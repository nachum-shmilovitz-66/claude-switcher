import AppKit
import SwitcherCore

/// Sends the browser's sign-in link to the right account.
///
/// After a browser sign-in, the page opens a claude:// link. With several copies running, macOS gives it to the
/// copy that started first. So while one account signs in, the switcher takes claude:// links and passes them to
/// that account's copy; then it gives them back to Claude. Links are never logged or stored.
final class SignInRouter {
    var changed: () -> Void = {}
    var failed: (Error) -> Void = { _ in }

    /// The account that is signing in. Looked up by id, because it can be renamed meanwhile.
    var waitingFor: Account? { copies.store.accounts.first { $0.id == waitingID } }

    private let copies: ClaudeCopies
    private var waitingID: String?
    private var deadline = Date.distantPast
    private var timer: Timer?
    private static let limit: TimeInterval = 10 * 60

    init(copies: ClaudeCopies) { self.copies = copies }

    func begin(_ account: Account) {
        waitingID = account.id
        deadline = Date().addingTimeInterval(Self.limit)
        timer?.invalidate()
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)   // also while a menu or an alert is open
        self.timer = timer
        applyHandler()
        changed()
    }

    func end(then done: @escaping () -> Void = {}) {
        timer?.invalidate()
        timer = nil
        waitingID = nil
        applyHandler(then: done)
        changed()
    }

    private func tick() {
        // The handler is checked every time: a Claude that is just starting may register itself again.
        if Date() < deadline { applyHandler() } else { end() }
    }

    func receive(_ url: URL) {
        guard SignInLink.isClaudeLink(url) else { return }
        guard let account = waitingFor, Date() < deadline else {
            // Not for us (for example after a crash during a sign-in): give links back and let Claude open this one.
            end()
            guard let claude = copies.genuineAppURL else { return failed(ClaudeCopies.CopyError.notClaude) }
            NSWorkspace.shared.open([url], withApplicationAt: claude, configuration: .init()) { [weak self] _, error in
                if let error { DispatchQueue.main.async { self?.failed(error) } }
            }
            return
        }
        guard let target = copies.copy(for: account) else { return failed(ClaudeCopies.CopyError.notRunning) }
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let result = Result { try copies.deliver(url, to: target) }
            DispatchQueue.main.async {
                switch result {
                case .success:
                    target.activate(options: [.activateAllWindows])
                    if SignInLink.finishesSignIn(url), self.waitingID == account.id { self.end() }
                case .failure(let error):
                    self.failed(error)
                }
            }
        }
    }

    // MARK: - Who opens claude:// links

    private var current: URL? {
        NSWorkspace.shared.urlForApplication(toOpen: URL(string: "\(SignInLink.scheme)://")!)?.standardizedFileURL
    }

    /// Makes the handler what it should be now: this app during a sign-in, Claude otherwise. macOS changes it in the
    /// background, so the state is compared again afterwards in case it was changed meanwhile.
    func applyHandler(attempts: Int = 3, then done: @escaping () -> Void = {}) {
        let taking = waitingID != nil
        guard let wanted = taking ? Bundle.main.bundleURL : copies.genuineAppURL,
              current != wanted.standardizedFileURL, attempts > 0 else { return done() }
        NSWorkspace.shared.setDefaultApplication(at: wanted, toOpenURLsWithScheme: SignInLink.scheme) { [weak self] error in
            DispatchQueue.main.async {
                guard let self, error == nil else { return done() }
                self.applyHandler(attempts: attempts - 1, then: done)
            }
        }
    }
}
