package com.paisapulse.app.ui.screens

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.paisapulse.app.BuildConfig
import com.paisapulse.app.R
import com.paisapulse.app.cloud.Cloud
import com.paisapulse.app.data.*
import com.paisapulse.app.logic.*
import com.paisapulse.app.ui.*
import com.paisapulse.app.widget.AddExpenseTile
import com.paisapulse.app.widget.SayItTile
import com.paisapulse.app.widget.SpendingWidgetReceiver
import com.paisapulse.app.work.AlertQueue
import com.paisapulse.app.work.Updates
import java.time.LocalDate
import java.time.format.TextStyle
import java.time.temporal.ChronoUnit
import java.util.Locale

/**
 * The features hub (the fourth tab). Every feature is grouped by what it's for, each row says what it's doing now,
 * and one search covers features and settings. Settings sits behind the gear.
 * The list itself is logic/FeatureIndex.kt; the iPhone's twin is App/Browse/BrowseView.swift.
 */
@Composable fun BrowseScreen() {
  val db by Store.db.collectAsState()
  val ctx = LocalContext.current
  var q by remember { mutableStateOf("") }
  val alerts by AlertQueue.count.collectAsState()
  LaunchedEffect(Unit) { AlertQueue.refresh(ctx); if (!BuildConfig.STORE_BUILD) Updates.check() }
  // Worked out when the data changes, not on every key typed in the search box.
  val facts = remember(db, alerts, Prefs.hideAmounts, Prefs.autoCapture, Cloud.state, Cloud.session) { browseFacts(db, alerts) }
  val query = q.trim()
  PScreen("Browse", actions = { GlassIcon("gearshape.fill", "Settings") { Ui.push(Route.Settings) } }) {
    item { SearchField(q, { q = it; if (it.isNotBlank()) Tips.done(Tips.browse.id) }, "Features and settings") }
    if (query.isEmpty()) {
      item { InlineTip(Tips.browse) }
      Updates.available?.takeIf { !BuildConfig.STORE_BUILD }?.let { u ->
        group {
          PRow("Software Update", subtitle = "Build ${u.build} is ready. Your data stays.", leading = { Badge("arrow.down.circle.fill", "#34C759") },
            chevron = true, onClick = { ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(u.apk ?: u.page))) })
        }
      }
      FeatureIndex.groups.forEach { g ->
        group(g.title) {
          FeatureIndex.items(g).forEachIndexed { i, f -> if (i > 0) Divider(58.dp); FeatureRow(f, FeatureIndex.status(f.id, facts)) }
        }
      }
      group { FeatureRow(FeatureIndex.item("settings")) }
    } else {
      val hits = FeatureIndex.search(query)
      if (hits.isEmpty()) item {
        EmptyHint("No features match", "magnifyingglass", "Try another word, or look for “$query” in your transactions.", "Search Transactions") {
          Ui.push(Route.SearchAll(query))
        }
      } else {
        group { hits.forEachIndexed { i, f -> if (i > 0) Divider(58.dp); FeatureRow(f) } }
        group {
          PRow("Search transactions for “$query”", titleColor = C.accent, leading = { Icon2("magnifyingglass") }, chevron = true,
            onClick = { Ui.push(Route.SearchAll(query)) })
        }
      }
    }
  }
}

/** Icon, name, and what it's doing now (or what it's for, until it's used). Tapping opens the feature. */
@Composable fun FeatureRow(item: FeatureIndex.Item, status: FeatureIndex.Status? = null) {
  val color = when (status?.tone) {
    FeatureIndex.Tone.Good -> C.income; FeatureIndex.Tone.Bad -> C.expense; FeatureIndex.Tone.Accent -> C.accent; else -> C.secondary
  }
  Row(Modifier.fillMaxWidth().clickable(onClickLabel = item.title) { FeatureNav.open(item.id) }.heightIn(min = 58.dp)
    .padding(horizontal = 16.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
    CategoryBadge(item.icon, item.color, 30.dp)
    Spacer(Modifier.width(12.dp))
    Column(Modifier.weight(1f)) {
      // Wraps at big font sizes instead of cutting off.
      Text(item.title, style = T.body, color = C.label)
      Text(status?.text ?: item.subtitle, style = T.footnote, color = color)
    }
    Icon(Sym.of("chevron.right"), null, tint = C.tertiary, modifier = Modifier.padding(start = 8.dp).size(14.dp))
  }
}

/** Where each feature opens (same ids as iOS FeatureNav). */
object FeatureNav {
  fun route(id: String): Route? = when (id) {
    "sayIt" -> Route.Capture("voice"); "screenshots" -> Route.Capture("screenshot"); "autoCapture" -> Route.AutoCapture
    "import" -> Route.Import(); "templates" -> Route.Templates; "shortcuts" -> Route.Shortcuts
    "budgets" -> Route.Budgets; "bills" -> Route.Bills; "subscriptions" -> Route.Subscriptions; "recurring" -> Route.Recurring
    "splits" -> Route.Splits; "loans" -> Route.Loans; "sharing" -> Route.Account
    "ask" -> Route.Ask(); "insights" -> Route.Insights; "calendar" -> Route.Calendar; "recap" -> Route.Recap(-1)
    "netWorth" -> Route.NetWorth; "tags" -> Route.Tags
    "goals" -> Route.Goals; "planning" -> Route.Planning; "converter" -> Route.Converter
    "categories" -> Route.Categories; "backup" -> Route.Backup; "cleanup" -> Route.Cleanup; "accent" -> Route.Accent
    "appIcon" -> Route.AppIcon; "mainCurrency" -> Route.MainCurrency
    "settings", "exportCsv", "theme", "notifications", "privacy", "monthStart" -> Route.Settings
    else -> null
  }

  fun open(id: String) {
    if (id == "homeLayout") { Ui.sheet = Sheet.HomeLayout; return }
    route(id)?.let { Ui.push(it) }
  }
}

/** What Browse says about each feature, from the data. Same rules as iOS BrowseView.makeFacts. */
fun browseFacts(db: Db, alerts: Int): FeatureIndex.Facts {
  val l = Lookups(db)
  val txns = db.liveTxns
  val today = LocalDate.now()
  val nowMs = System.currentTimeMillis()
  val month = Periods.month(today, Prefs.monthStartDay)
  val week = Periods.week(today, Prefs.weekStartDay)
  val budgetTxns = TripMath.budgetTxns(txns, db.trips)
  val progress = Budgets.progress(db.budgets, budgetTxns, l.categories, month, week)
  val paces = Pace.forBudgets(progress, budgetTxns, db.recurringRules, l.categories, month, week, nowMs)
  val balances = Ledger.balances(db.accounts, txns, db.valuations)
  val bills = Bills.upcoming(db.accounts, txns, db.recurringRules, balances, days = 7)
  val subs = db.recurringRules.filter { it.type == "expense" && Subscriptions.isActive(it) }
  val goal = db.goals.firstOrNull { it.archivedAt == null && it.saved < it.target }
  val people = PeopleMoney.summary(db.splitEntries, db.loans, db.loanPayments)
  val me = Cloud.me
  val inbox = me?.let { Cloud.state.unread + Cloud.state.pendingShares(it).size + Cloud.state.pendingSettlements(it).size } ?: 0
  val live = db.trips.filter { it.archivedAt == null }
  val ongoing = TripMath.ongoing(live)
  val next = if (ongoing != null) null else live.filter { (it.startAt ?: 0L) > nowMs }.minByOrNull { it.startAt ?: Long.MAX_VALUE }
  val nextDays = next?.startAt?.let { ChronoUnit.DAYS.between(today, it.toDate()).toInt() }?.takeIf { it <= 60 }
  return FeatureIndex.Facts(
    hidden = Prefs.hideAmounts,
    budgets = db.budgets.size, budgetsOver = progress.count { it.over },
    budgetsHeadingOver = progress.count { !it.over && paces[it.budget.id]?.status == Pace.Status.HeadingOver },
    billsThisWeek = bills.size, billsSoon = bills.count { Bills.daysLeft(it) <= 3 },
    subscriptions = subs.size, subscriptionsMonthly = subs.sumOf { Subscriptions.monthly(it) },
    subscriptionsFound = Subscriptions.detect(db.transactions, db.recurringRules).size,
    recurring = db.recurringRules.count { it.pausedAt == null },
    goalName = goal?.name, goalPercent = goal?.let { if (it.target > 0) Math.round(it.saved * 100.0 / it.target).toInt() else 0 } ?: 0,
    owedToYou = people.owedToYou, youOwe = people.youOwe, splitFriends = db.splitEntries.map { it.friendId }.toSet().size,
    toGetBack = people.toGetBack, toPayBack = people.toPayBack,
    signedIn = Cloud.signedIn, username = Cloud.state.me?.username, inbox = inbox,
    alerts = alerts, autoCaptureOn = Prefs.autoCapture,
    templates = db.templates.size,
    spentThisMonth = Ledger.summary(txns, month).spent,
    lastMonth = if (txns.any { it.occurredAt < month.start })
      Periods.month(-1, Prefs.monthStartDay).start.toDate().month.getDisplayName(TextStyle.FULL, Locale.ENGLISH) else null,
    netWorth = if (db.accounts.any { it.archivedAt == null }) NetWorth.breakdown(db.accounts, balances).total else null,
    tags = txns.flatMap { it.tags.orEmpty() }.toSet().size,
    tripName = ongoing?.name ?: next?.name?.takeIf { nextDays != null },
    tripDays = if (ongoing != null) 0 else nextDays,
  )
}

// ------------------------------------------------------------ Get started (Home)

/** Home's "Get started" card: steps that tick themselves off from your data. Same as iPhone GetStartedSection. */
fun LazyListScope.getStartedGroup(done: Set<String>) {
  group("Get started", trailing = {
    Row(verticalAlignment = Alignment.CenterVertically) {
      Text("${done.size} of ${FeatureIndex.startSteps.size}", style = T.subhead, color = C.secondary)
      Text("Hide", style = T.subhead, color = C.accent,
        modifier = Modifier.clip(CircleShape).clickable(onClickLabel = "Hide Get started") { Prefs.set("getStartedHidden", true) }
          .padding(horizontal = 12.dp, vertical = 10.dp))
    }
  }) {
    FeatureIndex.startSteps.forEachIndexed { i, s ->
      if (i > 0) Divider(54.dp)
      StepRow(s, s.id in done)
    }
  }
}

/** One Get started step: done or not, what it is, and a tap to do it. Wraps at big font sizes. */
@Composable private fun StepRow(s: FeatureIndex.StartStep, ok: Boolean) {
  Row(Modifier.fillMaxWidth().clickable(onClickLabel = s.title) { FeatureNav.open(s.feature) }.heightIn(min = 56.dp)
    .padding(horizontal = 16.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
    Icon(Sym.of(if (ok) "checkmark.circle.fill" else "circle"), if (ok) "Done" else "Not done yet",
      tint = if (ok) C.income else C.tertiary, modifier = Modifier.size(26.dp))
    Spacer(Modifier.width(12.dp))
    Column(Modifier.weight(1f)) {
      Text(s.title, style = T.body, color = if (ok) C.secondary else C.label)
      if (!ok) Text(s.subtitle, style = T.footnote, color = C.secondary)
    }
    Icon(Sym.of("chevron.right"), null, tint = C.tertiary, modifier = Modifier.padding(start = 8.dp).size(14.dp))
  }
}

/** Get started's facts, from the data and this phone. */
fun startDone(db: Db, pendingAlerts: Int, widget: Boolean): Set<String> = FeatureIndex.startDone(FeatureIndex.StartFacts(
  voice = db.liveTxns.any { it.source == "voice" },
  autoCapture = Prefs.autoCapture || pendingAlerts > 0 || db.liveTxns.any { it.source == "sms" },
  budget = db.budgets.isNotEmpty(), split = db.splitEntries.isNotEmpty(), widget = widget))

// ------------------------------------------------------------ Shortcuts & Widgets

/** Ways in without opening the app, each one tap to add (the iPhone page explains its Action Button and controls). */
object Widgets {
  /** A widget, a tile or a pinned Say It shortcut is on this phone. */
  fun onPhone(ctx: Context): Boolean = Prefs.tileAdded ||
    runCatching { AppWidgetManager.getInstance(ctx).getAppWidgetIds(ComponentName(ctx, SpendingWidgetReceiver::class.java)).isNotEmpty() }.getOrDefault(false) ||
    runCatching { androidx.core.content.pm.ShortcutManagerCompat.getShortcuts(ctx, androidx.core.content.pm.ShortcutManagerCompat.FLAG_MATCH_PINNED).isNotEmpty() }.getOrDefault(false)

  fun addTile(ctx: Context, cls: Class<*>, label: String, icon: Int) {
    if (Build.VERSION.SDK_INT >= 33) {
      val bar = ctx.getSystemService(android.app.StatusBarManager::class.java)
      if (bar != null) {
        bar.requestAddTileService(ComponentName(ctx, cls), label, android.graphics.drawable.Icon.createWithResource(ctx, icon), ctx.mainExecutor) { r ->
          if (r == android.app.StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ADDED || r == android.app.StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ALREADY_ADDED) {
            Prefs.set("tileAdded", true)
            Ui.show("$label is in Quick Settings")
          }
        }
        return
      }
    }
    Ui.show("Swipe down twice, tap the pencil, then drag in $label")
  }

  fun pinWidget(ctx: Context) {
    val m = AppWidgetManager.getInstance(ctx)
    if (m.isRequestPinAppWidgetSupported) m.requestPinAppWidget(ComponentName(ctx, SpendingWidgetReceiver::class.java), null, null)
    else Ui.show("Touch and hold your home screen, then Widgets › Paisa Pulse")
  }

  fun pinSayIt(ctx: Context) {
    val sc = androidx.core.content.pm.ShortcutInfoCompat.Builder(ctx, "say-it-pinned").setShortLabel("Say It")
      .setIcon(androidx.core.graphics.drawable.IconCompat.createWithResource(ctx, android.R.drawable.ic_btn_speak_now))
      .setIntent(Intent(Intent.ACTION_VIEW, Uri.parse("paisapulse://capture?mode=voice"), ctx, com.paisapulse.app.MainActivity::class.java)).build()
    if (!androidx.core.content.pm.ShortcutManagerCompat.requestPinShortcut(ctx, sc, null)) Ui.show("Your launcher doesn't allow adding shortcuts")
  }
}

@Composable fun ShortcutsScreen() {
  val ctx = LocalContext.current
  PScreen("Shortcuts & Widgets", back = true) {
    group("Without opening the app", footer = "Quick Settings is two swipes down from the top of the screen.") {
      HowRow("Say It tile", "Tap it in Quick Settings and speak.", "mic.fill", "#FF2D55", add = true) {
        Widgets.addTile(ctx, SayItTile::class.java, "Say It", R.drawable.ic_tile_mic)
      }
      Divider(58.dp)
      HowRow("Add Expense tile", "Opens Quick Add from anywhere.", "plus", "#5E5CE6", add = true) {
        Widgets.addTile(ctx, AddExpenseTile::class.java, "Add Expense", R.drawable.ic_tile_add)
      }
      Divider(58.dp)
      HowRow("Home screen widget", "This month's spending, with a Say It button.", "apps.iphone", "#5856D6", add = true) { Widgets.pinWidget(ctx) }
      Divider(58.dp)
      HowRow("Say It on your home screen", "An icon that starts listening as it opens.", "mic.fill", "#AF52DE", add = true) { Widgets.pinSayIt(ctx) }
    }
    group("From other apps") {
      HowRow("Share a screenshot", "In GPay, PhonePe or your bank app, share the payment screenshot to Paisa Pulse.", "square.and.arrow.up", "#AF52DE")
      Divider(58.dp)
      HowRow("Bank messages", "SMS and payment notifications, checked by you before they're added.", "message.badge.filled.fill", "#34C759") {
        Ui.push(Route.AutoCapture)
      }
      Divider(58.dp)
      HowRow("App icon", "Touch and hold the Paisa Pulse icon for Say It, Add Expense, Add Income and From Screenshots.", "hand.tap.fill", "#007AFF")
    }
  }
}

/** One way in, with how to set it up; [add] shows an Add button that does it. */
@Composable private fun HowRow(title: String, text: String, icon: String, color: String, add: Boolean = false, onClick: (() -> Unit)? = null) {
  val m = if (onClick != null) Modifier.clickable(onClickLabel = if (add) "Add $title" else title, onClick = onClick) else Modifier
  Row(Modifier.fillMaxWidth().then(m).heightIn(min = 58.dp).padding(horizontal = 16.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
    CategoryBadge(icon, color, 30.dp)
    Spacer(Modifier.width(12.dp))
    Column(Modifier.weight(1f)) {
      Text(title, style = T.body, color = C.label)
      Text(text, style = T.footnote, color = C.secondary)
    }
    if (add) Text("Add", style = T.subhead.copy(fontWeight = FontWeight.SemiBold), color = Color.White,
      modifier = Modifier.padding(start = 8.dp).clip(CircleShape).background(C.accent).padding(horizontal = 14.dp, vertical = 6.dp)
        .semantics { contentDescription = "Add" })
    else if (onClick != null) Icon(Sym.of("chevron.right"), null, tint = C.tertiary, modifier = Modifier.padding(start = 8.dp).size(14.dp))
  }
}
