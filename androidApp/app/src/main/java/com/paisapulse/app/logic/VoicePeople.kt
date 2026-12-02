package com.paisapulse.app.logic

import com.paisapulse.app.data.Db
import com.paisapulse.app.data.Friend
import com.paisapulse.app.data.Loan
import com.paisapulse.app.data.LoanPayment
import com.paisapulse.app.data.SplitEntry
import com.paisapulse.app.data.Txn
import com.paisapulse.app.data.now

/**
 * Spoken splits, Lent & Borrowed, settle-ups and IOUs:
 * "dinner 1200 split with Ashwin and Ravi", "Ashwin paid 900 for movie, split", "lent Ravi 500", "borrowed 2000 from Priya",
 * "Ravi returned 300", "paid Ashwin back 450", "settled up with Ashwin", "Ravi owes me 200" (and Hinglish: "Ravi ko 500 udhaar diya").
 * Every other phrase goes to VoiceParser. Nothing is saved until the review is confirmed ([apply]). Same as iOS VoicePeople.
 */
object VoicePeople {
  enum class Kind { Split, Lent, Borrowed, LoanRepay, Settle, Owe }

  data class Draft(
    val key: String, val kind: Kind, val amount: Long,
    /** Friend ids, or "new:Name" for someone not in your people yet. Lent/Borrowed/Settle/Owe: one person. */
    val people: List<String> = emptyList(),
    /** Split: who paid (null = you). */
    val payer: String? = null,
    val includeMe: Boolean = true,
    val title: String? = null, val categoryId: String? = null,
    /** The account money leaves or arrives in (you paid a split, lending, repayments, paying someone back). */
    val accountId: String? = null,
    /** LoanRepay: the open Lent & Borrowed entry. */
    val loanId: String? = null,
    /** Settle / Owe: +1 = money towards you (they paid you, they owe you), −1 = from you. */
    val direction: Int = 0,
    /** Settle: you paid them, so an expense is added too (like "Pay with…" then "Did it go through?"). */
    val paid: Boolean = false,
    val occurredAt: Long, val source: String, val include: Boolean = true, val warning: String? = null,
  )

  data class People(val friends: List<Friend>, val entries: List<SplitEntry>, val loans: List<Loan>, val payments: List<LoanPayment>) {
    companion object { fun of(d: Db) = People(d.friends, d.splitEntries, d.loans, d.loanPayments) }
  }

  data class Result(val people: List<Draft>, val drafts: List<CaptureDraft>, val skipped: List<String>)

  private fun ri(p: String) = Regex(p, RegexOption.IGNORE_CASE)
  private const val W = "[a-z][a-z.'-]*"
  /** One or two words after "with", "to", "from". */
  private const val NAME = "($W(?:\\s+$W)?)"
  /** One word before a verb ("Ashwin paid"). */
  private const val NAME1 = "($W)"

  private val notNames = setOf("me", "myself", "us", "we", "i", "him", "her", "them", "everyone", "everybody", "all", "friends", "guys", "the", "a", "an",
    "and", "aur", "for", "of", "to", "from", "with", "you", "my", "mere", "mujhe", "maine", "bina", "without", "including", "plus", "equally", "evenly",
    "back", "up", "it", "this", "that", "money", "cash", "rs", "rupees", "rupee", "rupaye", "ko", "se", "ne", "ka", "ki", "ke", "yesterday", "today", "tonight",
    "kal", "aaj", "parso", "dinner", "lunch", "breakfast", "movie", "trip", "on", "at", "in", "by", "paid", "split", "ways", "each", "also", "too", "just",
    "some", "who", "his", "their", "night", "morning", "evening", "last", "saath", "sath", "please", "udhaar", "udhar", "loan", "via", "upi", "gpay", "bank",
    "paise", "paisa", "wapas", "lautaye", "lautaya", "diya", "diye", "liya", "kiya", "hisaab", "hisab", "returned", "owes", "owe", "pura", "sab", "saare")

  private val splitWord = ri("\\b(?:split(?:ting)?|divided?|baant(?:a|o|i|e|na)?|shared?\\s+with|went\\s+halves|half\\s+half|aadha\\s+aadha)\\b")
  private val withoutMe = ri("\\b(?:without\\s+me|not\\s+(?:including\\s+)?me|excluding\\s+me|except\\s+me|mere\\s+bina)\\b")
  private val settleRes = listOf(ri("\\b(?:settled?|settling)\\s*(?:up\\s+)?with\\s+$NAME"), ri("\\bhisaa?b\\s+(?:clear|barabar|settle)\\w*\\s+(?:with\\s+)?$NAME"),
    ri("\\b$NAME1\\s+(?:ke\\s+)?(?:saath|sath)\\s+hisaa?b"))
  private val oweMe = ri("\\b$NAME1\\s+owes\\s+(?:me|us)\\b")
  private val iOwe = ri("\\b(?:i|we)\\s+owe\\s+$NAME")
  private val gotBackRes = listOf(
    ri("\\b$NAME1\\s+(?:returned|repaid|paid\\s+(?:me\\s+)?back|gave\\s+(?:me\\s+)?back|sent\\s+(?:me\\s+)?back|lautaye|lautaya|lautai|wapas\\s+(?:kiye|kiya|kar\\s+diye|diye|diya|de\\s+diye))\\b"),
    ri("\\bgot\\s+(?:\\S+\\s+)*?back\\s+from\\s+$NAME"),
    ri("\\b$NAME1\\s+ne\\b.*\\b(?:wapas|lauta)"))
  private val paidBackRes = listOf(
    ri("\\b(?:paid|returned|gave|sent)\\s+$NAME1\\s+back\\b"),
    ri("\\b(?:paid|gave)\\s+back\\s+(?:to\\s+)?$NAME"),
    ri("\\b(?:returned|repaid)\\s+(?:\\S+\\s+)*?to\\s+$NAME"),
    ri("\\brepaid\\s+$NAME"),
    ri("\\b$NAME1\\s+ko\\b.*\\b(?:wapas|lautaye|lautaya|lauta\\s+diye)"))
  private val lentWord = ri("\\b(?:lent|lend|loaned|loan\\s+(?:diya|de\\s+diya)|udhaa?r\\s+(?:diya|diye|de\\s+diya|de\\s+diye))\\b|\\bgave\\b.*\\b(?:as\\s+)?(?:a\\s+)?(?:loan|udhaa?r)\\b")
  private val lentPerson = listOf(ri("\\bto\\s+$NAME"), ri("\\b(?:lent|lend|loaned)\\s+$NAME"), ri("\\b$NAME1\\s+ko\\b"))
  private val borrowWord = ri("\\b(?:borrowed|borrow|udhaa?r\\s+(?:liya|liye|le\\s+liya)|loan\\s+liya)\\b")
  private val borrowPerson = listOf(ri("\\bfrom\\s+$NAME"), ri("\\b$NAME1\\s+se\\b"))
  private val payerRes = listOf(ri("\\bpaid\\s+by\\s+$NAME"), ri("\\b$NAME1\\s+(?:paid|ne\\s+(?:pay\\s+kiya|diya|diye|bhara|bhare))\\b"))
  private val withClause = ri("\\b(?:with|between|among|amongst)\\s+(.+)$")
  private val saathClause = ri("^(.*?)\\s+(?:ke\\s+)?(?:saath|sath)\\b")
  private val filler = ri("\\b(?:i|i've|ive|we|just|spent|spend|paid|pay|bought|for|on|at|the|a|an|my|our|of|it|some|today|rupees?|rs|bucks|expense|it|up|equally|evenly|ka|ke|ki|ko|mein|me|pe|par|liye|kiya|ne|kharcha|rupaye|also|too)\\b")

  private fun tidy(t: String) = t.replace(Regex("\\s+"), " ").replace(Regex("^[\\s,.\\-–]+|[\\s,.\\-–]+$"), "").trim()
  private fun cut(s: String, part: String) = s.indexOf(part, ignoreCase = true).let { if (it < 0) s else s.substring(0, it) + " " + s.substring(it + part.length) }

  /** A friend whose full name, first name or another word of their name (3+ letters) is [token]. */
  private fun friendFor(token: String, friends: List<Friend>): Friend? {
    val t = token.trim().lowercase()
    if (t.isEmpty()) return null
    return friends.firstOrNull { it.name.lowercase() == t }
      ?: friends.firstOrNull { it.name.lowercase().split(Regex("\\s+")).firstOrNull() == t }
      ?: friends.firstOrNull { f -> f.name.lowercase().split(Regex("\\s+")).any { it.length >= 3 && it == t } }
  }

  /** Friend id, "new:Name", or null when the words aren't a name. */
  fun person(raw: String, friends: List<Friend>): String? {
    val words = raw.lowercase().split(Regex("\\s+")).map { it.trim(',', '.', '!', '?') }.filter { it.isNotEmpty() }
    friendFor(words.joinToString(" "), friends)?.let { return it.id }
    for (w in words) friendFor(w, friends)?.let { return it.id }
    val kept = words.filter { it !in notNames && Regex("^[a-z][a-z.'-]*$").matches(it) }
    if (kept.isEmpty() || kept.size > 2) return null
    return "new:" + CaptureDrafts.displayName(kept.joinToString(" "))
  }

  private fun people(clause: String, friends: List<Friend>): List<String> =
    clause.split(ri(",|&|\\band\\b|\\baur\\b|\\bplus\\b")).mapNotNull { person(it, friends) }.distinct()

  private fun find(res: List<Regex>, text: String, friends: List<Friend>): Pair<String, MatchResult>? {
    for (r in res) for (m in r.findAll(text)) person(m.groupValues[1], friends)?.let { return it to m }
    return null
  }

  fun name(id: String, friends: List<Friend>) = if (id.startsWith("new:")) id.removePrefix("new:") else friends.firstOrNull { it.id == id }?.name ?: "Someone"

  private fun openLoan(who: String, lent: Boolean, data: People): Loan? {
    val n = name(who, data.friends).lowercase()
    return data.loans.filter { it.closedAt == null && it.lent == lent && LoanMath.outstanding(it, data.payments) > 0 }
      .sortedBy { it.startedAt }
      .firstOrNull { (!who.startsWith("new:") && it.friendId == who) || it.person.lowercase() == n || it.person.lowercase().split(" ").first() == n.split(" ").first() }
  }

  private fun balance(who: String, data: People) = if (who.startsWith("new:")) 0L else Splits.balances(data.entries)[who] ?: 0L

  private fun title(rest: String, cuts: List<String>): String {
    var t = rest
    cuts.forEach { t = cut(t, it) }
    return tidy(t.replace(splitWord, " ").replace(withoutMe, " ").replace(filler, " "))
  }

  /** Reads one phrase; null when it isn't about people. */
  fun read(phrase: String, key: String, ctx: CaptureContext, data: People, fallbackDate: Long?): Draft? {
    val amount = VoiceParser.findAmount(phrase)
    var rest = amount?.let { cut(phrase, it.second) } ?: phrase
    val date = VoiceParser.findDate(rest, ctx.now)
    if (date != null) rest = cut(rest, date.second)
    rest = tidy(rest)
    val at = date?.first ?: fallbackDate ?: ctx.now
    val amt = amount?.first ?: 0L
    val f = data.friends
    val account = CaptureDrafts.findAccount(rest, ctx.accounts)
    val acc = account?.first?.id ?: ctx.defaultAccountId ?: ctx.accounts.firstOrNull()?.id
    fun base(kind: Kind, who: List<String>) = Draft(key, kind, amt, who, accountId = acc, occurredAt = at, source = phrase.trim())
    fun needAmount(d: Draft) = if (amt > 0) d else d.copy(include = false, warning = "Didn't catch an amount")

    // Settled up with Ashwin (whole balance, or the amount said).
    find(settleRes, rest, f)?.let { (who, _) ->
      val bal = balance(who, data)
      if (bal != 0L) {
        val dir = if (bal > 0) 1 else -1
        val a = if (amt > 0) amt else Math.abs(bal)
        return base(Kind.Settle, listOf(who)).copy(amount = a, direction = dir, title = "Settled up")
      }
      val loan = openLoan(who, true, data) ?: openLoan(who, false, data)
      if (loan != null) return base(Kind.LoanRepay, listOf(who)).copy(amount = if (amt > 0) amt else LoanMath.outstanding(loan, data.payments), loanId = loan.id,
        direction = if (loan.lent) 1 else -1, accountId = account?.first?.id ?: loan.accountId ?: acc)
      return base(Kind.Settle, listOf(who)).copy(include = false, warning = "Nothing open with ${name(who, f)}")
    }
    // Ravi owes me 200 / I owe Ashwin 300.
    oweMe.find(rest)?.let { m -> person(m.groupValues[1], f)?.let { who ->
      return needAmount(base(Kind.Owe, listOf(who)).copy(direction = 1, title = title(rest, listOf(m.value)).ifEmpty { null }?.let(CaptureDrafts::displayName)))
    } }
    iOwe.find(rest)?.let { m -> person(m.groupValues[1], f)?.let { who ->
      return needAmount(base(Kind.Owe, listOf(who)).copy(direction = -1, title = title(rest, listOf(m.value)).ifEmpty { null }?.let(CaptureDrafts::displayName)))
    } }
    // Ravi returned 300 (Lent & Borrowed first, then a split balance).
    find(gotBackRes, rest, f)?.let { (who, _) ->
      val loan = openLoan(who, true, data)
      if (loan != null) {
        val a = if (amt > 0) amt else LoanMath.outstanding(loan, data.payments)
        return base(Kind.LoanRepay, listOf(who)).copy(amount = a, loanId = loan.id, direction = 1, accountId = account?.first?.id ?: loan.accountId ?: acc)
      }
      val bal = balance(who, data)
      if (bal > 0) return base(Kind.Settle, listOf(who)).copy(amount = if (amt > 0) amt else bal, direction = 1, title = "Settled up")
      return base(Kind.Settle, listOf(who)).copy(include = false, warning = "${name(who, f)} doesn't owe you anything")
    }
    // Paid Ashwin back 450.
    find(paidBackRes, rest, f)?.let { (who, _) ->
      val loan = openLoan(who, false, data)
      if (loan != null) {
        val a = if (amt > 0) amt else LoanMath.outstanding(loan, data.payments)
        return base(Kind.LoanRepay, listOf(who)).copy(amount = a, loanId = loan.id, direction = -1, accountId = account?.first?.id ?: loan.accountId ?: acc)
      }
      val bal = balance(who, data)
      if (bal < 0) return base(Kind.Settle, listOf(who)).copy(amount = if (amt > 0) amt else -bal, direction = -1, paid = true, title = "Settled up")
      return base(Kind.Settle, listOf(who)).copy(include = false, warning = "You don't owe ${name(who, f)} anything")
    }
    // Lent Ravi 500 / borrowed 2000 from Priya.
    if (lentWord.containsMatchIn(rest)) {
      val who = find(lentPerson, rest, f)?.first
      val d = base(Kind.Lent, listOfNotNull(who))
      return needAmount(if (who == null) d.copy(include = false, warning = "Say who you lent it to") else d)
    }
    if (borrowWord.containsMatchIn(rest)) {
      val who = find(borrowPerson, rest, f)?.first
      val d = base(Kind.Borrowed, listOfNotNull(who))
      return needAmount(if (who == null) d.copy(include = false, warning = "Say who you borrowed from") else d)
    }
    // Splits.
    if (!splitWord.containsMatchIn(rest)) return null
    val cuts = mutableListOf<String>()
    var payer: String? = null
    for (r in payerRes) {
      val m = r.find(rest) ?: continue
      val w = m.groupValues[1].lowercase()
      cuts.add(m.value)
      if (w == "i" || w == "we" || w == "maine") break
      payer = person(w, f); if (payer != null) break
    }
    var who = listOf<String>()
    val left = cuts.fold(rest) { s, c -> cut(s, c) }
    val wc = withClause.find(left)
    if (wc != null) { who = people(wc.groupValues[1].replace(withoutMe, " ").replace(splitWord, " "), f); cuts.add(wc.value) }
    else saathClause.find(left)?.let { m ->
      // "Ashwin aur Ravi ke saath": the names are right before "saath".
      val names = m.groupValues[1].split(Regex("\\s+")).takeLast(5).joinToString(" ")
      who = people(names, f); if (who.isNotEmpty()) cuts.add(names)
      cuts.add(m.value.substring(m.groupValues[1].length))
    }
    if (payer != null && payer !in who) who = listOf(payer) + who
    val includeMe = !withoutMe.containsMatchIn(rest)
    val description = title(rest, cuts + listOfNotNull(account?.second))
    val brand = Brands.match(description)
    val ttl = brand?.name ?: description.ifEmpty { null }?.let(CaptureDrafts::displayName)
    var d = base(Kind.Split, who).copy(payer = payer, includeMe = includeMe, title = ttl,
      categoryId = CaptureDrafts.guessCategory(description, ttl, "expense", ctx))
    if (who.isEmpty()) d = d.copy(include = false, warning = "Say who you split it with")
    else if (payer != null && !includeMe) d = d.copy(include = false, warning = "Nothing for you to pay")
    return needAmount(d)
  }

  /** The whole sentence: people phrases here, everything else through VoiceParser. */
  fun parseAll(sentence: String, ctx: CaptureContext, data: People): Result {
    val text = VoiceParser.wordsToDigits(sentence.replace(Regex("[“”\"]"), ""))
    val phrases = mutableListOf<String>()
    for (p in VoiceParser.splitPhrases(text)) {
      // "Ashwin paid 900 for the movie, split it": the split belongs to the phrase before.
      if (phrases.isNotEmpty() && VoiceParser.findAmount(p) == null && splitWord.containsMatchIn(p) && VoiceParser.findAmount(phrases.last()) != null)
        phrases[phrases.size - 1] = phrases.last() + " " + p
      else phrases.add(p)
    }
    val dates = phrases.map { p -> VoiceParser.findDate(VoiceParser.findAmount(p)?.let { cut(p, it.second) } ?: p, ctx.now) }
    val sentenceDate = dates.firstOrNull { it != null }?.first
    val out = mutableListOf<Draft>(); val leftover = mutableListOf<String>()
    phrases.forEachIndexed { i, p -> read(p, "people-$i", ctx, data, sentenceDate)?.let { out.add(it) } ?: leftover.add(p) }
    if (leftover.isEmpty()) return Result(out, emptyList(), emptyList())
    val (drafts, skipped) = VoiceParser.parse(leftover.joinToString(", "), ctx)
    val leftoverDated = leftover.any { p -> VoiceParser.findDate(VoiceParser.findAmount(p)?.let { cut(p, it.second) } ?: p, ctx.now) != null }
    val fixed = if (sentenceDate != null && !leftoverDated) drafts.map { it.copy(occurredAt = sentenceDate) } else drafts
    return Result(out, fixed, skipped)
  }

  /** One line for the review card and Siri: "Split 3 ways with Ashwin, Ravi · you paid · ₹400 each". */
  fun describe(d: Draft, friends: List<Friend>): String {
    val who = d.people.map { name(it, friends) }
    return when (d.kind) {
      Kind.Split -> {
        val n = who.size + if (d.includeMe) 1 else 0
        val each = if (n > 0) d.amount / n else 0
        val payer = d.payer?.let { "${name(it, friends)} paid" } ?: "you paid"
        "Split ${if (n > 1) "$n ways " else ""}with ${who.joinToString(", ")}${if (!d.includeMe) " (not you)" else ""} · $payer · ${Money.format(each)} each"
      }
      Kind.Lent -> "Lent to ${who.firstOrNull() ?: "?"}"
      Kind.Borrowed -> "Borrowed from ${who.firstOrNull() ?: "?"}"
      Kind.LoanRepay -> if (d.direction > 0) "${who.first()} paid you back" else "You paid ${who.first()} back"
      Kind.Settle -> if (d.direction > 0) "${who.first()} paid you · settle up" else if (d.direction < 0) "You paid ${who.first()} · settle up" else "Settle up with ${who.first()}"
      Kind.Owe -> if (d.direction > 0) "${who.first()} owes you" else "You owe ${who.first()}"
    }
  }

  /** Saves the ticked drafts. */
  fun apply(d0: Db, drafts: List<Draft>): Db {
    var d = d0
    fun friendId(p: String): String {
      if (!p.startsWith("new:")) return p
      val n = p.removePrefix("new:")
      d.friends.firstOrNull { it.name.equals(n, true) }?.let { return it.id }
      val fr = Friend(name = n); d = d.copy(friends = d.friends + fr); return fr.id
    }
    for (x in drafts) {
      if (!x.include || x.amount <= 0) continue
      when (x.kind) {
        Kind.Split -> {
          val payer = x.payer?.let(::friendId)
          val people = x.people.map(::friendId).distinct()
          val r = SplitMath.compute(x.amount, SplitSetup(people = people, includeMe = x.includeMe, payer = payer))
          if (payer != null) d = d.copy(splitEntries = d.splitEntries + r.entries.map { (f, v) -> SplitEntry(friendId = f, amount = v, note = x.title, occurredAt = x.occurredAt) })
          else {
            val acc = x.accountId ?: continue
            val t = Txn(type = "expense", amount = x.amount, accountId = acc, categoryId = x.categoryId, payee = x.title, occurredAt = x.occurredAt, source = "voice", splitShare = r.myShare)
            d = d.copy(transactions = d.transactions + t,
              splitEntries = d.splitEntries + r.entries.map { (f, v) -> SplitEntry(friendId = f, txnId = t.id, amount = v, note = x.title, occurredAt = x.occurredAt) })
          }
        }
        Kind.Lent, Kind.Borrowed -> {
          val p = x.people.firstOrNull() ?: continue
          val n = name(p, d.friends)
          val fid = if (p.startsWith("new:")) d.friends.firstOrNull { it.name.equals(n, true) }?.id else p
          val l = Loan(person = n, friendId = fid, direction = if (x.kind == Kind.Lent) "lent" else "borrowed", amount = x.amount, startedAt = x.occurredAt,
            note = x.title, accountId = x.accountId)
          d = LoanMoney.sync(d.copy(loans = d.loans + l), l.id)
        }
        Kind.LoanRepay -> {
          val l = d.loans.firstOrNull { it.id == x.loanId } ?: continue
          val left = LoanMath.outstanding(l, d.loanPayments)
          val p = LoanPayment(loanId = l.id, amount = x.amount, occurredAt = x.occurredAt, accountId = x.accountId)
          d = LoanMoney.sync(d.copy(loanPayments = d.loanPayments + p, loans = d.loans.map { if (it.id == l.id && x.amount >= left) it.copy(closedAt = now()) else it }), l.id)
        }
        Kind.Settle -> {
          val p = x.people.firstOrNull() ?: continue
          val f = friendId(p)
          d = d.copy(splitEntries = d.splitEntries + SplitEntry(friendId = f, amount = -x.direction * x.amount, note = "Settled up", occurredAt = x.occurredAt))
          if (x.paid && x.accountId != null) d = d.copy(transactions = d.transactions + Txn(type = "expense", amount = x.amount, accountId = x.accountId,
            payee = name(f, d.friends), note = "Settled up", occurredAt = x.occurredAt, source = "settle"))
        }
        Kind.Owe -> {
          val p = x.people.firstOrNull() ?: continue
          d = d.copy(splitEntries = d.splitEntries + SplitEntry(friendId = friendId(p), amount = x.direction * x.amount,
            note = x.title ?: if (x.direction > 0) "They owe me" else "I owe them", occurredAt = x.occurredAt))
        }
      }
    }
    return d
  }

  /** Undo for [apply]: removes what it added and reopens what it closed. */
  fun undo(d: Db, before: Db): Db {
    val txns = before.transactions.associateBy { it.id }
    val entries = before.splitEntries.map { it.id }.toSet()
    val loans = before.loans.associateBy { it.id }
    val payments = before.loanPayments.map { it.id }.toSet()
    val friends = before.friends.map { it.id }.toSet()
    val usedByOthers = d.splitEntries.filter { it.id in entries }.map { it.friendId }.toSet()
    return d.copy(
      transactions = d.transactions.map { if (it.id !in txns && it.deletedAt == null) it.copy(deletedAt = now(), updatedAt = now()) else it },
      splitEntries = d.splitEntries.filter { it.id in entries },
      loans = d.loans.filter { it.id in loans }.map { it.copy(closedAt = loans[it.id]!!.closedAt) },
      loanPayments = d.loanPayments.filter { it.id in payments },
      friends = d.friends.filter { it.id in friends || it.id in usedByOthers })
  }
}
