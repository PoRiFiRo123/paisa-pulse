import Foundation
import SwiftData

/// Split v2 maths: who paid, equal / amounts / shares, with or without you. Same as Android SplitMath.
enum SplitMode: String, CaseIterable, Identifiable {
  case equal, amount, shares
  var id: String { rawValue }
  var label: String { switch self { case .equal: "Equally"; case .amount: "Amounts"; case .shares: "Shares" } }
}

struct SplitSetup: Equatable {
  /// Friend ids (you are "me").
  var people: [String] = []
  var includeMe = true
  /// nil = you paid; else the friend who paid.
  var payer: String?
  var mode: SplitMode = .equal
  /// Paise (amounts) or weights (shares), keyed by "me" or a friend id.
  var values: [String: Int] = [:]
  var groupId: String?
  var isEmpty: Bool { people.isEmpty }
}

struct SplitResult: Equatable {
  var myShare: Int
  var shares: [String: Int]
  /// Split entries: + they owe you, − you owe them.
  var entries: [String: Int]
  /// For amounts: how far the amounts are from the total (0 = balanced).
  var unassigned: Int
  var valid: Bool { unassigned == 0 }
}

enum SplitMath {
  static func compute(total: Int, _ s: SplitSetup) -> SplitResult {
    let keys = (s.includeMe ? ["me"] : []) + s.people
    var shares: [String: Int] = [:]
    var unassigned = 0
    guard !keys.isEmpty, total > 0 else { return SplitResult(myShare: total, shares: [:], entries: [:], unassigned: 0) }
    switch s.mode {
    case .equal:
      let each = total / keys.count
      keys.forEach { shares[$0] = each }
      shares[keys[0], default: 0] += total - each * keys.count
    case .amount:
      keys.forEach { shares[$0] = max(0, s.values[$0] ?? 0) }
      unassigned = total - shares.values.reduce(0, +)
    case .shares:
      let weights = keys.map { max(0, s.values[$0] ?? 1) }
      let sum = max(1, weights.reduce(0, +))
      for (k, w) in zip(keys, weights) { shares[k] = total * w / sum }
      shares[keys[0], default: 0] += total - shares.values.reduce(0, +)
    }
    let mine = s.includeMe ? shares["me"] ?? 0 : 0
    var entries: [String: Int] = [:]
    if let payer = s.payer {
      if mine > 0 { entries[payer] = -mine }
    } else {
      for f in s.people where (shares[f] ?? 0) > 0 { entries[f] = shares[f] }
    }
    return SplitResult(myShare: mine, shares: shares, entries: entries, unassigned: unassigned)
  }

  /// A UPI payment link (any UPI app pays it; also what the QR code holds).
  static func upiURL(to upiId: String, name: String, amount: Int, note: String?) -> URL? {
    var c = URLComponents()
    c.scheme = "upi"; c.host = "pay"
    c.queryItems = [URLQueryItem(name: "pa", value: upiId), URLQueryItem(name: "pn", value: name),
                    URLQueryItem(name: "am", value: String(format: "%.2f", Double(amount) / 100)), URLQueryItem(name: "cu", value: "INR")]
      + (note.map { [URLQueryItem(name: "tn", value: String($0.prefix(50)))] } ?? [])
    return c.url
  }

  /// The static pay page (GitHub Pages): the details travel only in the link's #fragment, never to a server.
  /// No amount: the payer types it.
  static func payPageURL(to upiId: String, name: String, amount: Int?, note: String?) -> URL? {
    var c = URLComponents()
    c.queryItems = [URLQueryItem(name: "pa", value: upiId), URLQueryItem(name: "pn", value: name)]
      + (amount.map { [URLQueryItem(name: "am", value: String(format: "%.2f", Double($0) / 100))] } ?? [])
      + (note.map { [URLQueryItem(name: "tn", value: String($0.prefix(50)))] } ?? [])
    return URL(string: "https://porifiro123.github.io/paisa-pulse/pay/#" + (c.percentEncodedQuery ?? ""))
  }

  /// The request text. The UPI ID is in the message itself: many UPI apps decline payment links between people
  /// (only "pay to UPI ID" and QR codes work), so the link is for the QR and details. Same as Android.
  static func requestMessage(friend: String, amount: Int, note: String?, upiId: String, myName: String) -> String {
    let what = note.map { " for \($0)" } ?? ""
    let link = payPageURL(to: upiId, name: myName, amount: amount, note: note)?.absoluteString ?? ""
    return "Hi \(friend), your share\(what) is \(Money.format(amount)).\nPay me on UPI: \(upiId)\nQR code and details: \(link)"
  }

  /// One message for everyone in a split; the link has no amount since each person pays their own.
  static func groupRequestMessage(people: [(name: String, amount: Int)], note: String?, upiId: String, myName: String) -> String {
    let lines = people.map { "\($0.name): \(Money.format($0.amount))" }.joined(separator: "\n")
    let total = people.reduce(0) { $0 + $1.amount }
    let link = payPageURL(to: upiId, name: myName, amount: nil, note: note)?.absoluteString ?? ""
    return "Split\(note.map { " for \($0)" } ?? ""):\n\(lines)\nTotal \(Money.format(total)).\nPay me on UPI: \(upiId)\nQR code and details: \(link)"
  }
}

/// Settling up, same as Android SplitSettle (Stage3.kt), with the same tests. `open` says which split amounts are
/// still owed once settle-ups count: a settle-up pays off the oldest amounts first, and one made inside a group pays
/// that group's amounts first.
enum SplitSettle {
  /// Open amount per entry id, with the entry's sign (0 = paid off).
  static func open(_ entries: [SplitEntry]) -> [String: Int] {
    var out: [String: Int] = [:]
    for mine in Dictionary(grouping: entries, by: \.friendId).values {
      let sorted = mine.sorted { a, b in
        if a.occurredAt != b.occurredAt { return a.occurredAt < b.occurredAt }
        if a.createdAt != b.createdAt { return a.createdAt < b.createdAt }
        return a.id < b.id
      }
      var left: [String: Int] = [:]
      var groups: [String] = []
      for e in sorted { if let g = e.groupId, !groups.contains(g) { groups.append(g) } }
      for g in groups { fifo(sorted.filter { $0.groupId == g }.map { ($0.id, $0.amount) }, &left) }
      // Then everything still open, groups included, in time order.
      let rest = sorted.map { ($0.id, $0.groupId == nil ? $0.amount : left[$0.id] ?? 0) }.filter { $0.1 != 0 }
      fifo(rest, &left)
      for e in sorted { out[e.id] = left[e.id] ?? 0 }
    }
    return out
  }

  /// Each amount pays off the oldest open amounts of the other sign; what's left of it stays open.
  private static func fifo(_ items: [(String, Int)], _ left: inout [String: Int]) {
    var queue: [(id: String, left: Int)] = []
    for (id, amount) in items {
      var r = amount
      while r != 0, let q = queue.first, (q.left > 0) != (r > 0) {
        if abs(q.left) <= abs(r) {
          r += q.left; left[q.id] = 0; queue.removeFirst()
        } else {
          queue[0].left += r; left[q.id] = queue[0].left; r = 0
        }
      }
      left[id] = r
      if r != 0 { queue.append((id, r)) }
    }
  }

  /// What the transaction detail says about one person's part of a split, and whether it's settled.
  static func status(amount: Int, left: Int) -> (text: String, settled: Bool) {
    if amount >= 0 {
      if left <= 0 { return ("paid you back", true) }
      return (left < amount ? "owes \(Money.format(left)) of \(Money.format(amount))" : "owes \(Money.format(amount))", false)
    }
    if left >= 0 { return ("you paid them back", true) }
    return (left > amount ? "you owe \(Money.format(-left)) of \(Money.format(-amount))" : "paid, you owe \(Money.format(-amount))", false)
  }
}

/// Settling up moves real money, same as Android SplitMoney. A friend paying you back arrives in an account as a
/// transfer from a hidden, archived "Splits" account: your spending already counts only your share, so it isn't
/// income. Paying a friend back is an expense (your share of what they paid). The money is linked to its split entry
/// by `externalId = "settle:<entry id>"`, so removing the settle-up removes the money too.
enum SplitMoney {
  static let accountId = "splits"
  static func link(_ entryId: String) -> String { "settle:\(entryId)" }
  static func entryId(_ t: Txn) -> String? {
    guard t.source == "settle", let x = t.externalId, x.hasPrefix("settle:") else { return nil }
    return String(x.dropFirst("settle:".count))
  }
  static func payee(_ name: String, theyPaid: Bool) -> String { theyPaid ? "\(name) paid back" : "Paid back \(name)" }

  /// Unless you pick another: the first of `preferred` that's open and not a credit card (UPI money lands in a
  /// bank), else the first such account.
  static func defaultAccount(_ accounts: [Account], preferred: [String?]) -> String? {
    let open = accounts.filter { $0.archivedAt == nil && !$0.isHidden }.sorted { $0.sortOrder < $1.sortOrder }
    let usable = open.filter { $0.type != .card }
    if let p = preferred.compactMap({ $0 }).first(where: { p in usable.contains { $0.id == p } }) { return p }
    return (usable.first ?? open.first)?.id
  }

  /// The amount field's text: 1394 or 1394.50.
  static func amountText(_ p: Int) -> String { p % 100 == 0 ? "\(p / 100)" : String(format: "%d.%02d", p / 100, p % 100) }

  /// Under the account picker.
  static func footer(theyPay: Bool, youPay: Bool, recording: Bool) -> String {
    if !recording { return "Only the split balance changes. Pick this if the money is already in Activity." }
    if theyPay && youPay { return "What friends paid you goes into this account; what you paid comes out of it as spending (your share)." }
    if theyPay { return "Recorded as money back into this account. It isn't income: your spending already counts only your share." }
    return "Recorded as spending from this account: your share of what they paid."
  }

  @MainActor static func ensureAccount(_ context: ModelContext) {
    let id = accountId
    let found = (try? context.fetch(FetchDescriptor<Account>(predicate: #Predicate { $0.id == id }))) ?? []
    if found.isEmpty {
      context.insert(Account(id: id, name: "Splits", type: .cash, color: "#5E5CE6", icon: "person.2.fill", excludeFromTotals: true, archivedAt: .now))
    }
  }

  /// The money for a settle-up of `amount` (> 0 they paid you, < 0 you paid them).
  static func money(entryId: String, name: String, amount: Int, accountId: String, at: Date, note: String = "Settled up") -> Txn {
    if amount > 0 {
      return Txn(type: .transfer, amount: amount, accountId: Self.accountId, toAccountId: accountId, payee: payee(name, theyPaid: true),
                 note: note, occurredAt: at, source: "settle", externalId: link(entryId))
    }
    return Txn(type: .expense, amount: -amount, accountId: accountId, payee: payee(name, theyPaid: false), note: note,
               occurredAt: at, source: "settle", externalId: link(entryId))
  }

  /// Settles `amount` with a friend (> 0 they paid you, < 0 you paid them): the split entry that clears it and, with
  /// an account, the money. Returns both so Undo can take them away.
  @MainActor @discardableResult
  static func settle(friendId: String, name: String, amount: Int, groupId: String?, accountId: String?, at: Date = .now,
                     note: String = "Settled up", context: ModelContext) -> (entry: SplitEntry, txn: Txn?) {
    let e = SplitEntry(friendId: friendId, amount: -amount, note: note, groupId: groupId, occurredAt: at)
    context.insert(e)
    var t: Txn?
    if let accountId { t = record(entryId: e.id, name: name, amount: amount, accountId: accountId, at: at, note: note, context: context) }
    return (e, t)
  }

  /// Only the money, for a settle-up already in the balance (one a friend sent from Paisa Pulse).
  @MainActor @discardableResult
  static func record(entryId: String, name: String, amount: Int, accountId: String, at: Date = .now, note: String = "Settled up",
                     context: ModelContext) -> Txn {
    if amount > 0 { ensureAccount(context) }
    let t = money(entryId: entryId, name: name, amount: amount, accountId: accountId, at: at, note: note)
    context.insert(t)
    return t
  }

  /// Deletes a settle-up from a person's history, and the money recorded with it (soft delete, like any transaction).
  @MainActor static func remove(_ entry: SplitEntry, context: ModelContext) {
    let ext = link(entry.id), settle = "settle"
    let txns = (try? context.fetch(FetchDescriptor<Txn>(predicate: #Predicate { $0.source == settle }))) ?? []
    for t in txns where t.externalId == ext && t.deletedAt == nil { t.deletedAt = .now; t.updatedAt = .now }
    context.delete(entry)
  }
}

/// Accounts the app keeps for itself (archived, hidden from lists and pickers): Lent & Borrowed and split settle-ups.
enum HiddenAccounts { static let ids: Set<String> = [LoanMoney.accountId, SplitMoney.accountId] }
extension Account { var isHidden: Bool { HiddenAccounts.ids.contains(id) } }

/// Data clean-up: transactions older than the kept period are removed and folded into opening balances.
enum Cleanup {
  static let options: [(key: String, label: String, months: Int)] = [
    ("off", "Off", 0), ("monthly", "Keep 1 month", 1), ("quarterly", "Keep 3 months", 3),
    ("halfyearly", "Keep 6 months", 6), ("yearly", "Keep 1 year", 12), ("custom", "Custom", 0),
  ]

  static func months(key: String, custom: Int) -> Int? {
    if key == "custom" { return custom > 0 ? custom : nil }
    let m = options.first { $0.key == key }?.months ?? 0
    return m > 0 ? m : nil
  }

  static func cutoff(months: Int, now: Date = .now, calendar: Calendar = .current) -> Date {
    calendar.startOfDay(for: calendar.date(byAdding: .month, value: -months, to: now)!)
  }

  /// Opening-balance changes per account and the transactions to remove (live and deleted) before `cutoff`.
  static func plan(_ txns: [Txn], before cutoff: Date) -> (delta: [String: Int], remove: Set<String>) {
    var delta: [String: Int] = [:]
    var remove = Set<String>()
    for t in txns where t.occurredAt < cutoff {
      remove.insert(t.id)
      guard t.deletedAt == nil else { continue }
      switch t.type {
      case .expense: delta[t.accountId, default: 0] -= t.amount
      case .income: delta[t.accountId, default: 0] += t.amount
      case .transfer:
        delta[t.accountId, default: 0] -= t.amount
        if let to = t.toAccountId { delta[to, default: 0] += t.amount }
      }
    }
    return (delta, remove)
  }
}

/// Loans move money: lending takes it out of an account, a repayment puts it back (borrowing the other way
/// round). Each is a transfer to or from a hidden, archived "Loans" account, so balances and Activity show it
/// while spending, income and net worth don't count it. Same as Android's LoanMoney.
enum LoanMoney {
  static let accountId = "loans"

  /// (from, to): money goes out of `account` when lending or paying back what you borrowed.
  static func legs(lent: Bool, start: Bool, account: String) -> (from: String, to: String) {
    lent == start ? (account, accountId) : (accountId, account)
  }
  static func startPayee(_ l: Loan) -> String { l.lent ? "Lent to \(l.person)" : "Borrowed from \(l.person)" }
  static func repayPayee(_ l: Loan) -> String { l.lent ? "\(l.person) paid back" : "Paid back \(l.person)" }

  @MainActor private static func ensureAccount(_ context: ModelContext) {
    let id = accountId
    let found = (try? context.fetch(FetchDescriptor<Account>(predicate: #Predicate { $0.id == id }))) ?? []
    if let a = found.first, a.name != "Lent & Borrowed" { a.name = "Lent & Borrowed" } // was "Loans"
    if found.isEmpty {
      context.insert(Account(id: id, name: "Lent & Borrowed", type: .cash, color: "#E5484D", icon: "banknote.fill", excludeFromTotals: true, archivedAt: .now))
    }
  }

  @MainActor private static func upsert(_ txnId: String?, account: String?, amount: Int, at: Date, payee: String, lent: Bool, start: Bool,
                                        context: ModelContext) -> String? {
    let existing = txnId.flatMap { id in ((try? context.fetch(FetchDescriptor<Txn>(predicate: #Predicate { $0.id == id }))) ?? []).first }
    guard let account, amount > 0 else {
      if let e = existing, e.deletedAt == nil { e.deletedAt = .now; e.updatedAt = .now }
      return nil
    }
    ensureAccount(context)
    let legs = legs(lent: lent, start: start, account: account)
    if let t = existing {
      t.type = .transfer; t.accountId = legs.from; t.toAccountId = legs.to; t.categoryId = nil; t.amount = amount; t.occurredAt = at
      t.payee = payee; t.deletedAt = nil; t.updatedAt = .now
      return t.id
    }
    let t = Txn(type: .transfer, amount: amount, accountId: legs.from, toAccountId: legs.to, payee: payee, occurredAt: at, source: "loan")
    context.insert(t)
    return t.id
  }

  /// Brings a loan's transfers (the loan and each repayment) in line with it. Call after any change to the loan or its repayments.
  @MainActor static func sync(_ loan: Loan, context: ModelContext) {
    loan.txnId = upsert(loan.txnId, account: loan.accountId, amount: loan.amount, at: loan.startedAt, payee: startPayee(loan),
                        lent: loan.lent, start: true, context: context)
    let id = loan.id
    for p in (try? context.fetch(FetchDescriptor<LoanPayment>(predicate: #Predicate { $0.loanId == id }))) ?? [] {
      p.txnId = upsert(p.txnId, account: p.accountId, amount: p.amount, at: p.occurredAt, payee: repayPayee(loan),
                       lent: loan.lent, start: false, context: context)
    }
  }

  /// Removes a transfer made for a loan or repayment (soft delete, like any transaction).
  @MainActor static func removeTxn(_ txnId: String?, context: ModelContext) {
    _ = upsert(txnId, account: nil, amount: 0, at: .now, payee: "", lent: true, start: true, context: context)
  }
}

/// What's open with people: split balances and open loans, for Home's "Splits and loans" section.
enum PeopleMoney {
  struct Summary: Equatable { var owedToYou = 0, youOwe = 0, toGetBack = 0, toPayBack = 0
    var isEmpty: Bool { owedToYou == 0 && youOwe == 0 && toGetBack == 0 && toPayBack == 0 } }
  static func summary(entries: [SplitEntry], loans: [Loan], payments: [LoanPayment]) -> Summary {
    var s = Summary()
    for b in Splits.balances(entries).values { if b > 0 { s.owedToYou += b } else { s.youOwe -= b } }
    for l in loans where l.closedAt == nil {
      let left = LoanMath.outstanding(l, payments)
      if l.lent { s.toGetBack += left } else { s.toPayBack += left }
    }
    return s
  }
}

enum LoanMath {
  static func repaid(_ loan: Loan, _ payments: [LoanPayment]) -> Int { payments.filter { $0.loanId == loan.id }.reduce(0) { $0 + $1.amount } }
  static func outstanding(_ loan: Loan, _ payments: [LoanPayment]) -> Int { max(0, loan.amount - repaid(loan, payments)) }
}

extension String {
  var nilIfEmpty: String? { let t = trimmingCharacters(in: .whitespaces); return t.isEmpty ? nil : t }
}
