package com.paisapulse.app.logic

/**
 * Every feature and setting in one place.
 * - Browse (the hub tab) lists the features by group, each with what it's doing right now.
 * - Search covers features and settings, including Hinglish words.
 * - Activity's search shows the strongest feature matches above the transactions.
 * - Home's Get started card is built from the steps below.
 *
 * The iPhone has the same list: App/Features/FeatureIndex.swift, with the same ids, words, order and status text.
 * Tests: FeatureIndexTest here, FeatureIndexTests on iOS (same cases). Only a few subtitles differ by platform
 * (auto-capture, shortcuts, the lock).
 */
object FeatureIndex {
  enum class Group(val title: String) { Add("Add faster"), Track("Track"), People("People"), Understand("Understand"), Plan("Plan") }

  /** [group] null: search only (a setting, not a Browse row). [words]: other words people use for it, Hinglish too. */
  data class Item(val id: String, val title: String, val subtitle: String, val icon: String, val color: String, val group: Group?, val words: List<String>)

  val all: List<Item> = listOf(
    // Add faster
    Item("sayIt", "Say It", "Speak what you spent, in English or Hinglish", "mic.fill", "#FF2D55", Group.Add,
      listOf("voice", "speak", "talk", "mic", "dictate", "bolo", "hinglish")),
    Item("screenshots", "From Screenshots", "GPay, PhonePe, Paytm, CRED or bank app screenshots", "photo.on.rectangle", "#AF52DE", Group.Add,
      listOf("screenshot", "photo", "image", "picture", "upi", "gpay", "google pay", "phonepe", "paytm", "cred", "scan")),
    Item("autoCapture", "Auto-capture", "Bank SMS and payment notifications become entries", "message.badge.filled.fill", "#34C759", Group.Add,
      listOf("sms", "bank sms", "message", "messages", "notification", "automatic", "autocapture", "alerts", "read sms")),
    Item("import", "Import Statement", "PDF, CSV or Excel from your bank or card", "doc.text.viewfinder", "#007AFF", Group.Add,
      listOf("statement", "bank statement", "pdf", "csv", "excel", "xlsx", "upload", "old transactions", "history", "backfill")),
    Item("templates", "Templates", "One tap for things you buy often", "bolt.fill", "#FFB800", Group.Add,
      listOf("quick add", "favourite", "favorite", "frequent", "preset", "saved entry")),
    Item("shortcuts", "Shortcuts & Widgets", "Quick Settings tiles, widgets and home-screen shortcuts", "apps.iphone", "#5856D6", Group.Add,
      listOf("widget", "tile", "quick settings", "home screen", "shortcut", "action button", "control center", "lock screen")),
    // Track
    Item("budgets", "Budgets", "Monthly or weekly limits, and where you'll land", "gauge.with.dots.needle.33percent", "#5E5CE6", Group.Track,
      listOf("budget", "limit", "spending limit", "pace", "overspend", "allowance")),
    Item("bills", "Bills", "Card bills and repeating payments due soon", "calendar.badge.clock", "#FF3B30", Group.Track,
      listOf("due", "due date", "credit card bill", "card bill", "emi", "payment due", "reminder")),
    Item("subscriptions", "Subscriptions", "Netflix, Spotify, the gym: what they cost a year", "creditcard.and.123", "#32ADE6", Group.Track,
      listOf("subscription", "netflix", "spotify", "prime", "hotstar", "ott", "membership", "renewal")),
    Item("recurring", "Recurring", "Rent, SIPs and salary that log themselves", "repeat", "#30B0C7", Group.Track,
      listOf("repeat", "rent", "sip", "emi", "salary", "auto debit", "standing instruction", "monthly", "kiraya")),
    // People
    Item("splits", "Splits", "Share bills with friends and settle up by UPI", "person.2.fill", "#007AFF", Group.People,
      listOf("split", "share bill", "friends", "group", "settle", "settle up", "owe", "dinner", "hisaab", "hisab")),
    Item("loans", "Lent & Borrowed", "Money you lent or borrowed, with reminders", "banknote.fill", "#E5484D", Group.People,
      listOf("loan", "lend", "lent", "borrow", "borrowed", "udhaar", "udhar", "karz", "karza", "iou", "repay", "owe me")),
    Item("sharing", "Your Account", "Sign in so friends see shared splits on their phone", "person.crop.circle.fill", "#5E5CE6", Group.People,
      listOf("account", "sign in", "sign up", "login", "log in", "profile", "sync", "invite", "inbox", "sign out", "logout", "username")),
    // Understand
    Item("ask", "Ask", "Ask about your money in plain words", "sparkles", "#5E5CE6", Group.Understand,
      listOf("question", "how much", "kitna", "kitne", "assistant", "chat", "ai")),
    Item("insights", "Insights", "Where it went, by week, month or year", "chart.bar.xaxis", "#AF52DE", Group.Understand,
      listOf("report", "chart", "graph", "analysis", "breakdown", "trend", "stats", "kharcha", "spending")),
    Item("calendar", "Calendar", "Spending day by day", "calendar", "#FF2D55", Group.Understand,
      listOf("day", "daily", "date", "month view")),
    Item("recap", "Monthly Recap", "Last month at a glance, with a PDF report", "doc.richtext", "#5E5CE6", Group.Understand,
      listOf("summary", "review", "pdf", "report", "wrapped", "month end")),
    Item("netWorth", "Net Worth", "What you have minus what you owe", "chart.line.uptrend.xyaxis", "#34C759", Group.Understand,
      listOf("net worth", "assets", "wealth", "investments", "total balance", "liabilities")),
    Item("tags", "Tags", "Totals for #goa-trip, #work and more", "number", "#FF9500", Group.Understand,
      listOf("tag", "hashtag", "label")),
    // Plan
    Item("goals", "Goals", "Save towards a trip, a phone or a fund", "target", "#1E9E5A", Group.Plan,
      listOf("goal", "saving", "savings", "save", "target", "fund", "bachat")),
    Item("planning", "Trips & Events", "Budget, forex and splits for a trip or a wedding", "airplane", "#2563EB", Group.Plan,
      listOf("trip", "travel", "vacation", "holiday", "event", "wedding", "plan", "planning", "forex", "abroad")),
    Item("converter", "Currency Converter", "Live rates that also work offline", "dollarsign.arrow.circlepath", "#30B0C7", Group.Plan,
      listOf("currency", "forex", "exchange rate", "dollar", "usd", "euro", "convert")),
    // Settings (search only)
    Item("settings", "Settings", "Look, categories, notifications, privacy and data", "gearshape.fill", "#8E8E93", null,
      listOf("preferences", "options")),
    Item("categories", "Categories", "Add, rename or reorder categories", "square.grid.2x2.fill", "#FF9500", null,
      listOf("category", "sub category", "subcategory")),
    Item("backup", "Backup & Restore", "Daily backups, and moving to a new phone", "externaldrive.fill", "#5E5CE6", null,
      listOf("restore", "google drive", "icloud", "new phone", "transfer data", "encrypt")),
    Item("exportCsv", "Export CSV", "Every transaction as a spreadsheet", "tablecells.fill", "#1E9E5A", null,
      listOf("csv", "excel", "spreadsheet", "download")),
    Item("cleanup", "Clean Up Data", "Remove old transactions, or everything", "trash.fill", "#8E8E93", null,
      listOf("delete", "erase", "wipe", "reset", "delete all")),
    Item("theme", "Theme", "Light, dark or the same as your phone", "circle.lefthalf.filled", "#5856D6", null,
      listOf("dark mode", "light mode", "appearance", "night")),
    Item("accent", "Accent Colour", "The colour of buttons and highlights", "paintpalette.fill", "#FF2D55", null,
      listOf("color", "colour", "tint")),
    Item("appIcon", "App Icon", "Pick another icon for your home screen", "app.badge.fill", "#007AFF", null,
      listOf("icon", "logo")),
    Item("homeLayout", "Home Screen", "Reorder or hide what Home shows", "square.grid.2x2.fill", "#5E5CE6", null,
      listOf("layout", "sections", "customise", "customize", "rearrange")),
    Item("mainCurrency", "Main Currency", "The currency your amounts are kept in", "banknote.fill", "#34C759", null,
      listOf("base currency", "inr", "rupee")),
    Item("notifications", "Notifications", "Budget alerts, bill reminders and a Sunday summary", "bell.badge.fill", "#FF9500", null,
      listOf("alert", "alerts", "reminders", "notify")),
    Item("privacy", "Fingerprint Lock", "Lock the app, hide amounts, merchant logos", "faceid", "#34C759", null,
      listOf("lock", "face lock", "face id", "fingerprint", "passcode", "pin", "privacy", "hide amounts")),
    Item("monthStart", "Month Starts On", "Count months from your salary day", "calendar", "#FF3B30", null,
      listOf("salary day", "payday", "month start", "cycle", "week starts")),
  )

  val groups = Group.entries
  fun items(g: Group) = all.filter { it.group == g }
  fun item(id: String) = all.first { it.id == id }

  /** Lowercase words only: "Lent & Borrowed" → "lent and borrowed", "#goa-trip" → "#goa trip". */
  fun normalize(s: String): String =
    s.lowercase().replace("&", " and ").map { if (it.isLetterOrDigit() || it == '#') it else ' ' }.joinToString("")
      .split(' ').filter { it.isNotEmpty() }.joinToString(" ")

  private fun tokenScore(t: String, item: Item): Int {
    val title = normalize(item.title)
    val words = item.words.map(::normalize)
    return when {
      title == t -> 100
      title.startsWith(t) -> 90
      title.split(' ').any { it.startsWith(t) } -> 80
      t in words -> 75
      words.any { w -> w.startsWith(t) || w.split(' ').any { it.startsWith(t) } } -> 70
      t.length >= 4 && words.any { it.contains(t) } -> 50
      t.length >= 3 && normalize(item.subtitle).split(' ').any { it.startsWith(t) } -> 40
      else -> 0
    }
  }

  /** How well [query] fits [item]; 0 = not at all. Every word of the query has to fit somewhere. */
  fun score(query: String, item: Item): Int {
    val q = normalize(query)
    if (q.isEmpty()) return 0
    val title = normalize(item.title)
    val words = item.words.map(::normalize)
    val phrase = when {
      title == q -> 100
      title.startsWith(q) -> 95
      q in words -> 85
      words.any { it.startsWith(q) } -> 78
      else -> 0
    }
    val tokens = q.split(' ').map { tokenScore(it, item) }
    return maxOf(phrase, if (tokens.all { it > 0 }) tokens.min() else 0)
  }

  /** Features and settings that fit [query], best first (ties keep the list order). */
  fun search(query: String, limit: Int = 30): List<Item> =
    all.mapIndexed { i, it -> Triple(it, score(query, it), i) }.filter { it.second > 0 }
      .sortedWith(compareByDescending<Triple<Item, Int, Int>> { it.second }.thenBy { it.third }).take(limit).map { it.first }

  /** For Activity's search: only features whose name starts with the query (3+ letters), so payee searches stay clean. */
  fun strongMatches(query: String, limit: Int = 3): List<Item> {
    val q = normalize(query)
    if (q.length < 3) return emptyList()
    return search(query).filter { val t = normalize(it.title); t.startsWith(q) || t.split(' ').any { w -> w.startsWith(q) } }.take(limit)
  }

  // ------------------------------------------------------------ what each feature is doing now

  enum class Tone { Neutral, Good, Bad, Accent }
  data class Status(val text: String, val tone: Tone = Tone.Neutral)

  /** What Browse knows about the data, worked out by the screen. Amounts in paise. */
  data class Facts(
    val hidden: Boolean = false,
    val budgets: Int = 0, val budgetsOver: Int = 0, val budgetsHeadingOver: Int = 0,
    /** Bills due in the next 7 days, and how many of them are due within 3 days (or overdue). */
    val billsThisWeek: Int = 0, val billsSoon: Int = 0,
    val subscriptions: Int = 0, val subscriptionsMonthly: Long = 0, val subscriptionsFound: Int = 0,
    val recurring: Int = 0,
    val goalName: String? = null, val goalPercent: Int = 0,
    val owedToYou: Long = 0, val youOwe: Long = 0, val splitFriends: Int = 0,
    val toGetBack: Long = 0, val toPayBack: Long = 0,
    val signedIn: Boolean = false, val username: String? = null, val inbox: Int = 0,
    val alerts: Int = 0, val autoCaptureOn: Boolean = false,
    val templates: Int = 0,
    val spentThisMonth: Long = 0,
    /** Last month's name when there's something to recap. */
    val lastMonth: String? = null,
    val netWorth: Long? = null,
    val tags: Int = 0,
    /** The trip on now (days 0) or the next one within 60 days. */
    val tripName: String? = null, val tripDays: Int? = null,
  )

  /** One short line for a Browse row, or null to show the feature's description instead. */
  fun status(id: String, f: Facts): Status? {
    fun m(v: Long) = Money.format(v)
    return when (id) {
      "budgets" -> when {
        f.budgetsOver > 0 -> Status("${f.budgetsOver} over budget", Tone.Bad)
        f.budgetsHeadingOver > 0 -> Status("${f.budgetsHeadingOver} heading over", Tone.Bad)
        f.budgets > 0 -> Status("All on track", Tone.Good)
        else -> null
      }
      "bills" -> if (f.billsThisWeek > 0) Status("${f.billsThisWeek} due this week", if (f.billsSoon > 0) Tone.Bad else Tone.Neutral) else null
      "subscriptions" -> when {
        f.subscriptions > 0 -> {
          val base = if (f.hidden) "${f.subscriptions} tracked" else "${f.subscriptions} · ${m(f.subscriptionsMonthly)} a month"
          Status(if (f.subscriptionsFound > 0) "$base · ${f.subscriptionsFound} new found" else base)
        }
        f.subscriptionsFound > 0 -> Status("${f.subscriptionsFound} found to track", Tone.Accent)
        else -> null
      }
      "recurring" -> if (f.recurring > 0) Status("${f.recurring} active") else null
      "goals" -> f.goalName?.let { Status("$it · ${f.goalPercent}%") }
      "splits" -> when {
        f.owedToYou > 0 && f.youOwe > 0 -> Status(if (f.hidden) "Owed to you · you owe" else "${m(f.owedToYou)} owed to you · you owe ${m(f.youOwe)}")
        f.owedToYou > 0 -> Status(if (f.hidden) "Owed to you" else "${m(f.owedToYou)} owed to you", Tone.Good)
        f.youOwe > 0 -> Status(if (f.hidden) "You owe" else "You owe ${m(f.youOwe)}", Tone.Bad)
        f.splitFriends > 0 -> Status("All settled")
        else -> null
      }
      "loans" -> when {
        f.toGetBack > 0 && f.toPayBack > 0 -> Status(if (f.hidden) "To get back · to pay back" else "${m(f.toGetBack)} to get back · ${m(f.toPayBack)} to pay back")
        f.toGetBack > 0 -> Status(if (f.hidden) "To get back" else "${m(f.toGetBack)} to get back", Tone.Good)
        f.toPayBack > 0 -> Status(if (f.hidden) "To pay back" else "${m(f.toPayBack)} to pay back", Tone.Bad)
        else -> null
      }
      "sharing" -> when {
        !f.signedIn -> null
        f.inbox > 0 -> Status("${f.inbox} new in Inbox", Tone.Accent)
        else -> Status(f.username?.let { "@$it" } ?: "Signed in")
      }
      "autoCapture" -> when {
        f.alerts > 0 -> Status("${f.alerts} to review", Tone.Accent)
        f.autoCaptureOn -> Status("On", Tone.Good)
        else -> null
      }
      "templates" -> if (f.templates > 0) Status("${f.templates} saved") else null
      "insights" -> if (f.spentThisMonth > 0 && !f.hidden) Status("${m(f.spentThisMonth)} spent this month") else null
      "recap" -> f.lastMonth?.let { Status("Your $it recap is ready") }
      "netWorth" -> f.netWorth?.takeIf { !f.hidden }?.let { if (it < 0) Status("${m(-it)} below zero", Tone.Bad) else Status(m(it)) }
      "tags" -> if (f.tags > 0) Status(if (f.tags == 1) "1 tag" else "${f.tags} tags") else null
      "planning" -> {
        val n = f.tripName; val d = f.tripDays
        if (n == null || d == null) null
        else Status(if (d <= 0) "$n · on now" else if (d == 1) "$n · tomorrow" else "$n · in $d days", if (d <= 0) Tone.Accent else Tone.Neutral)
      }
      else -> null
    }
  }

  // ------------------------------------------------------------ Get started (Home)

  data class StartStep(val id: String, val title: String, val subtitle: String, val icon: String, val color: String, val feature: String)

  val startSteps = listOf(
    StartStep("voice", "Say what you spent", "Tap the mic and say \"Swiggy 450\"", "mic.fill", "#FF2D55", "sayIt"),
    StartStep("autoCapture", "Let bank messages add entries", "Bank SMS and payment notifications", "message.badge.filled.fill", "#34C759", "autoCapture"),
    StartStep("budget", "Set a monthly budget", "See where the month will land", "gauge.with.dots.needle.33percent", "#5E5CE6", "budgets"),
    StartStep("split", "Split a bill with friends", "Track who owes whom, settle up by UPI", "person.2.fill", "#007AFF", "splits"),
    StartStep("widget", "Add a widget or tile", "Home screen widget or Quick Settings tile", "apps.iphone", "#5856D6", "shortcuts"),
  )

  data class StartFacts(val voice: Boolean = false, val autoCapture: Boolean = false, val budget: Boolean = false, val split: Boolean = false, val widget: Boolean = false)

  /** Steps already done, from what's in the data. */
  fun startDone(f: StartFacts): Set<String> = buildSet {
    if (f.voice) add("voice"); if (f.autoCapture) add("autoCapture"); if (f.budget) add("budget"); if (f.split) add("split"); if (f.widget) add("widget")
  }
}
