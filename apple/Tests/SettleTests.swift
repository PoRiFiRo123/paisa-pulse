import SwiftData
import XCTest
@testable import PaisaPulse

/// Settling up: what's still open, the money it records, the request text. Same cases as Android SettleTest.
@MainActor
final class SettleTests: XCTestCase {
  private func e(_ id: String, _ amount: Int, _ at: Double, friend: String = "jay", group: String? = nil, txn: String? = nil,
                 note: String? = nil) -> SplitEntry {
    let d = Date(timeIntervalSince1970: at)
    return SplitEntry(id: id, friendId: friend, txnId: txn, amount: amount, note: note, groupId: group, occurredAt: d, createdAt: d)
  }

  func testOldestPaidFirst() {
    let open = SplitSettle.open([e("e1", 1_000_00, 1), e("e2", 500_00, 2), e("s", -1_200_00, 3, note: "Settled up")])
    XCTAssertEqual(open, ["e1": 0, "e2": 300_00, "s": 0])
  }

  func testPartOfOne() {
    let open = SplitSettle.open([e("date", 1_394_00, 1, txn: "t"), e("s", -700_00, 2)])
    XCTAssertEqual(open["date"], 694_00)
    let s = SplitSettle.status(amount: 1_394_00, left: open["date"]!)
    XCTAssertEqual(s.text, "owes ₹694 of ₹1,394")
    XCTAssertFalse(s.settled)
  }

  func testGroupSettleUpPaysThatGroupFirst() {
    let open = SplitSettle.open([e("b", 300_00, 1), e("g1", 500_00, 2, group: "g"), e("gs", -500_00, 3, group: "g")])
    XCTAssertEqual(open, ["b": 300_00, "g1": 0, "gs": 0])
    // A settle-up outside any group covers group amounts too.
    XCTAssertEqual(SplitSettle.open([e("g1", 500_00, 1, group: "g"), e("s", -500_00, 2)])["g1"], 0)
  }

  func testYouOweAndPaidBack() {
    XCTAssertEqual(SplitSettle.open([e("n", -500_00, 1), e("p", 500_00, 2, note: "Paid by UPI")]), ["n": 0, "p": 0])
    XCTAssertEqual(SplitSettle.status(amount: -500_00, left: 0).text, "you paid them back")
    XCTAssertTrue(SplitSettle.status(amount: -500_00, left: 0).settled)
  }

  func testOverpaymentStaysOpenAndPeopleAreSeparate() {
    let open = SplitSettle.open([e("e1", 500_00, 1), e("s", -800_00, 2), e("r", 200_00, 1, friend: "ravi")])
    XCTAssertEqual(open, ["e1": 0, "s": -300_00, "r": 200_00])
  }

  func testStatusText() {
    XCTAssertEqual(SplitSettle.status(amount: 1_394_00, left: 1_394_00).text, "owes ₹1,394")
    XCTAssertEqual(SplitSettle.status(amount: 1_394_00, left: 0).text, "paid you back")
    XCTAssertEqual(SplitSettle.status(amount: -500_00, left: -500_00).text, "paid, you owe ₹500")
    XCTAssertEqual(SplitSettle.status(amount: -500_00, left: -200_00).text, "you owe ₹200 of ₹500")
  }

  /// Bank of Baroda paid ₹2,788 for a date; Agent Jay owes half.
  private func seed(_ context: ModelContext) {
    context.insert(Account(id: "bob", name: "Bank of Baroda", type: .bank, openingBalance: 10_000_00, color: "#000000", icon: "building.columns.fill", sortOrder: 1))
    context.insert(Account(id: "axis", name: "Axis MyZone", type: .card, color: "#000000", icon: "creditcard.fill", sortOrder: 0))
    context.insert(Txn(id: "t", type: .expense, amount: 2_788_00, accountId: "bob", occurredAt: Date(timeIntervalSince1970: 1), splitShare: 1_394_00))
    context.insert(e("date", 1_394_00, 1, txn: "t"))
  }

  func testTheyPaidYouBack() throws {
    let container = Store.makeContainer(inMemory: true)
    let context = container.mainContext
    seed(context)
    let (entry, t) = SplitMoney.settle(friendId: "jay", name: "Agent Jay", amount: 1_394_00, groupId: nil, accountId: "bob",
                                       at: Date(timeIntervalSince1970: 5), context: context)
    try context.save()
    XCTAssertEqual(entry.amount, -1_394_00)
    XCTAssertEqual(entry.note, "Settled up")
    let money = try XCTUnwrap(t)
    XCTAssertEqual(money.type, .transfer)
    XCTAssertEqual(money.accountId, SplitMoney.accountId)
    XCTAssertEqual(money.toAccountId, "bob")
    XCTAssertEqual(money.payee, "Agent Jay paid back")
    XCTAssertEqual(money.externalId, "settle:\(entry.id)")
    XCTAssertEqual(SplitMoney.entryId(money), entry.id)
    let accounts = try context.fetch(FetchDescriptor<Account>())
    let hidden = try XCTUnwrap(accounts.first { $0.id == SplitMoney.accountId })
    XCTAssertNotNil(hidden.archivedAt)
    XCTAssertTrue(hidden.excludeFromTotals)
    // The bank is back to what you really spent, and only your share counts as spending; nothing counts as income.
    let txns = try context.fetch(FetchDescriptor<Txn>())
    XCTAssertEqual(Ledger.balances(accounts: accounts, txns: txns)["bob"], 10_000_00 - 1_394_00)
    XCTAssertEqual(Ledger.summary(txns, in: DateInterval(start: .distantPast, end: Date(timeIntervalSince1970: 10))),
                   Ledger.Summary(spent: 1_394_00, income: 0))
    XCTAssertEqual(SplitSettle.open(try context.fetch(FetchDescriptor<SplitEntry>()))["date"], 0)
    withExtendedLifetime(container) {}
  }

  func testYouPaidThemBack() throws {
    let container = Store.makeContainer(inMemory: true)
    let context = container.mainContext
    seed(context)
    let (entry, t) = SplitMoney.settle(friendId: "jay", name: "Agent Jay", amount: -500_00, groupId: "g", accountId: "bob",
                                       at: Date(timeIntervalSince1970: 5), note: "Paid by UPI", context: context)
    try context.save()
    XCTAssertEqual(entry.amount, 500_00)
    XCTAssertEqual(entry.groupId, "g")
    let money = try XCTUnwrap(t)
    XCTAssertEqual(money.type, .expense)
    XCTAssertEqual(money.accountId, "bob")
    XCTAssertNil(money.toAccountId)
    XCTAssertEqual(money.payee, "Paid back Agent Jay")
    XCTAssertEqual(money.note, "Paid by UPI")
    XCTAssertEqual(money.amount, 500_00)
    XCTAssertFalse(try context.fetch(FetchDescriptor<Account>()).contains { $0.id == SplitMoney.accountId })
    withExtendedLifetime(container) {}
  }

  func testWithoutMoneyAndRemove() throws {
    let container = Store.makeContainer(inMemory: true)
    let context = container.mainContext
    seed(context)
    let quiet = SplitMoney.settle(friendId: "jay", name: "Agent Jay", amount: 1_394_00, groupId: nil, accountId: nil, context: context)
    XCTAssertNil(quiet.txn)
    try context.save()
    XCTAssertEqual(try context.fetch(FetchDescriptor<Txn>()).count, 1)

    let (entry, _) = SplitMoney.settle(friendId: "jay", name: "Agent Jay", amount: 1_394_00, groupId: nil, accountId: "bob", context: context)
    try context.save()
    let id = entry.id
    SplitMoney.remove(entry, context: context)
    try context.save()
    XCTAssertFalse(try context.fetch(FetchDescriptor<SplitEntry>()).contains { $0.id == id })
    XCTAssertNotNil(try context.fetch(FetchDescriptor<Txn>()).first { $0.source == "settle" }?.deletedAt)

    // Money for a settle-up a friend sent (already in the balance): only the transfer.
    let t = SplitMoney.record(entryId: "c:settle:x", name: "Agent Jay", amount: 1_394_00, accountId: "bob", context: context)
    XCTAssertEqual(t.externalId, "settle:c:settle:x")
    withExtendedLifetime(container) {}
  }

  func testDefaultAccountSkipsCards() {
    func a(_ id: String, _ type: AccountType, _ order: Int, archived: Bool = false) -> Account {
      Account(id: id, name: id, type: type, color: "#000000", icon: "banknote.fill", sortOrder: order, archivedAt: archived ? .now : nil)
    }
    let axis = a("axis", .card, 0), bob = a("bob", .bank, 1), cash = a("cash", .cash, 2), old = a("old", .bank, 3, archived: true)
    let all = [axis, bob, cash, old]
    XCTAssertEqual(SplitMoney.defaultAccount(all, preferred: ["axis", "bob"]), "bob")
    XCTAssertEqual(SplitMoney.defaultAccount(all, preferred: ["cash"]), "cash")
    XCTAssertEqual(SplitMoney.defaultAccount(all, preferred: ["old", nil]), "bob")
    XCTAssertEqual(SplitMoney.defaultAccount([axis], preferred: [nil]), "axis")
    XCTAssertNil(SplitMoney.defaultAccount([old, a(LoanMoney.accountId, .cash, 4), a(SplitMoney.accountId, .cash, 5)], preferred: []))
  }

  func testTextAndHiddenAccounts() {
    XCTAssertEqual([SplitMoney.amountText(1_394_00), SplitMoney.amountText(1_394_50), SplitMoney.amountText(5)], ["1394", "1394.50", "0.05"])
    func a(_ id: String) -> Account { Account(id: id, name: id, type: .cash, color: "#000000", icon: "banknote.fill") }
    XCTAssertEqual([a(SplitMoney.accountId).isHidden, a(LoanMoney.accountId).isHidden, a("bob").isHidden], [true, true, false])
    XCTAssertEqual(SplitMoney.footer(theyPay: true, youPay: false, recording: true),
                   "Recorded as money back into this account. It isn't income: your spending already counts only your share.")
  }

  func testRequestsCarryTheUpiId() {
    let link = SplitMath.payPageURL(to: "me@okaxis", name: "Nishit", amount: 1_394_00, note: "Date")!.absoluteString
    XCTAssertEqual(link, "https://porifiro123.github.io/paisa-pulse/pay/#pa=me@okaxis&pn=Nishit&am=1394.00&tn=Date")
    XCTAssertEqual(SplitMath.requestMessage(friend: "Agent Jay", amount: 1_394_00, note: "Date", upiId: "me@okaxis", myName: "Nishit"),
                   "Hi Agent Jay, your share for Date is ₹1,394.\nPay me on UPI: me@okaxis\nQR code and details: \(link)")
    XCTAssertEqual(SplitMath.groupRequestMessage(people: [(name: "Ravi", amount: 500_00), (name: "Priya", amount: 700_00)], note: "Dinner", upiId: "me@okaxis", myName: "Nishit"),
                   "Split for Dinner:\nRavi: ₹500\nPriya: ₹700\nTotal ₹1,200.\nPay me on UPI: me@okaxis\n"
                   + "QR code and details: https://porifiro123.github.io/paisa-pulse/pay/#pa=me@okaxis&pn=Nishit&tn=Dinner")
  }
}
