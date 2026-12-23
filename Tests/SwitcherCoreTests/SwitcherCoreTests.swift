import XCTest
@testable import SwitcherCore

final class AccountStoreTests: XCTestCase {
    private var root: URL!
    private let files = FileManager.default

    override func setUpWithError() throws {
        root = files.temporaryDirectory.appendingPathComponent("switcher-\(UUID().uuidString)")
    }
    override func tearDownWithError() throws { try? files.removeItem(at: root) }

    private func mode(_ url: URL) throws -> Int {
        try XCTUnwrap(files.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int)
    }
    private func write(_ text: String) throws {
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: root.appendingPathComponent("accounts.json"))
    }

    func testStartsWithTheMainAccountInClaudesOwnFolder() throws {
        let store = try AccountStore(root: root)
        XCTAssertEqual(store.accounts, [Account(id: "main", name: "Main")])
        XCTAssertNil(store.folder(of: store.accounts[0]))
    }

    func testAddCreatesAPrivateFolderAndIsRemembered() throws {
        let account = try AccountStore(root: root).add(name: "  Work Account ")
        XCTAssertEqual(account, Account(id: "work-account", name: "Work Account"))
        let store = try AccountStore(root: root)
        XCTAssertEqual(store.accounts.map(\.name), ["Main", "Work Account"])
        XCTAssertEqual(try mode(root), 0o700)
        XCTAssertEqual(try mode(XCTUnwrap(store.folder(of: account))), 0o700)
        XCTAssertEqual(try mode(root.appendingPathComponent("accounts.json")), 0o600)
    }

    func testRefusesEmptyAndDuplicateNames() throws {
        let store = try AccountStore(root: root)
        try store.add(name: "Work")
        XCTAssertThrowsError(try store.add(name: " \n ")) { XCTAssertEqual($0 as? AccountError, .emptyName) }
        XCTAssertThrowsError(try store.add(name: "WORK")) { XCTAssertEqual($0 as? AccountError, .duplicateName("WORK")) }
        XCTAssertEqual(store.accounts.count, 2)
    }

    func testFolderNamesAreSafeAndUnique() throws {
        let store = try AccountStore(root: root)
        XCTAssertEqual(try store.add(name: "../../etc").id, "etc")
        XCTAssertEqual(try store.add(name: "etc!").id, "etc-2")
        XCTAssertEqual(try store.add(name: "✨").id, "account")
        XCTAssertTrue(AccountStore.isValidID(try store.add(name: "עבודה").id))
        try store.rename("main", to: "Home")
        XCTAssertEqual(try store.add(name: "main").id, "main-2")
    }

    func testRenameKeepsTheFolder() throws {
        let store = try AccountStore(root: root)
        let account = try store.add(name: "Work")
        try store.rename(account.id, to: "Office")
        try store.rename(account.id, to: "office")   // its own name in another case is fine
        XCTAssertEqual(try AccountStore(root: root).accounts.last, Account(id: "work", name: "office"))
        XCTAssertThrowsError(try store.rename("gone", to: "x")) { XCTAssertEqual($0 as? AccountError, .unknownAccount) }
    }

    func testMainIsListedOnlyWhileThereIsAnotherAccount() throws {
        let store = try AccountStore(root: root)
        XCTAssertEqual(store.listed, [])
        let work = try store.add(name: "Work")
        XCTAssertEqual(store.listed.map(\.name), ["Main", "Work"])
        try store.remove(work.id) { try self.files.removeItem(at: $0) }
        XCTAssertEqual(store.listed, [])
        XCTAssertEqual(store.accounts.map(\.id), ["main"])
    }

    func testRemoveDiscardsTheFolder() throws {
        let store = try AccountStore(root: root)
        let account = try store.add(name: "Work")
        try store.remove(account.id) { try self.files.removeItem(at: $0) }
        XCTAssertEqual(try AccountStore(root: root).accounts.map(\.id), ["main"])
        XCTAssertThrowsError(try store.remove("main") { _ in XCTFail("must not touch Claude's own folder") }) {
            XCTAssertEqual($0 as? AccountError, .mainAccount)
        }
    }

    func testAFailedDiscardKeepsTheAccount() throws {
        let store = try AccountStore(root: root)
        let account = try store.add(name: "Work")
        XCTAssertThrowsError(try store.remove(account.id) { _ in throw CocoaError(.fileWriteNoPermission) })
        XCTAssertEqual(store.accounts.last, account)
    }

    func testADamagedListIsKeptAsideAndRebuiltFromTheFolders() throws {
        try AccountStore(root: root).add(name: "Work")
        try write("{broken")
        XCTAssertEqual(try AccountStore(root: root).accounts.map(\.id), ["main", "work"])
        XCTAssertTrue(try files.contentsOfDirectory(atPath: root.path).contains { $0.hasPrefix("accounts-damaged-") })
    }

    func testAnEditedListCannotPointOutsideTheRoot() throws {
        try write(#"[{"id":"../../Documents","name":"x"},{"id":"/etc","name":"y"},{"id":"ok","name":"a"},{"id":"ok","name":"b"}]"#)
        XCTAssertEqual(try AccountStore(root: root).accounts.map(\.id), ["main", "ok"])
    }

    func testFindsTheAccountOfARunningCopy() throws {
        let store = try AccountStore(root: root)
        let work = try store.add(name: "Work")
        XCTAssertEqual(store.account(usingFolder: nil)?.id, "main")
        XCTAssertEqual(store.account(usingFolder: store.folder(of: work)!.path + "/"), work)
        XCTAssertNil(store.account(usingFolder: "/tmp/other"))
        let main = root.deletingLastPathComponent().appendingPathComponent("Claude")
        XCTAssertEqual(store.account(usingFolder: main.path)?.id, "main")
    }
}

final class ProcessArgumentsTests: XCTestCase {
    private func block(_ count: Int32, _ text: String) -> [UInt8] {
        withUnsafeBytes(of: count) { Array($0) } + Array(text.utf8)
    }

    func testReadsArgumentsAndStopsBeforeTheEnvironment() {
        let bytes = block(2, "/A/Claude\0\0\0\0/A/Claude\0--user-data-dir=/x y/work\0SECRET=1\0")
        XCTAssertEqual(ProcessArguments.parse(bytes), ["/A/Claude", "--user-data-dir=/x y/work"])
    }

    func testKeepsEmptyArguments() {
        XCTAssertEqual(ProcessArguments.parse(block(3, "/A\0\0a\0\0b\0")), ["a", "", "b"])
    }

    func testRefusesCutOffData() {
        XCTAssertNil(ProcessArguments.parse([]))
        XCTAssertNil(ProcessArguments.parse(block(0, "/A\0")))
        XCTAssertNil(ProcessArguments.parse(block(5, "/A\0\0a\0")))
    }

    func testReadsARealProcess() {
        XCTAssertEqual(ProcessArguments.of(pid: getpid())?.count, CommandLine.arguments.count)
        XCTAssertNil(ProcessArguments.of(pid: -5))
    }

    func testFindsTheDataFolder() {
        XCTAssertEqual(ProcessArguments.dataFolder(in: ["c", "--user-data-dir=/a b"]), "/a b")
        XCTAssertEqual(ProcessArguments.dataFolder(in: ["c", "--user-data-dir=/a", "-user-data-dir=/b"]), "/b")
        XCTAssertNil(ProcessArguments.dataFolder(in: ["c", "--other"]))
    }
}

final class ReleaseCheckTests: XCTestCase {
    private let mac = "ClaudeSwitcher-x-macOS.pkg", windows = "ClaudeSwitcher-x-Windows-Setup.exe"

    private func release(_ tag: String, _ files: [String], draft: Bool = false, prerelease: Bool = false) -> [String: Any] {
        ["tag_name": tag, "draft": draft, "prerelease": prerelease, "html_url": "https://evil.example",
         "assets": files.map { ["name": $0, "size": 1] }]
    }

    private func read(_ releases: [[String: Any]], current: String = "0.1.9", status: Int = 200) -> ReleaseCheck.Answer? {
        ReleaseCheck.read(status: status, body: try! JSONSerialization.data(withJSONObject: releases), current: current,
                          fileEnding: "-macOS.pkg")
    }

    private func read(_ tag: String, current: String = "0.1.9", status: Int = 200) -> ReleaseCheck.Answer? {
        read([release(tag, [mac])], current: current, status: status)
    }

    func testComparesVersionsAsNumbers() {
        XCTAssertEqual(read("v0.1.10"), .newer("0.1.10"))
        XCTAssertEqual(read("v1.0.0"), .newer("1.0.0"))
        XCTAssertEqual(read("v0.1.9"), .upToDate)
        XCTAssertEqual(read("v0.1.2"), .upToDate)
    }

    func testOnlyReleasesWithAFileForThisSystemCount() {
        XCTAssertEqual(read([release("v0.2.0", [windows])]), .upToDate)
        XCTAssertEqual(read([release("v0.3.1", [windows]), release("v0.2.0", [mac]), release("v0.3.0", [mac, windows])]), .newer("0.3.0"))
    }

    func testDraftsAndPrereleasesDoNotCount() {
        XCTAssertEqual(read([release("v0.3.0", [mac], draft: true), release("v0.2.0", [mac], prerelease: true),
                             release("v0.1.9", [mac])]), .upToDate)
    }

    func testAFailedCheckIsNotUpToDate() {
        XCTAssertNil(read("v0.1.9", status: 403))
        XCTAssertNil(read("v0.1.9", status: 301))
        XCTAssertNil(read("latest"))
        XCTAssertNil(read("v0.1.9", current: ""))
        XCTAssertNil(read([]))
        XCTAssertNil(ReleaseCheck.read(status: 200, body: Data("<html>".utf8), current: "0.1.9", fileEnding: "-macOS.pkg"))
    }

    func testOnlyOpensThisProjectsReleasePages() {
        XCTAssertEqual(ReleaseCheck.page(of: "0.2.0")?.absoluteString,
                       "https://github.com/nachum-shmilovitz-66/claude-switcher/releases/tag/v0.2.0")
        for bad in ["", "0.2", "0.2.0/../../x", "0.2.0-beta", "0.2.0.1", "٠.٢.٠", "0..1", "1234567.0.0"] {
            XCTAssertNil(ReleaseCheck.page(of: bad), bad)
        }
    }

    func testChecksOnceADayCountedFromTheLastAnswer() {
        let now = Date()
        XCTAssertTrue(ReleaseCheck.isDue(lastAnswer: nil, now: now))
        XCTAssertFalse(ReleaseCheck.isDue(lastAnswer: now.addingTimeInterval(-23 * 3600), now: now))
        XCTAssertTrue(ReleaseCheck.isDue(lastAnswer: now.addingTimeInterval(-24 * 3600), now: now))
        XCTAssertTrue(ReleaseCheck.isDue(lastAnswer: now.addingTimeInterval(3600), now: now))
    }
}

final class SignInLinkTests: XCTestCase {
    private func finishes(_ link: String) -> Bool { SignInLink.finishesSignIn(URL(string: link)!) }

    func testKnowsSignInLinks() {
        XCTAssertTrue(finishes("claude://claude.ai/magic-link?x=1#abc"))
        XCTAssertTrue(finishes("claude://claude.ai/sso-callback?code=1"))
        XCTAssertTrue(finishes("claude://login/google-auth?code=1"))
        XCTAssertTrue(finishes("CLAUDE://claude.ai/magic-link/x"))
    }

    func testOtherLinksDoNotEndTheSignIn() {
        XCTAssertFalse(finishes("claude://claude.ai/new"))
        XCTAssertFalse(finishes("claude://login/anything"))
        XCTAssertFalse(finishes("claude://evil/magic-link"))
        XCTAssertFalse(finishes("claude://claude.ai/x/magic-link"))
        XCTAssertFalse(finishes("claude://login"))
        XCTAssertFalse(finishes("claude://claude.ai/new?q=magic-link"))
        XCTAssertFalse(finishes("https://claude.ai/magic-link"))
        XCTAssertFalse(SignInLink.isClaudeLink(URL(string: "https://claude.ai")!))
    }
}
