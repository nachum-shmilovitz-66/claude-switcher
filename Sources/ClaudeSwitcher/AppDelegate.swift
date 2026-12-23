import AppKit
import ServiceManagement
import SwitcherCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var store: AccountStore!
    private var copies: ClaudeCopies!
    private var router: SignInRouter!
    private var statusItem: NSStatusItem!
    private let menu = NSMenu()
    private let updates = UpdateChecker()
    private var lastUsedID: String?
    /// Accounts whose Claude is closing so that they can be removed.
    private var removing = Set<String>()

    /// "Will", not "did": a link that starts this app arrives between the two.
    func applicationWillFinishLaunching(_ notification: Notification) {
        let mine = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
        if mine.contains(where: { $0 != .current && !$0.isTerminated }) { exit(0) }   // e.g. a second build
        do { store = try AccountStore() } catch {
            show("Claude Switcher can’t read its accounts", error.localizedDescription)
            return NSApp.terminate(nil)
        }
        copies = ClaudeCopies(store: store)
        router = SignInRouter(copies: copies)
        router.changed = { [weak self] in self?.updateIcon() }
        router.failed = { [weak self] in self?.linkFailed($0) }
        router.applyHandler()   // undoes a takeover that a crash left behind

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.menu = menu
        menu.delegate = self
        menu.autoenablesItems = false
        updateIcon()
        openAtLoginByDefault()
        updates.notify = { [weak self] in
            self?.whenIdle {
                // Not over another question, and not while a sign-in is under way.
                guard let self, let version = self.updates.unshown, self.router.waitingFor == nil, NSApp.modalWindow == nil
                else { return }
                self.offer(version)
            }
        }
        updates.start()

        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(appActivated), name: NSWorkspace.didActivateApplicationNotification, object: nil)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let router, router.waitingFor != nil else { return .terminateNow }
        // Give claude:// links back before leaving, but never hang on it.
        var answered = false
        let answer = { if !answered { answered = true; NSApp.reply(toApplicationShouldTerminate: true) } }
        router.end(then: answer)
        let limit = Timer(timeInterval: 3, repeats: false) { _ in answer() }
        RunLoop.main.add(limit, forMode: .common)
        return .terminateLater
    }

    func application(_ application: NSApplication, open urls: [URL]) { urls.forEach { router?.receive($0) } }

    /// Opening Claude Switcher again (Spotlight, Finder) shows the menu at the pointer, which also helps when
    /// the menu bar is too full to show the icon.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        DispatchQueue.main.async { self.menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil) }
        return false
    }

    @objc private func appActivated(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.bundleIdentifier == ClaudeCopies.bundleID else { return }
        lastUsedID = copies.account(of: app)?.id
    }

    private func updateIcon() {
        let name = router.waitingFor == nil ? "person.2.circle" : "person.2.circle.fill"
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "Claude Switcher")
        image?.isTemplate = true
        statusItem.button?.image = image
        statusItem.button?.toolTip = "Switch Claude accounts"
    }

    // MARK: - Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard copies.appURL != nil else {
            menu.addItem(label("Claude isn’t installed on this Mac"))
            menu.addItem(.separator())
            addSettings()
            menu.addItem(item("Quit Claude Switcher", #selector(quit), key: "q"))
            return
        }
        let runningIDs = Set(copies.running.compactMap { copies.account(of: $0)?.id })
        for (index, account) in store.listed.enumerated() {
            let entry = item(account.name, #selector(openClicked(_:)), key: index < 9 ? "\(index + 1)" : "", account: account)
            let isRunning = runningIDs.contains(account.id)
            entry.state = account.id == lastUsedID && isRunning ? .on : .off
            entry.image = dot(isRunning)
            entry.toolTip = isRunning ? "Open. Click to switch to it." : "Not open. Click to start it."
            menu.addItem(entry)
        }
        if !store.listed.isEmpty { menu.addItem(.separator()) }
        if let waiting = router.waitingFor {
            menu.addItem(label("Waiting for the browser sign-in of “\(waiting.name)”"))
            menu.addItem(item("Stop Waiting", #selector(stopWaiting)))
            menu.addItem(.separator())
        }
        for account in store.accounts where removing.contains(account.id) {
            menu.addItem(label("Closing “\(account.name)” to remove it…"))
            menu.addItem(.separator())
        }
        menu.addItem(item("Add Account…", #selector(add), key: "n"))
        if !store.listed.isEmpty {
            let manage = NSMenuItem(title: "Manage", action: nil, keyEquivalent: "")
            manage.submenu = manageMenu(runningIDs)
            menu.addItem(manage)
        }
        menu.addItem(.separator())
        addSettings()
        menu.addItem(item("About Claude Switcher", #selector(about)))
        menu.addItem(item("Quit Claude Switcher", #selector(quit), key: "q"))
    }

    private func addSettings() {
        let login = item("Open at Login", #selector(toggleLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        let automatic = item("Check for Updates Automatically", #selector(toggleUpdates))
        automatic.state = updates.isOn ? .on : .off
        menu.addItem(automatic)
        if let newer = updates.newer {
            menu.addItem(item("Claude Switcher \(newer) Is Available…", #selector(offerNewer)))
        }
        menu.addItem(item(updates.isChecking ? "Checking for Updates…" : "Check for Updates…",
                          #selector(checkForUpdates), enabled: !updates.isChecking))
    }

    private func manageMenu(_ runningIDs: Set<String>) -> NSMenu {
        let result = NSMenu()
        for account in store.listed {
            let actions = NSMenu()
            actions.autoenablesItems = false
            let isRunning = runningIDs.contains(account.id)
            actions.addItem(item("Rename…", #selector(rename(_:)), account: account))
            actions.addItem(item("Sign In with the Browser…", #selector(signIn(_:)), account: account))
            actions.addItem(item("Close Its Claude", #selector(close(_:)), account: account, enabled: isRunning))
            if !account.isMain {
                actions.addItem(item("Show Data Folder", #selector(showFolder(_:)), account: account))
                actions.addItem(.separator())
                actions.addItem(item("Remove…", #selector(remove(_:)), account: account))
            }
            let entry = NSMenuItem(title: account.name, action: nil, keyEquivalent: "")
            entry.submenu = actions
            result.addItem(entry)
        }
        return result
    }

    private func item(_ title: String, _ action: Selector, key: String = "", account: Account? = nil,
                      enabled: Bool = true) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        item.representedObject = account?.id
        item.isEnabled = enabled
        return item
    }

    private func label(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func dot(_ isRunning: Bool) -> NSImage {
        NSImage(size: NSSize(width: 10, height: 10), flipped: false) { rect in
            let circle = NSBezierPath(ovalIn: rect.insetBy(dx: 1.5, dy: 1.5))
            if isRunning { NSColor.systemGreen.setFill(); circle.fill() }
            else { NSColor.tertiaryLabelColor.setStroke(); circle.stroke() }
            return true
        }
    }

    private func account(_ sender: NSMenuItem) -> Account? {
        store.accounts.first { $0.id == sender.representedObject as? String }
    }

    // MARK: - Actions

    @objc private func openClicked(_ sender: NSMenuItem) { if let account = account(sender) { open(account) } }

    private func open(_ account: Account, orElse: @escaping () -> Void = {}) {
        copies.open(account) { [weak self] error in
            orElse()
            var text = error.localizedDescription
            if case ClaudeCopies.CopyError.notAllowed = error { text += " Or click that Claude’s own icon in the Dock." }
            self?.show("Claude didn’t open its window", text)
        }
    }

    @objc private func add() {
        guard noOtherSignIn(than: nil) else { return }
        let others = store.listed.isEmpty ? "The Claude you use now is already included, as \(store.accounts[0].name): add only your other account."
            : "Your other accounts stay signed in."
        guard let name = ask("Add an account", "Name it, for example Work or Private. Claude then opens a new window "
                             + "where you sign in once. " + others, button: "Add", value: "")
        else { return }
        do { startSignIn(try store.add(name: name)) } catch { show("The account wasn’t added", error.localizedDescription) }
    }

    @objc private func signIn(_ sender: NSMenuItem) { if let account = account(sender) { startSignIn(account) } }

    private func startSignIn(_ account: Account) {
        guard noOtherSignIn(than: account) else { return }
        // With no other copy running, macOS already sends the link to the right one.
        if copies.running.contains(where: { copies.account(of: $0)?.id != account.id }) { router.begin(account) }
        open(account) { [weak self] in self?.router.end() }
    }

    /// One sign-in at a time: a link doesn't say which account it is for.
    private func noOtherSignIn(than account: Account?) -> Bool {
        guard let waiting = router.waitingFor, waiting.id != account?.id else { return true }
        show("“\(waiting.name)” is still signing in", "Finish that sign-in first, or choose Stop Waiting in the menu.")
        return false
    }

    @objc private func stopWaiting() { router.end() }

    @objc private func rename(_ sender: NSMenuItem) {
        guard let account = account(sender),
              let name = ask("Rename “\(account.name)”", "", button: "Rename", value: account.name) else { return }
        do { try store.rename(account.id, to: name) } catch { show("The name wasn’t changed", error.localizedDescription) }
    }

    @objc private func close(_ sender: NSMenuItem) {
        guard let account = account(sender) else { return }
        copies.copy(for: account)?.terminate()
    }

    @objc private func showFolder(_ sender: NSMenuItem) {
        guard let account = account(sender), let folder = store.folder(of: account) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([folder])
    }

    @objc private func remove(_ sender: NSMenuItem) {
        guard let account = account(sender), !account.isMain, !removing.contains(account.id) else { return }
        let isOpen = copies.copy(for: account) != nil
        let alert = NSAlert()
        alert.messageText = "Remove “\(account.name)”?"
        alert.informativeText = (isOpen ? "Its Claude is open and closes first, which stops anything it is doing. " : "")
            + "Its data folder on this Mac moves to the Trash: the sign-in, settings, and local Code "
            + "and Cowork sessions. Chats stored on claude.ai stay there."
        alert.addButton(withTitle: isOpen ? "Close and Move to Trash" : "Move to Trash").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        guard run(alert) == .alertFirstButtonReturn else { return }
        // It may have been opened while the question was up; then the answer didn't cover closing it.
        guard isOpen || copies.isFree(account) else { return notClosed(account) }
        removing.insert(account.id)
        copies.close(account) { [weak self] closed in
            guard let self else { return }
            removing.remove(account.id)
            guard closed else { return notClosed(account) }
            do {
                if router.waitingFor?.id == account.id { router.end() }
                try store.remove(account.id) { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
            } catch { show("The account wasn’t removed", error.localizedDescription) }
        }
    }

    private func notClosed(_ account: Account) {
        show("“\(account.name)” wasn’t removed", "Its Claude hasn’t quit yet. It may still be finishing, or asking "
             + "something in its window. Try again once it has closed.")
    }

    /// Open at Login starts out on. Done once, at the first start of an installed copy, so turning it off lasts.
    private func openAtLoginByDefault() {
        guard Bundle.main.bundlePath.contains("/Applications/"),
              !UserDefaults.standard.bool(forKey: Self.loginDecided) else { return }
        UserDefaults.standard.set(true, forKey: Self.loginDecided)
        if SMAppService.mainApp.status != .enabled { try? SMAppService.mainApp.register() }
    }

    private static let loginDecided = "OpenAtLoginDefaultApplied"

    @objc private func toggleLogin() {
        UserDefaults.standard.set(true, forKey: Self.loginDecided)
        // Turned off in System Settings: only the user can turn it on again, there.
        if SMAppService.mainApp.status == .requiresApproval { return SMAppService.openSystemSettingsLoginItems() }
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch { show("Open at Login didn’t change", error.localizedDescription) }
    }

    @objc private func toggleUpdates() { updates.isOn.toggle() }

    @objc private func offerNewer() { if let newer = updates.newer { offer(newer) } }

    @objc private func checkForUpdates() {
        updates.check { [weak self] outcome in
            self?.whenIdle {
                switch outcome {
                case .upToDate:
                    self?.show("Claude Switcher is up to date", "There is no newer version for the Mac. You have \(UpdateChecker.version).")
                case .newer(let version): self?.offer(version)
                case .failed(let reason): self?.show("Couldn’t check for updates", reason)
                }
            }
        }
    }

    /// Runs once no menu is open. A dialog shown from a block on the main queue would hold up everything else there.
    private func whenIdle(_ block: @escaping () -> Void) { RunLoop.main.perform(inModes: [.default], block: block) }

    private func offer(_ version: String) {
        updates.markShown(version)
        let alert = NSAlert()
        alert.messageText = "Claude Switcher \(version) is available"
        alert.informativeText = "You have \(UpdateChecker.version). The release page says what is new and has the download."
        alert.addButton(withTitle: "Open Release Page")
        alert.addButton(withTitle: "Later")
        guard run(alert) == .alertFirstButtonReturn, let page = ReleaseCheck.page(of: version) else { return }
        NSWorkspace.shared.open(page)
    }

    @objc private func about() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(nil)
    }

    @objc private func quit() { NSApp.terminate(nil) }

    // MARK: - Dialogs

    private func linkFailed(_ error: Error) {
        show("The sign-in link didn’t reach Claude", error.localizedDescription)
    }

    private func ask(_ title: String, _ text: String, button: String, value: String) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 230, height: 24))
        field.stringValue = value
        field.placeholderString = "Account name"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        return run(alert) == .alertFirstButtonReturn ? field.stringValue : nil
    }

    private func show(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        _ = run(alert)
    }

    private func run(_ alert: NSAlert) -> NSApplication.ModalResponse {
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal()
    }
}
