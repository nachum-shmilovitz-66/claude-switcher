import Foundation

/// The list of accounts, kept in `accounts.json`, with one data folder per added account.
///
///     <root>/accounts.json
///     <root>/<id>/           Claude's data folder for that account
///
/// Folders hold login cookies, so everything is readable by the user only.
public final class AccountStore {
    public let root: URL
    public private(set) var accounts: [Account] = []

    /// What the menu shows: nothing while Main is alone, because there is nothing to switch to yet.
    public var listed: [Account] { accounts.count > 1 ? accounts : [] }

    private var file: URL { root.appendingPathComponent("accounts.json") }
    private let files = FileManager.default

    public static var defaultRoot: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ClaudeSwitcher", isDirectory: true)
    }

    /// Claude's own data folder, which the main account uses.
    private let mainFolder: URL

    public init(root: URL = AccountStore.defaultRoot, mainFolder: URL? = nil) throws {
        self.root = root
        self.mainFolder = mainFolder ?? root.deletingLastPathComponent().appendingPathComponent("Claude")
        try files.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
        try load()
    }

    /// The account's data folder, or nil for the main account (Claude's own folder).
    public func folder(of account: Account) -> URL? {
        account.isMain ? nil : root.appendingPathComponent(account.id, isDirectory: true)
    }

    /// The account whose data folder a running Claude uses. `path` is nil when it was started normally.
    public func account(usingFolder path: String?) -> Account? {
        guard let path else { return accounts.first(where: \.isMain) }
        let wanted = Self.canonical(path)
        if wanted == Self.canonical(mainFolder.path) { return accounts.first(where: \.isMain) }
        return accounts.first { folder(of: $0).map { Self.canonical($0.path) == wanted } ?? false }
    }

    @discardableResult
    public func add(name: String) throws -> Account {
        let name = try checked(name, except: nil)
        let account = Account(id: freeID(for: name), name: name)
        try files.createDirectory(at: folder(of: account)!, withIntermediateDirectories: false,
                                  attributes: [.posixPermissions: 0o700])
        try save(accounts + [account])
        return account
    }

    public func rename(_ id: String, to name: String) throws {
        guard let index = accounts.firstIndex(where: { $0.id == id }) else { throw AccountError.unknownAccount }
        var changed = accounts
        changed[index].name = try checked(name, except: id)
        try save(changed)
    }

    /// Takes the account off the list. `discardFolder` moves its data folder away (the app uses the Trash);
    /// if that fails, the account stays.
    public func remove(_ id: String, discardFolder: (URL) throws -> Void) throws {
        guard let account = accounts.first(where: { $0.id == id }) else { throw AccountError.unknownAccount }
        guard let folder = folder(of: account) else { throw AccountError.mainAccount }
        if files.fileExists(atPath: folder.path) { try discardFolder(folder) }
        try save(accounts.filter { $0.id != id })
    }

    // MARK: - Names and ids

    private func checked(_ name: String, except id: String?) throws -> String {
        let name = name.components(separatedBy: .controlCharacters).joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw AccountError.emptyName }
        let short = String(name.prefix(40))
        if accounts.contains(where: { $0.id != id && $0.name.caseInsensitiveCompare(short) == .orderedSame }) {
            throw AccountError.duplicateName(short)
        }
        return short
    }

    private func freeID(for name: String) -> String {
        let base = Self.slug(name)
        var candidate = base
        var number = 2
        while candidate == Account.mainID || accounts.contains(where: { $0.id == candidate })
            || files.fileExists(atPath: root.appendingPathComponent(candidate).path) {
            candidate = "\(base)-\(number)"
            number += 1
        }
        return candidate
    }

    /// A short, plain folder name: a–z, 0–9 and dashes. Short, because Claude makes sockets below it and
    /// macOS limits a socket's path to 104 characters.
    static func slug(_ name: String) -> String {
        let latin = name.applyingTransform(.toLatin, reverse: false)?
            .applyingTransform(.stripDiacritics, reverse: false) ?? name
        let words = latin.lowercased().split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
        let slug = String(words.joined(separator: "-").prefix(20))
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return slug.isEmpty ? "account" : slug
    }

    static func isValidID(_ id: String) -> Bool {
        !id.isEmpty && !id.hasPrefix("-")
            && id.allSatisfy { $0.isASCII && ($0.isLowercase || $0.isNumber || $0 == "-") }
    }

    static func canonical(_ path: String) -> String {
        URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
    }

    // MARK: - Disk

    private func load() throws {
        var list: [Account] = []
        if files.fileExists(atPath: file.path) {
            let data = try Data(contentsOf: file)
            if let saved = try? JSONDecoder().decode([Account].self, from: data) {
                // An id becomes a path, so an edited file must not be able to point outside the root.
                list = saved.filter { Self.isValidID($0.id) }
            } else {
                // Keep the damaged file and rebuild the list from the folders below.
                let aside = root.appendingPathComponent("accounts-damaged-\(UUID().uuidString.prefix(8)).json")
                try files.moveItem(at: file, to: aside)
            }
        }
        var seen = Set<String>()
        list = list.filter { seen.insert($0.id).inserted }
        if !seen.contains(Account.mainID) { list.insert(Account(id: Account.mainID, name: "Main"), at: 0) }

        // A folder that is not on the list still holds a login: show it instead of losing it.
        let folders = try files.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey])
        for folder in folders.sorted(by: { $0.path < $1.path }) {
            let id = folder.lastPathComponent
            let isFolder = (try? folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isFolder, Self.isValidID(id), seen.insert(id).inserted { list.append(Account(id: id, name: id)) }
        }
        accounts = list
    }

    private func save(_ list: [Account]) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(list).write(to: file, options: .atomic)
        try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        accounts = list
    }
}
