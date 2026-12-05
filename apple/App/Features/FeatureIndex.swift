import Foundation

/// Every feature and setting in one place.
/// - Browse (the hub tab) lists the features by group, each with what it's doing right now.
/// - Search covers features and settings, including Hinglish words.
/// - Activity's search shows the strongest feature matches above the transactions.
/// - Home's Get started card is built from the steps below.
///
/// Android has the same list: logic/FeatureIndex.kt, with the same ids, words, order and status text.
/// Tests: FeatureIndexTests here, FeatureIndexTest on Android (same cases). Only a few subtitles differ by platform
/// (auto-capture, shortcuts, the lock).
enum FeatureIndex {
  enum Group: String, CaseIterable, Identifiable {
    case add, track, people, understand, plan
    var id: String { rawValue }
    var title: String {
      switch self {
      case .add: "Add faster"
      case .track: "Track"
      case .people: "People"
      case .understand: "Understand"
      case .plan: "Plan"
      }
    }
  }

  /// `group` nil: search only (a setting, not a Browse row). `words`: other words people use for it, Hinglish too.
  struct Item: Identifiable, Hashable {
    let id: String
    let title: String
    let subtitle: String
    let icon: String
    let color: String
    let group: Group?
    let words: [String]
  }

  static let all: [Item] = [
    // Add faster
    Item(id: "sayIt", title: "Say It", subtitle: "Speak what you spent, in English or Hinglish", icon: "mic.fill", color: "#FF2D55", group: .add,
         words: ["voice", "speak", "talk", "mic", "dictate", "bolo", "hinglish"]),
    Item(id: "screenshots", title: "From Screenshots", subtitle: "GPay, PhonePe, Paytm, CRED or bank app screenshots", icon: "photo.on.rectangle", color: "#AF52DE", group: .add,
         words: ["screenshot", "photo", "image", "picture", "upi", "gpay", "google pay", "phonepe", "paytm", "cred", "scan"]),
    Item(id: "autoCapture", title: "Auto-capture", subtitle: "Bank SMS become entries through a Shortcuts automation", icon: "message.badge.filled.fill", color: "#34C759", group: .add,
         words: ["sms", "bank sms", "message", "messages", "notification", "automatic", "autocapture", "alerts", "read sms"]),
    Item(id: "import", title: "Import Statement", subtitle: "PDF, CSV or Excel from your bank or card", icon: "doc.text.viewfinder", color: "#007AFF", group: .add,
         words: ["statement", "bank statement", "pdf", "csv", "excel", "xlsx", "upload", "old transactions", "history", "backfill"]),
    Item(id: "templates", title: "Templates", subtitle: "One tap for things you buy often", icon: "bolt.fill", color: "#FFB800", group: .add,
         words: ["quick add", "favourite", "favorite", "frequent", "preset", "saved entry"]),
    Item(id: "shortcuts", title: "Shortcuts & Widgets", subtitle: "Action Button, Control Center, Siri and widgets", icon: "apps.iphone", color: "#5856D6", group: .add,
         words: ["widget", "tile", "quick settings", "home screen", "shortcut", "action button", "control center", "lock screen"]),
    // Track
    Item(id: "budgets", title: "Budgets", subtitle: "Monthly or weekly limits, and where you'll land", icon: "gauge.with.dots.needle.33percent", color: "#5E5CE6", group: .track,
         words: ["budget", "limit", "spending limit", "pace", "overspend", "allowance"]),
    Item(id: "bills", title: "Bills", subtitle: "Card bills and repeating payments due soon", icon: "calendar.badge.clock", color: "#FF3B30", group: .track,
         words: ["due", "due date", "credit card bill", "card bill", "emi", "payment due", "reminder"]),
    Item(id: "subscriptions", title: "Subscriptions", subtitle: "Netflix, Spotify, the gym: what they cost a year", icon: "creditcard.and.123", color: "#32ADE6", group: .track,
         words: ["subscription", "netflix", "spotify", "prime", "hotstar", "ott", "membership", "renewal"]),
    Item(id: "recurring", title: "Recurring", subtitle: "Rent, SIPs and salary that log themselves", icon: "repeat", color: "#30B0C7", group: .track,
         words: ["repeat", "rent", "sip", "emi", "salary", "auto debit", "standing instruction", "monthly", "kiraya"]),
    // People
    Item(id: "splits", title: "Splits", subtitle: "Share bills with friends and settle up by UPI", icon: "person.2.fill", color: "#007AFF", group: .people,
         words: ["split", "share bill", "friends", "group", "settle", "settle up", "owe", "dinner", "hisaab", "hisab"]),
    Item(id: "loans", title: "Lent & Borrowed", subtitle: "Money you lent or borrowed, with reminders", icon: "banknote.fill", color: "#E5484D", group: .people,
         words: ["loan", "lend", "lent", "borrow", "borrowed", "udhaar", "udhar", "karz", "karza", "iou", "repay", "owe me"]),
    Item(id: "sharing", title: "Your Account", subtitle: "Sign in so friends see shared splits on their phone", icon: "person.crop.circle.fill", color: "#5E5CE6", group: .people,
         words: ["account", "sign in", "sign up", "login", "log in", "profile", "sync", "invite", "inbox", "sign out", "logout", "username"]),
    // Understand
    Item(id: "ask", title: "Ask", subtitle: "Ask about your money in plain words", icon: "sparkles", color: "#5E5CE6", group: .understand,
         words: ["question", "how much", "kitna", "kitne", "assistant", "chat", "ai"]),
    Item(id: "insights", title: "Insights", subtitle: "Where it went, by week, month or year", icon: "chart.bar.xaxis", color: "#AF52DE", group: .understand,
         words: ["report", "chart", "graph", "analysis", "breakdown", "trend", "stats", "kharcha", "spending"]),
    Item(id: "calendar", title: "Calendar", subtitle: "Spending day by day", icon: "calendar", color: "#FF2D55", group: .understand,
         words: ["day", "daily", "date", "month view"]),
    Item(id: "recap", title: "Monthly Recap", subtitle: "Last month at a glance, with a PDF report", icon: "doc.richtext", color: "#5E5CE6", group: .understand,
         words: ["summary", "review", "pdf", "report", "wrapped", "month end"]),
    Item(id: "netWorth", title: "Net Worth", subtitle: "What you have minus what you owe", icon: "chart.line.uptrend.xyaxis", color: "#34C759", group: .understand,
         words: ["net worth", "assets", "wealth", "investments", "total balance", "liabilities"]),
    Item(id: "tags", title: "Tags", subtitle: "Totals for #goa-trip, #work and more", icon: "number", color: "#FF9500", group: .understand,
         words: ["tag", "hashtag", "label"]),
    // Plan
    Item(id: "goals", title: "Goals", subtitle: "Save towards a trip, a phone or a fund", icon: "target", color: "#1E9E5A", group: .plan,
         words: ["goal", "saving", "savings", "save", "target", "fund", "bachat"]),
    Item(id: "planning", title: "Trips & Events", subtitle: "Budget, forex and splits for a trip or a wedding", icon: "airplane", color: "#2563EB", group: .plan,
         words: ["trip", "travel", "vacation", "holiday", "event", "wedding", "plan", "planning", "forex", "abroad"]),
    Item(id: "converter", title: "Currency Converter", subtitle: "Live rates that also work offline", icon: "dollarsign.arrow.circlepath", color: "#30B0C7", group: .plan,
         words: ["currency", "forex", "exchange rate", "dollar", "usd", "euro", "convert"]),
    // Settings (search only)
    Item(id: "settings", title: "Settings", subtitle: "Look, categories, notifications, privacy and data", icon: "gearshape.fill", color: "#8E8E93", group: nil,
         words: ["preferences", "options"]),
    Item(id: "categories", title: "Categories", subtitle: "Add, rename or reorder categories", icon: "square.grid.2x2.fill", color: "#FF9500", group: nil,
         words: ["category", "sub category", "subcategory"]),
    Item(id: "backup", title: "Backup & Restore", subtitle: "Daily backups, and moving to a new phone", icon: "externaldrive.fill", color: "#5E5CE6", group: nil,
         words: ["restore", "google drive", "icloud", "new phone", "transfer data", "encrypt"]),
    Item(id: "exportCsv", title: "Export CSV", subtitle: "Every transaction as a spreadsheet", icon: "tablecells.fill", color: "#1E9E5A", group: nil,
         words: ["csv", "excel", "spreadsheet", "download"]),
    Item(id: "cleanup", title: "Clean Up Data", subtitle: "Remove old transactions, or everything", icon: "trash.fill", color: "#8E8E93", group: nil,
         words: ["delete", "erase", "wipe", "reset", "delete all"]),
    Item(id: "theme", title: "Theme", subtitle: "Light, dark or the same as your phone", icon: "circle.lefthalf.filled", color: "#5856D6", group: nil,
         words: ["dark mode", "light mode", "appearance", "night"]),
    Item(id: "accent", title: "Accent Colour", subtitle: "The colour of buttons and highlights", icon: "paintpalette.fill", color: "#FF2D55", group: nil,
         words: ["color", "colour", "tint"]),
    Item(id: "appIcon", title: "App Icon", subtitle: "Pick another icon for your home screen", icon: "app.badge.fill", color: "#007AFF", group: nil,
         words: ["icon", "logo"]),
    Item(id: "homeLayout", title: "Home Screen", subtitle: "Reorder or hide what Home shows", icon: "square.grid.2x2.fill", color: "#5E5CE6", group: nil,
         words: ["layout", "sections", "customise", "customize", "rearrange"]),
    Item(id: "mainCurrency", title: "Main Currency", subtitle: "The currency your amounts are kept in", icon: "banknote.fill", color: "#34C759", group: nil,
         words: ["base currency", "inr", "rupee"]),
    Item(id: "notifications", title: "Notifications", subtitle: "Budget alerts, bill reminders and a Sunday summary", icon: "bell.badge.fill", color: "#FF9500", group: nil,
         words: ["alert", "alerts", "reminders", "notify"]),
    Item(id: "privacy", title: "Face ID Lock", subtitle: "Lock the app, hide amounts, merchant logos", icon: "faceid", color: "#34C759", group: nil,
         words: ["lock", "face lock", "face id", "fingerprint", "passcode", "pin", "privacy", "hide amounts"]),
    Item(id: "monthStart", title: "Month Starts On", subtitle: "Count months from your salary day", icon: "calendar", color: "#FF3B30", group: nil,
         words: ["salary day", "payday", "month start", "cycle", "week starts"]),
  ]

  static func items(in group: Group) -> [Item] { all.filter { $0.group == group } }
  static func item(_ id: String) -> Item? { all.first { $0.id == id } }

  /// Lowercase words only: "Lent & Borrowed" → "lent and borrowed", "#goa-trip" → "#goa trip".
  static func normalize(_ s: String) -> String {
    let mapped = s.lowercased().replacingOccurrences(of: "&", with: " and ").map { c -> Character in
      c.isLetter || c.isNumber || c == "#" ? c : " "
    }
    return String(mapped).split(separator: " ").joined(separator: " ")
  }

  private static func tokenScore(_ t: String, _ item: Item) -> Int {
    let title = normalize(item.title)
    let words = item.words.map(normalize)
    if title == t { return 100 }
    if title.hasPrefix(t) { return 90 }
    if title.split(separator: " ").contains(where: { $0.hasPrefix(t) }) { return 80 }
    if words.contains(t) { return 75 }
    if words.contains(where: { w in w.hasPrefix(t) || w.split(separator: " ").contains { $0.hasPrefix(t) } }) { return 70 }
    if t.count >= 4 && words.contains(where: { $0.contains(t) }) { return 50 }
    if t.count >= 3 && normalize(item.subtitle).split(separator: " ").contains(where: { $0.hasPrefix(t) }) { return 40 }
    return 0
  }

  /// How well `query` fits `item`; 0 = not at all. Every word of the query has to fit somewhere.
  static func score(_ query: String, _ item: Item) -> Int {
    let q = normalize(query)
    guard !q.isEmpty else { return 0 }
    let title = normalize(item.title)
    let words = item.words.map(normalize)
    let phrase: Int
    if title == q { phrase = 100 }
    else if title.hasPrefix(q) { phrase = 95 }
    else if words.contains(q) { phrase = 85 }
    else if words.contains(where: { $0.hasPrefix(q) }) { phrase = 78 }
    else { phrase = 0 }
    let tokens = q.split(separator: " ").map { tokenScore(String($0), item) }
    return max(phrase, tokens.allSatisfy { $0 > 0 } ? (tokens.min() ?? 0) : 0)
  }

  /// Features and settings that fit `query`, best first (ties keep the list order).
  static func search(_ query: String, limit: Int = 30) -> [Item] {
    let scored = all.enumerated().map { (offset, item) in (item: item, score: score(query, item), index: offset) }
    let hits = scored.filter { $0.score > 0 }.sorted { $0.score != $1.score ? $0.score > $1.score : $0.index < $1.index }
    return hits.prefix(limit).map { $0.item }
  }

  /// For Activity's search: only features whose name starts with the query (3+ letters), so payee searches stay clean.
  static func strongMatches(_ query: String, limit: Int = 3) -> [Item] {
    let q = normalize(query)
    guard q.count >= 3 else { return [] }
    let hits = search(query).filter { item in
      let t = normalize(item.title)
      return t.hasPrefix(q) || t.split(separator: " ").contains { $0.hasPrefix(q) }
    }
    return Array(hits.prefix(limit))
  }

  // MARK: What each feature is doing now

  enum Tone { case neutral, good, bad, accent }
  struct Status: Equatable {
    let text: String
    var tone: Tone = .neutral
  }

  /// What Browse knows about the data, worked out by the screen. Amounts in paise.
  struct Facts {
    var hidden = false
    var budgets = 0, budgetsOver = 0, budgetsHeadingOver = 0
    /// Bills due in the next 7 days, and how many of them are due within 3 days (or overdue).
    var billsThisWeek = 0, billsSoon = 0
    var subscriptions = 0, subscriptionsMonthly = 0, subscriptionsFound = 0
    var recurring = 0
    var goalName: String? = nil
    var goalPercent = 0
    var owedToYou = 0, youOwe = 0, splitFriends = 0
    var toGetBack = 0, toPayBack = 0
    var signedIn = false
    var username: String? = nil
    var inbox = 0
    var alerts = 0
    var autoCaptureOn = false
    var templates = 0
    var spentThisMonth = 0
    /// Last month's name when there's something to recap.
    var lastMonth: String? = nil
    var netWorth: Int? = nil
    var tags = 0
    /// The trip on now (days 0) or the next one within 60 days.
    var tripName: String? = nil
    var tripDays: Int? = nil
  }

  /// One short line for a Browse row, or nil to show the feature's description instead.
  static func status(_ id: String, _ f: Facts) -> Status? {
    func m(_ v: Int) -> String { Money.format(v) }
    switch id {
    case "budgets":
      if f.budgetsOver > 0 { return Status(text: "\(f.budgetsOver) over budget", tone: .bad) }
      if f.budgetsHeadingOver > 0 { return Status(text: "\(f.budgetsHeadingOver) heading over", tone: .bad) }
      return f.budgets > 0 ? Status(text: "All on track", tone: .good) : nil
    case "bills":
      guard f.billsThisWeek > 0 else { return nil }
      return Status(text: "\(f.billsThisWeek) due this week", tone: f.billsSoon > 0 ? .bad : .neutral)
    case "subscriptions":
      if f.subscriptions > 0 {
        let base = f.hidden ? "\(f.subscriptions) tracked" : "\(f.subscriptions) · \(m(f.subscriptionsMonthly)) a month"
        return Status(text: f.subscriptionsFound > 0 ? "\(base) · \(f.subscriptionsFound) new found" : base)
      }
      return f.subscriptionsFound > 0 ? Status(text: "\(f.subscriptionsFound) found to track", tone: .accent) : nil
    case "recurring":
      return f.recurring > 0 ? Status(text: "\(f.recurring) active") : nil
    case "goals":
      return f.goalName.map { Status(text: "\($0) · \(f.goalPercent)%") }
    case "splits":
      if f.owedToYou > 0 && f.youOwe > 0 {
        return Status(text: f.hidden ? "Owed to you · you owe" : "\(m(f.owedToYou)) owed to you · you owe \(m(f.youOwe))")
      }
      if f.owedToYou > 0 { return Status(text: f.hidden ? "Owed to you" : "\(m(f.owedToYou)) owed to you", tone: .good) }
      if f.youOwe > 0 { return Status(text: f.hidden ? "You owe" : "You owe \(m(f.youOwe))", tone: .bad) }
      return f.splitFriends > 0 ? Status(text: "All settled") : nil
    case "loans":
      if f.toGetBack > 0 && f.toPayBack > 0 {
        return Status(text: f.hidden ? "To get back · to pay back" : "\(m(f.toGetBack)) to get back · \(m(f.toPayBack)) to pay back")
      }
      if f.toGetBack > 0 { return Status(text: f.hidden ? "To get back" : "\(m(f.toGetBack)) to get back", tone: .good) }
      if f.toPayBack > 0 { return Status(text: f.hidden ? "To pay back" : "\(m(f.toPayBack)) to pay back", tone: .bad) }
      return nil
    case "sharing":
      guard f.signedIn else { return nil }
      if f.inbox > 0 { return Status(text: "\(f.inbox) new in Inbox", tone: .accent) }
      return Status(text: f.username.map { "@\($0)" } ?? "Signed in")
    case "autoCapture":
      if f.alerts > 0 { return Status(text: "\(f.alerts) to review", tone: .accent) }
      return f.autoCaptureOn ? Status(text: "On", tone: .good) : nil
    case "templates":
      return f.templates > 0 ? Status(text: "\(f.templates) saved") : nil
    case "insights":
      return f.spentThisMonth > 0 && !f.hidden ? Status(text: "\(m(f.spentThisMonth)) spent this month") : nil
    case "recap":
      return f.lastMonth.map { Status(text: "Your \($0) recap is ready") }
    case "netWorth":
      guard let n = f.netWorth, !f.hidden else { return nil }
      return n < 0 ? Status(text: "\(m(-n)) below zero", tone: .bad) : Status(text: m(n))
    case "tags":
      return f.tags > 0 ? Status(text: f.tags == 1 ? "1 tag" : "\(f.tags) tags") : nil
    case "planning":
      guard let n = f.tripName, let d = f.tripDays else { return nil }
      return Status(text: d <= 0 ? "\(n) · on now" : d == 1 ? "\(n) · tomorrow" : "\(n) · in \(d) days", tone: d <= 0 ? .accent : .neutral)
    default:
      return nil
    }
  }

  // MARK: Get started (Home)

  struct StartStep: Identifiable, Hashable {
    let id: String
    let title: String
    let subtitle: String
    let icon: String
    let color: String
    /// The feature the step opens.
    let feature: String
  }

  static let startSteps: [StartStep] = [
    StartStep(id: "voice", title: "Say what you spent", subtitle: "Tap the mic and say \"Swiggy 450\"", icon: "mic.fill", color: "#FF2D55", feature: "sayIt"),
    StartStep(id: "autoCapture", title: "Let bank messages add entries", subtitle: "A Shortcuts automation reads bank SMS", icon: "message.badge.filled.fill", color: "#34C759", feature: "autoCapture"),
    StartStep(id: "budget", title: "Set a monthly budget", subtitle: "See where the month will land", icon: "gauge.with.dots.needle.33percent", color: "#5E5CE6", feature: "budgets"),
    StartStep(id: "split", title: "Split a bill with friends", subtitle: "Track who owes whom, settle up by UPI", icon: "person.2.fill", color: "#007AFF", feature: "splits"),
    StartStep(id: "widget", title: "Add a widget or control", subtitle: "Home Screen, Lock Screen or Action Button", icon: "apps.iphone", color: "#5856D6", feature: "shortcuts"),
  ]

  struct StartFacts { var voice = false, autoCapture = false, budget = false, split = false, widget = false }

  /// Steps already done, from what's in the data.
  static func startDone(_ f: StartFacts) -> Set<String> {
    var done = Set<String>()
    if f.voice { done.insert("voice") }
    if f.autoCapture { done.insert("autoCapture") }
    if f.budget { done.insert("budget") }
    if f.split { done.insert("split") }
    if f.widget { done.insert("widget") }
    return done
  }
}
