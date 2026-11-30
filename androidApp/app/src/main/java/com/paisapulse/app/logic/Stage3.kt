package com.paisapulse.app.logic

import com.paisapulse.app.data.Account
import com.paisapulse.app.data.Db
import com.paisapulse.app.data.Loan
import com.paisapulse.app.data.LoanPayment
import com.paisapulse.app.data.Txn
import com.paisapulse.app.data.TxnType
import com.paisapulse.app.data.now
import java.net.URLEncoder
import java.time.Instant

/** Split v2 maths, same as iOS SplitMath (Stage3.swift). */
enum class SplitMode(val key: String, val label: String) { Equal("equal", "Equally"), Amount("amount", "Amounts"), Shares("shares", "Shares") }

data class SplitSetup(
  /** Friend ids; you are "me". */
  val people: List<String> = emptyList(),
  val includeMe: Boolean = true,
  /** null = you paid. */
  val payer: String? = null,
  val mode: SplitMode = SplitMode.Equal,
  /** Paise (amounts) or weights (shares) keyed by "me" or a friend id. */
  val values: Map<String, Long> = emptyMap(),
  val groupId: String? = null,
) { val isEmpty get() = people.isEmpty() }

data class SplitResult(val myShare: Long, val shares: Map<String, Long>, val entries: Map<String, Long>, val unassigned: Long) {
  val valid get() = unassigned == 0L
}

object SplitMath {
  fun compute(total: Long, s: SplitSetup): SplitResult {
    val keys = (if (s.includeMe) listOf("me") else emptyList()) + s.people
    if (keys.isEmpty() || total <= 0) return SplitResult(total, emptyMap(), emptyMap(), 0)
    val shares = LinkedHashMap<String, Long>()
    var unassigned = 0L
    when (s.mode) {
      SplitMode.Equal -> {
        val each = total / keys.size
        keys.forEach { shares[it] = each }
        shares[keys[0]] = shares[keys[0]]!! + total - each * keys.size
      }
      SplitMode.Amount -> {
        keys.forEach { shares[it] = maxOf(0L, s.values[it] ?: 0L) }
        unassigned = total - shares.values.sum()
      }
      SplitMode.Shares -> {
        val weights = keys.map { maxOf(0L, s.values[it] ?: 1L) }
        val sum = maxOf(1L, weights.sum())
        keys.zip(weights).forEach { (k, w) -> shares[k] = total * w / sum }
        shares[keys[0]] = shares[keys[0]]!! + total - shares.values.sum()
      }
    }
    val mine = if (s.includeMe) shares["me"] ?: 0L else 0L
    val entries = LinkedHashMap<String, Long>()
    if (s.payer != null) { if (mine > 0) entries[s.payer] = -mine }
    else s.people.forEach { f -> val v = shares[f] ?: 0L; if (v > 0) entries[f] = v }
    return SplitResult(mine, shares, entries, unassigned)
  }

  private fun enc(s: String) = URLEncoder.encode(s, "UTF-8").replace("+", "%20")
  private fun rupees(p: Long) = "%d.%02d".format(p / 100, p % 100)

  fun upiUri(upiId: String, name: String, amount: Long, note: String?): String =
    "upi://pay?pa=${enc(upiId)}&pn=${enc(name)}&am=${rupees(amount)}&cu=INR" + (note?.let { "&tn=${enc(it.take(50))}" } ?: "")

  /** Static pay page on GitHub Pages; the details are only in the #fragment. */
  fun payPageUrl(upiId: String, name: String, amount: Long, note: String?): String =
    "https://porifiro123.github.io/paisa-pulse/pay/#pa=${enc(upiId)}&pn=${enc(name)}&am=${rupees(amount)}" + (note?.let { "&tn=${enc(it.take(50))}" } ?: "")

  fun requestMessage(friend: String, amount: Long, note: String?, upiId: String, myName: String): String =
    "Hi $friend, your share${note?.let { " for $it" } ?: ""} is ${Money.format(amount)}. Pay me on UPI: ${payPageUrl(upiId, myName, amount, note)}"
}

/** Data clean-up, same as iOS Cleanup. */
object Cleanup {
  val options = listOf(Triple("off", "Off", 0), Triple("monthly", "Keep 1 month", 1), Triple("quarterly", "Keep 3 months", 3),
    Triple("halfyearly", "Keep 6 months", 6), Triple("yearly", "Keep 1 year", 12), Triple("custom", "Custom", 0))

  fun months(key: String, custom: Int): Int? =
    if (key == "custom") custom.takeIf { it > 0 } else options.firstOrNull { it.first == key }?.third?.takeIf { it > 0 }

  fun cutoff(months: Int, now: Long = System.currentTimeMillis()): Long =
    Instant.ofEpochMilli(now).atZone(zone).toLocalDate().minusMonths(months.toLong()).atStartOfDay(zone).toInstant().toEpochMilli()

  /** Opening-balance changes per account and the ids to remove (live and deleted) before `cutoff`. */
  fun plan(txns: List<Txn>, cutoff: Long): Pair<Map<String, Long>, Set<String>> {
    val delta = HashMap<String, Long>(); val remove = HashSet<String>()
    for (t in txns) {
      if (t.occurredAt >= cutoff) continue
      remove.add(t.id)
      if (t.deletedAt != null) continue
      when (t.kind) {
        TxnType.Expense -> delta[t.accountId] = (delta[t.accountId] ?: 0) - t.amount
        TxnType.Income -> delta[t.accountId] = (delta[t.accountId] ?: 0) + t.amount
        TxnType.Transfer -> {
          delta[t.accountId] = (delta[t.accountId] ?: 0) - t.amount
          t.toAccountId?.let { delta[it] = (delta[it] ?: 0) + t.amount }
        }
      }
    }
    return delta to remove
  }
}

object LoanMath {
  fun repaid(l: Loan, payments: List<LoanPayment>) = payments.filter { it.loanId == l.id }.sumOf { it.amount }
  fun outstanding(l: Loan, payments: List<LoanPayment>) = maxOf(0L, l.amount - repaid(l, payments))
}

/**
 * Loans move money: lending takes it out of an account, a repayment puts it back (borrowing the other way round).
 * Each is a transfer to or from a hidden, archived "Loans" account, so balances and Activity show it while
 * spending, income and net worth don't count it. Same as iOS LoanMoney.
 */
/** What's open with people: split balances and open loans, for Home's "Splits and loans" section. Same as iOS PeopleMoney. */
object PeopleMoney {
  data class Summary(val owedToYou: Long = 0, val youOwe: Long = 0, val toGetBack: Long = 0, val toPayBack: Long = 0) {
    val isEmpty get() = owedToYou == 0L && youOwe == 0L && toGetBack == 0L && toPayBack == 0L
  }
  fun summary(entries: List<com.paisapulse.app.data.SplitEntry>, loans: List<Loan>, payments: List<LoanPayment>): Summary {
    val b = Splits.balances(entries).values
    val open = loans.filter { it.closedAt == null }
    return Summary(b.filter { it > 0 }.sum(), -b.filter { it < 0 }.sum(),
      open.filter { it.lent }.sumOf { LoanMath.outstanding(it, payments) }, open.filter { !it.lent }.sumOf { LoanMath.outstanding(it, payments) })
  }
}

object LoanMoney {
  const val ACCOUNT = "loans"

  fun account() = Account(id = ACCOUNT, name = "Lent & Borrowed", type = "cash", color = "#E5484D", icon = "banknote.fill", excludeFromTotals = true, archivedAt = now())

  /** (from, to): money goes out of [account] when lending or paying back what you borrowed. */
  fun legs(lent: Boolean, start: Boolean, account: String) = if (lent == start) account to ACCOUNT else ACCOUNT to account

  fun startPayee(l: Loan) = if (l.lent) "Lent to ${l.person}" else "Borrowed from ${l.person}"
  fun repayPayee(l: Loan) = if (l.lent) "${l.person} paid back" else "Paid back ${l.person}"

  private fun upsert(d0: Db, txnId: String?, account: String?, amount: Long, at: Long, payee: String, lent: Boolean, start: Boolean): Pair<Db, String?> {
    var d = d0
    val existing = txnId?.let { id -> d.transactions.firstOrNull { it.id == id } }
    if (account == null || amount <= 0) {
      if (existing != null && existing.deletedAt == null) d = d.copy(transactions = d.transactions.map { if (it.id == existing.id) it.copy(deletedAt = now(), updatedAt = now()) else it })
      return d to null
    }
    // Created on first use; renamed from the old "Loans" so Activity reads "Axis → Lent & Borrowed".
    d = if (d.accounts.none { it.id == ACCOUNT }) d.copy(accounts = d.accounts + account())
      else d.copy(accounts = d.accounts.map { if (it.id == ACCOUNT && it.name != account().name) it.copy(name = account().name) else it })
    val (from, to) = legs(lent, start, account)
    return if (existing != null) {
      d.copy(transactions = d.transactions.map {
        if (it.id == existing.id) it.copy(type = "transfer", accountId = from, toAccountId = to, categoryId = null, amount = amount, occurredAt = at,
          payee = payee, deletedAt = null, updatedAt = now()) else it
      }) to existing.id
    } else {
      val t = Txn(type = "transfer", amount = amount, accountId = from, toAccountId = to, payee = payee, occurredAt = at, source = "loan")
      d.copy(transactions = d.transactions + t) to t.id
    }
  }

  /** Brings a loan's transfers (the loan and each repayment) in line with it. Call after any change to the loan or its repayments. */
  fun sync(d0: Db, loanId: String): Db {
    var d = d0
    val l = d.loans.firstOrNull { it.id == loanId } ?: return d
    val (d1, id) = upsert(d, l.txnId, l.accountId, l.amount, l.startedAt, startPayee(l), l.lent, true)
    d = d1.copy(loans = d1.loans.map { if (it.id == loanId) it.copy(txnId = id) else it })
    d.loanPayments.filter { it.loanId == loanId }.forEach { p ->
      val (d2, pid) = upsert(d, p.txnId, p.accountId, p.amount, p.occurredAt, repayPayee(l), l.lent, false)
      d = d2.copy(loanPayments = d2.loanPayments.map { if (it.id == p.id) it.copy(txnId = pid) else it })
    }
    return d
  }

  /** Deletes the loan, its repayments and their transfers (soft delete, like any transaction). */
  fun delete(d: Db, loanId: String): Db {
    val l = d.loans.firstOrNull { it.id == loanId } ?: return d
    val ids = (listOfNotNull(l.txnId) + d.loanPayments.filter { it.loanId == loanId }.mapNotNull { it.txnId }).toSet()
    return d.copy(loans = d.loans.filter { it.id != loanId }, loanPayments = d.loanPayments.filter { it.loanId != loanId },
      transactions = d.transactions.map { if (it.id in ids && it.deletedAt == null) it.copy(deletedAt = now(), updatedAt = now()) else it })
  }

  /** Removes one repayment and its transfer, and reopens the loan. */
  fun deletePayment(d: Db, paymentId: String): Db {
    val p = d.loanPayments.firstOrNull { it.id == paymentId } ?: return d
    return d.copy(loanPayments = d.loanPayments.filter { it.id != paymentId },
      loans = d.loans.map { if (it.id == p.loanId) it.copy(closedAt = null) else it },
      transactions = d.transactions.map { if (it.id == p.txnId && it.deletedAt == null) it.copy(deletedAt = now(), updatedAt = now()) else it })
  }
}
