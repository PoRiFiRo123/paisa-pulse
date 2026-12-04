import AppIntents
import Foundation
import SwiftData

/// "Hey Siri, ask Paisa Pulse" → "How much did I spend on food this month?" → a spoken answer.
/// Runs in the app's process without opening it; worked out on the phone by Ask (and Apple's on-device model
/// for unusual wording). Lives in the app target, so it needs no extra app extension (no free-account slot).
struct AskPaisaPulseIntent: AppIntent {
  static let title: LocalizedStringResource = "Ask Paisa Pulse"
  static let description = IntentDescription("Answers a question about your spending, budgets, balances or who owes you, on this iPhone.")
  static let openAppWhenRun = false

  @Parameter(title: "Question", requestValueDialog: "What do you want to know?") var question: String

  @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
    let context = (Cloud.container ?? Store.makeContainer()).mainContext
    let d = Ask.DataSet(
      txns: (try? context.fetch(FetchDescriptor<Txn>(predicate: #Predicate { $0.deletedAt == nil }))) ?? [],
      categories: (try? context.fetch(FetchDescriptor<Category>())) ?? [],
      accounts: (try? context.fetch(FetchDescriptor<Account>())) ?? [],
      budgets: (try? context.fetch(FetchDescriptor<Budget>())) ?? [],
      friends: (try? context.fetch(FetchDescriptor<Friend>())) ?? [],
      entries: (try? context.fetch(FetchDescriptor<SplitEntry>())) ?? [],
      loans: (try? context.fetch(FetchDescriptor<Loan>())) ?? [],
      loanPayments: (try? context.fetch(FetchDescriptor<LoanPayment>())) ?? [],
      rules: (try? context.fetch(FetchDescriptor<RecurringRule>())) ?? [])
    var query = Ask.parse(question, d)
    if query.kind == .unknown, AskAI.available, let understood = await AskAI.interpret(question, d) { query = understood }
    let text = Ask.answer(query, d).text
    // Siri reads the first lines; keep long budget lists short.
    let spoken = text.split(separator: "\n").prefix(4).joined(separator: ". ")
    return .result(dialog: IntentDialog(stringLiteral: spoken))
  }
}

/// "Hey Siri, log in Paisa Pulse" → "Chai 40 aur auto 120" → both entries added (VoiceParser, same as Say It).
/// Splits, Lent & Borrowed and settle-ups ("dinner 1200 split with Ashwin", "lent Ravi 500") are read back first and saved on "Add".
struct LogSpokenIntent: AppIntent {
  static let title: LocalizedStringResource = "Log Spending"
  static let description = IntentDescription("Adds what you say, e.g. \"chai 40, auto 120\", \"dinner 1200 split with Ashwin and Ravi\" or \"lent Ravi 500\".")
  static let openAppWhenRun = false

  @Parameter(title: "What you spent", requestValueDialog: "What did you spend?") var sentence: String

  @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
    let context = (Cloud.container ?? Store.makeContainer()).mainContext
    let accounts = (try? context.fetch(FetchDescriptor<Account>())) ?? []
    let categories = (try? context.fetch(FetchDescriptor<Category>())) ?? []
    let txns = (try? context.fetch(FetchDescriptor<Txn>(predicate: #Predicate { $0.deletedAt == nil }))) ?? []
    let friends = (try? context.fetch(FetchDescriptor<Friend>())) ?? []
    let people = VoicePeople.People(friends: friends, entries: (try? context.fetch(FetchDescriptor<SplitEntry>())) ?? [],
                                    loans: (try? context.fetch(FetchDescriptor<Loan>())) ?? [],
                                    payments: (try? context.fetch(FetchDescriptor<LoanPayment>())) ?? [])
    let last = AppGroup.defaults.string(forKey: PrefKey.lastAccountId)
    let ctx = CaptureDrafts.context(accounts: accounts, categories: categories, txns: txns, defaultAccountId: last?.isEmpty == false ? last : nil)
    let parsed = VoicePeople.parseAll(sentence, ctx: ctx, data: people)
    let drafts = parsed.drafts.filter { $0.accountId != nil }
    let social = parsed.people.filter { $0.include && $0.amount > 0 }
    guard !drafts.isEmpty || !social.isEmpty else {
      let why = parsed.people.compactMap(\.warning).first
      return .result(dialog: IntentDialog(stringLiteral: why.map { "\($0)." } ?? "I couldn't find an amount. Say it like \"chai 40\"."))
    }
    let lines = drafts.prefix(4).map { "\($0.payee ?? $0.note ?? "entry") \(Money.format($0.amount))" }
      + social.prefix(4).map { "\($0.title.map { "\($0), " } ?? "")\(VoicePeople.describe($0, friends)), \(Money.format($0.amount))" }
    let said = lines.joined(separator: "; ")
    if !social.isEmpty {
      // Review first: Siri reads it back and waits for "Add" (cancelling throws, so nothing is saved).
      try await requestConfirmation(result: .result(dialog: IntentDialog(stringLiteral: "\(said). Add it?")), confirmationActionName: .add)
    }
    for d in drafts {
      context.insert(Txn(type: d.type, amount: d.amount, accountId: d.accountId!, toAccountId: d.toAccountId, categoryId: d.categoryId,
                         payee: d.payee, note: d.note, occurredAt: d.occurredAt, source: "voice"))
    }
    try? context.save()
    let saved = VoicePeople.apply(social, context: context)
    if !saved.loans.isEmpty || !saved.payments.isEmpty { Notifier.refresh(context) }
    WidgetRefresh.now()
    let n = drafts.count + saved.count
    return .result(dialog: IntentDialog(stringLiteral: social.isEmpty ? "Added \(n == 1 ? "" : "\(n): ")\(said)." : "Added \(n == 1 ? "it" : "all \(n)")."))
  }
}
