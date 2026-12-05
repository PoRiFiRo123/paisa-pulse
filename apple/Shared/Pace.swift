import Foundation

/// Budget pace: where a category (or all spending) will land by the end of the month or week at the current rate.
/// Projected = spent so far + recurring bills still due + the rest of the period's everyday spending, which is how
/// much went out in the same part of the last 3 periods blended with this period's daily rate (the further into the
/// period, the more this period counts). Bills from recurring rules are counted once, never multiplied, and a category
/// that usually has only one or two payments a period (rent, school fees) follows its history, so paying rent on the
/// 1st doesn't project 30× rent. Same as Android Pace.kt.
enum Pace {
  enum Status { case tooEarly, onTrack, tight, headingOver, over }

  struct Result: Equatable {
    let spent: Int
    let projected: Int
    let upcoming: Int
    let limit: Int?
    /// What you can spend per day for the rest of the period and still stay within the limit.
    let perDay: Int?
    let daysLeft: Int
    let status: Status
    let weekly: Bool

    /// By how much the projection passes the limit (0 when it doesn't).
    var overBy: Int { limit.map { max(0, projected - $0) } ?? 0 }
    /// Where the projection sits on the budget bar (can be past 1).
    var marker: Double? {
      guard let limit, limit > 0, status != .tooEarly else { return nil }
      return Double(projected) / Double(limit)
    }
  }

  private static let day: TimeInterval = 86_400
  private static func rupees(_ v: Double) -> Int { Int((v / 100).rounded()) * 100 }

  /// The last `n` periods before `r`: months for monthly budgets, weeks for weekly ones.
  static func history(_ r: DateInterval, weekly: Bool, n: Int = 3, calendar: Calendar = .current) -> [DateInterval] {
    (1...n).map { k in
      if weekly { return DateInterval(start: r.start.addingTimeInterval(-7 * day * Double(k)), end: r.end.addingTimeInterval(-7 * day * Double(k))) }
      let s = calendar.date(byAdding: .month, value: -k, to: r.start)!
      let e = calendar.date(byAdding: .month, value: -k, to: r.end)!
      return DateInterval(start: s, end: e)
    }
  }

  /// Expenses that count for a budget: its category and subcategories, or everything for an overall budget.
  static func counts(categoryId: String?, _ categories: [String: Category]) -> (String?) -> Bool {
    guard let cid = categoryId else { return { _ in true } }
    return { $0 == cid || Ledger.topLevel($0, categories) == cid }
  }

  /// `txns`: budget transactions (already through TripMath.budgetTxns). `inCategory` picks the expenses that count.
  /// `firstEntry`: the earliest transaction in the app (periods before it are ignored).
  static func project(_ txns: [Txn], inCategory: (String?) -> Bool, rules: [RecurringRule], period: DateInterval, history: [DateInterval],
                      now: Date, limit: Int?, weekly: Bool = false, firstEntry: Date? = nil) -> Result {
    let live = txns.filter { $0.deletedAt == nil && $0.type == .expense && inCategory($0.categoryId) }
    let spent = live.reduce(0) { period.contains($1.occurredAt) && $1.occurredAt < period.end ? $0 + $1.effectiveAmount : $0 }
    let len = period.duration
    let at = min(max(now, period.start), period.end)
    let f = len > 0 ? at.timeIntervalSince(period.start) / len : 1
    let daysLeftExact = period.end.timeIntervalSince(at) / day
    let daysLeft = max(0, Int((daysLeftExact - 1e-9).rounded(.up)))
    let elapsedDays = at.timeIntervalSince(period.start) / day

    // Bills from recurring rules still due before the period ends: counted once.
    var upcoming = 0
    for r in rules where r.pausedAt == nil && r.type == .expense && inCategory(r.categoryId) {
      var t = r.nextAt
      var guardCount = 0
      while t < period.end && guardCount < 40 {
        if let end = r.endAt, t > end { break }
        if t >= at { upcoming += r.amount }
        t = Recurrence.next(after: t, rule: r)
        guardCount += 1
      }
    }

    // Everyday spending (not from a recurring rule).
    let everyday = live.filter { $0.recurringId == nil }
    let sinceStart = Double(everyday.reduce(0) { $1.occurredAt >= period.start && $1.occurredAt < at ? $0 + $1.effectiveAmount : $0 })
    let first = firstEntry ?? txns.map(\.occurredAt).min()
    let past = history.filter { h in first.map { h.start >= $0.addingTimeInterval(-day) } ?? false }
    let histRemaining: [Double] = past.map { h in
      let cut = h.start.addingTimeInterval(h.duration * f)
      return Double(everyday.reduce(0) { $1.occurredAt >= cut && $1.occurredAt < h.end ? $0 + $1.effectiveAmount : $0 })
    }
    let histCount: [Double] = past.map { h in Double(everyday.filter { $0.occurredAt >= h.start && $0.occurredAt < h.end }.count) }

    var remaining = 0.0
    var tooEarly = false
    if past.isEmpty {
      // No history yet: straight line once a little of the period has gone.
      if f < 0.1 || elapsedDays < 0.5 { tooEarly = true } else { remaining = sinceStart / elapsedDays * daysLeftExact }
    } else {
      let hist = histRemaining.reduce(0, +) / Double(histRemaining.count)
      let lumpy = histCount.reduce(0, +) / Double(histCount.count) < 3
      let rate = elapsedDays >= 1 ? sinceStart / elapsedDays * daysLeftExact : hist
      remaining = lumpy ? hist : (1 - f) * hist + f * rate
    }
    let projected = rupees(Double(spent + upcoming) + remaining)
    let perDay = limit.map { rupees(max(0, Double($0 - spent - upcoming) / Double(max(1, daysLeft)))) }
    let status: Status
    if let limit, spent > limit { status = .over }
    else if tooEarly { status = .tooEarly }
    else if let limit {
      status = projected > limit ? .headingOver : Double(projected) > Double(limit) * 0.9 ? .tight : .onTrack
    } else { status = .onTrack }
    return Result(spent: spent, projected: max(projected, spent), upcoming: upcoming, limit: limit, perDay: perDay, daysLeft: daysLeft,
                  status: status, weekly: weekly)
  }

  /// Pace for each budget, by budget id.
  static func forBudgets(_ progress: [Budgets.Progress], txns: [Txn], rules: [RecurringRule], categories: [String: Category],
                         month: DateInterval, week: DateInterval, now: Date = .now) -> [String: Result] {
    let first = txns.map(\.occurredAt).min()
    var out: [String: Result] = [:]
    for p in progress {
      let weekly = p.budget.period == "weekly"
      let r = weekly ? week : month
      out[p.budget.id] = project(txns, inCategory: counts(categoryId: p.budget.categoryId, categories), rules: rules, period: r,
                                 history: history(r, weekly: weekly), now: now, limit: p.limit, weekly: weekly, firstEntry: first)
    }
    return out
  }

  private static func end(_ weekly: Bool) -> String { weekly ? "by the week's end" : "by month end" }

  /// The line under a budget bar.
  static func line(_ r: Result) -> String {
    let limit = r.limit ?? 0
    switch r.status {
    case .tooEarly: return "Too early to tell where this \(r.weekly ? "week" : "month") will land"
    case .over: return "Over by \(Money.format(r.spent - limit)) · at this rate \(Money.format(r.projected)) \(end(r.weekly))"
    case .headingOver: return "At this rate \(Money.format(r.projected)) \(end(r.weekly)), \(Money.format(r.overBy)) over"
    case .tight: return "At this rate \(Money.format(r.projected)) of \(Money.format(limit)) · up to \(Money.format(r.perDay ?? 0))/day"
    case .onTrack:
      return r.limit == nil ? "At this rate \(Money.format(r.projected)) \(end(r.weekly))"
        : "On track for \(Money.format(r.projected)) · up to \(Money.format(r.perDay ?? 0))/day"
    }
  }

  /// Home's spending card, with or without a budget: "At this rate ≈₹42,000 by month end · ₹38,500 last month".
  static func total(_ r: Result, lastPeriod: Int?) -> String? {
    guard r.status != .tooEarly else { return nil }
    let last = lastPeriod.flatMap { $0 > 0 ? " · \(Money.format($0)) last \(r.weekly ? "week" : "month")" : nil } ?? ""
    return "At this rate ≈\(Money.format(r.projected)) \(end(r.weekly))" + last
  }

  /// A few words for the home-screen widget.
  static func short(_ r: Result, hidden: Bool = false) -> String? {
    switch r.status {
    case .tooEarly: return nil
    case .over: return hidden ? "Over budget" : "Over by \(Money.compact(r.spent - (r.limit ?? 0)))"
    case .headingOver: return hidden ? "Heading over" : "Heading \(Money.compact(r.overBy)) over"
    case .tight: return hidden ? "Tight" : "Tight · \(Money.compact(r.perDay ?? 0))/day"
    case .onTrack:
      if r.limit == nil { return hidden ? nil : "≈\(Money.compact(r.projected)) by month end" }
      return hidden ? "On track" : "On track · \(Money.compact(r.perDay ?? 0))/day"
    }
  }

  /// A short badge: On track / Tight / Heading over / Over.
  static func badge(_ r: Result) -> String? {
    switch r.status {
    case .tooEarly: return nil
    case .onTrack: return "On track"
    case .tight: return "Tight"
    case .headingOver: return "Heading over"
    case .over: return "Over"
    }
  }

  /// One spoken/written sentence for Ask, Siri and notifications.
  static func sentence(_ name: String, _ r: Result) -> String {
    let p = r.weekly ? "this week" : "this month"
    let limit = r.limit ?? 0
    switch r.status {
    case .tooEarly: return "It's too early to tell where \(name) will land \(p). So far \(Money.format(r.spent))."
    case .over:
      return "\(name) is already \(Money.format(r.spent - limit)) over its \(Money.format(limit)) budget \(p). At this rate it ends at \(Money.format(r.projected))."
    case .headingOver:
      return "At this rate \(name) ends \(p) at \(Money.format(r.projected)), \(Money.format(r.overBy)) over its \(Money.format(limit)) budget. Keep it to \(Money.format(r.perDay ?? 0)) a day to stay within."
    case .tight:
      return "At this rate \(name) ends \(p) at \(Money.format(r.projected)), just within \(Money.format(limit)). Up to \(Money.format(r.perDay ?? 0)) a day keeps it there."
    case .onTrack:
      if r.limit == nil { return "At this rate you'll spend \(Money.format(r.projected)) on \(name) \(p) (\(Money.format(r.spent)) so far)." }
      return "\(name) is on track: about \(Money.format(r.projected)) of \(Money.format(limit)) \(p). You can spend up to \(Money.format(r.perDay ?? 0)) a day."
    }
  }
}
