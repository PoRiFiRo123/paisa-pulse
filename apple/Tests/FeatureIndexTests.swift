import XCTest
@testable import PaisaPulse

/// Same cases as Android FeatureIndexTest.
final class FeatureIndexTests: XCTestCase {
  private typealias Status = FeatureIndex.Status
  private func first(_ q: String) -> String? { FeatureIndex.search(q).first?.id }

  func testSearchFindsFeaturesByNameAndOtherWords() {
    XCTAssertEqual(first("budget"), "budgets")
    XCTAssertEqual(first("udhaar"), "loans")
    XCTAssertEqual(first("Lent & Borrowed"), "loans")
    XCTAssertEqual(first("sms"), "autoCapture")
    XCTAssertEqual(first("bank sms"), "autoCapture")
    XCTAssertEqual(first("export"), "exportCsv")
    XCTAssertEqual(first("dark"), "theme")
    XCTAssertEqual(first("Netflix"), "subscriptions")
    XCTAssertEqual(first("lock"), "privacy")
    XCTAssertEqual(first("trip"), "planning")
    XCTAssertEqual(first("hisaab"), "splits")
    XCTAssertEqual(first("kitna"), "ask")
    XCTAssertEqual(FeatureIndex.search("emi").map(\.id), ["bills", "recurring"])
  }

  func testSearchNeedsEveryWordAndSomethingToMatch() {
    XCTAssertTrue(FeatureIndex.search("zzzz").isEmpty)
    XCTAssertTrue(FeatureIndex.search("  ").isEmpty)
    XCTAssertTrue(FeatureIndex.search("budget zzzz").isEmpty)
    XCTAssertEqual(FeatureIndex.normalize("Lent & Borrowed"), "lent and borrowed")
    XCTAssertEqual(FeatureIndex.normalize("#goa-trip"), "#goa trip")
  }

  func testActivityOnlyShowsFeaturesWhoseNameFits() {
    XCTAssertTrue(FeatureIndex.strongMatches("bu").isEmpty)
    XCTAssertEqual(FeatureIndex.strongMatches("budg").map(\.id), ["budgets"])
    XCTAssertTrue(FeatureIndex.strongMatches("rent").isEmpty)
    XCTAssertTrue(FeatureIndex.strongMatches("swiggy").isEmpty)
    XCTAssertEqual(FeatureIndex.strongMatches("net worth").first?.id, "netWorth")
  }

  func testBrowseGroupsKeepTheirOrder() {
    XCTAssertEqual(FeatureIndex.items(in: .add).map(\.id), ["sayIt", "screenshots", "autoCapture", "import", "templates", "shortcuts"])
    XCTAssertEqual(FeatureIndex.items(in: .track).map(\.id), ["budgets", "bills", "subscriptions", "recurring"])
    XCTAssertEqual(FeatureIndex.items(in: .people).map(\.id), ["splits", "loans", "sharing"])
    XCTAssertEqual(FeatureIndex.items(in: .understand).map(\.id), ["ask", "insights", "calendar", "recap", "netWorth", "tags"])
    XCTAssertEqual(FeatureIndex.items(in: .plan).map(\.id), ["goals", "planning", "converter"])
    XCTAssertEqual(Set(FeatureIndex.all.map(\.id)).count, FeatureIndex.all.count)
  }

  func testStatusSaysWhatEachFeatureIsDoing() {
    var f = FeatureIndex.Facts()
    f.budgets = 3; f.budgetsHeadingOver = 1; f.billsThisWeek = 2; f.billsSoon = 1; f.subscriptions = 4; f.subscriptionsMonthly = 1_850_00
    f.subscriptionsFound = 2; f.recurring = 5; f.goalName = "Germany fund"; f.goalPercent = 25; f.owedToYou = 1_200_00; f.splitFriends = 2
    f.toPayBack = 2_000_00; f.signedIn = true; f.username = "nishit"; f.alerts = 3; f.templates = 2; f.spentThisMonth = 5_327_00
    f.lastMonth = "November"; f.netWorth = 4_36_157_00; f.tags = 1; f.tripName = "Goa"; f.tripDays = 3
    XCTAssertEqual(FeatureIndex.status("budgets", f), Status(text: "1 heading over", tone: .bad))
    XCTAssertEqual(FeatureIndex.status("bills", f), Status(text: "2 due this week", tone: .bad))
    XCTAssertEqual(FeatureIndex.status("subscriptions", f), Status(text: "4 · ₹1,850 a month · 2 new found"))
    XCTAssertEqual(FeatureIndex.status("recurring", f), Status(text: "5 active"))
    XCTAssertEqual(FeatureIndex.status("goals", f), Status(text: "Germany fund · 25%"))
    XCTAssertEqual(FeatureIndex.status("splits", f), Status(text: "₹1,200 owed to you", tone: .good))
    XCTAssertEqual(FeatureIndex.status("loans", f), Status(text: "₹2,000 to pay back", tone: .bad))
    XCTAssertEqual(FeatureIndex.status("sharing", f), Status(text: "@nishit"))
    XCTAssertEqual(FeatureIndex.status("autoCapture", f), Status(text: "3 to review", tone: .accent))
    XCTAssertEqual(FeatureIndex.status("templates", f), Status(text: "2 saved"))
    XCTAssertEqual(FeatureIndex.status("insights", f), Status(text: "₹5,327 spent this month"))
    XCTAssertEqual(FeatureIndex.status("recap", f), Status(text: "Your November recap is ready"))
    XCTAssertEqual(FeatureIndex.status("netWorth", f), Status(text: "₹4,36,157"))
    XCTAssertEqual(FeatureIndex.status("tags", f), Status(text: "1 tag"))
    XCTAssertEqual(FeatureIndex.status("planning", f), Status(text: "Goa · in 3 days"))
    XCTAssertNil(FeatureIndex.status("ask", f))
  }

  func testStatusWithoutDataOrWithHiddenAmounts() {
    let none = FeatureIndex.Facts()
    for id in ["budgets", "bills", "subscriptions", "recurring", "goals", "splits", "loans", "sharing", "autoCapture", "templates",
               "insights", "recap", "netWorth", "tags", "planning"] {
      XCTAssertNil(FeatureIndex.status(id, none), id)
    }
    var hidden = FeatureIndex.Facts()
    hidden.hidden = true; hidden.subscriptions = 2; hidden.subscriptionsMonthly = 500_00; hidden.owedToYou = 300_00; hidden.youOwe = 100_00
    hidden.netWorth = 10_000_00; hidden.spentThisMonth = 900_00; hidden.budgets = 2; hidden.budgetsOver = 2; hidden.signedIn = true
    hidden.inbox = 4; hidden.autoCaptureOn = true; hidden.tripName = "Goa"; hidden.tripDays = 0
    XCTAssertEqual(FeatureIndex.status("subscriptions", hidden), Status(text: "2 tracked"))
    XCTAssertEqual(FeatureIndex.status("splits", hidden), Status(text: "Owed to you · you owe"))
    XCTAssertNil(FeatureIndex.status("netWorth", hidden))
    XCTAssertNil(FeatureIndex.status("insights", hidden))
    XCTAssertEqual(FeatureIndex.status("budgets", hidden), Status(text: "2 over budget", tone: .bad))
    XCTAssertEqual(FeatureIndex.status("sharing", hidden), Status(text: "4 new in Inbox", tone: .accent))
    XCTAssertEqual(FeatureIndex.status("autoCapture", hidden), Status(text: "On", tone: .good))
    XCTAssertEqual(FeatureIndex.status("planning", hidden), Status(text: "Goa · on now", tone: .accent))
    var below = FeatureIndex.Facts(); below.netWorth = -500_00
    XCTAssertEqual(FeatureIndex.status("netWorth", below), Status(text: "₹500 below zero", tone: .bad))
    var settled = FeatureIndex.Facts(); settled.splitFriends = 1
    XCTAssertEqual(FeatureIndex.status("splits", settled), Status(text: "All settled"))
  }

  func testGetStartedTicksItselfOff() {
    XCTAssertEqual(FeatureIndex.startSteps.map(\.id), ["voice", "autoCapture", "budget", "split", "widget"])
    var f = FeatureIndex.StartFacts(); f.budget = true; f.split = true
    XCTAssertEqual(FeatureIndex.startDone(f), ["budget", "split"])
    XCTAssertTrue(FeatureIndex.startSteps.allSatisfy { s in FeatureIndex.all.contains { $0.id == s.feature } })
  }
}
