import SwiftData
import SwiftUI
import TipKit

/// The features hub (the fourth tab). Every feature is grouped by what it's for, each row says what it's doing now,
/// and one search covers features and settings. Settings sits behind the gear.
/// The list itself is FeatureIndex.swift; Android's twin is ui/screens/Browse.kt.
struct BrowseView: View {
  @Environment(Router.self) private var router
  @Environment(\.openURL) private var openURL
  @Environment(\.scenePhase) private var scenePhase
  @Query(filter: #Predicate<Txn> { $0.deletedAt == nil }, sort: \Txn.occurredAt, order: .reverse) private var txns: [Txn]
  @Query(sort: \Account.sortOrder) private var accounts: [Account]
  @Query(sort: \Category.sortOrder) private var categories: [Category]
  @Query private var budgets: [Budget]
  @Query(sort: \RecurringRule.nextAt) private var rules: [RecurringRule]
  @Query(sort: \Goal.createdAt) private var goals: [Goal]
  @Query private var templates: [TxnTemplate]
  @Query private var valuations: [Valuation]
  @Query(sort: \Trip.startAt) private var trips: [Trip]
  @Query private var splitEntries: [SplitEntry]
  @Query private var loans: [Loan]
  @Query private var loanPayments: [LoanPayment]
  @AppStorage(PrefKey.monthStartDay, store: AppGroup.defaults) private var monthStartDay = 1
  @AppStorage(PrefKey.weekStartDay, store: AppGroup.defaults) private var weekStartDay = 2
  @AppStorage(PrefKey.hideAmounts, store: AppGroup.defaults) private var hidden = false
  @State private var query = ""
  @State private var alerts = 0
  @State private var updates = UpdateChecker.shared
  @State private var pi = PiInstaller.shared
  @State private var cloud = Cloud.shared

  var body: some View {
    let q = query.trimmingCharacters(in: .whitespaces)
    List {
      if q.isEmpty {
        Section { TipView(BrowseTip()) }
        updateSection
        // Worked out only while the list shows (not while typing a search).
        let facts = makeFacts()
        ForEach(FeatureIndex.Group.allCases) { group in
          Section(group.title) {
            ForEach(FeatureIndex.items(in: group)) { item in
              FeatureLink(item: item, status: FeatureIndex.status(item.id, facts))
            }
          }
        }
        if let settings = FeatureIndex.item("settings") {
          Section { FeatureLink(item: settings) }
        }
      } else {
        let hits = FeatureIndex.search(q)
        if hits.isEmpty {
          ContentUnavailableView {
            Label("No features match", systemImage: "magnifyingglass")
          } description: {
            Text("Try another word, or look for \u{201C}\(q)\u{201D} in your transactions.")
          } actions: {
            NavigationLink("Search Transactions", value: NavRoute.searchAll(q))
          }
        } else {
          Section { ForEach(hits) { FeatureLink(item: $0) } }
          Section {
            NavigationLink(value: NavRoute.searchAll(q)) {
              Label("Search transactions for \u{201C}\(q)\u{201D}", systemImage: "magnifyingglass")
            }
          }
        }
      }
    }
    .navigationTitle("Browse")
    .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Features and settings")
    .onChange(of: query) { _, new in if !new.isEmpty { BrowseTip().invalidate(reason: .actionPerformed) } }
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        NavigationLink(value: NavRoute.settings) { Image(systemName: "gearshape") }
          .accessibilityLabel("Settings")
      }
    }
    .task { _ = await updates.check(); if pi.connected { await pi.refresh() } }
    .onAppear { alerts = PendingAlerts.all().count }
    .onChange(of: scenePhase) { _, p in if p == .active { alerts = PendingAlerts.all().count } }
    .onChange(of: router.capture) { _, open in if !open { alerts = PendingAlerts.all().count } }
  }

  /// A new build, at the top while there is one (Settings has it too).
  @ViewBuilder private var updateSection: some View {
    if let a = updates.available {
      Section {
        Button {
          if pi.connected { Task { await pi.installNow(expecting: a.build) } } else { updates.install(openURL) }
        } label: {
          HStack(spacing: 12) {
            CategoryBadge(icon: "arrow.down.circle.fill", color: "#34C759", size: 30)
            VStack(alignment: .leading, spacing: 1) {
              Text(pi.connected ? "Install Build \(a.build) Now" : "Software Update").foregroundStyle(Color.primary)
              Text(pi.connected ? "Your Pi installs it over this one. Your data stays." : "Build \(a.build) is ready. Your data stays.")
                .font(.footnote).foregroundStyle(Color.secondary)
            }
            Spacer()
            if pi.busy { ProgressView() }
          }
        }
        .disabled(pi.busy)
      }
    }
  }

  private func makeFacts() -> FeatureIndex.Facts {
    var f = FeatureIndex.Facts()
    f.hidden = hidden
    let lookups = Lookups(accounts: accounts, categories: categories)
    let month = Periods.month(containing: .now, startDay: monthStartDay)
    let week = Periods.week(containing: .now, firstWeekday: weekStartDay)
    let budgetTxns = TripMath.budgetTxns(txns, trips: trips)
    let progress = Budgets.progress(budgets, txns: budgetTxns, categories: lookups.categories, month: month, week: week)
    let paces = Pace.forBudgets(progress, txns: budgetTxns, rules: rules, categories: lookups.categories, month: month, week: week)
    f.budgets = budgets.count
    f.budgetsOver = progress.filter(\.over).count
    f.budgetsHeadingOver = progress.filter { !$0.over && paces[$0.budget.id]?.status == .headingOver }.count
    let balances = Ledger.balances(accounts: accounts, txns: txns, valuations: valuations)
    let bills = Bills.upcoming(accounts: accounts, txns: txns, rules: rules, balances: balances, days: 7)
    f.billsThisWeek = bills.count
    f.billsSoon = bills.filter { Bills.daysLeft($0) <= 3 }.count
    let subs = rules.filter { $0.type == .expense && Subscriptions.isActive($0) }
    f.subscriptions = subs.count
    f.subscriptionsMonthly = subs.reduce(0) { $0 + Subscriptions.monthly($1) }
    f.subscriptionsFound = Subscriptions.detect(txns, rules: rules).count
    f.recurring = rules.filter { $0.pausedAt == nil }.count
    if let g = goals.first(where: { $0.archivedAt == nil && $0.saved < $0.target }) {
      f.goalName = g.name
      f.goalPercent = g.target > 0 ? Int((Double(g.saved) / Double(g.target) * 100).rounded()) : 0
    }
    let people = PeopleMoney.summary(entries: splitEntries, loans: loans, payments: loanPayments)
    f.owedToYou = people.owedToYou
    f.youOwe = people.youOwe
    f.toGetBack = people.toGetBack
    f.toPayBack = people.toPayBack
    f.splitFriends = Set(splitEntries.map(\.friendId)).count
    f.signedIn = cloud.signedIn
    f.username = cloud.state.me?.username
    f.inbox = cloud.badge
    f.alerts = alerts
    f.autoCaptureOn = txns.contains { $0.source == "sms" }
    f.templates = templates.count
    f.spentThisMonth = Ledger.summary(txns, in: month).spent
    if txns.contains(where: { $0.occurredAt < month.start }) {
      f.lastMonth = Periods.month(offset: -1, startDay: monthStartDay).start.formatted(.dateTime.month(.wide))
    }
    if accounts.contains(where: { $0.archivedAt == nil }) {
      f.netWorth = NetWorth.breakdown(accounts: accounts, balances: balances).total
    }
    f.tags = Set(txns.flatMap(\.tags)).count
    let live = trips.filter { $0.archivedAt == nil }
    if let t = TripMath.ongoing(live) {
      f.tripName = t.name
      f.tripDays = 0
    } else if let t = live.filter({ ($0.startAt ?? .distantPast) > .now }).min(by: { ($0.startAt ?? .distantFuture) < ($1.startAt ?? .distantFuture) }),
              let start = t.startAt {
      let cal = Calendar.current
      let days = cal.dateComponents([.day], from: cal.startOfDay(for: .now), to: cal.startOfDay(for: start)).day ?? 0
      if days <= 60 {
        f.tripName = t.name
        f.tripDays = days
      }
    }
    return f
  }
}

/// A feature row that opens the feature: a value route (so it works from any tab's stack) or, for Say It and
/// screenshots, the capture sheet.
struct FeatureLink: View {
  let item: FeatureIndex.Item
  var status: FeatureIndex.Status? = nil
  @Environment(Router.self) private var router

  var body: some View {
    if let route = FeatureNav.route(item.id) {
      NavigationLink(value: route) { FeatureRow(item: item, status: status) }
    } else {
      Button { FeatureNav.run(item.id, router: router) } label: { FeatureRow(item: item, status: status) }
    }
  }
}

/// Icon, name, and what it's doing now (or what it's for, until it's used).
struct FeatureRow: View {
  let item: FeatureIndex.Item
  var status: FeatureIndex.Status? = nil

  var body: some View {
    HStack(spacing: 12) {
      CategoryBadge(icon: item.icon, color: item.color, size: 30)
      // Plain colours, not .primary/.secondary: inside a Button those resolve to the tint.
      VStack(alignment: .leading, spacing: 1) {
        Text(item.title).foregroundStyle(Color.primary)
        Text(status?.text ?? item.subtitle)
          .font(.footnote)
          .foregroundStyle(toneColor)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .padding(.vertical, 1)
    .accessibilityElement(children: .combine)
  }

  private var toneColor: Color {
    switch status?.tone ?? .neutral {
    case .good: Color.income
    case .bad: Color.expense
    case .accent: Color.accentColor
    case .neutral: Color.secondary
    }
  }
}

/// Where each feature opens.
enum FeatureNav {
  static func route(_ id: String) -> NavRoute? {
    switch id {
    case "autoCapture": .autoCapture
    case "import": .importStatement
    case "templates": .templates
    case "shortcuts": .shortcuts
    case "budgets": .budgets
    case "bills": .bills
    case "subscriptions": .subscriptions
    case "recurring": .recurring
    case "splits": .splits
    case "loans": .loans
    case "sharing": .profile
    case "ask": .ask(nil)
    case "insights": .insights("month")
    case "calendar": .calendar
    case "recap": .recap(-1)
    case "netWorth": .netWorth
    case "tags": .tags
    case "goals": .goals
    case "planning": .planning
    case "converter": .converter
    case "categories": .categories
    case "backup": .backup
    case "cleanup": .cleanup
    case "accent": .accentColor
    case "appIcon": .appIcon
    case "homeLayout": .homeLayout
    case "mainCurrency": .mainCurrency
    case "settings", "exportCsv", "theme", "notifications", "privacy", "monthStart": .settings
    default: nil
    }
  }

  /// Features that open a sheet rather than a screen.
  static func run(_ id: String, router: Router) {
    switch id {
    case "sayIt":
      router.captureMode = "voice"
      router.capture = true
    case "screenshots":
      router.captureMode = "screenshot"
      router.capture = true
    default:
      break
    }
  }
}
