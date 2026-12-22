import Foundation

/// One Claude account: a name the user chose, and the data folder that holds its login.
public struct Account: Codable, Equatable, Identifiable {
    /// The id of the account that lives in Claude's own data folder.
    public static let mainID = "main"

    /// "main", or the name of the account's folder.
    public let id: String
    public var name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    /// The account Claude uses when it is opened normally. It is never removed.
    public var isMain: Bool { id == Account.mainID }
}

public enum AccountError: LocalizedError, Equatable {
    case emptyName
    case duplicateName(String)
    case unknownAccount
    case mainAccount

    public var errorDescription: String? {
        switch self {
        case .emptyName: return "Type a name for the account."
        case .duplicateName(let name): return "There is already an account called “\(name)”."
        case .unknownAccount: return "That account no longer exists."
        case .mainAccount: return "The main account uses Claude’s own data folder and can’t be removed here."
        }
    }
}
