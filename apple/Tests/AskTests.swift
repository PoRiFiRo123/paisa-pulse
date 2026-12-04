import XCTest
@testable import PaisaPulse

/// Same cases as Android AskTest. "now" is Wed 10 Dec 2026, 18:00 (local time).
final class AskTests: XCTestCase {
  private let cal = Calendar.current
  private func d(_ m: Int, _ day: Int, _ h: Int = 12) -> Date { cal.date(from: DateComponents(year: 2026, month: m, day: day, hour: h))! }
  private lazy var now = d(12, 10, 18)

  private func data() -> Ask.DataSet {
    func t(_ id: String, _ type: TxnType, _ amt: Int, _ acc: String, _ cat: String, _ payee: String, _ at: Date) -> Txn {
      Txn(id: id, type: type, amount: amt, accountId: acc, categoryId: cat, payee: payee, occurredAt: at)
    }
    let cab = Category(id: "cab", parentId: "transport", kind: .expense, name: "Metro/Auto/Cab", icon: "tag", color: "#888888")
    let loan = Loan(id: "l", person: "Ravi", amount: 2_600_00)
    return Ask.DataSet(
      txns: [t("t1", .expense, 420_00, "axis", "food", "Swiggy", d(12, 2)), t("t2", .expense, 180_00, "axis", "food", "Swiggy", d(12, 9)),
             t("t3", .expense, 2_500_00, "card", "shopping", "Myntra", d(12, 8)), t("t4", .expense, 90_00, "axis", "cab", "Rapido", d(12, 10)),
             t("t5", .expense, 600_00, "axis", "food", "Truffles", d(11, 20)), t("t6", .income, 90_000_00, "axis", "salary", "Boomi", d(12, 1))],
      categories: [Category(id: "food", kind: .expense, name: "Food & Dining", icon: "tag", color: "#888888"), Category(id: "shopping", kind: .expense, name: "Shopping", icon: "tag", color: "#888888"),
                   Category(id: "transport", kind: .expense, name: "Transport", icon: "tag", color: "#888888"), cab, Category(id: "salary", kind: .income, name: "Salary", icon: "tag", color: "#888888")],
      accounts: [Account(id: "axis", name: "Axis Bank", type: .bank, institution: "Axis Bank", openingBalance: 10_000_00, color: "#000000", icon: "building.columns.fill"),
                 Account(id: "card", name: "MyZone", type: .card, color: "#000000", icon: "creditcard.fill")],
      budgets: [Budget(id: "b", categoryId: "food", amount: 500_00)],
      friends: [Friend(id: "ash", name: "Ashwin")],
      entries: [SplitEntry(id: "e", friendId: "ash", amount: 1_000_00)],
      loans: [loan])
  }

  private func ask(_ q: String) -> Ask.Answer { Ask.ask(q, data(), now: now) }

  func testSpentByCategoryAndPeriod() {
    XCTAssertEqual(ask("How much did I spend on food this month?").amount, 600_00)
    XCTAssertEqual(ask("food kitna kharcha is mahine").amount, 600_00)
    XCTAssertEqual(ask("How much did I spend on food last month").amount, 600_00)
    XCTAssertEqual(ask("how much on transport this month").amount, 90_00)
    XCTAssertEqual(ask("spent on food yesterday").amount, 180_00)
    XCTAssertEqual(ask("how much did I spend this month").amount, 3_190_00)
  }

  func testPayeeCountBiggestEarned() {
    XCTAssertEqual(ask("how much at swiggy this month").amount, 600_00)
    XCTAssertEqual(ask("how many times did I order swiggy this month").txnIds.sorted(), ["t1", "t2"])
    let b = ask("biggest expense this week")
    XCTAssertEqual(b.txnIds, ["t3"]); XCTAssertTrue(b.text.contains("Myntra"), b.text)
    XCTAssertEqual(ask("how much did I earn this month").amount, 90_000_00)
    XCTAssertEqual(ask("spent from MyZone this month").amount, 2_500_00)
  }

  func testBudgetsOwedBalance() {
    XCTAssertTrue(ask("am I over budget?").text.hasPrefix("You're over on 1 budget"))
    let pace = ask("will I stay within my food budget?")
    XCTAssertTrue(pace.text.hasPrefix("Food & Dining is already"), pace.text)
    let all = ask("at this rate how much will I spend this month")
    XCTAssertTrue(all.text.hasPrefix("At this rate you'll spend"), all.text)
    XCTAssertEqual(ask("who owes me money").amount, 3_600_00)
    XCTAssertEqual(ask("how much does Ashwin owe me").amount, 1_000_00)
    XCTAssertEqual(ask("how much do I have in Axis").amount, 98_710_00)
  }

  func testHinglishVoice() {
    let ctx = CaptureContext(accounts: [CaptureAccount(id: "axis", name: "Axis Bank", type: .bank, institution: "Axis Bank", last4: "5678")],
                             categories: [CaptureCategory(id: "food", name: "Food & Dining", kind: .expense, parentId: nil),
                                          CaptureCategory(id: "cab", name: "Metro/Auto/Cab", kind: .expense, parentId: nil)],
                             defaultAccountId: "axis", now: now)
    let drafts = VoiceParser.parse("chai 40 aur auto 120 kal", ctx: ctx).drafts
    XCTAssertEqual(drafts.map(\.amount), [40_00, 120_00])
    XCTAssertEqual(drafts.map(\.categoryId), ["food", "cab"])
    XCTAssertTrue(drafts.allSatisfy { $0.occurredAt < now.addingTimeInterval(-20 * 3600) })
    XCTAssertEqual(VoiceParser.parse("khana 2 hazaar", ctx: ctx).drafts.first?.amount, 2_000_00)
    XCTAssertEqual(VoiceParser.wordsToDigits("two hundred and fifty for lunch"), "250 for lunch")
    XCTAssertEqual(VoiceParser.splitPhrases("250 lunch, 80 auto and 40 chai"), ["250 lunch", "80 auto", "40 chai"])
  }
}
