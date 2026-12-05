package com.paisapulse.app

import com.paisapulse.app.data.RecurringRule
import com.paisapulse.app.data.Txn
import com.paisapulse.app.logic.Pace
import com.paisapulse.app.logic.Pace.Status
import com.paisapulse.app.logic.Range
import com.paisapulse.app.logic.zone
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.LocalDate

/** Same cases as iOS PaceTests. The month is November 2026; "now" is the start of 11 Nov (10 days gone, 20 left). */
class PaceTest {
  private fun at(m: Int, d: Int, h: Int = 12) = LocalDate.of(2026, m, d).atStartOfDay(zone).plusHours(h.toLong()).toInstant().toEpochMilli()
  private val month = Range(at(11, 1, 0), at(12, 1, 0))
  private val now = at(11, 11, 0)
  private val hist = Pace.history(month, false)
  private fun exp(cat: String, amount: Long, time: Long, rec: String? = null) =
    Txn(amount = amount, accountId = "a", categoryId = cat, occurredAt = time, recurringId = rec)
  private fun daily(cat: String, amount: Long, m: Int, days: IntRange) = days.map { exp(cat, amount, at(m, it)) }
  private fun food(cat: String = "food") = { c: String? -> c == cat }

  /** ₹300 a day for Aug–Oct. */
  private val history = daily("food", 300_00, 8, 1..31) + daily("food", 300_00, 9, 1..30) + daily("food", 300_00, 10, 1..31) +
    listOf(8, 9, 10).map { exp("rent", 15_000_00, at(it, 1)) }

  @Test fun steadyCategoryIsOnTrack() {
    val txns = history + daily("food", 300_00, 11, 1..10)
    val r = Pace.project(txns, food(), emptyList(), month, hist, now, 12_000_00)
    assertEquals(3_000_00L, r.spent)
    assertTrue("${r.projected}", r.projected in 8_800_00..9_300_00)
    assertEquals(Status.OnTrack, r.status)
    assertEquals(20, r.daysLeft)
    assertEquals(450_00L, r.perDay)
    assertTrue(Pace.line(r).startsWith("On track for ₹"))
    val total = Pace.total(Pace.project(txns, { true }, emptyList(), month, hist, now, null), 9_300_00)!!
    assertTrue(total, total.startsWith("At this rate ≈₹") && total.endsWith("· ₹9,300 last month"))
    assertEquals(null, Pace.total(Pace.project(txns, food(), emptyList(), month, hist, at(11, 1, 1), null).copy(status = Status.TooEarly), null))
  }

  @Test fun fastSpendingHeadsOver() {
    val txns = history + daily("food", 600_00, 11, 1..10)
    val r = Pace.project(txns, food(), emptyList(), month, hist, now, 12_000_00)
    assertTrue("${r.projected}", r.projected in 13_700_00..14_300_00)
    assertEquals(Status.HeadingOver, r.status)
    assertTrue(r.overBy in 1_700_00..2_300_00)
    assertEquals(300_00L, r.perDay)
  }

  @Test fun rentIsNotMultiplied() {
    val txns = history + exp("rent", 15_000_00, at(11, 1))
    val r = Pace.project(txns, food("rent"), emptyList(), month, hist, now, 16_000_00)
    assertEquals(15_000_00L, r.projected)
    assertEquals(Status.Tight, r.status)
  }

  @Test fun recurringBillsCountOnce() {
    val rule = RecurringRule(id = "n", amount = 649_00, accountId = "a", categoryId = "subs", startAt = at(1, 20), nextAt = at(11, 20))
    val txns = history + listOf(8, 9, 10).map { exp("subs", 649_00, at(it, 20), rec = "n") }
    val r = Pace.project(txns, food("subs"), listOf(rule), month, hist, now, 1_000_00)
    assertEquals(649_00L, r.upcoming); assertEquals(649_00L, r.projected); assertEquals(Status.OnTrack, r.status)
  }

  @Test fun newUserAndOverBudget() {
    val first = listOf(exp("food", 200_00, at(11, 1)))
    val early = Pace.project(first, food(), emptyList(), month, hist, at(11, 2, 0), 9_000_00)
    assertEquals(Status.TooEarly, early.status)
    val straight = Pace.project(first + daily("food", 200_00, 11, 2..10), food(), emptyList(), month, hist, now, 9_000_00)
    assertEquals(6_000_00L, straight.projected); assertEquals(Status.OnTrack, straight.status)
    val over = Pace.project(listOf(exp("food", 10_000_00, at(11, 2))), food(), emptyList(), month, hist, now, 9_000_00)
    assertEquals(Status.Over, over.status)
    assertEquals(0L, over.perDay)
  }

  @Test fun weeksAndNoBudget() {
    val week = Range(at(11, 9, 0), at(11, 16, 0))
    assertEquals(Range(at(11, 2, 0), at(11, 9, 0)), Pace.history(week, true).first())
    val r = Pace.project(history + daily("food", 300_00, 11, 1..10), food(), emptyList(), month, hist, now, null)
    assertEquals(null, r.limit); assertEquals(null, r.marker)
    assertTrue(Pace.sentence("Food", r).startsWith("At this rate you'll spend ₹"))
  }
}
