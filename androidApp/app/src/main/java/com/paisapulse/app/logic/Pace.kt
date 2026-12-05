package com.paisapulse.app.logic

import com.paisapulse.app.data.Budget
import com.paisapulse.app.data.Category
import com.paisapulse.app.data.RecurringRule
import com.paisapulse.app.data.Txn
import com.paisapulse.app.data.TxnType
import java.time.Instant
import kotlin.math.ceil
import kotlin.math.roundToLong

/**
 * Budget pace: where a category (or all spending) will land by the end of the month or week at the current rate.
 * Projected = spent so far + recurring bills still due + the rest of the period's everyday spending, which is
 * how much went out in the same part of the last 3 periods blended with this period's daily rate (the further
 * into the period, the more this period counts). Bills from recurring rules are counted once, never multiplied,
 * and a category that usually has only one or two payments a period (rent, school fees) follows its history,
 * so paying rent on the 1st doesn't project 30× rent. Same as iOS Pace.swift.
 */
object Pace {
  enum class Status { TooEarly, OnTrack, Tight, HeadingOver, Over }

  data class Result(
    val spent: Long, val projected: Long, val upcoming: Long, val limit: Long?,
    /** What you can spend per day for the rest of the period and still stay within the limit. */
    val perDay: Long?,
    val daysLeft: Int, val status: Status, val weekly: Boolean,
  ) {
    /** By how much the projection passes the limit (0 when it doesn't). */
    val overBy get() = limit?.let { maxOf(0L, projected - it) } ?: 0L
    /** Where the projection sits on the budget bar (can be past 1). */
    val marker: Double? get() = limit?.takeIf { it > 0 && status != Status.TooEarly }?.let { projected.toDouble() / it }
  }

  private const val DAY = 86_400_000L
  private fun rupees(v: Double) = (v / 100).roundToLong() * 100

  /** The last [n] periods before [r]: months for monthly budgets, weeks for weekly ones. */
  fun history(r: Range, weekly: Boolean, n: Int = 3): List<Range> = (1..n).map { k ->
    if (weekly) Range(r.start - 7 * DAY * k, r.end - 7 * DAY * k)
    else Range(Instant.ofEpochMilli(r.start).atZone(zone).minusMonths(k.toLong()).toInstant().toEpochMilli(),
      Instant.ofEpochMilli(r.end).atZone(zone).minusMonths(k.toLong()).toInstant().toEpochMilli())
  }

  /** Expenses that count for [b]: its category and subcategories, or everything for an overall budget. */
  fun counts(b: Budget?, categoryId: String?, cats: Map<String, Category>): (String?) -> Boolean {
    val cid = b?.categoryId ?: categoryId ?: return { true }
    return { it == cid || Ledger.topLevel(it, cats) == cid }
  }

  /**
   * [txns]: budget transactions (already through TripMath.budgetTxns). [inCategory] picks the expenses that count.
   * [weekly] only changes the wording. [firstEntry]: the earliest transaction in the app (periods before it are ignored).
   */
  fun project(
    txns: List<Txn>, inCategory: (String?) -> Boolean, rules: List<RecurringRule>, period: Range, history: List<Range>,
    now: Long, limit: Long?, weekly: Boolean = false, firstEntry: Long? = null,
  ): Result {
    val live = txns.filter { it.deletedAt == null && it.kind == TxnType.Expense && inCategory(it.categoryId) }
    val spent = live.filter { it.occurredAt in period }.sumOf { it.effectiveAmount }
    val len = (period.end - period.start).toDouble()
    val at = now.coerceIn(period.start, period.end)
    val f = if (len > 0) (at - period.start) / len else 1.0
    val daysLeftExact = (period.end - at).toDouble() / DAY
    val daysLeft = ceil(daysLeftExact - 1e-9).toInt().coerceAtLeast(0)
    val elapsedDays = (at - period.start).toDouble() / DAY

    // Bills from recurring rules still due before the period ends: counted once.
    var upcoming = 0L
    for (r in rules) {
      if (r.pausedAt != null || r.type != "expense" || !inCategory(r.categoryId)) continue
      var t = r.nextAt; var guard = 0
      while (t < period.end && guard < 40) {
        if (r.endAt != null && t > r.endAt) break
        if (t >= at) upcoming += r.amount
        t = Recurrence.next(t, r); guard++
      }
    }

    // Everyday spending (not from a recurring rule).
    val everyday = live.filter { it.recurringId == null }
    val sinceStart = everyday.filter { it.occurredAt >= period.start && it.occurredAt < at }.sumOf { it.effectiveAmount }
    val first = firstEntry ?: txns.minOfOrNull { it.occurredAt }
    val past = history.filter { first != null && it.start >= first - DAY }
    val histRemaining = past.map { h ->
      val cut = h.start + ((h.end - h.start) * f).toLong()
      everyday.filter { it.occurredAt >= cut && it.occurredAt < h.end }.sumOf { it.effectiveAmount }.toDouble()
    }
    val histCount = past.map { h -> everyday.count { it.occurredAt in h }.toDouble() }

    val remaining: Double
    var tooEarly = false
    if (past.isEmpty()) {
      // No history yet: straight line once a little of the period has gone.
      if (f < 0.1 || elapsedDays < 0.5) { tooEarly = true; remaining = 0.0 }
      else remaining = sinceStart / elapsedDays * daysLeftExact
    } else {
      val hist = histRemaining.average()
      val lumpy = histCount.average() < 3
      val rate = if (elapsedDays >= 1) sinceStart / elapsedDays * daysLeftExact else hist
      remaining = if (lumpy) hist else (1 - f) * hist + f * rate
    }
    val projected = rupees(spent + upcoming + remaining)
    val perDay = limit?.let { rupees(maxOf(0.0, (it - spent - upcoming).toDouble() / maxOf(1, daysLeft))) }
    val status = when {
      limit != null && spent > limit -> Status.Over
      tooEarly -> Status.TooEarly
      limit == null -> Status.OnTrack
      projected > limit -> Status.HeadingOver
      projected > limit * 0.9 -> Status.Tight
      else -> Status.OnTrack
    }
    return Result(spent, maxOf(projected, spent), upcoming, limit, perDay, daysLeft, status, weekly)
  }

  /** Pace for each budget, in the order of [progress]. */
  fun forBudgets(
    progress: List<Budgets.Progress>, txns: List<Txn>, rules: List<RecurringRule>, cats: Map<String, Category>,
    month: Range, week: Range, now: Long,
  ): Map<String, Result> {
    val first = txns.minOfOrNull { it.occurredAt }
    return progress.associate { p ->
      val weekly = p.budget.period == "weekly"
      val r = if (weekly) week else month
      p.budget.id to project(txns, counts(p.budget, null, cats), rules, r, history(r, weekly), now, p.limit, weekly, first)
    }
  }

  private fun end(weekly: Boolean) = if (weekly) "by the week's end" else "by month end"

  /** The line under a budget bar. */
  fun line(r: Result): String = when (r.status) {
    Status.TooEarly -> "Too early to tell where this ${if (r.weekly) "week" else "month"} will land"
    Status.Over -> "Over by ${Money.format(r.spent - (r.limit ?: 0))} · at this rate ${Money.format(r.projected)} ${end(r.weekly)}"
    Status.HeadingOver -> "At this rate ${Money.format(r.projected)} ${end(r.weekly)}, ${Money.format(r.overBy)} over"
    Status.Tight -> "At this rate ${Money.format(r.projected)} of ${Money.format(r.limit ?: 0)} · up to ${Money.format(r.perDay ?: 0)}/day"
    Status.OnTrack -> if (r.limit == null) "At this rate ${Money.format(r.projected)} ${end(r.weekly)}"
      else "On track for ${Money.format(r.projected)} · up to ${Money.format(r.perDay ?: 0)}/day"
  }

  /** Home's spending card, with or without a budget: "At this rate ≈₹42,000 by month end · ₹38,500 last month". */
  fun total(r: Result, lastPeriod: Long?): String? = if (r.status == Status.TooEarly) null
    else "At this rate ≈${Money.format(r.projected)} ${end(r.weekly)}" + (lastPeriod?.takeIf { it > 0 }?.let { " · ${Money.format(it)} last ${if (r.weekly) "week" else "month"}" } ?: "")

  /** A few words for the home-screen widget. */
  fun short(r: Result, hidden: Boolean = false): String? = when (r.status) {
    Status.TooEarly -> null
    Status.Over -> if (hidden) "Over budget" else "Over by ${Money.compact(r.spent - (r.limit ?: 0), false)}"
    Status.HeadingOver -> if (hidden) "Heading over" else "Heading ${Money.compact(r.overBy, false)} over"
    Status.Tight -> if (hidden) "Tight" else "Tight · ${Money.compact(r.perDay ?: 0, false)}/day"
    Status.OnTrack -> if (r.limit == null) (if (hidden) null else "≈${Money.compact(r.projected, false)} by month end")
      else if (hidden) "On track" else "On track · ${Money.compact(r.perDay ?: 0, false)}/day"
  }

  /** A short badge: On track / Tight / Heading over / Over. */
  fun badge(r: Result): String? = when (r.status) {
    Status.TooEarly -> null
    Status.OnTrack -> "On track"
    Status.Tight -> "Tight"
    Status.HeadingOver -> "Heading over"
    Status.Over -> "Over"
  }

  /** One spoken/written sentence for Ask, Siri and notifications. */
  fun sentence(name: String, r: Result): String {
    val p = if (r.weekly) "this week" else "this month"
    return when (r.status) {
      Status.TooEarly -> "It's too early to tell where $name will land $p. So far ${Money.format(r.spent)}."
      Status.Over -> "$name is already ${Money.format(r.spent - (r.limit ?: 0))} over its ${Money.format(r.limit ?: 0)} budget $p. At this rate it ends at ${Money.format(r.projected)}."
      Status.HeadingOver -> "At this rate $name ends $p at ${Money.format(r.projected)}, ${Money.format(r.overBy)} over its ${Money.format(r.limit ?: 0)} budget. Keep it to ${Money.format(r.perDay ?: 0)} a day to stay within."
      Status.Tight -> "At this rate $name ends $p at ${Money.format(r.projected)}, just within ${Money.format(r.limit ?: 0)}. Up to ${Money.format(r.perDay ?: 0)} a day keeps it there."
      Status.OnTrack -> if (r.limit == null) "At this rate you'll spend ${Money.format(r.projected)} on $name $p (${Money.format(r.spent)} so far)."
        else "$name is on track: about ${Money.format(r.projected)} of ${Money.format(r.limit)} $p. You can spend up to ${Money.format(r.perDay ?: 0)} a day."
    }
  }
}
