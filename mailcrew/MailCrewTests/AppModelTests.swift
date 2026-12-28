import MailCrewCore
import XCTest

@testable import MailCrewMac

/// Which screen shows, and what the inbox does with what the Rust side
/// answers. Google, the Keychain and the browser are out of reach
/// (DEVELOPMENT.md): the Rust side here is `FakeCore`.
@MainActor
final class AppModelTests: XCTestCase {
    private var core: FakeCore!
    private var opened: [URL] = []

    override func setUp() {
        core = FakeCore()
        opened = []
    }

    private func model() -> AppModel {
        AppModel(core: core, openURL: { [unowned self] in opened.append($0) })
    }

    func testStartsAtTheSignInWhenNobodyIsSignedIn() async {
        let model = model()
        await model.start()
        XCTAssertEqual(model.screen, .signIn)
        XCTAssertNil(model.signInError)
        XCTAssertTrue(core.inboxCalls.isEmpty)
    }

    func testStartsAtTheSignInWithWhyWhenTheAccountsCannotBeRead() async {
        core.accountsError = .Keychain(message: "キーチェーンを読めませんでした")
        let model = model()
        await model.start()
        XCTAssertEqual(model.screen, .signIn)
        XCTAssertEqual(model.signInError, "キーチェーンを読めませんでした")
    }

    func testStartsAtTheInboxOfEveryAccount() async {
        core.accounts = ["a@example.com"]
        core.inboxAnswers = [.success(InboxPage(cards: [card("t1"), card("t2")], failures: []))]
        let model = model()
        await model.start()
        XCTAssertEqual(model.screen, .inbox)
        XCTAssertEqual(model.cards.map(\.id), ["t1", "t2"])
        XCTAssertEqual(core.inboxCalls.count, 1)
        XCTAssertEqual(core.inboxCalls[0].accounts, [])
        XCTAssertEqual(core.inboxCalls[0].mailbox, .inbox)
        XCTAssertEqual(core.inboxCalls[0].query, "")
    }

    func testAnAccountThatDidNotAnswerIsANotice() async {
        core.accounts = ["a@example.com", "b@example.com"]
        core.inboxAnswers = [.success(InboxPage(
            cards: [card("t1")],
            failures: [AccountFailure(account: "b@example.com", kind: .network, message: "つながりません")]
        ))]
        let model = model()
        await model.start()
        XCTAssertEqual(model.cards.map(\.id), ["t1"])
        XCTAssertEqual(model.notice, "b@example.com: つながりません")
        XCTAssertTrue(model.showsAccounts)
    }

    private func signedOut(_ account: String) -> AccountFailure {
        AccountFailure(account: account, kind: .signedOut, message: "ログインし直してください")
    }

    func testAnExpiredAccountStaysAndAsksToSignInAgain() async {
        core.accounts = ["a@example.com", "b@example.com"]
        core.expired = ["b@example.com"]
        core.inboxAnswers = [.success(InboxPage(cards: [card("t1")], failures: [signedOut("b@example.com")]))]
        let model = model()
        await model.start()
        XCTAssertEqual(model.screen, .inbox)
        XCTAssertEqual(model.accounts, ["a@example.com", "b@example.com"])
        XCTAssertEqual(model.expiredAccounts, ["b@example.com"])
        XCTAssertEqual(model.cards.map(\.id), ["t1"])
        XCTAssertFalse(model.needsSignInAgain)
        XCTAssertNil(model.notice)
    }

    func testEveryAccountExpiredStaysInTheInboxAndAsksToSignInAgain() async {
        core.accounts = ["a@example.com"]
        core.expired = ["a@example.com"]
        core.inboxAnswers = [.success(InboxPage(cards: [], failures: [signedOut("a@example.com")]))]
        let model = model()
        await model.start()
        XCTAssertEqual(model.screen, .inbox)
        XCTAssertTrue(model.needsSignInAgain)
        // It signed in again.
        core.expired = []
        await model.load()
        XCTAssertFalse(model.needsSignInAgain)
        XCTAssertTrue(model.expiredAccounts.isEmpty)
    }

    func testAnActionThatFindsTheAccountExpiredTakesItsCardsOffAndSaysWhy() async {
        core.accounts = ["a@example.com", "b@example.com"]
        core.inboxAnswers = [.success(InboxPage(
            cards: [card("t1"), card("t2", account: "b@example.com"), card("t3", account: "b@example.com")],
            failures: []
        ))]
        let model = model()
        await model.start()
        core.expired = ["b@example.com"]
        core.actionError = .SignedOut(message: "ログインし直してください")
        await model.archive(model.cards[1])
        XCTAssertEqual(model.cards.map(\.id), ["t1"])
        XCTAssertEqual(model.expiredAccounts, ["b@example.com"])
        XCTAssertEqual(model.notice, "ログインし直してください")
        XCTAssertEqual(model.screen, .inbox)
    }

    func testSigningInAgainNamesTheAccountAndSaysWhyItFailed() async {
        core.accounts = ["a@example.com", "b@example.com"]
        core.expired = ["b@example.com"]
        core.startSignInError = .Network(message: "つながりません")
        let model = model()
        await model.start()
        await model.signInAgain("b@example.com")
        XCTAssertEqual(core.signInAgainCalls, ["b@example.com"])
        XCTAssertEqual(model.signInAgainError, "つながりません")
        XCTAssertNil(model.signingInAgain)
        XCTAssertFalse(model.changingAccounts)
        XCTAssertEqual(model.expiredAccounts, ["b@example.com"])
        XCTAssertTrue(opened.isEmpty)

        core.startSignInError = .Cancelled(message: "中止しました")
        await model.signInAgain("b@example.com")
        XCTAssertNil(model.signInAgainError)
    }

    func testAFailedLoadKeepsTheCardsAndSaysWhy() async {
        core.accounts = ["a@example.com"]
        core.inboxAnswers = [.success(InboxPage(cards: [card("t1")], failures: []))]
        let model = model()
        await model.start()
        core.inboxAnswers = [.failure(.Network(message: "つながりません"))]
        await model.load()
        XCTAssertEqual(model.screen, .inbox)
        XCTAssertEqual(model.cards.map(\.id), ["t1"])
        XCTAssertEqual(model.notice, "つながりません")
    }

    func testASignInThatCannotStartSaysWhy() async {
        core.startSignInError = .Internal(message: "クライアント ID とクライアント シークレットを入力してください")
        let model = model()
        await model.start()
        await model.signIn(clientId: "", clientSecret: "")
        XCTAssertEqual(model.screen, .signIn)
        XCTAssertFalse(model.signingIn)
        XCTAssertEqual(model.signInError, "クライアント ID とクライアント シークレットを入力してください")
        XCTAssertTrue(opened.isEmpty)
    }

    func testACancelledSignInSaysNothing() async {
        core.startSignInError = .Cancelled(message: "中止しました")
        let model = model()
        await model.start()
        await model.signIn(clientId: "id", clientSecret: "secret")
        XCTAssertEqual(model.screen, .signIn)
        XCTAssertNil(model.signInError)
    }
}
