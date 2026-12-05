import XCTest
@testable import PaisaPulse

/// Same cases as Android PaceTest. The month is November 2026; "now" is the start of 11 Nov (10 days gone, 20 left).
final class PaceTests: XCTestCase {
  private let cal = Calendar.current
  private func at(_ m: Int, _ d: Int, _ h: Int = 12) -> Date { cal.date(from: DateComponents(year: 2026, month: m, day: d, hour: h))! }
  private lazy var month = DateInterval(start: at(11, 1, 0), end: at(12, 1, 0))
  private lazy var now = at(11, 11, 0)
  private lazy var hist = Pace.history(month, weekly: false)
  private func exp(_ cat: String, _ amount: Int, _ time: Date, rec: String? = nil) -> Txn {
    Txn(type: .expense, amount: amount, accountId: "a", categoryId: cat, occurredAt: time, recurringId: rec)
  }
  private func daily(_ cat: String, _ amount: Int, _ m: Int, _ days: ClosedRange<Int>) -> [Txn] { days.map { exp(cat, amount, at(m, $0)) } }
  private func only(_ cat: String) -> (String?) -> Bool { { $0 == cat } }

  /// ₹300 a day for Aug–Oct, plus rent on the 1st.
  private lazy var history: [Txn] = daily("food", 300_00, 8, 1...31) + daily("food", 300_00, 9, 1...30) + daily("food", 300_00, 10, 1...31)
    + [8, 9, 10].map { exp("rent", 15_000_00, at($0, 1)) }

  private func project(_ txns: [Txn], _ cat: String, rules: [RecurringRule] = [], now: Date? = nil, limit: Int?) -> Pace.Result {
    Pace.project(txns, inCategory: only(cat), rules: rules, period: month, history: hist, now: now ?? self.now, limit: limit)
  }

  func testSteadyCategoryIsOnTrack() {
    let r = project(history + daily("food", 300_00, 11, 1...10), "food", limit: 12_000_00)
    XCTAssertEqual(r.spent, 3_000_00)
    XCTAssertTrue((8_800_00...9_300_00).contains(r.projected), "\(r.projected)")
    XCTAssertEqual(r.status, .onTrack)
    XCTAssertEqual(r.daysLeft, 20)
    XCTAssertEqual(r.perDay, 450_00)
    XCTAssertTrue(Pace.line(r).hasPrefix("On track for ₹"))
    let total = Pace.total(Pace.project(history + daily("food", 300_00, 11, 1...10), inCategory: { _ in true }, rules: [], period: month,
                                        history: hist, now: now, limit: nil), lastPeriod: 9_300_00)!
    XCTAssertTrue(total.hasPrefix("At this rate ≈₹") && total.hasSuffix("· ₹9,300 last month"), total)
  }

  func testFastSpendingHeadsOver() {
    let r = project(history + daily("food", 600_00, 11, 1...10), "food", limit: 12_000_00)
    XCTAssertTrue((13_700_00...14_300_00).contains(r.projected), "\(r.projected)")
    XCTAssertEqual(r.status, .headingOver)
    XCTAssertTrue((1_700_00...2_300_00).contains(r.overBy))
    XCTAssertEqual(r.perDay, 300_00)
  }

  func testRentIsNotMultiplied() {
    let r = project(history + [exp("rent", 15_000_00, at(11, 1))], "rent", limit: 16_000_00)
    XCTAssertEqual(r.projected, 15_000_00)
    XCTAssertEqual(r.status, .tight)
  }

  func testRecurringBillsCountOnce() {
    let rule = RecurringRule(id: "n", type: .expense, amount: 649_00, accountId: "a", categoryId: "subs", frequency: .monthly,
                             startAt: at(1, 20), nextAt: at(11, 20))
    let txns = history + [8, 9, 10].map { exp("subs", 649_00, at($0, 20), rec: "n") }
    let r = project(txns, "subs", rules: [rule], limit: 1_000_00)
    XCTAssertEqual(r.upcoming, 649_00); XCTAssertEqual(r.projected, 649_00); XCTAssertEqual(r.status, .onTrack)
  }

  func testNewUserAndOverBudget() {
    let first = [exp("food", 200_00, at(11, 1))]
    XCTAssertEqual(project(first, "food", now: at(11, 2, 0), limit: 9_000_00).status, .tooEarly)
    let straight = project(first + daily("food", 200_00, 11, 2...10), "food", limit: 9_000_00)
    XCTAssertEqual(straight.projected, 6_000_00); XCTAssertEqual(straight.status, .onTrack)
    let over = project([exp("food", 10_000_00, at(11, 2))], "food", limit: 9_000_00)
    XCTAssertEqual(over.status, .over); XCTAssertEqual(over.perDay, 0)
  }

  func testWeeksAndNoBudget() {
    let week = DateInterval(start: at(11, 9, 0), end: at(11, 16, 0))
    XCTAssertEqual(Pace.history(week, weekly: true).first, DateInterval(start: at(11, 2, 0), end: at(11, 9, 0)))
    let r = project(history + daily("food", 300_00, 11, 1...10), "food", limit: nil)
    XCTAssertNil(r.limit); XCTAssertNil(r.marker)
    XCTAssertTrue(Pace.sentence("Food", r).hasPrefix("At this rate you'll spend ₹"))
  }
}
