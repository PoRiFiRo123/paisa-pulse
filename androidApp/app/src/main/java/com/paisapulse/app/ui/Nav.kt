package com.paisapulse.app.ui

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.paisapulse.app.data.TxnType
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** The four tabs. Browse is the features hub (Settings is inside it); Search is kept for old links. */
enum class Tab { Home, Activity, Accounts, Browse, Search }

sealed interface Route {
  data object Root : Route
  data class TxnDetail(val id: String) : Route
  data class AccountDetail(val id: String) : Route
  data object Insights : Route
  data object Calendar : Route
  data object NetWorth : Route
  data object Categories : Route
  data object Budgets : Route
  data object Recurring : Route
  data object Goals : Route
  data object Splits : Route
  data class Friend(val id: String, val groupId: String? = null) : Route
  data object Backup : Route
  data object Converter : Route
  data object Account : Route
  data class People(val invite: String? = null, val link: String? = null) : Route
  data object Inbox : Route
  data object MainCurrency : Route
  data object Accent : Route
  data object AppIcon : Route
  data object Planning : Route
  data object ArchivedTrips : Route
  data class TripDetail(val id: String) : Route
  data object Subscriptions : Route
  data class Import(val accountId: String? = null) : Route
  data class Capture(val mode: String) : Route
  data class Group(val id: String) : Route
  data object Loans : Route
  data class LoanDetail(val id: String) : Route
  data object Cleanup : Route
  data object Templates : Route
  data object Tags : Route
  data class TagDetail(val tag: String) : Route
  data class Recap(val offset: Int) : Route
  data object AutoCapture : Route
  data object Bills : Route
  /** Insights opened on a period ("week", "month"…), e.g. from the weekly notification. */
  data class InsightsFor(val kind: String) : Route
  /** Ask about your money, optionally with a question already asked (Siri on iPhone, the widget, deep link). */
  data class Ask(val question: String? = null) : Route
  /** Preferences, reached from Browse (the gear, or its last row). */
  data object Settings : Route
  /** Quick Settings tiles, the widget and home-screen shortcuts, each a tap to add. */
  data object Shortcuts : Route
  /** Transactions from every month that match (Browse: "Search transactions for …"). */
  data class SearchAll(val query: String) : Route
}

sealed interface Sheet {
  data class Add(val type: TxnType = TxnType.Expense, val editId: String? = null, val date: Long? = null, val accountId: String? = null, val tripId: String? = null) : Sheet
  data class AccountForm(val id: String?) : Sheet
  data class CategoryForm(val id: String?, val income: Boolean) : Sheet
  data class BudgetForm(val id: String?) : Sheet
  data class RecurringForm(val id: String?, val fromTxn: String? = null) : Sheet
  data class GoalForm(val id: String?) : Sheet
  data class CardForm(val accountId: String, val id: String?) : Sheet
  data class AccountNew(val type: String) : Sheet
  /** "accounts" or "categories:expense" / "categories:income" */
  data class Reorder(val what: String) : Sheet
  data class GroupForm(val id: String?) : Sheet
  data class LoanForm(val id: String?) : Sheet
  /** Ask people who owe you (Messages, QR, link). amounts: friend id → paise. */
  data class Request(val note: String?, val amounts: Map<String, Long>) : Sheet
  /** Settle Up and record the money (SplitMoney). With [entryId]: only the money for a settle-up a friend sent. */
  data class Settle(val items: List<com.paisapulse.app.logic.SettleItem>, val groupId: String? = null, val preferredAccount: String? = null,
    val entryId: String? = null, val note: String = "Settled up") : Sheet
  data object HomeLayout : Sheet
  data class TripForm(val kind: String = "trip", val editId: String? = null) : Sheet
  data class Wallet(val tripId: String) : Sheet
}

data class Toast(val text: String, val undo: (() -> Unit)? = null, val id: Long = System.nanoTime(), val error: Boolean = false)

/** App-wide UI state: tab, per-tab back stacks, the open sheet, the toast. Mirrors the iOS Router. */
object Ui {
  var tab by mutableStateOf(Tab.Home)
  val stacks = Tab.entries.associateWith { mutableStateListOf<Route>(Route.Root) }
  var sheet by mutableStateOf<Sheet?>(null)
  var toast by mutableStateOf<Toast?>(null)
  /** Hidden while Activity is in select mode (its bulk bar takes the space), like iOS. */
  var hideTabBar by mutableStateOf(false)
  /** Screenshots shared to the app from a UPI app, waiting for the capture screen. */
  var sharedImages by mutableStateOf(listOf<android.net.Uri>())
  fun handleShare(intent: android.content.Intent?) {
    val i = intent ?: return
    if (i.type?.startsWith("image/") != true) return
    val uris = when (i.action) {
      android.content.Intent.ACTION_SEND -> listOfNotNull(androidx.core.content.IntentCompat.getParcelableExtra(i, android.content.Intent.EXTRA_STREAM, android.net.Uri::class.java))
      android.content.Intent.ACTION_SEND_MULTIPLE -> androidx.core.content.IntentCompat.getParcelableArrayListExtra(i, android.content.Intent.EXTRA_STREAM, android.net.Uri::class.java).orEmpty()
      else -> emptyList()
    }
    if (uris.isEmpty()) return
    sharedImages = uris.take(10)
    tab = Tab.Home; stacks.getValue(Tab.Home).add(Route.Capture("screenshot"))
  }
  private var toastJob: Job? = null
  private val scope = CoroutineScope(Dispatchers.Main)

  val stack get() = stacks.getValue(tab)
  fun push(r: Route) { stack.add(r) }
  fun pop(): Boolean { if (stack.size > 1) { stack.removeAt(stack.lastIndex); return true }; return false }
  fun select(t: Tab) { if (tab == t) { val s = stacks.getValue(t); while (s.size > 1) s.removeAt(s.lastIndex) }; tab = t }

  /** A problem message: shows like a toast, with an error tap. */
  fun showError(text: String) = show(text, error = true, undo = null)

  // `undo` stays last so `show("…") { undo }` keeps working.
  fun show(text: String, error: Boolean = false, undo: (() -> Unit)? = null) {
    val t = Toast(text, undo, error = error); toast = t
    toastJob?.cancel(); toastJob = scope.launch { delay(5000); if (toast?.id == t.id) toast = null }
  }

  /** paisapulse://add?type=…, paisapulse://tab/<name> */
  fun handle(uri: android.net.Uri?) {
    uri ?: return
    if (uri.scheme != "paisapulse") return
    when (uri.host) {
      "add" -> sheet = Sheet.Add(TxnType.of(uri.getQueryParameter("type")))
      "capture" -> { tab = Tab.Home; stacks.getValue(Tab.Home).add(Route.Capture(uri.getQueryParameter("mode") ?: "screenshot")) }
      "invite" -> { tab = Tab.Browse; stacks.getValue(Tab.Browse).add(Route.People(uri.getQueryParameter("c"))) }
      // paisapulse://open/insights?period=week, /bills, /budgets, /loans, /loan?id=…, /splits, /inbox (notifications)
      "open" -> {
        val r: Route? = when (uri.lastPathSegment) {
          "insights" -> Route.InsightsFor(uri.getQueryParameter("period") ?: "week")
          "ask" -> Route.Ask(uri.getQueryParameter("q"))
          "bills" -> Route.Bills; "budgets" -> Route.Budgets; "loans" -> Route.Loans; "splits" -> Route.Splits; "inbox" -> Route.Inbox
          "loan" -> uri.getQueryParameter("id")?.let { Route.LoanDetail(it) }
          "account" -> uri.getQueryParameter("id")?.let { Route.AccountDetail(it) }
          else -> null
        }
        if (r != null) { sheet = null; tab = Tab.Home; stacks.getValue(Tab.Home).apply { clear(); add(Route.Root); add(r) } }
      }
      "tab" -> when (uri.lastPathSegment) {
        "activity", "search" -> tab = Tab.Activity
        "accounts" -> tab = Tab.Accounts
        "browse" -> tab = Tab.Browse
        // Settings lives in Browse now.
        "settings" -> { tab = Tab.Browse; stacks.getValue(Tab.Browse).apply { clear(); add(Route.Root); add(Route.Settings) } }
        else -> tab = Tab.Home
      }
    }
  }
}
