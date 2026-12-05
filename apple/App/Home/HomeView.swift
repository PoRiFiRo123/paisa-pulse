import SwiftData
import SwiftUI
import TipKit

struct HomeView: View {
  @Environment(Router.self) private var router
  @Environment(\.scenePhase) private var scenePhase
  @State private var pendingAlerts = 0
  @Environment(\.modelContext) private var context
  @Query(filter: #Predicate<Txn> { $0.deletedAt == nil }, sort: \Txn.occurredAt, order: .reverse) private var txns: [Txn]
  @Query(sort: \Account.sortOrder) private var accounts: [Account]
  @Query(sort: \Category.sortOrder) private var categories: [Category]
  @Query private var budgets: [Budget]
  @Query(sort: \RecurringRule.nextAt) private var rules: [RecurringRule]
  @Query(sort: \Goal.createdAt) private var goals: [Goal]
  @Query(sort: \TxnTemplate.sortOrder) private var templates: [TxnTemplate]
  @Query private var valuations: [Valuation]
  @Query(sort: \Trip.startAt) private var trips: [Trip]
  @Query private var tripItems: [TripItem]
  @Query private var tripWallets: [TripWallet]
  @Query private var splitEntries: [SplitEntry]
  @Query private var loans: [Loan]
  @Query private var loanPayments: [LoanPayment]
  @AppStorage(PrefKey.monthStartDay, store: AppGroup.defaults) private var monthStartDay = 1
  @AppStorage(PrefKey.weekStartDay, store: AppGroup.defaults) private var weekStartDay = 2
  @AppStorage(PrefKey.hideAmounts, store: AppGroup.defaults) private var hidden = false
  @AppStorage(PrefKey.homeOrder, store: AppGroup.defaults) private var homeOrder = ""
  @AppStorage(PrefKey.homeHidden, store: AppGroup.defaults) private var homeHidden = ""
  @AppStorage(PrefKey.lastAccountId, store: AppGroup.defaults) private var lastAccountId = ""
  @AppStorage(PrefKey.getStartedHidden, store: AppGroup.defaults) private var startHidden = false
  @AppStorage(PrefKey.hasWidget, store: AppGroup.defaults) private var hasWidget = false
  @State private var editingLayout = false


  /// "Due today", "Due tomorrow", "Due in 9 days" (same wording as Android).
  static func dueText(_ d: Date) -> String {
    let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: .now), to: Calendar.current.startOfDay(for: d)).day ?? 0
    return days <= 0 ? "Due today" : days == 1 ? "Due tomorrow" : "Due in \(days) days"
  }
  var body: some View {
    let lookups = Lookups(accounts: accounts, categories: categories)
    let month = Periods.month(containing: .now, startDay: monthStartDay)
    let off = HomeSections.hidden(homeHidden)
    let start = startDone
    List {
      if pendingAlerts > 0 {
        Section {
          Button { router.captureMode = "alerts"; router.capture = true } label: {
            Label("\(pendingAlerts) bank message\(pendingAlerts == 1 ? "" : "s") to review", systemImage: "message.badge.filled.fill")
              .font(.subheadline.weight(.semibold))
          }
        }
      }
      ForEach(homeKeys(off: off, start: start), id: \.self) { key in
        section(key, lookups: lookups, month: month, start: start)
      }
      Section {
        Button { editingLayout = true } label: { Label("Edit Home Screen", systemImage: "square.grid.2x2") }
          .frame(maxWidth: .infinity).font(.subheadline)
      }
      .listRowBackground(Color.clear)
    }
    .navigationTitle(month.start.formatted(.dateTime.month(.wide)))
    .toolbar {
      ToolbarItem(placement: .topBarLeading) {
        NavigationLink(value: NavRoute.calendar) { Image(systemName: "calendar") }
          .accessibilityLabel("Calendar")
      }
      // Voice: tap to say entries; hold for Ask.
      ToolbarItem(placement: .topBarTrailing) {
        Menu {
          Button { sayIt() } label: { Label("Say It", systemImage: "mic") }
          Button {
            VoiceTip().invalidate(reason: .actionPerformed)
            router.handle(url: URL(string: "paisapulse://open/ask")!)
          } label: { Label("Ask About Your Money", systemImage: "sparkles") }
        } label: {
          Image(systemName: "mic.fill")
        } primaryAction: { sayIt() }
        .accessibilityLabel("Say It")
        .accessibilityHint("Hold for Ask")
        .popoverTip(VoiceTip())
      }
      // One tap hides every amount in the app (and in the app switcher).
      ToolbarItem(placement: .topBarTrailing) {
        Button { withAnimation(.quick) { hidden.toggle() } } label: {
          Image(systemName: hidden ? "eye.slash" : "eye").contentTransition(.symbolEffect(.replace))
        }
        .accessibilityLabel(hidden ? "Show Amounts" : "Hide Amounts")
        .sensoryFeedback(.selection, trigger: hidden)
      }
    }
    .sheet(isPresented: $editingLayout) { NavigationStack { HomeLayoutView() } }
    .onAppear { pendingAlerts = PendingAlerts.all().count }
    .task { await WidgetPresence.refresh() }
    .onChange(of: scenePhase) { _, p in
      if p == .active {
        pendingAlerts = PendingAlerts.all().count
        Task { await WidgetPresence.refresh() }
      }
    }
    .onChange(of: router.capture) { _, open in if !open { pendingAlerts = PendingAlerts.all().count } }
  }

  private func sayIt() {
    Haptic.soft()
    VoiceTip().invalidate(reason: .actionPerformed)
    router.captureMode = "voice"
    router.capture = true
  }

  /// Get started's steps already done, from the data (FeatureIndex.startSteps).
  private var startDone: Set<String> {
    FeatureIndex.startDone(.init(voice: txns.contains { $0.source == "voice" },
                                 autoCapture: pendingAlerts > 0 || txns.contains { $0.source == "sms" },
                                 budget: !budgets.isEmpty, split: !splitEntries.isEmpty, widget: hasWidget))
  }

  /// The saved section order, with Get started just under the spending card until it's done or hidden.
  private func homeKeys(off: Set<String>, start: Set<String>) -> [String] {
    var keys = HomeSections.order(homeOrder).filter { !off.contains($0) }
    if !startHidden && start.count < FeatureIndex.startSteps.count {
      keys.insert("start", at: keys.firstIndex(of: "hero").map { $0 + 1 } ?? 0)
    }
    return keys
  }

  @ViewBuilder private func section(_ key: String, lookups: Lookups, month: DateInterval, start: Set<String>) -> some View {
    switch key {
    case "start":
      GetStartedSection(done: start)
    case "trips":
      HomeTripsSection(trips: trips, items: tripItems, wallets: tripWallets, txns: txns, hidden: hidden)
    case "hero":
      let summary = Ledger.summary(txns, in: month)
      let overall = budgets.first { $0.categoryId == nil && $0.period == "monthly" }
      // At this rate: the whole month, budget or not.
      let lastMonth = Pace.history(month, weekly: false, n: 1)[0]
      let pace = Pace.project(txns, inCategory: { _ in true }, rules: rules, period: month, history: Pace.history(month, weekly: false),
                              now: .now, limit: overall?.amount)
      Section {
        HeroCard(summary: summary, budget: overall?.amount, hidden: hidden, pace: pace,
                 lastMonth: Ledger.summary(txns, in: lastMonth).spent).listRowInsets(EdgeInsets())
      }
    case "templates":
      if !templates.isEmpty {
        Section {
          ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
              ForEach(templates) { t in
                Button { quickAdd(t) } label: {
                  VStack(alignment: .leading, spacing: 2) {
                    Label(t.name, systemImage: "bolt.fill").font(.subheadline.weight(.medium)).lineLimit(1)
                    Text(Money.format(t.amount, hidden: hidden)).font(.caption).foregroundStyle(.secondary)
                  }
                  .padding(.vertical, 8).padding(.horizontal, 12)
                  .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.pressable)
              }
            }
            .padding(.vertical, 2)
          }
          .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
        } header: {
          HStack { Text("Quick add"); Spacer(); NavigationLink("Edit", value: NavRoute.templates).font(.subheadline).textCase(nil) }
        } footer: { Text("Tap to add it now. Save more from any transaction › Save as Template.") }
      }
    case "forecast":
      let f = Forecast.monthEnd(accounts: accounts, txns: txns, valuations: valuations, rules: rules, month: month)
      if f.daysLeft > 0 {
        Section("Balance at month end") { ForecastCard(forecast: f, hidden: hidden) }
      }
    case "cards":
      let due = accounts.filter { $0.type == .card && $0.archivedAt == nil && $0.dueDay != nil }.compactMap { a -> (Account, Date, Int)? in
        let d = Cards.nextDue(dueDay: a.dueDay!)
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: .now), to: d).day ?? 99
        let amount = CardStatement.last(account: a, txns: txns).map(\.due) ?? max(0, -(Ledger.balances(accounts: [a], txns: txns)[a.id] ?? 0))
        return days <= 10 && amount > 0 ? (a, d, amount) : nil
      }
      if !due.isEmpty {
        Section("Card bills") {
          ForEach(due, id: \.0.id) { a, d, amount in
            Button { router.add = AddRequest(type: .transfer) } label: {
              HStack(spacing: 12) {
                CategoryBadge(icon: a.icon, color: a.color, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                  Text(a.name).foregroundStyle(.primary)
                  Text(Self.dueText(d)).font(.footnote)
                    .foregroundStyle(d < Date.now.addingTimeInterval(3 * 86_400) ? Color.expense : .secondary)
                }
                Spacer()
                Text(Money.format(amount, hidden: hidden)).fontDesign(.rounded).fontWeight(.semibold).foregroundStyle(.primary)
              }
            }
          }
        }
      }
    case "categories":
      let top = Ledger.byCategory(txns, in: month, categories: lookups.categories).prefix(6)
      if !top.isEmpty {
        Section("Where it went") {
          ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
              ForEach(Array(top), id: \.id) { item in
                let c = lookups.categories[item.id]
                HStack(spacing: 8) {
                  CategoryBadge(icon: c?.icon ?? "questionmark", color: c?.color ?? "#8E8E93", size: 28)
                  VStack(alignment: .leading, spacing: 0) {
                    Text(c?.name ?? "Uncategorised").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    Text(Money.format(item.amount, hidden: hidden)).font(.subheadline.weight(.semibold)).fontDesign(.rounded)
                  }
                }
                .padding(.vertical, 8).padding(.horizontal, 12)
                .background(Color(.tertiarySystemFill), in: Capsule())
              }
            }
            .padding(.vertical, 4)
          }
          .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
          NavigationLink(value: NavRoute.insights("month")) { Label("Insights", systemImage: "chart.bar.xaxis") }
        }
      }
    case "budgets":
      let week = Periods.week(containing: .now, firstWeekday: weekStartDay)
      let budgetTxns = TripMath.budgetTxns(txns, trips: trips)
      let progress = Budgets.progress(budgets, txns: budgetTxns, categories: lookups.categories, month: month, week: week)
      let paces = Pace.forBudgets(progress, txns: budgetTxns, rules: rules, categories: lookups.categories, month: month, week: week)
      if !progress.isEmpty {
        Section {
          ForEach(progress) { p in BudgetRow(progress: p, lookups: lookups, pace: paces[p.budget.id]) }
        } header: {
          HStack { Text("Budgets"); Spacer(); NavigationLink("Edit", value: NavRoute.budgets).font(.subheadline).textCase(nil) }
        }
      }
    case "goals":
      let activeGoals = goals.filter { $0.archivedAt == nil }
      if !activeGoals.isEmpty {
        Section {
          ForEach(activeGoals.prefix(3)) { g in GoalRow(goal: g) }
        } header: {
          HStack { Text("Goals"); Spacer(); NavigationLink("All", value: NavRoute.goals).font(.subheadline).textCase(nil) }
        }
      }
    case "upcoming":
      let upcoming = rules.filter { $0.pausedAt == nil && $0.nextAt < Date.now.addingTimeInterval(7 * 86_400) }.prefix(3)
      if !upcoming.isEmpty {
        Section("Next 7 days") {
          ForEach(Array(upcoming)) { r in
            HStack {
              let c = r.categoryId.flatMap { lookups.categories[$0] }
              CategoryBadge(icon: c?.icon ?? "repeat", color: c?.color ?? "#8E8E93", size: 30)
              VStack(alignment: .leading) {
                Text(r.payee ?? c?.name ?? "Recurring")
                Text(r.nextAt.formatted(.relative(presentation: .named))).font(.footnote).foregroundStyle(.secondary)
              }
              Spacer()
              AmountText(amount: r.amount, type: r.type)
            }
          }
        }
      }
    case "recap":
      // The first week of a month: last month's recap.
      if Calendar.current.dateComponents([.day], from: month.start, to: .now).day ?? 99 < 7,
         txns.contains(where: { $0.occurredAt < month.start }) {
        Section {
          NavigationLink(value: NavRoute.recap(-1)) {
            HStack(spacing: 12) {
              CategoryBadge(icon: "sparkles", color: "#5E5CE6", size: 36)
              VStack(alignment: .leading, spacing: 2) {
                Text("Your \(Periods.month(offset: -1, startDay: monthStartDay).start.formatted(.dateTime.month(.wide))) recap").font(.headline)
                Text("Where it went, your best streak and more").font(.footnote).foregroundStyle(.secondary)
              }
            }
          }
        }
      }
    case "people":
      let pm = PeopleMoney.summary(entries: splitEntries, loans: loans, payments: loanPayments)
      if !pm.isEmpty {
        Section("Splits, Lent & Borrowed") {
          if pm.owedToYou > 0 || pm.youOwe > 0 {
            NavigationLink(value: NavRoute.splits) {
              peopleRow("Splits", "person.2.fill", "#5E5CE6", owed: pm.owedToYou, owe: pm.youOwe, owedLabel: "owed to you", oweLabel: "you owe")
            }
          }
          if pm.toGetBack > 0 || pm.toPayBack > 0 {
            NavigationLink(value: NavRoute.loans) {
              peopleRow("Lent & Borrowed", "arrow.left.arrow.right.circle.fill", "#FF9500", owed: pm.toGetBack, owe: pm.toPayBack, owedLabel: "to get back", oweLabel: "to pay back")
            }
          }
        }
      }
    case "recent":
      Section {
        if txns.isEmpty {
          EmptyHint(title: "No transactions yet", icon: "indianrupeesign.circle",
                    message: "Tap + to add what you spent. It takes two taps.")
        }
        ForEach(txns.prefix(8)) { t in
          NavigationLink(value: t) { TxnRow(txn: t, lookups: lookups) }
            .txnActions(t)
        }
      } header: {
        HStack {
          Text("Recent"); Spacer()
          Button("See all") { router.tab = .activity }.font(.subheadline).textCase(nil)
        }
      }
    default:
      EmptyView()
    }
  }

  private func quickAdd(_ t: TxnTemplate) { TemplateAdd.run(t, context: context, router: router) }


  private func peopleRow(_ title: String, _ icon: String, _ color: String, owed: Int, owe: Int, owedLabel: String, oweLabel: String) -> some View {
    HStack(spacing: 12) {
      CategoryBadge(icon: icon, color: color, size: 30)
      Text(title)
      Spacer()
      VStack(alignment: .trailing, spacing: 1) {
        if owed > 0 { Text("\(Money.format(owed, hidden: hidden)) \(owedLabel)").font(.subheadline.weight(.semibold)).foregroundStyle(Color.income) }
        if owe > 0 { Text("\(Money.format(owe, hidden: hidden)) \(oweLabel)").font(.subheadline.weight(.semibold)).foregroundStyle(Color.expense) }
      }
    }
  }
}

/// The + in the toolbar: tap for an expense, long-press for income or a transfer.
struct AddButton: View {
  @Environment(Router.self) private var router
  var body: some View {
    Menu {
      Button { router.add = AddRequest(type: .income) } label: { Label("Income", systemImage: "arrow.down.left") }
      Button { router.add = AddRequest(type: .transfer) } label: { Label("Transfer", systemImage: "arrow.left.arrow.right") }
      Button { router.add = AddRequest(type: .expense) } label: { Label("Expense", systemImage: "arrow.up.right") }
      Divider()
      Button { router.captureMode = "screenshot"; router.capture = true } label: { Label("From Screenshots", systemImage: "photo.on.rectangle") }
    } label: {
      Image(systemName: "plus").fontWeight(.semibold)
    } primaryAction: {
      router.add = AddRequest(type: .expense)
    }
    .accessibilityLabel("Add expense")
  }
}

/// One card, one ring: this month's spending against the budget (or income when there's no budget).
struct HeroCard: View {
  let summary: Ledger.Summary
  let budget: Int?
  let hidden: Bool
  /// Where the month lands at this rate (Pace.swift), shown with or without a budget.
  var pace: Pace.Result? = nil
  var lastMonth: Int? = nil
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    let base = budget ?? summary.income
    let ratio = base > 0 ? min(Double(summary.spent) / Double(base), 1.5) : 0
    // The biggest text sizes stack everything, so nothing gets squeezed beside the ring.
    let big = typeSize.isAccessibilitySize
    let row = big ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(HStackLayout(alignment: .center, spacing: 18))
    let stats = big ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 16))
    VStack(alignment: .leading, spacing: 14) {
      row {
        VStack(alignment: .leading, spacing: 10) {
          Text("Spent this month").font(.subheadline).foregroundStyle(.secondary)
          Text(Money.format(summary.spent, hidden: hidden))
            .font(.system(size: 40, weight: .bold, design: .rounded)).monospacedDigit()
            .minimumScaleFactor(0.5).lineLimit(1)
            .rolling(summary.spent)
          stats {
            stat("Income", summary.income, .income)
            // Saved / overspent only mean something once money came in; before that, what's left of the budget.
            if summary.income > 0 {
              stat(summary.saved >= 0 ? "Saved" : "Overspent", abs(summary.saved), summary.saved >= 0 ? .primary : .expense)
            } else if let budget {
              stat(budget >= summary.spent ? "Left" : "Over", abs(budget - summary.spent), budget >= summary.spent ? .primary : .expense)
            }
          }
        }
        Spacer(minLength: 0)
        if base > 0 {
          ZStack {
            Circle().stroke(Color(.tertiarySystemFill), lineWidth: 10)
            // Where the month lands at this rate, faint ahead of what's spent.
            if let pace, pace.status != .tooEarly {
              Circle().trim(from: 0, to: min(Double(pace.projected) / Double(base), 1))
                .stroke((Double(pace.projected) > Double(base) ? Color.expense : Color.accentColor).opacity(0.28),
                        style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
            }
            Circle().trim(from: 0, to: min(ratio, 1))
              .stroke(ratio > 1 ? Color.expense : Color.accentColor, style: StrokeStyle(lineWidth: 10, lineCap: .round))
              .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
              Text("\(Int((ratio * 100).rounded()))%").font(.headline).fontDesign(.rounded)
              Text(budget != nil ? "of budget" : "of income").font(.caption2).foregroundStyle(.secondary)
            }
            .lineLimit(1).minimumScaleFactor(0.5).padding(.horizontal, 12)
          }
          .frame(width: big ? 128 : 88, height: big ? 128 : 88)
          .animation(.quick, value: ratio)
          .accessibilityElement(children: .combine)
        }
      }
      // Across the whole card, so it never gets cut off beside the ring.
      if !hidden, let pace, let line = Pace.total(pace, lastPeriod: lastMonth) {
        Label(line, systemImage: "chart.line.uptrend.xyaxis")
          .font(.caption).foregroundStyle(pace.status == .headingOver || pace.status == .over ? Color.expense : .secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    // Full width even when stacked (big text), so the card's background reaches both edges.
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(20)
    .background { LiquidBackground() }
  }

  private func stat(_ label: String, _ value: Int, _ color: Color) -> some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(label).font(.caption).foregroundStyle(.secondary)
      Text(Money.format(value, hidden: hidden)).font(.subheadline.weight(.semibold)).fontDesign(.rounded).foregroundStyle(color)
        .rolling(value)
    }
  }
}

struct BudgetRow: View {
  let progress: Budgets.Progress
  let lookups: Lookups
  /// At this rate: where the period will land (Pace.swift).
  var pace: Pace.Result? = nil
  @AppStorage(PrefKey.hideAmounts, store: AppGroup.defaults) private var hidden = false

  var body: some View {
    let c = progress.budget.categoryId.flatMap { lookups.categories[$0] }
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text(c?.name ?? "Everything").font(.subheadline.weight(.medium))
        if progress.budget.period == "weekly" { Text("weekly").font(.caption).foregroundStyle(.secondary) }
        Spacer()
        Text(progress.over ? "\(Money.format(-progress.left, hidden: hidden)) over" : "\(Money.format(progress.left, hidden: hidden)) left")
          .font(.subheadline).foregroundStyle(progress.over ? Color.expense : .secondary)
          .rolling(progress.left)
      }
      LiquidProgress(value: progress.ratio, tint: progress.over ? Color.expense : progress.ratio > 0.8 ? .orange : Color(hex: c?.color ?? "#5E5CE6"),
                     marker: pace?.marker)
      if let pace {
        HStack(spacing: 6) {
          if let badge = Pace.badge(pace) {
            Text(badge).font(.caption2.weight(.semibold))
              .padding(.horizontal, 6).padding(.vertical, 2)
              .foregroundStyle(paceColor(pace)).background(paceColor(pace).opacity(0.14), in: Capsule())
          }
          if !hidden { Text(Pace.line(pace)).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
        }
        .accessibilityElement(children: .combine)
      }
      if progress.carried != 0 {
        Label(progress.carried > 0 ? "\(Money.format(progress.carried, hidden: hidden)) rolled over from last month"
              : "\(Money.format(-progress.carried, hidden: hidden)) taken off for last month",
              systemImage: "arrow.uturn.forward").font(.caption).foregroundStyle(.secondary)
      }
    }
    .padding(.vertical, 4)
  }

  private func paceColor(_ p: Pace.Result) -> Color {
    switch p.status {
    case .over, .headingOver: return .expense
    case .tight: return .orange
    default: return .income
    }
  }
}
