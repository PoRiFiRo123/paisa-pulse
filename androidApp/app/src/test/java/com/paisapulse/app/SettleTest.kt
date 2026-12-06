package com.paisapulse.app

import com.paisapulse.app.data.Account
import com.paisapulse.app.data.Db
import com.paisapulse.app.data.SplitEntry
import com.paisapulse.app.data.Txn
import com.paisapulse.app.logic.*
import org.junit.Assert.assertEquals
import org.junit.Test

/** Settling up: what's still open, the money it records, the request text. Same cases as iOS SettleTests. */
class SettleTest {
  private fun e(id: String, amount: Long, at: Long, friend: String = "jay", group: String? = null, txn: String? = null, note: String? = null) =
    SplitEntry(id = id, friendId = friend, txnId = txn, amount = amount, note = note, occurredAt = at, createdAt = at, groupId = group)

  @Test fun oldestPaidFirst() {
    val open = SplitSettle.open(listOf(e("e1", 1_000_00, 1), e("e2", 500_00, 2), e("s", -1_200_00, 3, note = "Settled up")))
    assertEquals(mapOf("e1" to 0L, "e2" to 300_00L, "s" to 0L), open)
  }

  @Test fun partOfOne() {
    val open = SplitSettle.open(listOf(e("date", 1_394_00, 1, txn = "t"), e("s", -700_00, 2)))
    assertEquals(694_00L, open["date"])
    assertEquals("owes ₹694 of ₹1,394" to false, SplitSettle.status(1_394_00, open["date"]!!))
  }

  @Test fun groupSettleUpPaysThatGroupFirst() {
    val open = SplitSettle.open(listOf(e("b", 300_00, 1), e("g1", 500_00, 2, group = "g"), e("gs", -500_00, 3, group = "g")))
    assertEquals(mapOf("b" to 300_00L, "g1" to 0L, "gs" to 0L), open)
    // A settle-up outside any group covers group amounts too.
    assertEquals(0L, SplitSettle.open(listOf(e("g1", 500_00, 1, group = "g"), e("s", -500_00, 2)))["g1"])
  }

  @Test fun youOweAndPaidBack() {
    val open = SplitSettle.open(listOf(e("n", -500_00, 1), e("p", 500_00, 2, note = "Paid by UPI")))
    assertEquals(mapOf("n" to 0L, "p" to 0L), open)
    assertEquals("you paid them back" to true, SplitSettle.status(-500_00, 0))
  }

  @Test fun overpaymentStaysOpenAndPeopleAreSeparate() {
    val open = SplitSettle.open(listOf(e("e1", 500_00, 1), e("s", -800_00, 2), e("r", 200_00, 1, friend = "ravi")))
    assertEquals(mapOf("e1" to 0L, "s" to -300_00L, "r" to 200_00L), open)
  }

  @Test fun statusText() {
    assertEquals("owes ₹1,394" to false, SplitSettle.status(1_394_00, 1_394_00))
    assertEquals("paid you back" to true, SplitSettle.status(1_394_00, 0))
    assertEquals("paid, you owe ₹500" to false, SplitSettle.status(-500_00, -500_00))
    assertEquals("you owe ₹200 of ₹500" to false, SplitSettle.status(-500_00, -200_00))
  }

  private val bob = Account(id = "bob", name = "Bank of Baroda", type = "bank", openingBalance = 10_000_00, sortOrder = 1)
  private val axis = Account(id = "axis", name = "Axis MyZone", type = "card", sortOrder = 0)
  private val date = Txn(id = "t", type = "expense", amount = 2_788_00, accountId = "bob", occurredAt = 1, splitShare = 1_394_00)
  private val db = Db(accounts = listOf(bob, axis), transactions = listOf(date), splitEntries = listOf(e("date", 1_394_00, 1, txn = "t")))

  @Test fun theyPaidYouBack() {
    val (d, entry) = SplitMoney.settle(db, "jay", "Agent Jay", 1_394_00, null, "bob", at = 5)
    assertEquals(-1_394_00L, entry.amount); assertEquals("Settled up", entry.note)
    val t = d.transactions.single { it.source == "settle" }
    assertEquals(listOf("transfer", SplitMoney.ACCOUNT, "bob", "Agent Jay paid back", "settle:${entry.id}"),
      listOf(t.type, t.accountId, t.toAccountId, t.payee, t.externalId))
    val hidden = d.accounts.single { it.id == SplitMoney.ACCOUNT }
    assertEquals(true to true, (hidden.archivedAt != null) to (hidden.excludeFromTotals == true))
    // The bank is back to what you really spent, and only your share counts as spending; nothing counts as income.
    assertEquals(10_000_00L - 1_394_00L, Ledger.balances(d.accounts, d.transactions)["bob"])
    assertEquals(Ledger.Summary(spent = 1_394_00, income = 0), Ledger.summary(d.transactions, Range(0, 10)))
    assertEquals(0L, SplitSettle.open(d.splitEntries)["date"])
    assertEquals(entry.id, SplitMoney.entryId(t))
  }

  @Test fun youPaidThemBack() {
    val (d, entry) = SplitMoney.settle(db, "jay", "Agent Jay", -500_00, "g", "bob", at = 5, note = "Paid by UPI")
    assertEquals(500_00L to "g", entry.amount to entry.groupId)
    val t = d.transactions.single { it.source == "settle" }
    assertEquals(listOf("expense", "bob", null, "Paid back Agent Jay", "Paid by UPI"), listOf(t.type, t.accountId, t.toAccountId, t.payee, t.note))
    assertEquals(500_00L, t.amount)
    assertEquals(false, d.accounts.any { it.id == SplitMoney.ACCOUNT })
  }

  @Test fun withoutMoneyRemoveAndUndo() {
    val (quiet, _) = SplitMoney.settle(db, "jay", "Agent Jay", 1_394_00, null, null)
    assertEquals(db.transactions, quiet.transactions)
    assertEquals(db.accounts, quiet.accounts)

    val (d, entry) = SplitMoney.settle(db, "jay", "Agent Jay", 1_394_00, null, "bob")
    val removed = SplitMoney.remove(d, entry.id)
    assertEquals(false, removed.splitEntries.any { it.id == entry.id })
    assertEquals(true, removed.transactions.single { it.source == "settle" }.deletedAt != null)
    val undone = SplitMoney.undo(d, setOf(entry.id))
    assertEquals(db.splitEntries to db.transactions, undone.splitEntries to undone.transactions)

    // Money for a settle-up a friend sent (already in the balance): only the transfer.
    val recorded = SplitMoney.record(db, "c:settle:x", "Agent Jay", 1_394_00, "bob", at = 5)
    assertEquals(db.splitEntries, recorded.splitEntries)
    assertEquals("settle:c:settle:x", recorded.transactions.single { it.source == "settle" }.externalId)
  }

  @Test fun defaultAccountSkipsCards() {
    val cash = Account(id = "cash", name = "Cash", type = "cash", sortOrder = 2)
    val old = Account(id = "old", name = "Old", type = "bank", sortOrder = 3, archivedAt = 1)
    val all = listOf(axis, bob, cash, old)
    assertEquals("bob", SplitMoney.defaultAccount(all, listOf("axis", "bob")))
    assertEquals("cash", SplitMoney.defaultAccount(all, listOf("cash")))
    assertEquals("bob", SplitMoney.defaultAccount(all, listOf("old", null)))
    assertEquals("axis", SplitMoney.defaultAccount(listOf(axis), listOf(null)))
    assertEquals(null, SplitMoney.defaultAccount(listOf(old, LoanMoney.account(), SplitMoney.account()), emptyList()))
  }

  @Test fun textAndHiddenAccounts() {
    assertEquals(listOf("1394", "1394.50", "0.05"), listOf(SplitMoney.amountText(1_394_00), SplitMoney.amountText(1_394_50), SplitMoney.amountText(5)))
    assertEquals(listOf(true, true, false), listOf(SplitMoney.account().isHidden, LoanMoney.account().isHidden, bob.isHidden))
    assertEquals("Recorded as money back into this account. It isn't income: your spending already counts only your share.",
      SplitMoney.footer(theyPay = true, youPay = false, recording = true))
  }

  @Test fun requestsCarryTheUpiId() {
    val link = SplitMath.payPageUrl("me@okaxis", "Nishit", 1_394_00, "Date")
    assertEquals("https://porifiro123.github.io/paisa-pulse/pay/#pa=me%40okaxis&pn=Nishit&am=1394.00&tn=Date", link)
    assertEquals("Hi Agent Jay, your share for Date is ₹1,394.\nPay me on UPI: me@okaxis\nQR code and details: $link",
      SplitMath.requestMessage("Agent Jay", 1_394_00, "Date", "me@okaxis", "Nishit"))
    assertEquals("Split for Dinner:\nRavi: ₹500\nPriya: ₹700\nTotal ₹1,200.\nPay me on UPI: me@okaxis\n" +
      "QR code and details: https://porifiro123.github.io/paisa-pulse/pay/#pa=me%40okaxis&pn=Nishit&tn=Dinner",
      SplitMath.groupRequestMessage(listOf("Ravi" to 500_00L, "Priya" to 700_00L), "Dinner", "me@okaxis", "Nishit"))
  }
}
