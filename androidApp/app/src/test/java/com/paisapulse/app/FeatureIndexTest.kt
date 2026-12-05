package com.paisapulse.app

import com.paisapulse.app.logic.FeatureIndex
import com.paisapulse.app.logic.FeatureIndex.Facts
import com.paisapulse.app.logic.FeatureIndex.Status
import com.paisapulse.app.logic.FeatureIndex.Tone
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Same cases as iOS FeatureIndexTests. */
class FeatureIndexTest {
  private fun first(q: String) = FeatureIndex.search(q).firstOrNull()?.id

  @Test fun searchFindsFeaturesByNameAndOtherWords() {
    assertEquals("budgets", first("budget"))
    assertEquals("loans", first("udhaar"))
    assertEquals("loans", first("Lent & Borrowed"))
    assertEquals("autoCapture", first("sms"))
    assertEquals("autoCapture", first("bank sms"))
    assertEquals("exportCsv", first("export"))
    assertEquals("theme", first("dark"))
    assertEquals("subscriptions", first("Netflix"))
    assertEquals("privacy", first("lock"))
    assertEquals("planning", first("trip"))
    assertEquals("splits", first("hisaab"))
    assertEquals("ask", first("kitna"))
    assertEquals(listOf("bills", "recurring"), FeatureIndex.search("emi").map { it.id })
  }

  @Test fun searchNeedsEveryWordAndSomethingToMatch() {
    assertEquals(emptyList<FeatureIndex.Item>(), FeatureIndex.search("zzzz"))
    assertEquals(emptyList<FeatureIndex.Item>(), FeatureIndex.search("  "))
    assertEquals(emptyList<FeatureIndex.Item>(), FeatureIndex.search("budget zzzz"))
    assertEquals("lent and borrowed", FeatureIndex.normalize("Lent & Borrowed"))
    assertEquals("#goa trip", FeatureIndex.normalize("#goa-trip"))
  }

  @Test fun activityOnlyShowsFeaturesWhoseNameFits() {
    assertEquals(emptyList<FeatureIndex.Item>(), FeatureIndex.strongMatches("bu"))
    assertEquals(listOf("budgets"), FeatureIndex.strongMatches("budg").map { it.id })
    assertEquals(emptyList<FeatureIndex.Item>(), FeatureIndex.strongMatches("rent"))
    assertEquals(emptyList<FeatureIndex.Item>(), FeatureIndex.strongMatches("swiggy"))
    assertEquals("netWorth", FeatureIndex.strongMatches("net worth").first().id)
  }

  @Test fun browseGroupsKeepTheirOrder() {
    assertEquals(listOf("sayIt", "screenshots", "autoCapture", "import", "templates", "shortcuts"), FeatureIndex.items(FeatureIndex.Group.Add).map { it.id })
    assertEquals(listOf("budgets", "bills", "subscriptions", "recurring"), FeatureIndex.items(FeatureIndex.Group.Track).map { it.id })
    assertEquals(listOf("splits", "loans", "sharing"), FeatureIndex.items(FeatureIndex.Group.People).map { it.id })
    assertEquals(listOf("ask", "insights", "calendar", "recap", "netWorth", "tags"), FeatureIndex.items(FeatureIndex.Group.Understand).map { it.id })
    assertEquals(listOf("goals", "planning", "converter"), FeatureIndex.items(FeatureIndex.Group.Plan).map { it.id })
    assertEquals(FeatureIndex.all.size, FeatureIndex.all.map { it.id }.toSet().size)
  }

  @Test fun statusSaysWhatEachFeatureIsDoing() {
    val f = Facts(budgets = 3, budgetsHeadingOver = 1, billsThisWeek = 2, billsSoon = 1, subscriptions = 4, subscriptionsMonthly = 1_850_00,
      subscriptionsFound = 2, recurring = 5, goalName = "Germany fund", goalPercent = 25, owedToYou = 1_200_00, splitFriends = 2,
      toPayBack = 2_000_00, signedIn = true, username = "nishit", alerts = 3, templates = 2, spentThisMonth = 5_327_00,
      lastMonth = "November", netWorth = 4_36_157_00, tags = 1, tripName = "Goa", tripDays = 3)
    assertEquals(Status("1 heading over", Tone.Bad), FeatureIndex.status("budgets", f))
    assertEquals(Status("2 due this week", Tone.Bad), FeatureIndex.status("bills", f))
    assertEquals(Status("4 · ₹1,850 a month · 2 new found"), FeatureIndex.status("subscriptions", f))
    assertEquals(Status("5 active"), FeatureIndex.status("recurring", f))
    assertEquals(Status("Germany fund · 25%"), FeatureIndex.status("goals", f))
    assertEquals(Status("₹1,200 owed to you", Tone.Good), FeatureIndex.status("splits", f))
    assertEquals(Status("₹2,000 to pay back", Tone.Bad), FeatureIndex.status("loans", f))
    assertEquals(Status("@nishit"), FeatureIndex.status("sharing", f))
    assertEquals(Status("3 to review", Tone.Accent), FeatureIndex.status("autoCapture", f))
    assertEquals(Status("2 saved"), FeatureIndex.status("templates", f))
    assertEquals(Status("₹5,327 spent this month"), FeatureIndex.status("insights", f))
    assertEquals(Status("Your November recap is ready"), FeatureIndex.status("recap", f))
    assertEquals(Status("₹4,36,157"), FeatureIndex.status("netWorth", f))
    assertEquals(Status("1 tag"), FeatureIndex.status("tags", f))
    assertEquals(Status("Goa · in 3 days"), FeatureIndex.status("planning", f))
    assertEquals(null, FeatureIndex.status("ask", f))
  }

  @Test fun statusWithoutDataOrWithHiddenAmounts() {
    val none = Facts()
    for (id in listOf("budgets", "bills", "subscriptions", "recurring", "goals", "splits", "loans", "sharing", "autoCapture", "templates", "insights", "recap", "netWorth", "tags", "planning"))
      assertEquals(id, null, FeatureIndex.status(id, none))
    val hidden = Facts(hidden = true, subscriptions = 2, subscriptionsMonthly = 500_00, owedToYou = 300_00, youOwe = 100_00, netWorth = 10_000_00,
      spentThisMonth = 900_00, budgets = 2, budgetsOver = 2, signedIn = true, inbox = 4, autoCaptureOn = true, tripName = "Goa", tripDays = 0)
    assertEquals(Status("2 tracked"), FeatureIndex.status("subscriptions", hidden))
    assertEquals(Status("Owed to you · you owe"), FeatureIndex.status("splits", hidden))
    assertEquals(null, FeatureIndex.status("netWorth", hidden))
    assertEquals(null, FeatureIndex.status("insights", hidden))
    assertEquals(Status("2 over budget", Tone.Bad), FeatureIndex.status("budgets", hidden))
    assertEquals(Status("4 new in Inbox", Tone.Accent), FeatureIndex.status("sharing", hidden))
    assertEquals(Status("On", Tone.Good), FeatureIndex.status("autoCapture", hidden))
    assertEquals(Status("Goa · on now", Tone.Accent), FeatureIndex.status("planning", hidden))
    assertEquals(Status("₹500 below zero", Tone.Bad), FeatureIndex.status("netWorth", Facts(netWorth = -500_00)))
    assertEquals(Status("All settled"), FeatureIndex.status("splits", Facts(splitFriends = 1)))
  }

  @Test fun getStartedTicksItselfOff() {
    assertEquals(listOf("voice", "autoCapture", "budget", "split", "widget"), FeatureIndex.startSteps.map { it.id })
    assertEquals(setOf("budget", "split"), FeatureIndex.startDone(FeatureIndex.StartFacts(budget = true, split = true)))
    assertTrue(FeatureIndex.startSteps.all { s -> FeatureIndex.all.any { it.id == s.feature } })
  }
}
