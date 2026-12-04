import Foundation

/// "Ask": questions about your money, answered on the phone from your own data (no cloud).
/// `parse` turns a question (English or Hinglish) into an `Ask.Query`; `answer` works it out exactly from the
/// transactions. Apple's on-device model (AskAI) can fill a Query when the rules don't understand the wording,
/// but the numbers always come from `answer`. Same as Android's Ask (logic/Ask.kt); tests: AskTests / AskTest.
enum Ask {
  enum Kind: String, CaseIterable { case spent, earned, biggest, count, budget, pace, owed, balance, unknown }

  struct Period: Equatable { var start: Date; var end: Date; var label: String }

  struct Query: Equatable {
    var kind: Kind; var period: Period
    var categoryId: String? = nil; var payee: String? = nil; var accountId: String? = nil; var friendId: String? = nil
  }

  struct Answer: Equatable { var text: String; var amount: Int? = nil; var txnIds: [String] = [] }

  struct DataSet {
    var txns: [Txn]; var categories: [Category]; var accounts: [Account]; var budgets: [Budget] = []
    var friends: [Friend] = []; var entries: [SplitEntry] = []; var loans: [Loan] = []; var loanPayments: [LoanPayment] = []
    var rules: [RecurringRule] = []
  }

  /// For the Say It mic: a question rather than entries to add.
  static func looksLikeQuestion(_ text: String) -> Bool {
    Rx("^\\s*(?:how|what|what's|whats|who|which|when|where|am i|do i|did i|have i|is my|are my|show me|tell me|kitna|kitne|kitni|kya|kaun|kab)\\b|\\?\\s*$").test(text)
  }

  static let examples = ["How much did I spend on food this month?", "Biggest expense last week", "Swiggy kitna kharcha is mahine",
                         "Am I over budget?", "Will I stay within my food budget?", "Who owes me money?", "How much do I have in Axis?"]

  private static var cal: Calendar { Calendar.current }
  private static func startOfDay(_ d: Date) -> Date { cal.startOfDay(for: d) }
  private static func add(_ c: Calendar.Component, _ n: Int, _ d: Date) -> Date { cal.date(byAdding: c, value: n, to: d) ?? d }
  private static let months = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]
  private static func has(_ pattern: String, _ t: String) -> Bool { Rx(pattern).test(t) }
  private static func esc(_ s: String) -> String { NSRegularExpression.escapedPattern(for: s) }

  private static func monday(_ today: Date) -> Date {
    let wd = cal.component(.weekday, from: today) // 1 = Sunday
    return add(.day, -((wd + 5) % 7), today)
  }

  static func period(_ text: String, now: Date) -> Period? {
    let t = text.lowercased()
    let today = startOfDay(now), tomorrow = add(.day, 1, today)
    if let m = Rx("\\b(?:last|past|pichle)\\s+(\\d{1,3})\\s+(?:days?|din)\\b").first(t), let n = Int(m[1]) {
      return Period(start: add(.day, -(n - 1), today), end: tomorrow, label: "in the last \(n) days")
    }
    if has("\\b(?:day before yesterday|parso|parson)\\b", t) { return Period(start: add(.day, -2, today), end: add(.day, -1, today), label: "the day before yesterday") }
    if has("\\b(?:yesterday|kal)\\b", t) { return Period(start: add(.day, -1, today), end: today, label: "yesterday") }
    if has("\\b(?:today|aaj)\\b", t) { return Period(start: today, end: tomorrow, label: "today") }
    let mon = monday(today)
    if has("\\b(?:last|previous|pichle|pichhle)\\s+(?:week|hafte|hafta)\\b", t) { return Period(start: add(.day, -7, mon), end: mon, label: "last week") }
    if has("\\b(?:this|is)\\s+(?:week|hafte|hafta)\\b", t) { return Period(start: mon, end: tomorrow, label: "this week") }
    let first = cal.date(from: cal.dateComponents([.year, .month], from: today)) ?? today
    if has("\\b(?:last|previous|pichle|pichhle)\\s+(?:month|mahine|mahina)\\b", t) { return Period(start: add(.month, -1, first), end: first, label: "last month") }
    if has("\\b(?:this|is)\\s+(?:month|mahine|mahina)\\b", t) { return Period(start: first, end: tomorrow, label: "this month") }
    let jan = cal.date(from: cal.dateComponents([.year], from: today)) ?? today
    if has("\\b(?:last|previous|pichle)\\s+(?:year|saal)\\b", t) { return Period(start: add(.year, -1, jan), end: jan, label: "last year") }
    if has("\\b(?:this|is)\\s+(?:year|saal)\\b", t) { return Period(start: jan, end: tomorrow, label: "this year") }
    if has("\\b(?:all time|ever|overall|in total|so far|kabhi)\\b", t) { return Period(start: .distantPast, end: tomorrow, label: "so far") }
    for (i, name) in months.enumerated() where has("\\b(?:\(name)|\(name.prefix(3)))\\b", t) {
      if name == "may" && !has("\\b(?:in|during|for)\\s+may\\b", t) { continue }
      var start = cal.date(from: DateComponents(year: cal.component(.year, from: today), month: i + 1, day: 1)) ?? today
      if start > today { start = add(.year, -1, start) }
      return Period(start: start, end: add(.month, 1, start), label: "in \(name.capitalized)")
    }
    return nil
  }

  private static func kind(_ t: String) -> Kind {
    if has("\\b(owes?|owed|owing|lent|borrowed|udhaar|udhar|dena|lena|baaki)\\b", t) { return .owed }
    if has("\\b(at this rate|on track|on pace|will i (?:stay|be|go|end|spend|cross)|going to (?:spend|go over|cross)|by (?:the )?(?:month|week)[- ]?end|end of (?:the )?(?:month|week)|projected?|forecast|stay within|within (?:my )?budget|month end tak|mahine ke end|hafte ke end|kitna hoga|kitna ho jayega|cross (?:my |the )?budget)\\b", t) { return .pace }
    if has("\\bbudgets?\\b", t) { return .budget }
    if has("\\b(balance|bank me|account me|kitne paise|how much (?:money )?(?:do i have|have i got|is (?:there )?in|is left in))\\b", t) { return .balance }
    if has("\\b(biggest|largest|most expensive|highest|sabse bada|sabse zyada)\\b", t) { return .biggest }
    if has("\\b(how many times|how often|kitni baar|kitne baar|number of times)\\b", t) { return .count }
    if has("\\b(earn|earned|earning|income|received|receive|got paid|salary|kamaya|kamai|mila|aaya)\\b", t) { return .earned }
    if has("\\b(spend|spent|spending|expense|expenses|kharch|kharcha|kharche|cost|paid|pay|lagaya|lage|gaye)\\b", t) { return .spent }
    return .unknown
  }

  private static func words(_ name: String) -> [String] {
    Rx("[&/,+]| and ").split(name.lowercased()).map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.count >= 3 }
  }

  private static func category(_ t: String, _ d: DataSet, income: Bool) -> String? {
    let ofKind = d.categories.filter { $0.archivedAt == nil && $0.kind == (income ? .income : .expense) }
    if let c = ofKind.first(where: { has("\\b\(esc($0.name.lowercased()))\\b", t) }) { return c.id }
    if let c = ofKind.first(where: { c in words(c.name).contains { has("\\b\(esc($0))s?\\b", t) } }) { return c.id }
    guard let spoken = CaptureDrafts.spokenCategory(t) else { return nil }
    return ofKind.first { $0.name.lowercased() == spoken.lowercased() }?.id
  }

  private static func payee(_ t: String, _ d: DataSet, categoryId: String?) -> String? {
    let catNames = Set(d.categories.map { $0.name.lowercased() })
    var seen = Set<String>()
    let names = d.txns.compactMap { $0.payee?.trimmingCharacters(in: .whitespaces) }
      .filter { $0.count >= 3 && !catNames.contains($0.lowercased()) && seen.insert($0.lowercased()).inserted }
    guard let best = names.filter({ has("\\b\(esc($0.lowercased()))\\b", t) }).max(by: { $0.count < $1.count }) else { return nil }
    if let cid = categoryId, let cname = d.categories.first(where: { $0.id == cid })?.name, has("\\b\(esc(best.lowercased()))\\b", cname.lowercased()) { return nil }
    return best
  }

  private static let generic: Set<String> = ["bank", "card", "credit", "debit", "account", "savings", "saving", "current", "salary", "cash", "wallet", "my"]

  private static func account(_ t: String, _ d: DataSet) -> String? {
    for a in d.accounts where a.archivedAt == nil && a.id != LoanMoney.accountId {
      var names: [String] = [a.name.lowercased()]
      if let i = a.institution { names.append(i.lowercased()) }
      var words: [String] = []
      for n in names {
        words.append(n)
        for w in n.split(separator: " ") { words.append(String(w)) }
      }
      for w in words where w.count >= 3 && !generic.contains(w) {
        if has("\\b" + esc(w) + "\\b", t) { return a.id }
      }
    }
    return nil
  }

  private static func friend(_ t: String, _ d: DataSet) -> String? {
    d.friends.filter { $0.name.count >= 2 }.first { f in
      has("\\b\(esc(f.name.lowercased()))\\b", t) || has("\\b\(esc(String(f.name.lowercased().split(separator: " ").first ?? "")))\\b", t)
    }?.id
  }

  static func parse(_ question: String, _ d: DataSet, now: Date = .now) -> Query {
    let t = Rx("[?!.,]").replace(question.lowercased(), with: " ")
    var k = kind(t)
    let skip: Set<Kind> = [.owed, .balance, .budget]
    let cat = skip.contains(k) ? nil : category(t, d, income: k == .earned)
    let pay = skip.contains(k) ? nil : payee(t, d, categoryId: cat)
    if k == .unknown && (cat != nil || pay != nil) { k = .spent }
    let today = startOfDay(now)
    let first = cal.date(from: cal.dateComponents([.year, .month], from: today)) ?? today
    let p = period(t, now: now) ?? Period(start: first, end: add(.day, 1, today), label: "this month")
    return Query(kind: k, period: p, categoryId: cat, payee: pay, accountId: k == .owed ? nil : account(t, d), friendId: k == .owed ? friend(t, d) : nil)
  }

  private static func date(_ d: Date) -> String { d.formatted(.dateTime.day().month(.abbreviated)) }
  private static func plural(_ n: Int, _ one: String, _ many: String? = nil) -> String { n == 1 ? "1 \(one)" : "\(n) \(many ?? one + "s")" }

  /// Works the answer out from the data: amounts are always exact.
  static func answer(_ q: Query, _ d: DataSet, now: Date = .now) -> Answer {
    let cats = Dictionary(d.categories.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    let live = d.txns.filter { $0.deletedAt == nil }
    func inCat(_ t: Txn) -> Bool { q.categoryId == nil || t.categoryId == q.categoryId || t.categoryId.flatMap { cats[$0]?.parentId } == q.categoryId }
    func matches(_ t: Txn) -> Bool {
      t.occurredAt >= q.period.start && t.occurredAt < q.period.end && inCat(t) &&
        (q.payee == nil || t.payee?.lowercased() == q.payee?.lowercased()) && (q.accountId == nil || t.accountId == q.accountId)
    }
    let what = [q.categoryId.flatMap { cats[$0]?.name }.map { "on \($0)" }, q.payee.map { "at \($0)" },
                q.accountId.flatMap { id in d.accounts.first { $0.id == id }?.name }.map { "from \($0)" }].compactMap { $0 }.joined(separator: " ")
    let whatSp = what.isEmpty ? "" : " \(what)"
    switch q.kind {
    case .spent:
      let hits = live.filter { $0.type == .expense && matches($0) }.sorted { $0.occurredAt > $1.occurredAt }
      let sum = hits.reduce(0) { $0 + $1.effectiveAmount }
      if hits.isEmpty { return Answer(text: "Nothing spent\(whatSp) \(q.period.label).", amount: 0) }
      return Answer(text: "You spent \(Money.format(sum))\(whatSp) \(q.period.label), across \(plural(hits.count, "entry", "entries")).", amount: sum, txnIds: hits.map(\.id))
    case .earned:
      let hits = live.filter { $0.type == .income && matches($0) }.sorted { $0.occurredAt > $1.occurredAt }
      let sum = hits.reduce(0) { $0 + $1.amount }
      let from = [q.categoryId.flatMap { cats[$0]?.name }.map { "from \($0)" }, q.payee.map { "from \($0)" }].compactMap { $0 }.joined(separator: " ")
      let fromSp = from.isEmpty ? "" : " \(from)"
      if hits.isEmpty { return Answer(text: "No income\(fromSp) \(q.period.label).", amount: 0) }
      return Answer(text: "You received \(Money.format(sum))\(fromSp) \(q.period.label).", amount: sum, txnIds: hits.map(\.id))
    case .biggest:
      guard let top = live.filter({ $0.type == .expense && matches($0) }).max(by: { $0.effectiveAmount < $1.effectiveAmount }) else {
        return Answer(text: "No expenses\(whatSp) \(q.period.label).")
      }
      let name = top.payee ?? top.categoryId.flatMap { cats[$0]?.name } ?? "an expense"
      return Answer(text: "Your biggest expense\(whatSp) \(q.period.label) was \(Money.format(top.effectiveAmount)) for \(name) on \(date(top.occurredAt)).",
                    amount: top.effectiveAmount, txnIds: [top.id])
    case .count:
      let hits = live.filter { $0.type == .expense && matches($0) }.sorted { $0.occurredAt > $1.occurredAt }
      let sum = hits.reduce(0) { $0 + $1.effectiveAmount }
      let lead = plural(hits.count, "time")
      return Answer(text: "\(lead.prefix(1).uppercased() + lead.dropFirst())\(whatSp) \(q.period.label)\(hits.isEmpty ? "" : ", \(Money.format(sum)) in all").",
                    amount: sum, txnIds: hits.map(\.id))
    case .budget:
      guard !d.budgets.isEmpty else { return Answer(text: "You haven't set any budgets yet.") }
      let today = startOfDay(now)
      let first = cal.date(from: cal.dateComponents([.year, .month], from: today)) ?? today
      let mon = monday(today)
      let ps = Budgets.progress(d.budgets, txns: live, categories: cats, month: DateInterval(start: first, end: add(.month, 1, first)),
                                week: DateInterval(start: mon, end: add(.day, 7, mon)))
      let over = ps.filter(\.over)
      func name(_ p: Budgets.Progress) -> String { (p.budget.categoryId.flatMap { cats[$0]?.name } ?? "Overall") + (p.budget.period == "weekly" ? " (week)" : "") }
      let lines = ps.sorted { $0.ratio > $1.ratio }.map { p in
        p.over ? "\(name(p)): \(Money.format(-p.left)) over \(Money.format(p.limit))" : "\(name(p)): \(Money.format(p.left)) left of \(Money.format(p.limit))"
      }.joined(separator: "\n")
      return Answer(text: (over.isEmpty ? "You're within all your budgets." : "You're over on \(plural(over.count, "budget")).") + "\n" + lines)
    case .pace:
      let today = startOfDay(now)
      let first = cal.date(from: cal.dateComponents([.year, .month], from: today)) ?? today
      let mon = monday(today)
      let month = DateInterval(start: first, end: add(.month, 1, first))
      let week = DateInterval(start: mon, end: add(.day, 7, mon))
      let weekly = q.period.label.contains("week")
      let range = weekly ? week : month
      let ps = Budgets.progress(d.budgets, txns: live, categories: cats, month: month, week: week)
      let period = weekly ? "weekly" : "monthly"
      let firstEntry = live.map(\.occurredAt).min()
      func pace(_ categoryId: String?, _ limit: Int?, _ w: Bool, _ r: DateInterval) -> Pace.Result {
        Pace.project(live, inCategory: Pace.counts(categoryId: categoryId, cats), rules: d.rules, period: r, history: Pace.history(r, weekly: w),
                     now: now, limit: limit, weekly: w, firstEntry: firstEntry)
      }
      if let cid = q.categoryId {
        let b = ps.first { $0.budget.categoryId == cid && $0.budget.period == period } ?? ps.first { $0.budget.categoryId == cid }
        let w = b?.budget.period == "weekly" || (b == nil && weekly)
        let res = pace(cid, b?.limit, w, b == nil ? range : (w ? week : month))
        return Answer(text: Pace.sentence(cats[cid]?.name ?? "This category", res), amount: res.projected)
      }
      let overall = ps.first { $0.budget.categoryId == nil && $0.budget.period == period } ?? ps.first { $0.budget.categoryId == nil }
      let w = overall?.budget.period == "weekly" || (overall == nil && weekly)
      let res = pace(nil, overall?.limit, w, overall == nil ? range : (w ? week : month))
      // Plus any category budget that's heading over at this rate.
      let warnings: [String] = ps.filter { $0.budget.categoryId != nil }.compactMap { p in
        let pw = p.budget.period == "weekly"
        let r = pace(p.budget.categoryId, p.limit, pw, pw ? week : month)
        guard r.status == .headingOver || r.status == .over else { return nil }
        return Pace.sentence(p.budget.categoryId.flatMap { cats[$0]?.name } ?? "A category", r)
      }
      return Answer(text: ([Pace.sentence(overall != nil ? "Your spending" : "everything", res)] + warnings).joined(separator: "\n"), amount: res.projected)
    case .owed:
      let bal = Splits.balances(d.entries.filter { q.friendId == nil || $0.friendId == q.friendId })
      let open = d.loans.filter { $0.closedAt == nil && (q.friendId == nil || $0.friendId == q.friendId) }
      let lentLeft = open.filter(\.lent).reduce(0) { $0 + LoanMath.outstanding($1, d.loanPayments) }
      let borrowedLeft = open.filter { !$0.lent }.reduce(0) { $0 + LoanMath.outstanding($1, d.loanPayments) }
      let owedToYou = bal.values.filter { $0 > 0 }.reduce(0, +) + lentLeft
      let youOwe = -bal.values.filter { $0 < 0 }.reduce(0, +) + borrowedLeft
      if let who = q.friendId.flatMap({ id in d.friends.first { $0.id == id }?.name }) {
        if owedToYou == 0 && youOwe == 0 { return Answer(text: "You and \(who) are settled up.", amount: 0) }
        let text = [owedToYou > 0 ? "\(who) owes you \(Money.format(owedToYou))." : nil, youOwe > 0 ? "You owe \(who) \(Money.format(youOwe))." : nil]
          .compactMap { $0 }.joined(separator: " ")
        return Answer(text: text, amount: owedToYou - youOwe)
      }
      if owedToYou == 0 && youOwe == 0 { return Answer(text: "Nobody owes you anything, and you don't owe anyone.", amount: 0) }
      let names = Dictionary(d.friends.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
      let top = bal.filter { $0.value != 0 }.sorted { abs($0.value) > abs($1.value) }.prefix(3).map { id, v in
        v > 0 ? "\(names[id] ?? "Someone") owes you \(Money.format(v))" : "You owe \(names[id] ?? "someone") \(Money.format(-v))"
      }.joined(separator: "\n")
      return Answer(text: "People owe you \(Money.format(owedToYou)); you owe \(Money.format(youOwe))." + (top.isEmpty ? "" : "\n\(top)"), amount: owedToYou - youOwe)
    case .balance:
      let b = Ledger.balances(accounts: d.accounts, txns: live)
      if let acc = q.accountId.flatMap({ id in d.accounts.first { $0.id == id } }) {
        let v = b[acc.id] ?? 0
        return Answer(text: "\(acc.name): \(Money.format(abs(v)))\(v < 0 ? " due" : "").", amount: v)
      }
      let shown = d.accounts.filter { $0.archivedAt == nil && !$0.excludeFromTotals && $0.id != LoanMoney.accountId }
      let total = shown.reduce(0) { $0 + (b[$1.id] ?? 0) }
      return Answer(text: "You have \(Money.format(abs(total)))\(total < 0 ? " due" : "") across \(plural(shown.count, "account")).", amount: total)
    case .unknown:
      return Answer(text: "I can answer things like: how much you spent (on a category, at a place, from an account) in a period, your biggest expense, how often you paid someone, your budgets, who owes you, and your balances.")
    }
  }

  static func ask(_ question: String, _ d: DataSet, now: Date = .now) -> Answer { answer(parse(question, d, now: now), d, now: now) }
}
