package com.paisapulse.app.logic

import com.paisapulse.app.data.Account
import com.paisapulse.app.data.Budget
import com.paisapulse.app.data.Category
import com.paisapulse.app.data.Friend
import com.paisapulse.app.data.Loan
import com.paisapulse.app.data.LoanPayment
import com.paisapulse.app.data.RecurringRule
import com.paisapulse.app.data.SplitEntry
import com.paisapulse.app.data.Txn
import com.paisapulse.app.data.TxnType
import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.time.temporal.TemporalAdjusters
import java.util.Locale

/**
 * "Ask": questions about your money, answered on the phone from your own data (no AI, no cloud).
 * [parse] turns a question (English or Hinglish) into an [AskQuery]; [answer] works it out exactly from the
 * transactions. iPhone's on-device AI can fill an AskQuery when the rules don't understand the wording,
 * but the numbers always come from [answer]. Same as iOS `Ask` (Ask.swift); tests in AskTest / AskTests.
 */
object Ask {
  enum class Kind { Spent, Earned, Biggest, Count, Budget, Pace, Owed, Balance, Unknown }

  data class Period(val start: Long, val end: Long, val label: String)

  data class AskQuery(
    val kind: Kind, val period: Period, val categoryId: String? = null, val payee: String? = null,
    val accountId: String? = null, val friendId: String? = null,
  )

  data class Answer(val text: String, val amount: Long? = null, val txnIds: List<String> = emptyList())

  data class Data(
    val txns: List<Txn>, val categories: List<Category>, val accounts: List<Account>, val budgets: List<Budget> = emptyList(),
    val friends: List<Friend> = emptyList(), val entries: List<SplitEntry> = emptyList(),
    val loans: List<Loan> = emptyList(), val loanPayments: List<LoanPayment> = emptyList(),
    val rules: List<RecurringRule> = emptyList(),
  )

  private fun ri(p: String) = Regex(p, RegexOption.IGNORE_CASE)
  private fun day(d: LocalDate) = d.atStartOfDay(zone).toInstant().toEpochMilli()
  private val months = listOf("january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december")

  /** Examples shown under the question box. */
  /** For the Say It mic: a question rather than entries to add. */
  fun looksLikeQuestion(text: String) =
    Regex("^\\s*(?:how|what|what's|whats|who|which|when|where|am i|do i|did i|have i|is my|are my|show me|tell me|kitna|kitne|kitni|kya|kaun|kab)\\b|\\?\\s*$", RegexOption.IGNORE_CASE).containsMatchIn(text)

  val examples = listOf("How much did I spend on food this month?", "Biggest expense last week", "Swiggy kitna kharcha is mahine",
    "Am I over budget?", "Will I stay within my food budget?", "Who owes me money?", "How much do I have in Axis?")

  fun period(text: String, now: Long): Period? {
    val t = text.lowercase()
    val today = Instant.ofEpochMilli(now).atZone(zone).toLocalDate()
    ri("\\b(?:last|past|pichle)\\s+(\\d{1,3})\\s+(?:days?|din)\\b").find(t)?.let { m ->
      val n = m.groupValues[1].toLong(); return Period(day(today.minusDays(n - 1)), day(today.plusDays(1)), "in the last $n days")
    }
    if (ri("\\b(?:day before yesterday|parso|parson)\\b").containsMatchIn(t)) return Period(day(today.minusDays(2)), day(today.minusDays(1)), "the day before yesterday")
    if (ri("\\b(?:yesterday|kal)\\b").containsMatchIn(t)) return Period(day(today.minusDays(1)), day(today), "yesterday")
    if (ri("\\b(?:today|aaj)\\b").containsMatchIn(t)) return Period(day(today), day(today.plusDays(1)), "today")
    val monday = today.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY))
    if (ri("\\b(?:last|previous|pichle|pichhle)\\s+(?:week|hafte|hafta)\\b").containsMatchIn(t)) return Period(day(monday.minusWeeks(1)), day(monday), "last week")
    if (ri("\\b(?:this|is)\\s+(?:week|hafte|hafta)\\b").containsMatchIn(t)) return Period(day(monday), day(today.plusDays(1)), "this week")
    val first = today.withDayOfMonth(1)
    if (ri("\\b(?:last|previous|pichle|pichhle)\\s+(?:month|mahine|mahina)\\b").containsMatchIn(t)) return Period(day(first.minusMonths(1)), day(first), "last month")
    if (ri("\\b(?:this|is)\\s+(?:month|mahine|mahina)\\b").containsMatchIn(t)) return Period(day(first), day(today.plusDays(1)), "this month")
    val jan = today.withDayOfYear(1)
    if (ri("\\b(?:last|previous|pichle)\\s+(?:year|saal)\\b").containsMatchIn(t)) return Period(day(jan.minusYears(1)), day(jan), "last year")
    if (ri("\\b(?:this|is)\\s+(?:year|saal)\\b").containsMatchIn(t)) return Period(day(jan), day(today.plusDays(1)), "this year")
    if (ri("\\b(?:all time|ever|overall|in total|so far|kabhi)\\b").containsMatchIn(t)) return Period(0, day(today.plusDays(1)), "so far")
    months.forEachIndexed { i, name ->
      if (ri("\\b(?:${name}|${name.take(3)})\\b").containsMatchIn(t) && !(name == "may" && !ri("\\b(?:in|during|for)\\s+may\\b").containsMatchIn(t))) {
        var start = LocalDate.of(today.year, i + 1, 1)
        if (start.isAfter(today)) start = start.minusYears(1)
        return Period(day(start), day(start.plusMonths(1)), "in ${name.replaceFirstChar { it.uppercase() }}")
      }
    }
    return null
  }

  private fun kind(t: String): Kind = when {
    ri("\\b(owes?|owed|owing|lent|borrowed|udhaar|udhar|dena|lena|baaki)\\b").containsMatchIn(t) -> Kind.Owed
    ri("\\b(at this rate|on track|on pace|will i (?:stay|be|go|end|spend|cross)|going to (?:spend|go over|cross)|by (?:the )?(?:month|week)[- ]?end|end of (?:the )?(?:month|week)|projected?|forecast|stay within|within (?:my )?budget|month end tak|mahine ke end|hafte ke end|kitna hoga|kitna ho jayega|cross (?:my |the )?budget)\\b").containsMatchIn(t) -> Kind.Pace
    ri("\\bbudgets?\\b").containsMatchIn(t) -> Kind.Budget
    ri("\\b(balance|bank me|account me|kitne paise|how much (?:money )?(?:do i have|have i got|is (?:there )?in|is left in))\\b").containsMatchIn(t) -> Kind.Balance
    ri("\\b(biggest|largest|most expensive|highest|sabse bada|sabse zyada)\\b").containsMatchIn(t) -> Kind.Biggest
    ri("\\b(how many times|how often|kitni baar|kitne baar|number of times)\\b").containsMatchIn(t) -> Kind.Count
    ri("\\b(earn|earned|earning|income|received|receive|got paid|salary|kamaya|kamai|mila|aaya)\\b").containsMatchIn(t) -> Kind.Earned
    ri("\\b(spend|spent|spending|expense|expenses|kharch|kharcha|kharche|cost|paid|pay|lagaya|lage|gaye)\\b").containsMatchIn(t) -> Kind.Spent
    else -> Kind.Unknown
  }

  private fun words(name: String) = name.lowercase().split(Regex("[&/,+]| and ")).map { it.trim() }.filter { it.length >= 3 }

  private fun category(t: String, d: Data, income: Boolean): String? {
    val ofKind = d.categories.filter { it.archivedAt == null && it.kind == (if (income) "income" else "expense") }
    ofKind.firstOrNull { ri("\\b${Regex.escape(it.name.lowercase())}\\b").containsMatchIn(t) }?.let { return it.id }
    ofKind.firstOrNull { c -> words(c.name).any { w -> ri("\\b${Regex.escape(w)}s?\\b").containsMatchIn(t) } }?.let { return it.id }
    val spoken = CaptureDrafts.spokenCategory(t) ?: return null
    return ofKind.firstOrNull { it.name.equals(spoken, ignoreCase = true) }?.id
  }

  private fun payee(t: String, d: Data, categoryId: String?): String? {
    val catNames = d.categories.map { it.name.lowercase() }.toSet()
    return d.txns.asSequence().mapNotNull { it.payee?.trim() }.filter { it.length >= 3 && it.lowercase() !in catNames }.distinctBy { it.lowercase() }
      .filter { ri("\\b${Regex.escape(it.lowercase())}\\b").containsMatchIn(t) }.maxByOrNull { it.length }
      ?.takeIf { categoryId == null || !ri("\\b${Regex.escape(it.lowercase())}\\b").containsMatchIn(d.categories.first { c -> c.id == categoryId }.name.lowercase()) }
  }

  private val generic = setOf("bank", "card", "credit", "debit", "account", "savings", "saving", "current", "salary", "cash", "wallet", "my")

  private fun account(t: String, d: Data): String? = d.accounts.filter { it.archivedAt == null && it.id != LoanMoney.ACCOUNT }.firstOrNull { a ->
    (listOf(a.name) + listOfNotNull(a.institution)).flatMap { n -> listOf(n.lowercase()) + n.lowercase().split(Regex("\\s+")) }
      .filter { it.length >= 3 && it !in generic }.any { ri("\\b${Regex.escape(it)}\\b").containsMatchIn(t) }
  }?.id

  private fun friend(t: String, d: Data): String? = d.friends.filter { it.name.length >= 2 }
    .firstOrNull { f -> ri("\\b${Regex.escape(f.name.lowercase())}\\b").containsMatchIn(t) || ri("\\b${Regex.escape(f.name.lowercase().split(" ").first())}\\b").containsMatchIn(t) }?.id

  fun parse(question: String, d: Data, now: Long = System.currentTimeMillis()): AskQuery {
    val t = question.lowercase().replace(Regex("[?!.,]"), " ")
    var k = kind(t)
    val income = k == Kind.Earned
    val cat = if (k in setOf(Kind.Owed, Kind.Balance, Kind.Budget)) null else category(t, d, income)
    val pay = if (k in setOf(Kind.Owed, Kind.Balance, Kind.Budget)) null else payee(t, d, cat)
    if (k == Kind.Unknown && (cat != null || pay != null)) k = Kind.Spent
    val first = Instant.ofEpochMilli(now).atZone(zone).toLocalDate().withDayOfMonth(1)
    val p = period(t, now) ?: Period(day(first), day(Instant.ofEpochMilli(now).atZone(zone).toLocalDate().plusDays(1)), "this month")
    return AskQuery(k, p, cat, pay, if (k == Kind.Owed) null else account(t, d), if (k == Kind.Owed) friend(t, d) else null)
  }

  private val dayFmt = DateTimeFormatter.ofPattern("d MMM", Locale.ENGLISH)
  private fun date(ms: Long) = Instant.ofEpochMilli(ms).atZone(zone).toLocalDate().format(dayFmt)
  private fun plural(n: Int, one: String) = if (n == 1) "1 $one" else "$n ${one}s"

  /** Works the answer out from the data: amounts are always exact. */
  fun answer(q: AskQuery, d: Data, now: Long = System.currentTimeMillis()): Answer {
    val cats = d.categories.associateBy { it.id }
    val live = d.txns.filter { it.deletedAt == null }
    fun inCat(t: Txn) = q.categoryId == null || t.categoryId == q.categoryId || cats[t.categoryId]?.parentId == q.categoryId
    fun matches(t: Txn) = t.occurredAt >= q.period.start && t.occurredAt < q.period.end && inCat(t) &&
      (q.payee == null || t.payee?.equals(q.payee, ignoreCase = true) == true) && (q.accountId == null || t.accountId == q.accountId)
    val what = listOfNotNull(q.categoryId?.let { cats[it]?.name }?.let { "on $it" }, q.payee?.let { "at $it" },
      q.accountId?.let { id -> d.accounts.firstOrNull { it.id == id }?.name }?.let { "from $it" }).joinToString(" ")
    val whatSp = if (what.isEmpty()) "" else " $what"
    return when (q.kind) {
      Kind.Spent -> {
        val hits = live.filter { it.kind == TxnType.Expense && matches(it) }.sortedByDescending { it.occurredAt }
        val sum = hits.sumOf { it.effectiveAmount }
        if (hits.isEmpty()) Answer("Nothing spent$whatSp ${q.period.label}.", 0)
        else Answer("You spent ${Money.format(sum)}$whatSp ${q.period.label}, across ${plural(hits.size, "entry").replace("entrys", "entries")}.", sum, hits.map { it.id })
      }
      Kind.Earned -> {
        val hits = live.filter { it.kind == TxnType.Income && matches(it) }.sortedByDescending { it.occurredAt }
        val sum = hits.sumOf { it.amount }
        val from = listOfNotNull(q.categoryId?.let { cats[it]?.name }?.let { "from $it" }, q.payee?.let { "from $it" }).joinToString(" ")
        if (hits.isEmpty()) Answer("No income${if (from.isEmpty()) "" else " $from"} ${q.period.label}.", 0)
        else Answer("You received ${Money.format(sum)}${if (from.isEmpty()) "" else " $from"} ${q.period.label}.", sum, hits.map { it.id })
      }
      Kind.Biggest -> {
        val top = live.filter { it.kind == TxnType.Expense && matches(it) }.maxByOrNull { it.effectiveAmount }
          ?: return Answer("No expenses$whatSp ${q.period.label}.")
        val name = top.payee ?: top.categoryId?.let { cats[it]?.name } ?: "an expense"
        Answer("Your biggest expense$whatSp ${q.period.label} was ${Money.format(top.effectiveAmount)} for $name on ${date(top.occurredAt)}.", top.effectiveAmount, listOf(top.id))
      }
      Kind.Count -> {
        val hits = live.filter { it.kind == TxnType.Expense && matches(it) }.sortedByDescending { it.occurredAt }
        val sum = hits.sumOf { it.effectiveAmount }
        Answer("${plural(hits.size, "time").replaceFirstChar { it.uppercase() }}$whatSp ${q.period.label}${if (hits.isEmpty()) "" else ", ${Money.format(sum)} in all"}.", sum, hits.map { it.id })
      }
      Kind.Budget -> {
        if (d.budgets.isEmpty()) return Answer("You haven't set any budgets yet.")
        val today = Instant.ofEpochMilli(now).atZone(zone).toLocalDate()
        val monday = today.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY))
        val month = Range(day(today.withDayOfMonth(1)), day(today.withDayOfMonth(1).plusMonths(1)))
        val week = Range(day(monday), day(monday.plusWeeks(1)))
        val ps = Budgets.progress(d.budgets, live, cats, month, week)
        val over = ps.filter { it.over }
        fun name(p: Budgets.Progress) = (p.budget.categoryId?.let { cats[it]?.name } ?: "Overall") + if (p.budget.period == "weekly") " (week)" else ""
        val lines = ps.sortedByDescending { it.ratio }.joinToString("\n") { p ->
          if (p.over) "${name(p)}: ${Money.format(-p.left)} over ${Money.format(p.limit)}" else "${name(p)}: ${Money.format(p.left)} left of ${Money.format(p.limit)}"
        }
        Answer((if (over.isEmpty()) "You're within all your budgets." else "You're over on ${plural(over.size, "budget")}.") + "\n" + lines)
      }
      Kind.Pace -> {
        val today = Instant.ofEpochMilli(now).atZone(zone).toLocalDate()
        val weekly = q.period.label.contains("week")
        val monday = today.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY))
        val range = if (weekly) Range(day(monday), day(monday.plusWeeks(1))) else Range(day(today.withDayOfMonth(1)), day(today.withDayOfMonth(1).plusMonths(1)))
        val month = Range(day(today.withDayOfMonth(1)), day(today.withDayOfMonth(1).plusMonths(1)))
        val week = Range(day(monday), day(monday.plusWeeks(1)))
        val ps = Budgets.progress(d.budgets, live, cats, month, week)
        val period = if (weekly) "weekly" else "monthly"
        val first = live.minOfOrNull { it.occurredAt }
        fun pace(categoryId: String?, limit: Long?, w: Boolean, r: Range) =
          Pace.project(live, Pace.counts(null, categoryId, cats), d.rules, r, Pace.history(r, w), now, limit, w, first)
        val name = q.categoryId?.let { cats[it]?.name }
        if (q.categoryId != null) {
          val b = ps.firstOrNull { it.budget.categoryId == q.categoryId && (it.budget.period ?: "monthly") == period } ?: ps.firstOrNull { it.budget.categoryId == q.categoryId }
          val w = b?.budget?.period == "weekly" || (b == null && weekly)
          val res = pace(q.categoryId, b?.limit, w, if (b == null) range else if (w) week else month)
          return Answer(Pace.sentence(name ?: "This category", res), res.projected)
        }
        val overall = ps.firstOrNull { it.budget.categoryId == null && (it.budget.period ?: "monthly") == period } ?: ps.firstOrNull { it.budget.categoryId == null }
        val w = overall?.budget?.period == "weekly" || (overall == null && weekly)
        val res = pace(null, overall?.limit, w, if (overall == null) range else if (w) week else month)
        // Plus any category budget that's heading over at this rate.
        val warnings = ps.filter { it.budget.categoryId != null }.mapNotNull { p ->
          val pw = p.budget.period == "weekly"
          val r = pace(p.budget.categoryId, p.limit, pw, if (pw) week else month)
          if (r.status == Pace.Status.HeadingOver || r.status == Pace.Status.Over) Pace.sentence(cats[p.budget.categoryId]?.name ?: "A category", r) else null
        }
        Answer((listOf(Pace.sentence(if (overall != null) "Your spending" else "everything", res)) + warnings).joinToString("\n"), res.projected)
      }
      Kind.Owed -> {
        val bal = Splits.balances(d.entries.filter { q.friendId == null || it.friendId == q.friendId })
        val open = d.loans.filter { it.closedAt == null && (q.friendId == null || it.friendId == q.friendId) }
        val lentLeft = open.filter { it.lent }.sumOf { LoanMath.outstanding(it, d.loanPayments) }
        val borrowedLeft = open.filter { !it.lent }.sumOf { LoanMath.outstanding(it, d.loanPayments) }
        val owedToYou = bal.values.filter { it > 0 }.sum() + lentLeft
        val youOwe = -bal.values.filter { it < 0 }.sum() + borrowedLeft
        val who = q.friendId?.let { id -> d.friends.firstOrNull { it.id == id }?.name }
        when {
          who != null && owedToYou == 0L && youOwe == 0L -> Answer("You and $who are settled up.", 0)
          who != null -> Answer(listOfNotNull(if (owedToYou > 0) "$who owes you ${Money.format(owedToYou)}." else null,
            if (youOwe > 0) "You owe $who ${Money.format(youOwe)}." else null).joinToString(" "), owedToYou - youOwe)
          owedToYou == 0L && youOwe == 0L -> Answer("Nobody owes you anything, and you don't owe anyone.", 0)
          else -> {
            val names = d.friends.associate { it.id to it.name }
            val top = bal.filter { it.value != 0L }.entries.sortedByDescending { kotlin.math.abs(it.value) }.take(3)
              .joinToString("\n") { (id, v) -> if (v > 0) "${names[id] ?: "Someone"} owes you ${Money.format(v)}" else "You owe ${names[id] ?: "someone"} ${Money.format(-v)}" }
            Answer("People owe you ${Money.format(owedToYou)}; you owe ${Money.format(youOwe)}." + if (top.isEmpty()) "" else "\n$top", owedToYou - youOwe)
          }
        }
      }
      Kind.Balance -> {
        val b = Ledger.balances(d.accounts, live)
        val acc = q.accountId?.let { id -> d.accounts.firstOrNull { it.id == id } }
        if (acc != null) Answer("${acc.name}: ${Money.format(kotlin.math.abs(b[acc.id] ?: 0))}${if ((b[acc.id] ?: 0) < 0) " due" else ""}.", b[acc.id] ?: 0)
        else {
          val shown = d.accounts.filter { it.archivedAt == null && it.excludeFromTotals != true && it.id != LoanMoney.ACCOUNT }
          val total = shown.sumOf { b[it.id] ?: 0 }
          Answer("You have ${Money.format(kotlin.math.abs(total))}${if (total < 0) " due" else ""} across ${plural(shown.size, "account")}.", total)
        }
      }
      Kind.Unknown -> Answer("I can answer things like: how much you spent (on a category, at a place, from an account) in a period, your biggest expense, how often you paid someone, your budgets, who owes you, and your balances.")
    }
  }

  fun ask(question: String, d: Data, now: Long = System.currentTimeMillis()) = answer(parse(question, d, now), d, now)
}
