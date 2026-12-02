import Foundation
import SwiftData

/// Spoken splits, Lent & Borrowed, settle-ups and IOUs:
/// "dinner 1200 split with Ashwin and Ravi", "Ashwin paid 900 for movie, split", "lent Ravi 500", "borrowed 2000 from Priya",
/// "Ravi returned 300", "paid Ashwin back 450", "settled up with Ashwin", "Ravi owes me 200" (and Hinglish: "Ravi ko 500 udhaar diya").
/// Every other phrase goes to VoiceParser. Nothing is saved until the review is confirmed (`apply`). Same as Android VoicePeople.kt.
enum VoicePeople {
  enum Kind: String { case split, lent, borrowed, loanRepay, settle, owe }

  struct Draft: Identifiable, Hashable {
    var id: String { key }
    var key: String
    var kind: Kind
    var amount: Int
    /// Friend ids, or "new:Name" for someone not in your people yet. Lent/Borrowed/Settle/Owe: one person.
    var people: [String] = []
    /// Split: who paid (nil = you).
    var payer: String?
    var includeMe = true
    var title: String?
    var categoryId: String?
    /// The account money leaves or arrives in (you paid a split, lending, repayments, paying someone back).
    var accountId: String?
    /// LoanRepay: the open Lent & Borrowed entry.
    var loanId: String?
    /// Settle / Owe: +1 = towards you (they paid you, they owe you), −1 = from you.
    var direction = 0
    /// Settle: you paid them, so an expense is added too (like "Pay with…" then "Did it go through?").
    var paid = false
    var occurredAt: Date
    var source: String
    var include = true
    var warning: String?

    var movesMoney: Bool {
      switch kind {
      case .split: return payer == nil
      case .lent, .borrowed, .loanRepay: return true
      case .settle: return paid
      case .owe: return false
      }
    }
  }

  struct People {
    var friends: [Friend]
    var entries: [SplitEntry]
    var loans: [Loan]
    var payments: [LoanPayment]
  }

  struct Result {
    var people: [Draft]
    var drafts: [CaptureDraft]
    var skipped: [String]
  }

  private static let W = "[a-z][a-z.'-]*"
  /// One or two words after "with", "to", "from".
  private static let NAME = "(\(W)(?:\\s+\(W))?)"
  /// One word before a verb ("Ashwin paid").
  private static let NAME1 = "(\(W))"

  private static let notNames: Set<String> = [
    "me", "myself", "us", "we", "i", "him", "her", "them", "everyone", "everybody", "all", "friends", "guys", "the", "a", "an",
    "and", "aur", "for", "of", "to", "from", "with", "you", "my", "mere", "mujhe", "maine", "bina", "without", "including", "plus", "equally", "evenly",
    "back", "up", "it", "this", "that", "money", "cash", "rs", "rupees", "rupee", "rupaye", "ko", "se", "ne", "ka", "ki", "ke", "yesterday", "today", "tonight",
    "kal", "aaj", "parso", "dinner", "lunch", "breakfast", "movie", "trip", "on", "at", "in", "by", "paid", "split", "ways", "each", "also", "too", "just",
    "some", "who", "his", "their", "night", "morning", "evening", "last", "saath", "sath", "please", "udhaar", "udhar", "loan", "via", "upi", "gpay", "bank",
    "paise", "paisa", "wapas", "lautaye", "lautaya", "diya", "diye", "liya", "kiya", "hisaab", "hisab", "returned", "owes", "owe", "pura", "sab", "saare"]

  private static let splitWord = Rx("\\b(?:split(?:ting)?|divided?|baant(?:a|o|i|e|na)?|shared?\\s+with|went\\s+halves|half\\s+half|aadha\\s+aadha)\\b")
  private static let withoutMe = Rx("\\b(?:without\\s+me|not\\s+(?:including\\s+)?me|excluding\\s+me|except\\s+me|mere\\s+bina)\\b")
  private static let settleRes = [Rx("\\b(?:settled?|settling)\\s*(?:up\\s+)?with\\s+\(NAME)"), Rx("\\bhisaa?b\\s+(?:clear|barabar|settle)\\w*\\s+(?:with\\s+)?\(NAME)"),
                                  Rx("\\b\(NAME1)\\s+(?:ke\\s+)?(?:saath|sath)\\s+hisaa?b")]
  private static let oweMe = Rx("\\b\(NAME1)\\s+owes\\s+(?:me|us)\\b")
  private static let iOwe = Rx("\\b(?:i|we)\\s+owe\\s+\(NAME)")
  private static let gotBackRes = [
    Rx("\\b\(NAME1)\\s+(?:returned|repaid|paid\\s+(?:me\\s+)?back|gave\\s+(?:me\\s+)?back|sent\\s+(?:me\\s+)?back|lautaye|lautaya|lautai|wapas\\s+(?:kiye|kiya|kar\\s+diye|diye|diya|de\\s+diye))\\b"),
    Rx("\\bgot\\s+(?:\\S+\\s+)*?back\\s+from\\s+\(NAME)"),
    Rx("\\b\(NAME1)\\s+ne\\b.*\\b(?:wapas|lauta)")]
  private static let paidBackRes = [
    Rx("\\b(?:paid|returned|gave|sent)\\s+\(NAME1)\\s+back\\b"),
    Rx("\\b(?:paid|gave)\\s+back\\s+(?:to\\s+)?\(NAME)"),
    Rx("\\b(?:returned|repaid)\\s+(?:\\S+\\s+)*?to\\s+\(NAME)"),
    Rx("\\brepaid\\s+\(NAME)"),
    Rx("\\b\(NAME1)\\s+ko\\b.*\\b(?:wapas|lautaye|lautaya|lauta\\s+diye)")]
  private static let lentWord = Rx("\\b(?:lent|lend|loaned|loan\\s+(?:diya|de\\s+diya)|udhaa?r\\s+(?:diya|diye|de\\s+diya|de\\s+diye))\\b|\\bgave\\b.*\\b(?:as\\s+)?(?:a\\s+)?(?:loan|udhaa?r)\\b")
  private static let lentPerson = [Rx("\\bto\\s+\(NAME)"), Rx("\\b(?:lent|lend|loaned)\\s+\(NAME)"), Rx("\\b\(NAME1)\\s+ko\\b")]
  private static let borrowWord = Rx("\\b(?:borrowed|borrow|udhaa?r\\s+(?:liya|liye|le\\s+liya)|loan\\s+liya)\\b")
  private static let borrowPerson = [Rx("\\bfrom\\s+\(NAME)"), Rx("\\b\(NAME1)\\s+se\\b")]
  private static let payerRes = [Rx("\\bpaid\\s+by\\s+\(NAME)"), Rx("\\b\(NAME1)\\s+(?:paid|ne\\s+(?:pay\\s+kiya|diya|diye|bhara|bhare))\\b")]
  private static let withClause = Rx("\\b(?:with|between|among|amongst)\\s+(.+)$")
  private static let saathClause = Rx("^(.*?)\\s+(?:ke\\s+)?(?:saath|sath)\\b")
  private static let filler = Rx("\\b(?:i|i've|ive|we|just|spent|spend|paid|pay|bought|for|on|at|the|a|an|my|our|of|it|some|today|rupees?|rs|bucks|expense|up|equally|evenly|ka|ke|ki|ko|mein|me|pe|par|liye|kiya|ne|kharcha|rupaye|also|too)\\b")
  private static let listSplit = Rx(",|&|\\band\\b|\\baur\\b|\\bplus\\b")
  private static let nameShape = Rx("^[a-z][a-z.'-]*$")

  private static func tidy(_ t: String) -> String {
    Rx("^[\\s,.\\-–]+|[\\s,.\\-–]+$").replace(Rx("\\s+").replace(t, with: " "), with: "").trimmingCharacters(in: .whitespaces)
  }
  private static func cut(_ s: String, _ part: String) -> String {
    guard !part.isEmpty, let r = s.range(of: part, options: .caseInsensitive) else { return s }
    return s.replacingCharacters(in: r, with: " ")
  }
  private static func words(_ s: String) -> [String] { s.lowercased().split(whereSeparator: \.isWhitespace).map(String.init) }

  /// A friend whose full name, first name or another word of their name (3+ letters) is `token`.
  private static func friendFor(_ token: String, _ friends: [Friend]) -> Friend? {
    let t = token.trimmingCharacters(in: .whitespaces).lowercased()
    guard !t.isEmpty else { return nil }
    return friends.first { $0.name.lowercased() == t }
      ?? friends.first { words($0.name).first == t }
      ?? friends.first { f in words(f.name).contains { $0.count >= 3 && $0 == t } }
  }

  /// Friend id, "new:Name", or nil when the words aren't a name.
  static func person(_ raw: String, _ friends: [Friend]) -> String? {
    let ws = words(raw).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ",.!?")) }.filter { !$0.isEmpty }
    if let f = friendFor(ws.joined(separator: " "), friends) { return f.id }
    for w in ws { if let f = friendFor(w, friends) { return f.id } }
    let kept = ws.filter { !notNames.contains($0) && nameShape.test($0) }
    guard !kept.isEmpty, kept.count <= 2 else { return nil }
    return "new:" + CaptureDrafts.displayName(kept.joined(separator: " "))
  }

  private static func people(_ clause: String, _ friends: [Friend]) -> [String] {
    var out: [String] = []
    for part in listSplit.split(clause) { if let p = person(part, friends), !out.contains(p) { out.append(p) } }
    return out
  }

  private static func find(_ res: [Rx], _ text: String, _ friends: [Friend]) -> String? {
    for r in res { for m in r.all(text) { if let p = person(m[1], friends) { return p } } }
    return nil
  }

  static func name(_ id: String, _ friends: [Friend]) -> String {
    id.hasPrefix("new:") ? String(id.dropFirst(4)) : friends.first { $0.id == id }?.name ?? "Someone"
  }

  private static func openLoan(_ who: String, lent: Bool, _ data: People) -> Loan? {
    let n = name(who, data.friends).lowercased()
    let first = n.split(separator: " ").first.map(String.init) ?? n
    return data.loans.filter { $0.closedAt == nil && $0.lent == lent && LoanMath.outstanding($0, data.payments) > 0 }
      .sorted { $0.startedAt < $1.startedAt }
      .first { l in
        if !who.hasPrefix("new:"), l.friendId == who { return true }
        let person = l.person.lowercased()
        if person == n { return true }
        let personFirst: String = person.split(separator: " ").first.map(String.init) ?? ""
        return personFirst == first
      }
  }

  private static func balance(_ who: String, _ data: People) -> Int {
    who.hasPrefix("new:") ? 0 : Splits.balances(data.entries)[who] ?? 0
  }

  private static func title(_ rest: String, _ cuts: [String]) -> String {
    var t = rest
    for c in cuts { t = cut(t, c) }
    return tidy(filler.replace(withoutMe.replace(splitWord.replace(t, with: " "), with: " "), with: " "))
  }

  /// Reads one phrase; nil when it isn't about people.
  static func read(_ phrase: String, key: String, ctx: CaptureContext, data: People, fallbackDate: Date?) -> Draft? {
    let amount = VoiceParser.findAmount(phrase)
    var rest = amount.map { cut(phrase, $0.match) } ?? phrase
    let date = VoiceParser.findDate(rest, now: ctx.now)
    if let date { rest = cut(rest, date.match) }
    rest = tidy(rest)
    let at = date?.date ?? fallbackDate ?? ctx.now
    let amt = amount?.paise ?? 0
    let f = data.friends
    let account = CaptureDrafts.findAccount(rest, ctx.accounts)
    let acc = account?.account.id ?? ctx.defaultAccountId ?? ctx.accounts.first?.id
    func base(_ kind: Kind, _ who: [String]) -> Draft {
      Draft(key: key, kind: kind, amount: amt, people: who, accountId: acc, occurredAt: at, source: phrase.trimmingCharacters(in: .whitespaces))
    }
    func needAmount(_ d: Draft) -> Draft {
      guard amt <= 0 else { return d }
      var d = d; d.include = false; d.warning = "Didn't catch an amount"; return d
    }

    // Settled up with Ashwin (whole balance, or the amount said).
    if let who = find(settleRes, rest, f) {
      let bal = balance(who, data)
      if bal != 0 {
        var d = base(.settle, [who]); d.amount = amt > 0 ? amt : abs(bal); d.direction = bal > 0 ? 1 : -1; d.title = "Settled up"
        return d
      }
      if let loan = openLoan(who, lent: true, data) ?? openLoan(who, lent: false, data) {
        var d = base(.loanRepay, [who]); d.amount = amt > 0 ? amt : LoanMath.outstanding(loan, data.payments); d.loanId = loan.id
        d.direction = loan.lent ? 1 : -1; d.accountId = account?.account.id ?? loan.accountId ?? acc
        return d
      }
      var d = base(.settle, [who]); d.include = false; d.warning = "Nothing open with \(name(who, f))"
      return d
    }
    // Ravi owes me 200 / I owe Ashwin 300.
    if let m = oweMe.first(rest), let who = person(m[1], f) {
      var d = base(.owe, [who]); d.direction = 1
      let t = title(rest, [m[0]]); d.title = t.isEmpty ? nil : CaptureDrafts.displayName(t)
      return needAmount(d)
    }
    if let m = iOwe.first(rest), let who = person(m[1], f) {
      var d = base(.owe, [who]); d.direction = -1
      let t = title(rest, [m[0]]); d.title = t.isEmpty ? nil : CaptureDrafts.displayName(t)
      return needAmount(d)
    }
    // Ravi returned 300 (Lent & Borrowed first, then a split balance).
    if let who = find(gotBackRes, rest, f) {
      if let loan = openLoan(who, lent: true, data) {
        var d = base(.loanRepay, [who]); d.amount = amt > 0 ? amt : LoanMath.outstanding(loan, data.payments); d.loanId = loan.id
        d.direction = 1; d.accountId = account?.account.id ?? loan.accountId ?? acc
        return d
      }
      let bal = balance(who, data)
      var d = base(.settle, [who])
      if bal > 0 { d.amount = amt > 0 ? amt : bal; d.direction = 1; d.title = "Settled up"; return d }
      d.include = false; d.warning = "\(name(who, f)) doesn't owe you anything"
      return d
    }
    // Paid Ashwin back 450.
    if let who = find(paidBackRes, rest, f) {
      if let loan = openLoan(who, lent: false, data) {
        var d = base(.loanRepay, [who]); d.amount = amt > 0 ? amt : LoanMath.outstanding(loan, data.payments); d.loanId = loan.id
        d.direction = -1; d.accountId = account?.account.id ?? loan.accountId ?? acc
        return d
      }
      let bal = balance(who, data)
      var d = base(.settle, [who])
      if bal < 0 { d.amount = amt > 0 ? amt : -bal; d.direction = -1; d.paid = true; d.title = "Settled up"; return d }
      d.include = false; d.warning = "You don't owe \(name(who, f)) anything"
      return d
    }
    // Lent Ravi 500 / borrowed 2000 from Priya.
    if lentWord.test(rest) {
      let who = find(lentPerson, rest, f)
      var d = base(.lent, who.map { [$0] } ?? [])
      if who == nil { d.include = false; d.warning = "Say who you lent it to" }
      return needAmount(d)
    }
    if borrowWord.test(rest) {
      let who = find(borrowPerson, rest, f)
      var d = base(.borrowed, who.map { [$0] } ?? [])
      if who == nil { d.include = false; d.warning = "Say who you borrowed from" }
      return needAmount(d)
    }
    // Splits.
    guard splitWord.test(rest) else { return nil }
    var cuts: [String] = []
    var payer: String?
    for r in payerRes {
      guard let m = r.first(rest) else { continue }
      let w = m[1].lowercased()
      cuts.append(m[0])
      if w == "i" || w == "we" || w == "maine" { break }
      payer = person(w, f)
      if payer != nil { break }
    }
    var who: [String] = []
    let left = cuts.reduce(rest) { cut($0, $1) }
    if let wc = withClause.first(left) {
      who = people(splitWord.replace(withoutMe.replace(wc[1], with: " "), with: " "), f); cuts.append(wc[0])
    } else if let m = saathClause.first(left) {
      // "Ashwin aur Ravi ke saath": the names are right before "saath".
      let names = m[1].split(whereSeparator: \.isWhitespace).suffix(5).joined(separator: " ")
      who = people(names, f)
      if !who.isEmpty { cuts.append(names) }
      cuts.append(String(m[0].dropFirst(m[1].count)))
    }
    if let payer, !who.contains(payer) { who.insert(payer, at: 0) }
    let description = title(rest, cuts + [account?.phrase].compactMap { $0 })
    let brand = Brands.match(description)
    let ttl = brand?.name ?? (description.isEmpty ? nil : CaptureDrafts.displayName(description))
    var d = base(.split, who)
    d.payer = payer; d.includeMe = !withoutMe.test(rest); d.title = ttl
    d.categoryId = CaptureDrafts.guessCategory(description, payee: ttl, type: .expense, ctx: ctx)
    if who.isEmpty { d.include = false; d.warning = "Say who you split it with" }
    else if payer != nil && !d.includeMe { d.include = false; d.warning = "Nothing for you to pay" }
    return needAmount(d)
  }

  private static func dateIn(_ p: String, _ now: Date) -> Date? {
    VoiceParser.findDate(VoiceParser.findAmount(p).map { cut(p, $0.match) } ?? p, now: now)?.date
  }

  /// The whole sentence: people phrases here, everything else through VoiceParser.
  static func parseAll(_ sentence: String, ctx: CaptureContext, data: People) -> Result {
    let text = VoiceParser.wordsToDigits(Rx("[“”\"]").replace(sentence, with: ""))
    var phrases: [String] = []
    for p in VoiceParser.splitPhrases(text) {
      // "Ashwin paid 900 for the movie, split it": the split belongs to the phrase before.
      if let last = phrases.last, VoiceParser.findAmount(p) == nil, splitWord.test(p), VoiceParser.findAmount(last) != nil {
        phrases[phrases.count - 1] = last + " " + p
      } else {
        phrases.append(p)
      }
    }
    let sentenceDate = phrases.lazy.compactMap { dateIn($0, ctx.now) }.first
    var out: [Draft] = []
    var leftover: [String] = []
    for (i, p) in phrases.enumerated() {
      if let d = read(p, key: "people-\(i)", ctx: ctx, data: data, fallbackDate: sentenceDate) { out.append(d) } else { leftover.append(p) }
    }
    guard !leftover.isEmpty else { return Result(people: out, drafts: [], skipped: []) }
    var parsed = VoiceParser.parse(leftover.joined(separator: ", "), ctx: ctx)
    if let sentenceDate, !leftover.contains(where: { dateIn($0, ctx.now) != nil }) {
      parsed.drafts = parsed.drafts.map { var d = $0; d.occurredAt = sentenceDate; return d }
    }
    return Result(people: out, drafts: parsed.drafts, skipped: parsed.skipped)
  }

  /// One line for the review card and Siri: "Split 3 ways with Ashwin, Ravi · you paid · ₹400 each".
  static func describe(_ d: Draft, _ friends: [Friend]) -> String {
    let who = d.people.map { name($0, friends) }
    let first = who.first ?? "?"
    switch d.kind {
    case .split:
      let n = who.count + (d.includeMe ? 1 : 0)
      let each = n > 0 ? d.amount / n : 0
      let payer = d.payer.map { "\(name($0, friends)) paid" } ?? "you paid"
      return "Split \(n > 1 ? "\(n) ways " : "")with \(who.joined(separator: ", "))\(d.includeMe ? "" : " (not you)") · \(payer) · \(Money.format(each)) each"
    case .lent: return "Lent to \(first)"
    case .borrowed: return "Borrowed from \(first)"
    case .loanRepay: return d.direction > 0 ? "\(first) paid you back" : "You paid \(first) back"
    case .settle: return d.direction > 0 ? "\(first) paid you · settle up" : d.direction < 0 ? "You paid \(first) · settle up" : "Settle up with \(first)"
    case .owe: return d.direction > 0 ? "\(first) owes you" : "You owe \(first)"
    }
  }

  /// What `apply` added or closed, for Undo.
  struct Saved {
    var txns: [Txn] = []
    var entries: [SplitEntry] = []
    var loans: [Loan] = []
    var payments: [LoanPayment] = []
    var friends: [Friend] = []
    var closed: [Loan] = []
    var count = 0
  }

  /// Saves the ticked drafts.
  @MainActor static func apply(_ drafts: [Draft], context: ModelContext) -> Saved {
    var saved = Saved()
    var friends = (try? context.fetch(FetchDescriptor<Friend>())) ?? []
    func friendId(_ p: String) -> String {
      guard p.hasPrefix("new:") else { return p }
      let n = String(p.dropFirst(4))
      if let f = friends.first(where: { $0.name.lowercased() == n.lowercased() }) { return f.id }
      let f = Friend(name: n)
      context.insert(f); friends.append(f); saved.friends.append(f)
      return f.id
    }
    func entry(_ friend: String, _ amount: Int, _ note: String?, _ at: Date, txn: String? = nil) {
      let e = SplitEntry(friendId: friend, txnId: txn, amount: amount, note: note, occurredAt: at)
      context.insert(e); saved.entries.append(e)
    }
    for x in drafts where x.include && x.amount > 0 {
      switch x.kind {
      case .split:
        let payer = x.payer.map(friendId)
        var people: [String] = []
        for p in x.people.map(friendId) where !people.contains(p) { people.append(p) }
        let r = SplitMath.compute(total: x.amount, SplitSetup(people: people, includeMe: x.includeMe, payer: payer))
        if payer != nil {
          for (f, v) in r.entries { entry(f, v, x.title, x.occurredAt) }
        } else {
          guard let acc = x.accountId else { continue }
          let t = Txn(type: .expense, amount: x.amount, accountId: acc, categoryId: x.categoryId, payee: x.title, occurredAt: x.occurredAt,
                      source: "voice", splitShare: r.myShare)
          context.insert(t); saved.txns.append(t)
          for (f, v) in r.entries { entry(f, v, x.title, x.occurredAt, txn: t.id) }
        }
      case .lent, .borrowed:
        guard let p = x.people.first else { continue }
        let n = name(p, friends)
        let fid = p.hasPrefix("new:") ? friends.first { $0.name.lowercased() == n.lowercased() }?.id : p
        let l = Loan(person: n, friendId: fid, direction: x.kind == .lent ? "lent" : "borrowed", amount: x.amount, startedAt: x.occurredAt, note: x.title)
        l.accountId = x.accountId
        context.insert(l); saved.loans.append(l)
        LoanMoney.sync(l, context: context)
      case .loanRepay:
        guard let id = x.loanId, let l = ((try? context.fetch(FetchDescriptor<Loan>(predicate: #Predicate { $0.id == id }))) ?? []).first else { continue }
        let lid = l.id
        let payments = (try? context.fetch(FetchDescriptor<LoanPayment>(predicate: #Predicate { $0.loanId == lid }))) ?? []
        let left = LoanMath.outstanding(l, payments)
        let p = LoanPayment(loanId: l.id, amount: x.amount, occurredAt: x.occurredAt)
        p.accountId = x.accountId
        context.insert(p); saved.payments.append(p)
        if x.amount >= left, l.closedAt == nil { l.closedAt = .now; saved.closed.append(l) }
        LoanMoney.sync(l, context: context)
      case .settle:
        guard let p = x.people.first else { continue }
        let f = friendId(p)
        entry(f, -x.direction * x.amount, "Settled up", x.occurredAt)
        if x.paid, let acc = x.accountId {
          let t = Txn(type: .expense, amount: x.amount, accountId: acc, payee: name(f, friends), note: "Settled up", occurredAt: x.occurredAt, source: "settle")
          context.insert(t); saved.txns.append(t)
        }
      case .owe:
        guard let p = x.people.first else { continue }
        entry(friendId(p), x.direction * x.amount, x.title ?? (x.direction > 0 ? "They owe me" : "I owe them"), x.occurredAt)
      }
      saved.count += 1
    }
    try? context.save()
    return saved
  }

  /// Undo for `apply`: removes what it added and reopens what it closed.
  @MainActor static func undo(_ s: Saved, context: ModelContext) {
    let loanTxns = s.loans.compactMap(\.txnId) + s.payments.compactMap(\.txnId)
    for id in loanTxns { LoanMoney.removeTxn(id, context: context) }
    for t in s.txns { t.deletedAt = .now; t.updatedAt = .now }
    s.entries.forEach { context.delete($0) }
    s.payments.forEach { context.delete($0) }
    s.loans.forEach { context.delete($0) }
    s.closed.forEach { $0.closedAt = nil }
    s.friends.forEach { context.delete($0) }
    try? context.save()
  }
}
