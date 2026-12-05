import PhotosUI
import SwiftData
import SwiftUI
import TipKit
import Vision

/// Read payment screenshots (GPay, PhonePe, Paytm, CRED, bank apps) with on-device text recognition,
/// then review and add them. Same flow as the Android app's screenshot capture.
struct CaptureView: View {
  /// "screenshot", "voice" (say or type entries: "chai 40, auto 120 aur lunch 350"),
  /// or "alerts": bank messages queued by the Log Bank Message shortcut.
  var mode = "screenshot"
  @Query(sort: \Account.sortOrder) private var accounts: [Account]
  @Query(sort: \Category.sortOrder) private var categories: [Category]
  @Query(filter: #Predicate<Txn> { $0.deletedAt == nil }) private var txns: [Txn]
  @Query(sort: \Friend.name) private var friends: [Friend]
  @Query private var entries: [SplitEntry]
  @Query private var loans: [Loan]
  @Query private var loanPayments: [LoanPayment]
  @Environment(\.modelContext) private var context
  @Environment(Router.self) private var router
  @Environment(\.dismiss) private var dismiss
  @AppStorage(PrefKey.lastAccountId, store: AppGroup.defaults) private var lastAccountId = ""
  @State private var items: [PhotosPickerItem] = []
  @State private var drafts: [CaptureDraft] = []
  @State private var people: [VoicePeople.Draft] = []
  @State private var unread = 0
  @State private var reading = false
  @State private var speech = SpeechListener()
  @State private var spoken = ""

  var body: some View {
    let lookups = Lookups(accounts: accounts, categories: categories)
    List {
      if mode == "voice" {
        Section {
          TextField("Say or type: chai 40, auto 120 aur lunch 350 kal", text: $spoken, axis: .vertical)
            .lineLimit(2...5)
            .onSubmit { readVoice() }
          HStack(spacing: 12) {
            Button { speech.toggle() } label: {
              Label(speech.listening ? "Stop" : "Speak", systemImage: speech.listening ? "stop.fill" : "mic.fill")
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).tint(speech.listening ? .red : .accentColor)
            Button { readVoice() } label: { Label("Read It", systemImage: "text.magnifyingglass").frame(maxWidth: .infinity) }
              .buttonStyle(.bordered).disabled(spoken.trimmingCharacters(in: .whitespaces).isEmpty)
          }
          .controlSize(.large)
          .listRowBackground(Color.clear)
        } footer: {
          Text(speech.error ?? (unread > 0 ? "Couldn't find an amount in \(unread) part\(unread == 1 ? "" : "s"). Say it like \"250 lunch\"."
               : "Several at once, in English or Hinglish: amounts, \"yesterday\" or \"kal\", accounts (\"from Axis\"), payees (\"to Rahul\"), splits (\"dinner 1200 split with Ashwin and Ravi\"), Lent & Borrowed (\"lent Ravi 500\", \"Ravi returned 300\") and settle-ups (\"settled up with Ashwin\"). " +
                 (speech.onDevice ? "Speech is recognised on this phone." : "")))
        }
        .onChange(of: speech.text) { _, t in if speech.listening { spoken = t } }
      } else if mode == "alerts" {
        Section {} footer: {
          Text(drafts.isEmpty ? "No bank messages waiting. Set up the automation in Browse › Auto-capture." : "From your bank messages. Tick the ones to add.")
        }
      } else {
      Section {
        PhotosPicker(selection: $items, maxSelectionCount: 20, matching: .screenshots) {
          Label(reading ? "Reading…" : drafts.isEmpty ? "Choose Screenshots" : "Choose More", systemImage: "photo.on.rectangle")
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent).controlSize(.large).disabled(reading)
        .listRowBackground(Color.clear)
      } footer: {
        Text(unread > 0 ? "\(unread) screenshot\(unread == 1 ? "" : "s") had no amount we could read."
             : "Payment screens from GPay, PhonePe, Paytm, BHIM, CRED, Amazon Pay, WhatsApp, Navi or your bank. Read on this phone. Tip: share a screenshot straight from any UPI app to Paisa Pulse.")
      }
      if drafts.isEmpty && !reading {
        EmptyHint(title: "Snap it, log it", icon: "camera.viewfinder",
                  message: "Take a screenshot after you pay, then pick it here. Amount, payee, date and account are filled in.")
      }
      }
      if !people.isEmpty {
        Section("With People") {
          ForEach($people) { $d in
            PeopleDraftRow(draft: $d, friends: friends, accounts: accounts.filter { $0.archivedAt == nil && $0.id != LoanMoney.accountId }, lookups: lookups)
          }
        }
      }
      ForEach($drafts) { $d in DraftRow(draft: $d, lookups: lookups, accounts: accounts.filter { $0.archivedAt == nil }, categories: categories) }
    }
    .navigationTitle(mode == "alerts" ? "Bank Messages" : mode == "voice" ? "Say It" : "From Screenshots")
    .task {
      // Using the feature retires its tip.
      if mode == "voice" { VoiceTip().invalidate(reason: .actionPerformed) }
      if mode == "screenshot" { ScreenshotTip().invalidate(reason: .actionPerformed) }
      if mode == "alerts" { loadAlerts() }
      if mode == "voice" {
        speech.onFinish = { said in spoken = said; readVoice() }
        await speech.start()
      }
    }
    .onDisappear { speech.stop() }
    .toolbar {
      ToolbarItem(placement: .confirmationAction) {
        let n = drafts.filter { $0.include && $0.accountId != nil }.count + people.filter { $0.include && $0.amount > 0 }.count
        Button("Add \(n)") { commit() }.fontWeight(.semibold).disabled(n == 0)
      }
    }
    .onChange(of: items) { _, picked in
      guard !picked.isEmpty else { return }
      Task { await read(picked); items = [] }
    }
  }

  /// Spoken or typed sentence → entries to check (VoiceParser, same as Android).
  private func readVoice() {
    let said = spoken.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !said.isEmpty else { return }
    let ctx = CaptureDrafts.context(accounts: accounts, categories: categories, txns: Array(txns),
                                    defaultAccountId: lastAccountId.isEmpty ? nil : lastAccountId)
    let parsed = VoicePeople.parseAll(said, ctx: ctx, data: VoicePeople.People(friends: friends, entries: entries, loans: loans, payments: loanPayments))
    // A question ("how much on food this month?", "kitna kharcha") goes to Ask instead.
    if parsed.drafts.isEmpty, parsed.people.isEmpty, drafts.isEmpty, people.isEmpty, Ask.looksLikeQuestion(said) {
      dismiss()
      router.handle(url: URL(string: "paisapulse://open/ask?q=\(said.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")")!)
      return
    }
    withAnimation(.quick) { drafts = parsed.drafts; people = parsed.people }
    unread = parsed.skipped.count
  }

  private func read(_ picked: [PhotosPickerItem]) async {
    reading = true
    defer { reading = false }
    let ctx = CaptureDrafts.context(accounts: accounts, categories: categories, txns: Array(txns),
                                    defaultAccountId: lastAccountId.isEmpty ? nil : lastAccountId)
    var missed = 0
    for (i, item) in picked.enumerated() {
      guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data)?.cgImage else { missed += 1; continue }
      let lines = await Self.recognize(image)
      guard var d = ScreenshotParser.parse(lines, ctx: ctx, key: "shot-\(drafts.count + i)-\(UUID().uuidString.prefix(4))") else { missed += 1; continue }
      if d.warning == nil, looksLogged(d) { d.include = false; d.warning = "Looks like you've already added this one." }
      drafts.append(d)
    }
    unread = missed
  }

  private func loadAlerts() {
    let ctx = CaptureDrafts.context(accounts: accounts, categories: categories, txns: Array(txns),
                                    defaultAccountId: lastAccountId.isEmpty ? nil : lastAccountId)
    let known = Set(txns.compactMap(\.externalId))
    var seen = Set<String>()
    drafts = PendingAlerts.all().compactMap { BankAlerts.parse($0, ctx: ctx) }.compactMap { d in
      guard !known.contains(d.key), seen.insert(d.key).inserted else { return nil }
      var d = d
      if looksLogged(d) { d.include = false; d.warning = "Looks like you've already added this one." }
      return d
    }
    if drafts.isEmpty { PendingAlerts.save([]) }
  }

  private func looksLogged(_ d: CaptureDraft) -> Bool {
    txns.contains { $0.amount == d.amount && abs($0.occurredAt.timeIntervalSince(d.occurredAt)) <= 86_400 }
  }

  static func recognize(_ image: CGImage) async -> [String] { await ScreenText.read(image) }

  private func commit() {
    var added: [Txn] = []
    for d in drafts where d.include {
      guard let accountId = d.accountId else { continue }
      let alert = mode == "alerts", voice = mode == "voice"
      let t = Txn(type: d.type, amount: d.amount, accountId: accountId, toAccountId: d.toAccountId, categoryId: d.categoryId,
                  payee: d.payee, note: d.note, occurredAt: d.occurredAt, source: alert ? "sms" : voice ? "voice" : "screenshot", externalId: alert ? d.key : nil)
      if d.type != .transfer && !voice { t.paymentMethod = alert ? (PaymentMethod.fromText(d.source) ?? .upi).rawValue : PaymentMethod.upi.rawValue }
      context.insert(t)
      added.append(t)
    }
    try? context.save()
    let social = VoicePeople.apply(people, context: context)
    if mode == "alerts" { PendingAlerts.save([]) } // everything shown has been reviewed
    WidgetRefresh.now()
    if !social.loans.isEmpty || !social.payments.isEmpty { Notifier.refresh(context) }
    dismiss()
    router.show("Added \(added.count + social.count)") {
      added.forEach { $0.deletedAt = .now }
      try? context.save()
      VoicePeople.undo(social, context: context)
      WidgetRefresh.now()
    }
  }
}

/// A spoken split, Lent & Borrowed entry, settle-up or IOU to check before adding (same as Android's PeopleCard).
struct PeopleDraftRow: View {
  @Binding var draft: VoicePeople.Draft
  let friends: [Friend]
  let accounts: [Account]
  let lookups: Lookups

  var body: some View {
    HStack(alignment: .top, spacing: 12) {
      Button { draft.include.toggle() } label: {
        Image(systemName: draft.include ? "checkmark.circle.fill" : "circle").font(.title3)
          .foregroundStyle(draft.include ? Color.accentColor : Color.secondary)
      }
      .buttonStyle(.plain)
      VStack(alignment: .leading, spacing: 4) {
        HStack {
          if draft.kind == .split || draft.kind == .owe {
            TextField("What for", text: Binding(get: { draft.title ?? "" }, set: { draft.title = $0.isEmpty ? nil : $0 }))
          } else {
            Text(VoicePeople.describe(draft, friends))
          }
          Spacer()
          Text(Money.format(draft.amount)).font(.body.monospacedDigit()).foregroundStyle(draft.direction > 0 ? Color.income : .primary)
        }
        if draft.kind == .split || draft.kind == .owe {
          Text(VoicePeople.describe(draft, friends)).font(.caption).foregroundStyle(.secondary)
        }
        HStack(spacing: 12) {
          Text(draft.occurredAt, format: .dateTime.day().month()).font(.caption).foregroundStyle(.secondary)
          if draft.movesMoney {
            Menu {
              ForEach(accounts) { a in Button(a.name) { draft.accountId = a.id } }
            } label: {
              Text(draft.accountId.flatMap { lookups.accounts[$0]?.name } ?? "Account").font(.caption.weight(.medium))
            }
          }
          if draft.people.contains(where: { $0.hasPrefix("new:") }) {
            Text("New person").font(.caption).foregroundStyle(.secondary)
          }
        }
        if let w = draft.warning {
          Label(w, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
        }
      }
    }
    .opacity(draft.include ? 1 : 0.6)
  }
}

/// One captured transaction to check before adding (shared look with Android's DraftCard).
struct DraftRow: View {
  @Binding var draft: CaptureDraft
  let lookups: Lookups
  let accounts: [Account]
  let categories: [Category]

  var body: some View {
    let c = draft.categoryId.flatMap { lookups.categories[$0] }
    HStack(alignment: .top, spacing: 12) {
      Button { draft.include.toggle() } label: {
        Image(systemName: draft.include ? "checkmark.circle.fill" : "circle").font(.title3)
          .foregroundStyle(draft.include ? Color.accentColor : Color.secondary)
      }
      .buttonStyle(.pressable)
      VStack(alignment: .leading, spacing: 4) {
        HStack {
          if draft.type == .transfer {
            Text("To \(draft.toAccountId.flatMap { lookups.accounts[$0]?.name } ?? "card")").lineLimit(1)
          } else {
            TextField("Payee", text: Binding(get: { draft.payee ?? "" }, set: { draft.payee = $0.isEmpty ? nil : $0 }))
          }
          Spacer()
          AmountText(amount: draft.amount, type: draft.type)
        }
        HStack(spacing: 10) {
          DatePicker("", selection: $draft.occurredAt, displayedComponents: [.date, .hourAndMinute]).labelsHidden().scaleEffect(0.9, anchor: .leading)
        }
        HStack(spacing: 12) {
          Menu {
            Picker("Type", selection: $draft.type) { ForEach(TxnType.allCases) { Text($0.label).tag($0) } }
          } label: { Text(draft.type.label).font(.caption.weight(.medium)) }
          Menu {
            ForEach(accounts) { a in Button(a.name) { draft.accountId = a.id } }
          } label: {
            Label(draft.accountId.flatMap { lookups.accounts[$0]?.name } ?? "Account", systemImage: "building.columns").font(.caption.weight(.medium))
          }
          if draft.type != .transfer {
            Menu {
              Button("Uncategorised") { draft.categoryId = nil }
              ForEach(categories.filter { $0.archivedAt == nil && $0.kind == (draft.type == .income ? .income : .expense) }) { cat in
                Button { draft.categoryId = cat.id } label: { Label(cat.name, systemImage: cat.icon) }
              }
            } label: {
              Label(c?.name ?? "Category", systemImage: c?.icon ?? "questionmark.circle").font(.caption.weight(.medium))
            }
          }
        }
        if let w = draft.warning {
          Label(w, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
        }
      }
    }
    .opacity(draft.include ? 1 : 0.6)
    .padding(.vertical, 2)
  }
}
