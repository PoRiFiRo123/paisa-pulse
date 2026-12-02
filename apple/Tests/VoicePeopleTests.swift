import SwiftData
import XCTest
@testable import PaisaPulse

/// Same cases as Android VoicePeopleTest.
final class VoicePeopleTests: XCTestCase {
  private let now = Date(timeIntervalSince1970: 1_765_368_000)
  private lazy var ctx = CaptureContext(
    accounts: [CaptureAccount(id: "axis", name: "Axis Bank", type: .bank, institution: "Axis Bank", last4: "5678"),
               CaptureAccount(id: "cash", name: "Cash", type: .cash, institution: nil, last4: nil)],
    categories: [CaptureCategory(id: "food", name: "Food & Dining", kind: .expense, parentId: nil),
                 CaptureCategory(id: "fun", name: "Entertainment", kind: .expense, parentId: nil)],
    defaultAccountId: "axis", now: now)
  private let friends = [Friend(id: "ash", name: "Ashwin"), Friend(id: "ravi", name: "Ravi Kumar"), Friend(id: "priya", name: "Priya")]
  private lazy var data = VoicePeople.People(
    friends: friends,
    entries: [SplitEntry(id: "e1", friendId: "ash", amount: 1_000_00), SplitEntry(id: "e2", friendId: "priya", amount: -500_00)],
    loans: [Loan(id: "l1", person: "Ravi Kumar", friendId: "ravi", amount: 2_600_00), Loan(id: "l2", person: "Kiran", direction: "borrowed", amount: 2_000_00)],
    payments: [])

  private func all(_ s: String) -> VoicePeople.Result { VoicePeople.parseAll(s, ctx: ctx, data: data) }
  private func one(_ s: String) -> VoicePeople.Draft {
    let p = all(s).people
    XCTAssertEqual(p.count, 1, s)
    return p[0]
  }

  func testSplitYouPaid() {
    let d = one("dinner 1200 split with Ashwin and Ravi")
    XCTAssertEqual(d.kind, .split); XCTAssertEqual(d.amount, 1_200_00)
    XCTAssertEqual(d.people, ["ash", "ravi"]); XCTAssertNil(d.payer); XCTAssertTrue(d.includeMe)
    XCTAssertEqual(d.title, "Dinner"); XCTAssertEqual(d.categoryId, "food")
  }

  func testSplitFriendPaidAndNewPerson() {
    let d = one("Ashwin paid 900 for movie, split")
    XCTAssertEqual(d.payer, "ash"); XCTAssertEqual(d.people, ["ash"]); XCTAssertEqual(d.title, "Movie")
    let n = one("cab 600 split with Meera without me")
    XCTAssertEqual(n.people, ["new:Meera"]); XCTAssertFalse(n.includeMe)
    XCTAssertFalse(one("pizza 500 split").include)
  }

  func testLentBorrowedAndRepay() {
    let lent = one("lent Meera 500 yesterday")
    XCTAssertEqual(lent.kind, .lent); XCTAssertEqual(lent.people, ["new:Meera"]); XCTAssertLessThan(lent.occurredAt, now.addingTimeInterval(-20 * 3600))
    XCTAssertEqual(one("Ravi ko 300 udhaar diya").kind, .lent)
    XCTAssertEqual(one("borrowed 2000 from Priya").people, ["priya"])
    let back = one("Ravi returned 600")
    XCTAssertEqual(back.kind, .loanRepay); XCTAssertEqual(back.loanId, "l1"); XCTAssertEqual(back.amount, 600_00)
    let full = one("Kiran ko paise wapas lautaye")
    XCTAssertEqual(full.kind, .loanRepay); XCTAssertEqual(full.loanId, "l2"); XCTAssertEqual(full.amount, 2_000_00)
  }

  func testSettleAndOwe() {
    let s = one("settled up with Ashwin")
    XCTAssertEqual(s.kind, .settle); XCTAssertEqual(s.amount, 1_000_00); XCTAssertEqual(s.direction, 1)
    let p = one("paid Priya back 500")
    XCTAssertEqual(p.direction, -1); XCTAssertTrue(p.paid)
    XCTAssertFalse(one("paid Ashwin back 100").include)
    XCTAssertEqual(one("Priya owes me 200 for chai").direction, 1)
    XCTAssertEqual(one("I owe Ashwin 300").direction, -1)
  }

  func testMixedSentence() {
    let r = all("kal dinner 1200 split with Ashwin, auto 120 and lent Ravi 500")
    XCTAssertEqual(r.people.map(\.kind), [.split, .lent])
    XCTAssertEqual(r.drafts.map(\.amount), [120_00])
    XCTAssertLessThan(r.drafts[0].occurredAt, now.addingTimeInterval(-20 * 3600))
    XCTAssertTrue(all("250 lunch and 80 auto").people.isEmpty)
    XCTAssertTrue(all("paid 500 to Rahul for rent").people.isEmpty)
  }

  @MainActor func testApplyAndUndo() throws {
    let container = Store.makeContainer(inMemory: true)
    try withExtendedLifetime(container) {
      let context = container.mainContext
      friends.forEach { context.insert($0) }
      let d = one("dinner 1200 split with Ashwin and Meera")
      let saved = VoicePeople.apply([d], context: context)
      let txns = try context.fetch(FetchDescriptor<Txn>())
      XCTAssertEqual(txns.count, 1); XCTAssertEqual(txns[0].splitShare, 400_00)
      XCTAssertEqual(try context.fetch(FetchDescriptor<SplitEntry>()).count, 2)
      XCTAssertEqual(try context.fetch(FetchDescriptor<Friend>()).count, 4)
      VoicePeople.undo(saved, context: context)
      XCTAssertEqual(try context.fetch(FetchDescriptor<SplitEntry>()).count, 0)
      XCTAssertEqual(try context.fetch(FetchDescriptor<Friend>()).count, 3)
      XCTAssertNotNil(txns[0].deletedAt)
    }
  }
}
