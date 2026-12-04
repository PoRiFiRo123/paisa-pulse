package com.paisapulse.app

import com.paisapulse.app.data.Account
import com.paisapulse.app.data.Budget
import com.paisapulse.app.data.Category
import com.paisapulse.app.data.Friend
import com.paisapulse.app.data.Loan
import com.paisapulse.app.data.SplitEntry
import com.paisapulse.app.data.Txn
import com.paisapulse.app.logic.Ask
import com.paisapulse.app.logic.CaptureAccount
import com.paisapulse.app.logic.CaptureCategory
import com.paisapulse.app.logic.CaptureContext
import com.paisapulse.app.logic.VoiceParser
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.LocalDateTime
import java.time.ZoneId

/** Same cases as iOS AskTests. Dates are IST, "now" is Wed 10 Dec 2026, 18:00. */
class AskTest {
  private val z = ZoneId.of("Asia/Kolkata")
  private fun ms(m: Int, d: Int, h: Int = 12) = LocalDateTime.of(2026, m, d, h, 0).atZone(z).toInstant().toEpochMilli()
  private val now = ms(12, 10, 18)

  private val data = Ask.Data(
    txns = listOf(
      Txn(id = "t1", type = "expense", amount = 420_00, accountId = "axis", categoryId = "food", payee = "Swiggy", occurredAt = ms(12, 2)),
      Txn(id = "t2", type = "expense", amount = 180_00, accountId = "axis", categoryId = "food", payee = "Swiggy", occurredAt = ms(12, 9)),
      Txn(id = "t3", type = "expense", amount = 2_500_00, accountId = "card", categoryId = "shopping", payee = "Myntra", occurredAt = ms(12, 8)),
      Txn(id = "t4", type = "expense", amount = 90_00, accountId = "axis", categoryId = "cab", payee = "Rapido", occurredAt = ms(12, 10)),
      Txn(id = "t5", type = "expense", amount = 600_00, accountId = "axis", categoryId = "food", payee = "Truffles", occurredAt = ms(11, 20)),
      Txn(id = "t6", type = "income", amount = 90_000_00, accountId = "axis", categoryId = "salary", payee = "Boomi", occurredAt = ms(12, 1)),
    ),
    categories = listOf(Category(id = "food", name = "Food & Dining"), Category(id = "shopping", name = "Shopping"),
      Category(id = "transport", name = "Transport"), Category(id = "cab", parentId = "transport", name = "Metro/Auto/Cab"),
      Category(id = "salary", kind = "income", name = "Salary")),
    accounts = listOf(Account(id = "axis", name = "Axis Bank", type = "bank", institution = "Axis Bank", openingBalance = 10_000_00),
      Account(id = "card", name = "MyZone", type = "card")),
    budgets = listOf(Budget(id = "b", categoryId = "food", amount = 500_00)),
    friends = listOf(Friend(id = "ash", name = "Ashwin")),
    entries = listOf(SplitEntry(id = "e", friendId = "ash", amount = 1_000_00)),
    loans = listOf(Loan(id = "l", person = "Ravi", amount = 2_600_00)),
  )

  private fun ask(q: String) = Ask.ask(q, data, now)

  @Test fun spentByCategoryAndPeriod() {
    assertEquals(600_00L, ask("How much did I spend on food this month?").amount)
    assertEquals(600_00L, ask("food kitna kharcha is mahine").amount)
    assertEquals(600_00L, ask("How much did I spend on food last month").amount)
    assertEquals(90_00L, ask("how much on transport this month").amount)   // parent includes Metro/Auto/Cab
    assertEquals(180_00L, ask("spent on food yesterday").amount)
    assertEquals(3_190_00L, ask("how much did I spend this month").amount)
  }

  @Test fun payeeCountBiggestEarned() {
    assertEquals(600_00L, ask("how much at swiggy this month").amount)
    val c = ask("how many times did I order swiggy this month")
    assertEquals(listOf("t1", "t2"), c.txnIds.sorted())
    val b = ask("biggest expense this week")
    assertEquals(listOf("t3"), b.txnIds); assertTrue(b.text, b.text.contains("Myntra"))
    assertEquals(90_000_00L, ask("how much did I earn this month").amount)
    assertEquals(2_500_00L, ask("spent from MyZone this month").amount)
  }

  @Test fun budgetsOwedBalance() {
    val b = ask("am I over budget?")
    assertTrue(b.text, b.text.startsWith("You're over on 1 budget"))
    val pace = ask("will I stay within my food budget?")
    assertTrue(pace.text, pace.text.startsWith("Food & Dining is already"))
    val all = ask("at this rate how much will I spend this month")
    assertTrue(all.text, all.text.startsWith("At this rate you'll spend"))
    assertEquals(3_600_00L, ask("who owes me money").amount)              // 1,000 split + 2,600 lent
    assertEquals(1_000_00L, ask("how much does Ashwin owe me").amount)
    assertEquals(98_710_00L, ask("how much do I have in Axis").amount)    // 10,000 + 90,000 − 1,290 spent
  }

  @Test fun hinglishVoice() {
    val ctx = CaptureContext(listOf(CaptureAccount("axis", "Axis Bank", "bank", "Axis Bank", "5678")),
      listOf(CaptureCategory("food", "Food & Dining", "expense", null), CaptureCategory("cab", "Metro/Auto/Cab", "expense", null)), emptyMap(), "axis", now)
    val (d, _) = VoiceParser.parse("chai 40 aur auto 120 kal", ctx)
    assertEquals(listOf(40_00L, 120_00L), d.map { it.amount })
    assertEquals(listOf("food", "cab"), d.map { it.categoryId })
    assertTrue(d.all { it.occurredAt < now - 20 * 3_600_000L })
    assertEquals(2_000_00L, VoiceParser.parse("khana 2 hazaar", ctx).first.single().amount)
  }
}
