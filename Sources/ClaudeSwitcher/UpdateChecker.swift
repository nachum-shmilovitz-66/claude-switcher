import Foundation
import SwitcherCore

/// Asks GitHub which releases of Claude Switcher there are, at start and once a day unless it is turned off. This is
/// the app's only network code. The request carries nothing about the user, the accounts or this copy of the app, and
/// nothing is downloaded or installed.
///
/// Everything here runs on the main thread.
final class UpdateChecker: NSObject, URLSessionDataDelegate {
    enum Outcome { case upToDate, newer(String), failed(String) }

    /// Turn it off before the first start with: defaults write com.shmilovitz.claudeswitcher CheckForUpdates -bool NO
    private static let onKey = "CheckForUpdates"
    private static let shownKey = "UpdateNoticeShown"
    private static let sizeLimit = 1 << 20

    /// Called when `unshown` has a version. If it isn't shown then, this is called again later.
    var notify: () -> Void = {}
    private(set) var newer: String?
    private var lastAnswer: Date?
    private var timer: Timer?
    private var body = Data()
    private var waiting: [(Outcome) -> Void] = []

    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }

    var isChecking: Bool { !waiting.isEmpty }

    var isOn: Bool {
        get { UserDefaults.standard.object(forKey: Self.onKey) == nil || UserDefaults.standard.bool(forKey: Self.onKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.onKey)
            if newValue { tick() }
        }
    }

    /// The newer version the user hasn't been told about. Once per version: the menu keeps showing it after that.
    var unshown: String? { isOn && UserDefaults.standard.string(forKey: Self.shownKey) != newer ? newer : nil }

    func markShown(_ version: String) { UserDefaults.standard.set(version, forKey: Self.shownKey) }

    private lazy var session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 30
        return URLSession(configuration: configuration, delegate: self, delegateQueue: .main)
    }()

    func start() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { self.tick() }
        // Often enough to try again soon when there was no connection, for example right after login.
        let timer = Timer(timeInterval: 15 * 60, repeats: true) { [weak self] _ in self?.tick() }
        timer.tolerance = 60
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        guard isOn, !isChecking else { return }
        guard ReleaseCheck.isDue(lastAnswer: lastAnswer, now: Date()) else { return announce() }
        check { [weak self] _ in self?.announce() }
    }

    private func announce() { if unshown != nil { notify() } }

    /// Asks once; a call while a check is under way gets the result of that one.
    func check(then done: @escaping (Outcome) -> Void) {
        waiting.append(done)
        guard waiting.count == 1 else { return }
        body = Data()
        var request = URLRequest(url: ReleaseCheck.releases)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        // GitHub wants a name. Without these two, macOS adds the app's and the system's version, and the user's languages.
        request.setValue("ClaudeSwitcher", forHTTPHeaderField: "User-Agent")
        request.setValue("en", forHTTPHeaderField: "Accept-Language")
        session.dataTask(with: request).resume()
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        body.append(data)
        if body.count > Self.sizeLimit { dataTask.cancel() }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let outcome = read(status: (task.response as? HTTPURLResponse)?.statusCode ?? 0, error)
        body = Data()
        let callers = waiting
        waiting = []
        // Last one first: the user's own check before the automatic one, which then has nothing left to say.
        callers.reversed().forEach { $0(outcome) }
    }

    private func read(status: Int, _ error: Error?) -> Outcome {
        guard body.count <= Self.sizeLimit else { return .failed("GitHub’s answer was too big.") }
        if let error { return .failed(error.localizedDescription) }
        guard let answer = ReleaseCheck.read(status: status, body: body, current: Self.version, fileEnding: "-macOS.pkg")
        else { return .failed("GitHub’s answer couldn’t be used (code \(status)).") }
        lastAnswer = Date()
        guard case .newer(let version) = answer else { newer = nil; return .upToDate }
        newer = version
        return .newer(version)
    }

    /// The request goes to GitHub's address and nowhere else.
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
