package com.paisapulse.app.logic

import com.paisapulse.app.data.Account
import com.paisapulse.app.data.AccountType
import com.paisapulse.app.data.Db
import com.paisapulse.app.data.Loan
import com.paisapulse.app.data.LoanPayment
import com.paisapulse.app.data.SplitEntry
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

  /** Static pay page on GitHub Pages; the details are only in the #fragment. No amount: the payer types it. */
  fun payPageUrl(upiId: String, name: String, amount: Long?, note: String?): String =
    "https://porifiro123.github.io/paisa-pulse/pay/#pa=${enc(upiId)}&pn=${enc(name)}" + (amount?.let { "&am=${rupees(it)}" } ?: "") +
      (note?.let { "&tn=${enc(it.take(50))}" } ?: "")

  /**
   * The request text. The UPI ID is in the message itself: many UPI apps decline payment links for people
   * (only "pay to UPI ID" and QR codes work), so the link is for the QR and details. Same as iOS.
   */
  fun requestMessage(friend: String, amount: Long, note: String?, upiId: String, myName: String): String =
    "Hi $friend, your share${note?.let { " for $it" } ?: ""} is ${Money.format(amount)}.\nPay me on UPI: $upiId\nQR code and details: ${payPageUrl(upiId, myName, amount, note)}"

  /** One message for everyone in a split; the link has no amount since each person pays their own. */
  fun groupRequestMessage(people: List<Pair<String, Long>>, note: String?, upiId: String, myName: String): String =
    "Split${note?.let { " for $it" } ?: ""}:\n" + people.joinToString("\n") { "${it.first}: ${Money.format(it.second)}" } +
      "\nTotal ${Money.format(people.sumOf { it.second })}.\nPay me on UPI: $upiId\nQR code and details: ${payPageUrl(upiId, myName, null, note)}"
}

/** One person to settle with: their balance (> 0 they owe you, < 0 you owe them). */
data class SettleItem(val friendId: String, val name: String, val balance: Long)

/**
 * Settling up, same as iOS SplitSettle (Stage3.swift), with the same tests.
 * [open] says which split amounts are still owed once settle-ups count: a settle-up pays off the oldest amounts
 * first, and one made inside a group pays that group's amounts first.
 */
object SplitSettle {
  /** Open amount per entry id, with the entry's sign (0 = paid off). */
  fun open(entries: List<SplitEntry>): Map<String, Long> {
    val out = HashMap<String, Long>()
    entries.groupBy { it.friendId }.values.forEach { mine ->
      val sorted = mine.sortedWith(compareBy<SplitEntry>({ it.occurredAt }, { it.createdAt }, { it.id }))
      val left = HashMap<String, Long>()
      sorted.mapNotNull { it.groupId }.distinct().forEach { g -> fifo(sorted.filter { it.groupId == g }.map { it.id to it.amount }, left) }
      // Then everything still open, groups included, in time order.
      fifo(sorted.map { it.id to if (it.groupId == null) it.amount else left[it.id] ?: 0L }.filter { it.second != 0L }, left)
      sorted.forEach { out[it.id] = left[it.id] ?: 0L }
    }
    return out
  }

  private class Open(val id: String, var left: Long)

  /** Each amount pays off the oldest open amounts of the other sign; what's left of it stays open. */
  private fun fifo(items: List<Pair<String, Long>>, left: MutableMap<String, Long>) {
    val queue = ArrayDeque<Open>()
    for ((id, amount) in items) {
      var r = amount
      while (r != 0L && queue.isNotEmpty() && (queue.first().left > 0) != (r > 0)) {
        val q = queue.first()
        if (kotlin.math.abs(q.left) <= kotlin.math.abs(r)) { r += q.left; left[q.id] = 0L; queue.removeFirst() }
        else { q.left += r; left[q.id] = q.left; r = 0L }
      }
      left[id] = r
      if (r != 0L) queue.addLast(Open(id, r))
    }
  }

  /** What the transaction detail says about one person's part of a split, and whether it's settled. */
  fun status(amount: Long, left: Long): Pair<String, Boolean> = when {
    amount >= 0 && left <= 0 -> "paid you back" to true
    amount >= 0 -> (if (left < amount) "owes ${Money.format(left)} of ${Money.format(amount)}" else "owes ${Money.format(amount)}") to false
    left >= 0 -> "you paid them back" to true
    else -> (if (left > amount) "you owe ${Money.format(-left)} of ${Money.format(-amount)}" else "paid, you owe ${Money.format(-amount)}") to false
  }
}

/**
 * Settling up moves real money, same as iOS SplitMoney. A friend paying you back arrives in an account as a
 * transfer from a hidden, archived "Splits" account: your spending already counts only your share, so it isn't
 * income. Paying a friend back is an expense (your share of what they paid). The money is linked to its split
 * entry by `externalId = "settle:<entry id>"`, so removing the settle-up removes the money too.
 */
object SplitMoney {
  const val ACCOUNT = "splits"
  fun account() = Account(id = ACCOUNT, name = "Splits", type = "cash", color = "#5E5CE6", icon = "person.2.fill", excludeFromTotals = true, archivedAt = now())
  fun link(entryId: String) = "settle:$entryId"
  fun entryId(t: Txn): String? = t.externalId?.takeIf { t.source == "settle" && it.startsWith("settle:") }?.removePrefix("settle:")
  fun payee(name: String, theyPaid: Boolean) = if (theyPaid) "$name paid back" else "Paid back $name"

  /** Unless you pick another: the first of [preferred] that's open and not a credit card (UPI money lands in a bank), else the first such account. */
  fun defaultAccount(accounts: List<Account>, preferred: List<String?>): String? {
    val open = accounts.filter { it.archivedAt == null && !it.isHidden }.sortedBy { it.sortOrder }
    val usable = open.filter { it.kind != AccountType.Card }
    return preferred.filterNotNull().firstOrNull { p -> usable.any { it.id == p } } ?: (usable.firstOrNull() ?: open.firstOrNull())?.id
  }

  /** The amount field's text: 1394 or 1394.50. */
  fun amountText(p: Long) = if (p % 100 == 0L) "${p / 100}" else "%d.%02d".format(p / 100, p % 100)

  /** Under the account picker. */
  fun footer(theyPay: Boolean, youPay: Boolean, recording: Boolean): String = when {
    !recording -> "Only the split balance changes. Pick this if the money is already in Activity."
    theyPay && youPay -> "What friends paid you goes into this account; what you paid comes out of it as spending (your share)."
    theyPay -> "Recorded as money back into this account. It isn't income: your spending already counts only your share."
    else -> "Recorded as spending from this account: your share of what they paid."
  }

  /** The money for a settle-up of [amount] (> 0 they paid you, < 0 you paid them). */
  fun money(entryId: String, name: String, amount: Long, accountId: String, at: Long, note: String = "Settled up"): Txn =
    if (amount > 0) Txn(type = "transfer", amount = amount, accountId = ACCOUNT, toAccountId = accountId, payee = payee(name, true), note = note,
      occurredAt = at, source = "settle", externalId = link(entryId))
    else Txn(type = "expense", amount = -amount, accountId = accountId, payee = payee(name, false), note = note,
      occurredAt = at, source = "settle", externalId = link(entryId))

  /** Settles [amount] with a friend (> 0 they paid you, < 0 you paid them): the split entry that clears it and, with an account, the money. */
  fun settle(d: Db, friendId: String, name: String, amount: Long, groupId: String?, accountId: String?, at: Long = now(), note: String = "Settled up"): Pair<Db, SplitEntry> {
    val e = SplitEntry(friendId = friendId, amount = -amount, note = note, groupId = groupId, occurredAt = at)
    val d1 = d.copy(splitEntries = d.splitEntries + e)
    return (if (accountId != null) record(d1, e.id, name, amount, accountId, at, note) else d1) to e
  }

  /** Only the money, for a settle-up already in the balance (one a friend sent from Paisa Pulse). */
  fun record(d: Db, entryId: String, name: String, amount: Long, accountId: String, at: Long = now(), note: String = "Settled up"): Db {
    val d1 = if (amount > 0 && d.accounts.none { it.id == ACCOUNT }) d.copy(accounts = d.accounts + account()) else d
    return d1.copy(transactions = d1.transactions + money(entryId, name, amount, accountId, at, note))
  }

  /** Deletes a settle-up from a person's history, and the money recorded with it (soft delete, like any transaction). */
  fun remove(d: Db, entryId: String): Db = d.copy(splitEntries = d.splitEntries.filterNot { it.id == entryId },
    transactions = d.transactions.map { if (it.externalId == link(entryId) && it.deletedAt == null) it.copy(deletedAt = now(), updatedAt = now()) else it })

  /** Undo right after settling: the entries and their money are gone completely. */
  fun undo(d: Db, entryIds: Set<String>): Db {
    val links = entryIds.map { link(it) }.toSet()
    return d.copy(splitEntries = d.splitEntries.filterNot { it.id in entryIds }, transactions = d.transactions.filterNot { it.externalId in links })
  }
}

/** Accounts the app keeps for itself (archived, hidden from lists and pickers): Lent & Borrowed and split settle-ups. */
object HiddenAccounts { val ids = setOf(LoanMoney.ACCOUNT, SplitMoney.ACCOUNT) }
val Account.isHidden get() = id in HiddenAccounts.ids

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
