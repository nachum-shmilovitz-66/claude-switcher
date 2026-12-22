import AppKit
import Security
import SwitcherCore

/// The Claude desktop app and its running copies. Each copy uses one account's data folder.
/// Claude itself is never changed: a copy is the same app, started with `--user-data-dir`.
final class ClaudeCopies {
    static let bundleID = "com.anthropic.claudefordesktop"
    private static let requirement = "anchor apple generic and identifier \"\(bundleID)\""
        + " and certificate leaf[subject.OU] = \"Q6L2SF6YDW\""

    private static let rule: SecRequirement? = {
        var rule: SecRequirement?
        return SecRequirementCreateWithString(requirement as CFString, [], &rule) == errSecSuccess ? rule : nil
    }()

    let store: AccountStore
    /// Accounts whose Claude is starting and not in `running` yet, so a second click can't start another.
    private var starting = Set<String>()

    init(store: AccountStore) { self.store = store }

    var appURL: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID) }

    /// The Claude app, only if Anthropic signed it. Checks the program, not its thousands of resource files.
    var genuineAppURL: URL? {
        var code: SecStaticCode?
        guard let appURL, let rule = Self.rule,
              SecStaticCodeCreateWithPath(appURL as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSDoNotValidateResources), rule) == errSecSuccess
        else { return nil }
        return appURL
    }

    var running: [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).filter { !$0.isTerminated }
    }

    func account(of copy: NSRunningApplication) -> Account? {
        guard let arguments = ProcessArguments.of(pid: copy.processIdentifier) else { return nil }
        return store.account(usingFolder: ProcessArguments.dataFolder(in: arguments))
    }

    func copy(for account: Account) -> NSRunningApplication? {
        running.first { self.account(of: $0)?.id == account.id }
    }

    /// True when no Claude uses the account's folder or is about to. When a copy can't be read, the answer is no.
    func isFree(_ account: Account) -> Bool {
        !starting.contains(account.id) && allReadable && copy(for: account) == nil
    }

    private var allReadable: Bool {
        running.allSatisfy { ProcessArguments.of(pid: $0.processIdentifier) != nil }
    }

    /// Brings the account's Claude to the front, or starts it.
    ///
    /// Two copies must never share a data folder: Claude on macOS doesn't stop that itself, and it could damage
    /// the data. So a copy that runs is only ever activated, never started again.
    func open(_ account: Account, failed: @escaping (Error) -> Void) {
        guard let copy = copy(for: account) else { return start(account, failed: failed) }
        if #available(macOS 14, *) { NSApp.yieldActivation(to: copy) }
        copy.activate(options: [.activateAllWindows])
        // Claude keeps running after its window is closed; then it needs to be asked for its window. A copy that
        // just started has no window yet, so leave it alone.
        guard let started = copy.launchDate, started.timeIntervalSinceNow < -20 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
            guard !copy.isTerminated, !Self.hasWindow(copy.processIdentifier) else { return }
            DispatchQueue.global(qos: .userInitiated).async {
                do { try self.send(AEEventClass(kCoreEventClass), AEEventID(kAEReopenApplication), nil, to: copy) }
                catch { DispatchQueue.main.async { failed(error) } }
            }
        }
    }

    /// Quits the account's Claude the normal way and says whether its folder is free. Claude can ask about work in
    /// progress, and gives its own clean-up more than a minute, so this waits up to 100 seconds. Free means free twice
    /// in a row, which leaves a moment for its helper processes.
    func close(_ account: Account, then done: @escaping (Bool) -> Void) {
        copy(for: account)?.terminate()
        var checks = 0, free = 0
        let timer = Timer(timeInterval: 0.5, repeats: true) { timer in
            checks += 1
            free = self.isFree(account) ? free + 1 : 0
            guard free == 2 || checks == 200 else { return }
            timer.invalidate()
            done(free == 2)
        }
        RunLoop.main.add(timer, forMode: .common)
    }

    private func start(_ account: Account, failed: @escaping (Error) -> Void) {
        guard !starting.contains(account.id) else { return }
        guard let appURL = genuineAppURL else { return failed(CopyError.notClaude) }
        guard allReadable else { return failed(CopyError.unclear) }
        starting.insert(account.id)
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.activates = true
        if let folder = store.folder(of: account) {
            configuration.arguments = [ProcessArguments.folderSwitch + folder.path]
        }
        NSWorkspace.shared.openApplication(at: appURL, configuration: configuration) { _, error in
            DispatchQueue.main.async {
                self.starting.remove(account.id)
                if let error { failed(error) }
            }
        }
    }

    private static func hasWindow(_ pid: pid_t) -> Bool {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        return (list as? [[String: Any]] ?? []).contains { window in
            guard window[kCGWindowOwnerPID as String] as? pid_t == pid,
                  window[kCGWindowLayer as String] as? Int == 0,
                  let bounds = window[kCGWindowBounds as String] as? [String: Double] else { return false }
            return (bounds["Height"] ?? 0) > 200
        }
    }

    // MARK: - Messages to one copy

    enum CopyError: LocalizedError {
        case unclear, notRunning, notClaude, notAllowed, failed(Error)
        var errorDescription: String? {
            switch self {
            case .unclear: return "Another Claude is just starting or closing. Try again in a moment."
            case .notRunning: return "That account’s Claude isn’t open. Open it and sign in again."
            case .notClaude: return "This isn’t the Claude app signed by Anthropic."
            case .notAllowed:
                return "macOS didn’t allow Claude Switcher to control Claude. Turn on Claude under System Settings ▸ "
                    + "Privacy & Security ▸ Automation ▸ Claude Switcher, then try again."
            case .failed(let error): return error.localizedDescription
            }
        }
    }

    /// Hands a claude:// link to one copy. macOS alone would give it to whichever copy started first.
    /// Call it off the main thread (see `send`).
    func deliver(_ url: URL, to copy: NSRunningApplication) throws {
        try send(AEEventClass(kInternetEventClass), AEEventID(kAEGetURL),
                 NSAppleEventDescriptor(string: url.absoluteString), to: copy)
    }

    /// Sends an Apple event to one process. The first time, macOS asks the user for permission and this waits,
    /// so it must run off the main thread.
    private func send(_ eventClass: AEEventClass, _ eventID: AEEventID, _ object: NSAppleEventDescriptor?,
                      to copy: NSRunningApplication) throws {
        // A link can sign someone in, so events only go to a process signed by Anthropic.
        guard Self.isGenuine(copy.processIdentifier) else { throw CopyError.notClaude }
        let target = NSAppleEventDescriptor(processIdentifier: copy.processIdentifier)
        guard AEDeterminePermissionToAutomateTarget(target.aeDesc, eventClass, eventID, true) == noErr else {
            throw CopyError.notAllowed
        }
        // The question above can stay open for minutes, so check again who has this process id.
        guard !copy.isTerminated, Self.isGenuine(copy.processIdentifier) else { throw CopyError.notRunning }
        let event = NSAppleEventDescriptor(eventClass: eventClass, eventID: eventID, targetDescriptor: target,
                                           returnID: AEReturnID(kAutoGenerateReturnID),
                                           transactionID: AETransactionID(kAnyTransactionID))
        if let object { event.setParam(object, forKeyword: AEKeyword(keyDirectObject)) }
        do { _ = try event.sendEvent(options: [.noReply], timeout: 10) } catch { throw CopyError.failed(error) }
    }

    private static func isGenuine(_ pid: pid_t) -> Bool {
        var code: SecCode?
        let attributes = [kSecGuestAttributePid: pid] as CFDictionary
        guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &code) == errSecSuccess, let code,
              let rule else { return false }
        return SecCodeCheckValidity(code, [], rule) == errSecSuccess
    }
}
