import SwiftData
import SwiftUI

/// Pushes that must survive their row disappearing.
///
/// A destination-style `NavigationLink { Detail() }` only works while the link itself stays on screen:
/// when the row that pushed a screen is removed (the plan you just created hides Home's "Plan a trip"
/// row, archiving moves a trip to Archived, a repaid loan moves to Settled), SwiftUI's stack gets stuck
/// and the app looks frozen. Value links (`NavigationLink(value: NavRoute.trip(id))`) live in the
/// stack's path instead, so the open screen stays put whatever happens to the list behind it.
/// Every tab's `NavigationStack` registers `navDestinations()` (see `TabStack` in RootView).
///
/// Screens that push value links (Splits, Loans) must themselves be reached by a value link: a
/// destination-style link followed by a value link makes the stack show the same screen twice.
enum NavRoute: Hashable {
  case planning
  case splits
  case loans
  case bills
  case budgets
  case inbox
  case calendar
  /// Ask about your money, optionally with a question already asked.
  case ask(String?)
  case archivedTrips
  /// Link a friend to their Paisa Pulse account (or sign in first).
  case linkFriend(String)
  /// Monthly Recap, `offset` months from this one (-1 = last month).
  case recap(Int)
  case txn(String)
  /// Insights on a period ("week", "month"…).
  case insights(String)
  case trip(String)
  case account(String)
  case loan(String)
  case group(String)
  case friend(String, group: String? = nil)
  // Browse (the features hub) and Settings: every screen they open is a value route, so nothing in their stacks
  // mixes the two link styles.
  case settings
  case shortcuts
  case categories
  case recurring
  case recurringRule(String)
  case subscriptions
  case templates
  case goals
  case netWorth
  case tags
  case tag(String)
  case converter
  case mainCurrency
  case importStatement
  case backup
  case cleanup
  case autoCapture
  /// Your Paisa Pulse account (sign in, profile).
  case profile
  case people
  case accentColor
  case appIcon
  case homeLayout
  /// Transactions from every month that match (Browse: "Search transactions for …").
  case searchAll(String)
}

extension View {
  func navDestinations() -> some View {
    navigationDestination(for: NavRoute.self) { NavRouteView(route: $0) }
      // Registered once per stack here: a second registration for the same type on a pushed screen confuses the stack.
      .navigationDestination(for: Txn.self) { TransactionDetailView(txn: $0) }
  }
}

/// The screen for a route, looked up by id each time it draws.
struct NavRouteView: View {
  let route: NavRoute
  var body: some View {
    switch route {
    case .planning: PlanningView()
    case .splits: SplitsView()
    case .loans: LoansView()
    case .bills: BillsView()
    case .budgets: BudgetsView()
    case .inbox: InboxView()
    case .calendar: CalendarView()
    case .ask(let q): AskView(initial: q)
    case .archivedTrips: ArchivedTripsView()
    case .linkFriend(let id): LinkFriendByID(id: id)
    case .recap(let o): RecapView(offset: o)
    case .txn(let id): TxnByID(id: id)
    case .insights(let k): InsightsView(kind: PeriodKind(rawValue: k) ?? .month)
    case .trip(let id): TripByID(id: id)
    case .account(let id): AccountByID(id: id)
    case .loan(let id): LoanByID(id: id)
    case .group(let id): GroupByID(id: id)
    case .friend(let id, let group): FriendByID(id: id, groupId: group)
    case .settings: SettingsView()
    case .shortcuts: ShortcutsView()
    case .categories: CategoriesView()
    case .recurring: RecurringView()
    case .recurringRule(let id): RecurringByID(id: id)
    case .subscriptions: SubscriptionsView()
    case .templates: TemplatesView()
    case .goals: GoalsView()
    case .netWorth: NetWorthView()
    case .tags: TagsView()
    case .tag(let t): TagDetailView(tag: t)
    case .converter: ConverterView()
    case .mainCurrency: MainCurrencyView()
    case .importStatement: ImportView()
    case .backup: BackupView()
    case .cleanup: CleanupView()
    case .autoCapture: AutoCaptureView()
    case .profile: AccountView()
    case .people: PeopleView()
    case .accentColor: AppearanceColorsView()
    case .appIcon: AppIconPickerView()
    case .homeLayout: HomeLayoutView()
    case .searchAll(let q): SearchView(initial: q)
    }
  }
}

/// Shown if the thing a screen was showing is deleted (here or by a sync) while it's open.
private struct Gone: View {
  let text: String
  var body: some View {
    ContentUnavailableView(text, systemImage: "tray", description: Text("Go back to see the rest."))
  }
}

private struct LinkFriendByID: View {
  @Query private var found: [Friend]
  init(id: String) { _found = Query(filter: #Predicate<Friend> { $0.id == id }) }
  var body: some View {
    if let f = found.first { if Cloud.shared.signedIn { PeopleView(linking: f) } else { AccountView() } }
    else { Gone(text: "This person was removed") }
  }
}

private struct TxnByID: View {
  @Query private var found: [Txn]
  init(id: String) { _found = Query(filter: #Predicate<Txn> { $0.id == id && $0.deletedAt == nil }) }
  var body: some View { if let t = found.first { TransactionDetailView(txn: t) } else { Gone(text: "This transaction was deleted") } }
}

private struct RecurringByID: View {
  @Query private var found: [RecurringRule]
  init(id: String) { _found = Query(filter: #Predicate<RecurringRule> { $0.id == id }) }
  var body: some View { if let r = found.first { RecurringFormView(rule: r) } else { Gone(text: "This was deleted") } }
}

private struct TripByID: View {
  @Query private var found: [Trip]
  init(id: String) { _found = Query(filter: #Predicate<Trip> { $0.id == id }) }
  var body: some View { if let t = found.first { TripDetailView(trip: t) } else { Gone(text: "This plan was deleted") } }
}

private struct AccountByID: View {
  @Query private var found: [Account]
  init(id: String) { _found = Query(filter: #Predicate<Account> { $0.id == id }) }
  var body: some View { if let a = found.first { AccountDetailView(account: a) } else { Gone(text: "This account was deleted") } }
}

private struct LoanByID: View {
  @Query private var found: [Loan]
  init(id: String) { _found = Query(filter: #Predicate<Loan> { $0.id == id }) }
  var body: some View { if let l = found.first { LoanDetailView(loan: l) } else { Gone(text: "This was deleted") } }
}

private struct GroupByID: View {
  @Query private var found: [SplitGroup]
  init(id: String) { _found = Query(filter: #Predicate<SplitGroup> { $0.id == id }) }
  var body: some View { if let g = found.first { GroupDetailView(group: g) } else { Gone(text: "This group was deleted") } }
}

private struct FriendByID: View {
  let groupId: String?
  @Query private var found: [Friend]
  init(id: String, groupId: String?) {
    self.groupId = groupId
    _found = Query(filter: #Predicate<Friend> { $0.id == id })
  }
  var body: some View { if let f = found.first { FriendDetailView(friend: f, groupId: groupId) } else { Gone(text: "This person was removed") } }
}
