import Foundation

/// Rules for the claude:// links a browser sends back to the app.
public enum SignInLink {
    public static let scheme = "claude"
    /// The links Claude itself accepts as the end of a sign-in: host, then first part of the path.
    private static let endings: Set<String> = ["login/google-auth", "claude.ai/magic-link", "claude.ai/sso-callback"]

    public static func isClaudeLink(_ url: URL) -> Bool { url.scheme?.lowercased() == scheme }

    /// True for a link that finishes a sign-in, so the switcher can stop waiting for one.
    public static func finishesSignIn(_ url: URL) -> Bool {
        guard isClaudeLink(url), let host = url.host, url.pathComponents.count > 1 else { return false }
        return endings.contains("\(host)/\(url.pathComponents[1])".lowercased())
    }
}
