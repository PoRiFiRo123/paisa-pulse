package com.paisapulse.app

import com.paisapulse.app.data.Db
import com.paisapulse.app.data.Friend
import com.paisapulse.app.data.Loan
import com.paisapulse.app.data.SplitEntry
import com.paisapulse.app.logic.CaptureAccount
import com.paisapulse.app.logic.CaptureCategory
import com.paisapulse.app.logic.CaptureContext
import com.paisapulse.app.logic.Splits
import com.paisapulse.app.logic.VoicePeople
import com.paisapulse.app.logic.VoicePeople.Kind
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Same cases as iOS VoicePeopleTests. */
class VoicePeopleTest {
  private val now = 1_765_368_000_000L // Wed 10 Dec 2025, 17:30 IST
  private val ctx = CaptureContext(
    accounts = listOf(CaptureAccount("axis", "Axis Bank", "bank", "Axis Bank", "5678"), CaptureAccount("cash", "Cash", "cash", null, null)),
    categories = listOf(CaptureCategory("food", "Food & Dining", "expense", null), CaptureCategory("fun", "Entertainment", "expense", null)),
    defaultAccountId = "axis", now = now)
  private val friends = listOf(Friend(id = "ash", name = "Ashwin"), Friend(id = "ravi", name = "Ravi Kumar"), Friend(id = "priya", name = "Priya"))
  private val db = Db(friends = friends,
    splitEntries = listOf(SplitEntry(id = "e1", friendId = "ash", amount = 1_000_00), SplitEntry(id = "e2", friendId = "priya", amount = -500_00)),
    loans = listOf(Loan(id = "l1", person = "Ravi Kumar", friendId = "ravi", amount = 2_600_00), Loan(id = "l2", person = "Kiran", direction = "borrowed", amount = 2_000_00)))
  private val data = VoicePeople.People.of(db)
  private fun one(s: String) = VoicePeople.parseAll(s, ctx, data).people.single()

  @Test fun splitYouPaid() {
    val d = one("dinner 1200 split with Ashwin and Ravi")
    assertEquals(Kind.Split, d.kind); assertEquals(1_200_00L, d.amount)
    assertEquals(listOf("ash", "ravi"), d.people); assertEquals(null, d.payer); assertTrue(d.includeMe)
    assertEquals("Dinner", d.title); assertEquals("food", d.categoryId)
    val after = VoicePeople.apply(db, listOf(d))
    val t = after.transactions.single()
    assertEquals(400_00L, t.splitShare); assertEquals("voice", t.source)
    assertEquals(1_400_00L, Splits.balances(after.splitEntries)["ash"])
    assertEquals(db, VoicePeople.undo(after, db).copy(transactions = emptyList()))
  }

  @Test fun splitFriendPaidAndNewPerson() {
    val d = one("Ashwin paid 900 for movie, split")
    assertEquals("ash", d.payer); assertEquals(listOf("ash"), d.people); assertEquals("Movie", d.title)
    val after = VoicePeople.apply(db, listOf(d))
    assertTrue(after.transactions.isEmpty())
    assertEquals(1_000_00L - 450_00L, Splits.balances(after.splitEntries)["ash"])
    val n = one("cab 600 split with Meera without me")
    assertEquals(listOf("new:Meera"), n.people); assertFalse(n.includeMe)
    val a2 = VoicePeople.apply(db, listOf(n))
    val meera = a2.friends.single { it.name == "Meera" }
    assertEquals(600_00L, Splits.balances(a2.splitEntries)[meera.id])
    assertEquals(db.friends, VoicePeople.undo(a2, db).friends)
    assertFalse(one("pizza 500 split").include)
  }

  @Test fun lentBorrowedAndRepay() {
    val lent = one("lent Meera 500 yesterday")
    assertEquals(Kind.Lent, lent.kind); assertEquals(listOf("new:Meera"), lent.people); assertTrue(lent.occurredAt < now - 20 * 3_600_000L)
    val a = VoicePeople.apply(db, listOf(lent))
    assertEquals("Meera", a.loans.last().person); assertEquals(1, a.transactions.count { it.source == "loan" })
    assertEquals(Kind.Lent, one("Ravi ko 300 udhaar diya").kind)
    assertEquals(listOf("priya"), one("borrowed 2000 from Priya").people)
    val back = one("Ravi returned 600")
    assertEquals(Kind.LoanRepay, back.kind); assertEquals("l1", back.loanId); assertEquals(600_00L, back.amount)
    val full = one("Kiran ko paise wapas lautaye")
    assertEquals(Kind.LoanRepay, full.kind); assertEquals("l2", full.loanId); assertEquals(2_000_00L, full.amount)
    val closed = VoicePeople.apply(db, listOf(full))
    assertTrue(closed.loans.first { it.id == "l2" }.closedAt != null)
    assertEquals(null, VoicePeople.undo(closed, db).loans.first { it.id == "l2" }.closedAt)
  }

  @Test fun settleAndOwe() {
    val s = one("settled up with Ashwin")
    assertEquals(Kind.Settle, s.kind); assertEquals(1_000_00L, s.amount); assertEquals(1, s.direction)
    assertEquals(0L, Splits.balances(VoicePeople.apply(db, listOf(s)).splitEntries)["ash"])
    val p = one("paid Priya back 500")
    assertEquals(-1, p.direction); assertTrue(p.paid)
    val a = VoicePeople.apply(db, listOf(p))
    assertEquals(0L, Splits.balances(a.splitEntries)["priya"]); assertEquals("settle", a.transactions.single().source)
    assertFalse(one("paid Ashwin back 100").include)
    assertEquals(1, one("Priya owes me 200 for chai").direction)
    assertEquals(-1, one("I owe Ashwin 300").direction)
  }

  @Test fun mixedSentence() {
    val r = VoicePeople.parseAll("kal dinner 1200 split with Ashwin, auto 120 and lent Ravi 500", ctx, data)
    assertEquals(listOf(Kind.Split, Kind.Lent), r.people.map { it.kind })
    assertEquals(listOf(120_00L), r.drafts.map { it.amount })
    assertTrue(r.drafts.single().occurredAt < now - 20 * 3_600_000L)
    assertTrue(VoicePeople.parseAll("250 lunch and 80 auto", ctx, data).people.isEmpty())
    assertTrue(VoicePeople.parseAll("paid 500 to Rahul for rent", ctx, data).people.isEmpty())
  }
}
