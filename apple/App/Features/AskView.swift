import SwiftData
import SwiftUI
import TipKit
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Ask about your money: typed or spoken, answered on this iPhone from your own entries (Ask.swift).
/// When the rules don't understand the wording, Apple's on-device model (Apple Intelligence) works out what you
/// meant; the numbers still come from Ask.answer. Nothing leaves the phone. Same screen as Android's AskScreen.
struct AskView: View {
  var initial: String?
  @Query(filter: #Predicate<Txn> { $0.deletedAt == nil }) private var txns: [Txn]
  @Query(sort: \Category.sortOrder) private var categories: [Category]
  @Query(sort: \Account.sortOrder) private var accounts: [Account]
  @Query private var budgets: [Budget]
  @Query(sort: \Friend.name) private var friends: [Friend]
  @Query private var entries: [SplitEntry]
  @Query private var loans: [Loan]
  @Query private var loanPayments: [LoanPayment]
  @Query private var rules: [RecurringRule]
  @AppStorage(PrefKey.hideAmounts, store: AppGroup.defaults) private var hidden = false
  @State private var q = ""
  @State private var answer: Ask.Answer?
  @State private var usedAI = false
  @State private var thinking = false
  @State private var speech = SpeechListener()
  @FocusState private var focused: Bool

  private var data: Ask.DataSet {
    Ask.DataSet(txns: txns, categories: categories, accounts: accounts, budgets: budgets, friends: friends, entries: entries,
                loans: loans, loanPayments: loanPayments, rules: rules)
  }

  var body: some View {
    let lookups = Lookups(accounts: accounts, categories: categories)
    List {
      Section {
        HStack(spacing: 10) {
          TextField("Ask about your money", text: $q, axis: .vertical)
            .lineLimit(1...3)
            .focused($focused)
            .submitLabel(.search)
            .onSubmit { run() }
          Button { speech.toggle() } label: {
            Image(systemName: speech.listening ? "stop.fill" : "mic.fill")
              .font(.body.weight(.semibold)).foregroundStyle(.white)
              .frame(width: 36, height: 36).background(speech.listening ? Color.red : Color.accentColor, in: Circle())
          }
          .buttonStyle(.plain)
          .accessibilityLabel(speech.listening ? "Stop" : "Speak")
        }
      } footer: {
        if let e = speech.error { Text(e) }
      }
      Section {
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 8) {
            ForEach(Ask.examples, id: \.self) { e in
              Button { q = e; run() } label: {
                Text(e).font(.subheadline).padding(.horizontal, 12).padding(.vertical, 8)
                  .background(Color(.secondarySystemGroupedBackground), in: Capsule())
              }
              .buttonStyle(.pressable)
            }
          }
          .padding(.horizontal, 16)
        }
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
      }
      if thinking {
        Section { HStack { ProgressView(); Text("Working it out on this iPhone…").foregroundStyle(.secondary) } }
      } else if let a = answer {
        Section {
          VStack(alignment: .leading, spacing: 8) {
            if let amt = a.amount, amt != 0 {
              Text(Money.format(abs(amt), hidden: hidden)).font(.system(.largeTitle, design: .rounded).weight(.semibold)).monospacedDigit()
                .rolling(Double(amt))
            }
            Text(a.text).font(.body)
            if usedAI {
              Label("Understood with Apple Intelligence, on this iPhone", systemImage: "sparkles").font(.caption).foregroundStyle(.secondary)
            }
          }
          .padding(.vertical, 4)
        }
        let hits = a.txnIds.prefix(30).compactMap { id in txns.first { $0.id == id } }
        if !hits.isEmpty {
          Section(a.txnIds.count > 30 ? "Latest 30 of \(a.txnIds.count)" : "Entries") {
            ForEach(hits) { t in NavigationLink(value: t) { TxnRow(txn: t, lookups: lookups) } }
          }
        }
      } else {
        Section {} footer: { Text("Answers are worked out on this iPhone from your own entries. Nothing is sent anywhere.") }
      }
    }
    .navigationTitle("Ask")
    .onAppear {
      VoiceTip().invalidate(reason: .actionPerformed)
      speech.onFinish = { said in q = said; run() }
      if let initial, !initial.isEmpty, answer == nil { q = initial; run() } else if initial == nil { focused = true }
    }
    .onChange(of: speech.text) { _, t in if speech.listening { q = t } }
    .onDisappear { speech.stop() }
  }

  private func run() {
    let question = q.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !question.isEmpty else { return }
    focused = false
    let d = data
    let query = Ask.parse(question, d)
    if query.kind == .unknown, AskAI.available {
      thinking = true
      Task {
        let understood = await AskAI.interpret(question, d)
        answer = Ask.answer(understood ?? query, d)
        usedAI = understood != nil
        thinking = false
        Haptic.soft()
      }
    } else {
      answer = Ask.answer(query, d)
      usedAI = false
      Haptic.soft()
    }
  }
}

/// Apple's on-device model turns unusual wording into an Ask.Query (iOS 26, Apple Intelligence phones).
/// It only picks what was asked; Ask.answer works out the numbers.
enum AskAI {
  static var available: Bool {
    #if canImport(FoundationModels)
    if #available(iOS 26.0, *) { return SystemLanguageModel.default.isAvailable }
    #endif
    return false
  }

  @MainActor static func interpret(_ question: String, _ d: Ask.DataSet) async -> Ask.Query? {
    #if canImport(FoundationModels)
    if #available(iOS 26.0, *) {
      let cats = d.categories.filter { $0.archivedAt == nil }.map(\.name)
      let accts = d.accounts.filter { $0.archivedAt == nil && $0.id != LoanMoney.accountId }.map(\.name)
      let people = d.friends.map(\.name)
      let instructions = """
        You turn a question about the user's own spending into fields. Indian English and Hinglish are common \
        ("kharcha" = spent, "kal" = yesterday, "is mahine" = this month). Use only the names given; leave a field empty if unsure.
        Categories: \(cats.joined(separator: ", ")).
        Accounts: \(accts.joined(separator: ", ")).
        People: \(people.joined(separator: ", ")).
        """
      do {
        let session = LanguageModelSession(instructions: instructions)
        let r = try await session.respond(to: question, generating: AskIntent.self)
        let i = r.content
        guard let kind = Ask.Kind(rawValue: i.kind), kind != .unknown else { return nil }
        let now = Date.now
        let base = Ask.parse("", d, now: now)
        let period = Ask.period(i.period, now: now) ?? base.period
        func id<T>(_ items: [T], _ name: String, _ key: (T) -> String, _ value: (T) -> String) -> String? {
          let n = name.trimmingCharacters(in: .whitespaces).lowercased()
          guard !n.isEmpty else { return nil }
          return items.first { key($0).lowercased() == n }.map(value)
        }
        let payees = Set(d.txns.compactMap(\.payee))
        let payee = payees.first { $0.lowercased() == i.payee.trimmingCharacters(in: .whitespaces).lowercased() }
        return Ask.Query(kind: kind, period: period,
                         categoryId: id(d.categories, i.category, \.name, \.id), payee: payee,
                         accountId: id(d.accounts, i.account, \.name, \.id), friendId: id(d.friends, i.person, \.name, \.id))
      } catch {
        return nil
      }
    }
    #endif
    return nil
  }
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable
struct AskIntent {
  @Guide(description: "What is asked: spent, earned, biggest, count (how many times), budget, pace (where spending will land at this rate / will I stay within budget), owed (who owes whom), balance, or unknown",
         .anyOf(["spent", "earned", "biggest", "count", "budget", "pace", "owed", "balance", "unknown"]))
  var kind: String
  @Guide(description: "One of the user's category names, or empty")
  var category: String
  @Guide(description: "A shop, app or person paid, as written, or empty")
  var payee: String
  @Guide(description: "One of the user's account names, or empty")
  var account: String
  @Guide(description: "One of the user's people, or empty")
  var person: String
  @Guide(description: "The time asked about", .anyOf(["today", "yesterday", "this week", "last week", "this month", "last month",
                                                       "this year", "last year", "last 7 days", "last 30 days", "all time"]))
  var period: String
}
#endif
