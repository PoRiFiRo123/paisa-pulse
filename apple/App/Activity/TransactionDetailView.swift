import PhotosUI
import SwiftData
import SwiftUI

/// Receipt photos live in Documents/receipts on this phone (not in backups, to keep them small).
enum Receipts {
  static var folder: URL { URL.documentsDirectory.appending(path: "receipts") }
  static func url(_ name: String) -> URL { folder.appending(path: name) }
  static func save(_ image: UIImage, for id: String) -> String? {
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let scaled = image.preparingThumbnail(of: CGSize(width: 1600, height: 1600 * image.size.height / max(image.size.width, 1))) ?? image
    guard let data = scaled.jpegData(compressionQuality: 0.75) else { return nil }
    let name = "\(id)-\(Int(Date.now.timeIntervalSince1970)).jpg"
    do { try data.write(to: url(name)); return name } catch { return nil }
  }
  static func delete(_ name: String?) { if let name { try? FileManager.default.removeItem(at: url(name)) } }
  static func image(_ name: String?) -> UIImage? { name.flatMap { UIImage(contentsOfFile: url($0).path) } }
}

struct TransactionDetailView: View {
  @Bindable var txn: Txn
  @Environment(Router.self) private var router
  @Environment(\.modelContext) private var context
  @Environment(\.dismiss) private var dismiss
  @Query private var accounts: [Account]
  @Query private var categories: [Category]
  @Query private var friends: [Friend]
  @Query private var splitEntries: [SplitEntry]
  @Query private var trips: [Trip]
  @Query private var tripItems: [TripItem]
  @Query private var cards: [PaymentCard]
  @Query private var loans: [Loan]
  @Query private var loanPayments: [LoanPayment]
  @State private var editingRate = false
  @State private var rateText = ""
  @State private var repeatSheet = false
  @State private var photo: PhotosPickerItem?
  @State private var showingReceipt = false
  @State private var savingTemplate = false
  @State private var templateName = ""

  /// The loan this transfer was made for (LoanMoney); edited from the loan, not here.
  private var loan: Loan? {
    guard txn.source == "loan" else { return nil }
    if let l = loans.first(where: { $0.txnId == txn.id }) { return l }
    let lid = loanPayments.first { $0.txnId == txn.id }?.loanId
    return loans.first { $0.id == lid }
  }

  /// The person a settle-up's money is for (SplitMoney): by its link, or (older ones) by name.
  private var settledWith: Friend? {
    guard txn.source == "settle" else { return nil }
    if let id = SplitMoney.entryId(txn), let f = splitEntries.first(where: { $0.id == id })?.friendId { return friends.first { $0.id == f } }
    let payee = txn.payee ?? ""
    return friends.first { [$0.name, SplitMoney.payee($0.name, theyPaid: true), SplitMoney.payee($0.name, theyPaid: false)].contains(payee) }
  }

  /// Money a friend paid back comes in from the hidden Splits account; it's changed from their history, not here.
  private var settleTransfer: Bool { txn.source == "settle" && txn.type == .transfer }

  var body: some View {
    let lookups = Lookups(accounts: accounts, categories: categories)
    let loan = loan
    let settledWith = settledWith
    let badge = lookups.badge(txn)
    let mySplits = splitEntries.filter { $0.txnId == txn.id }
    // What's still owed on this split once settle-ups count (oldest paid first).
    let people = Set(mySplits.map(\.friendId))
    let open: [String: Int] = mySplits.isEmpty ? [:] : SplitSettle.open(splitEntries.filter { people.contains($0.friendId) })
    List {
      Section {
        VStack(spacing: 10) {
          CategoryBadge(icon: badge.icon, color: badge.color, size: 64)
          Text(lookups.title(txn)).font(.title3.weight(.semibold)).multilineTextAlignment(.center)
          AmountText(amount: txn.amount, type: txn.type, font: .system(size: 44, weight: .bold))
          if let c = txn.currency, let o = txn.originalAmount {
            Text(Money.format(o, code: c)).font(.title3.weight(.semibold)).fontDesign(.rounded).foregroundStyle(.secondary)
          }
          Text(txn.occurredAt.formatted(date: .complete, time: .shortened)).font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 12)
      }
      .listRowBackground(Color.clear)

      Section {
        LabeledContent("Type", value: txn.type.label)
        if txn.type == .transfer {
          LabeledContent("From", value: lookups.accounts[txn.accountId]?.displayName ?? "—")
          LabeledContent("To", value: txn.toAccountId.flatMap { lookups.accounts[$0]?.displayName } ?? "—")
        } else {
          LabeledContent("Category", value: txn.categoryId.flatMap { lookups.categories[$0]?.name } ?? "Uncategorised")
          LabeledContent("Account", value: lookups.accounts[txn.accountId]?.displayName ?? "—")
        }
        if let m = PaymentMethod(rawValue: txn.paymentMethod ?? "") {
          LabeledContent("Paid by") { Label(m.label, systemImage: m.icon) }
        }
        if let tid = txn.tripId, let trip = trips.first(where: { $0.id == tid }) {
          NavigationLink(value: NavRoute.trip(trip.id)) {
            LabeledContent("Trip") {
              Text([trip.name, txn.tripItemId.flatMap { id in tripItems.first { $0.id == id }?.label }].compactMap { $0 }.joined(separator: " · "))
            }
          }
        }
        if let loan {
          NavigationLink(value: NavRoute.loan(loan.id)) {
            LabeledContent("Lent & Borrowed", value: loan.lent ? "Lent to \(loan.person)" : "Borrowed from \(loan.person)")
          }
        }
        if let f = settledWith {
          NavigationLink(value: NavRoute.friend(f.id)) { LabeledContent("Settled up with", value: f.name) }
        }
        if let note = txn.note, !note.isEmpty { LabeledContent("Note", value: note) }
        if !txn.tags.isEmpty {
          LabeledContent("Tags") {
            Text(txn.tags.map { "#\($0)" }.joined(separator: " ")).foregroundStyle(Color.accentColor)
          }
        }
        if txn.source != "manual" { LabeledContent("Added by", value: txn.source.capitalized) }
      }

      if let c = txn.currency, let o = txn.originalAmount, o > 0 {
        Section {
          LabeledContent("Spent in \(c)", value: Money.format(o, code: c))
          let card = txn.cardId.flatMap { id in cards.first { $0.id == id } }
          let base = Double(txn.amount) / (1 + Double(card?.forexMarkupBps ?? 0) / 10_000)
          LabeledContent("Rate", value: "1 \(c) = \(Money.symbol)\(String(format: "%.4f", base / Double(o)))")
          if let bps = card?.forexMarkupBps, bps > 0 {
            LabeledContent("Card markup", value: "\(Money.format(txn.amount - Int(base.rounded()))) (\(ForexMarkup.label(bps)))")
          }
          Button("Fix the Rate") { rateText = String(format: "%.4f", base / Double(o)); editingRate = true }
        } header: { Text("Foreign currency") } footer: {
          Text("The rate is locked to the day you spent. Fix it to match your card statement.")
        }
        .alert("\(Money.symbol) per 1 \(c)", isPresented: $editingRate) {
          TextField("Rate", text: $rateText).keyboardType(.decimalPad)
          Button("Save") {
            if let r = Double(rateText), r > 0 {
              let card = txn.cardId.flatMap { id in cards.first { $0.id == id } }
              txn.amount = max(1, ForexMarkup.apply(Fx.convert(o, rate: r), bps: card?.forexMarkupBps)); txn.updatedAt = .now
              try? context.save(); WidgetRefresh.now()
            }
          }
          Button("Cancel", role: .cancel) {}
        }
      }

      if let share = txn.splitShare {
        Section {
          LabeledContent("Your share") { Text(Money.format(share)) }
          ForEach(mySplits) { e in
            let status = SplitSettle.status(amount: e.amount, left: open[e.id] ?? e.amount)
            NavigationLink(value: NavRoute.friend(e.friendId)) {
              LabeledContent(friends.first { $0.id == e.friendId }?.name ?? "Friend") {
                HStack(spacing: 4) {
                  if status.settled { Image(systemName: "checkmark.circle.fill").imageScale(.small) }
                  Text(status.text)
                }
                .foregroundStyle(status.settled ? Color.secondary : e.amount >= 0 ? Color.income : Color.expense)
              }
            }
          }
        } header: { Text("Split") } footer: {
          if mySplits.contains(where: { (open[$0.id] ?? $0.amount) != 0 }) { Text("Tap a person to settle up and record the money.") }
        }
      }

      Section("Receipt") {
        if let img = Receipts.image(txn.receipt) {
          Button { showingReceipt = true } label: {
            Image(uiImage: img).resizable().scaledToFill().frame(height: 180).frame(maxWidth: .infinity).clipped()
              .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
          }
          .buttonStyle(.pressable)
          Button("Remove Receipt", role: .destructive) { Receipts.delete(txn.receipt); txn.receipt = nil; try? context.save() }
        } else {
          PhotosPicker(selection: $photo, matching: .images) { Label("Add a Photo of the Receipt", systemImage: "doc.text.image") }
        }
      }

      if loan != nil {
        Section {
          Text("This was recorded in Lent & Borrowed. Change or delete it there so the two stay in step.").font(.footnote).foregroundStyle(.secondary)
        }
      } else if settleTransfer {
        Section {
          Text("Recorded when you settled up with \(settledWith?.name ?? "a friend"). To remove it, delete the settle-up from their history.")
            .font(.footnote).foregroundStyle(.secondary)
        }
      } else {
      Section {
        Button { router.add = AddRequest(type: txn.type, editing: txn) } label: { Label("Edit", systemImage: "pencil") }
        Button { templateName = txn.payee ?? ""; savingTemplate = true } label: { Label("Save as Template", systemImage: "bolt") }
        Button { TxnOps.duplicate(txn, context: context, router: router) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
        if txn.recurringId == nil {
          Button { repeatSheet = true } label: { Label("Repeat…", systemImage: "repeat") }
        }
        Button(role: .destructive) {
          TxnOps.delete(txn, context: context, router: router)
          dismiss()
        } label: { Label("Delete", systemImage: "trash") }
      }
      }
    }
    .navigationTitle("")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        if loan == nil && !settleTransfer { Button("Edit") { router.add = AddRequest(type: txn.type, editing: txn) } }
      }
    }
    .sheet(isPresented: $repeatSheet) {
      NavigationStack { RecurringFormView(from: txn) }
    }
    .onChange(of: photo) { _, item in
      guard let item else { return }
      Task {
        if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data), let name = Receipts.save(img, for: txn.id) {
          Receipts.delete(txn.receipt)
          txn.receipt = name
          try? context.save()
        }
        photo = nil
      }
    }
    .fullScreenCover(isPresented: $showingReceipt) {
      ZStack(alignment: .topTrailing) {
        Color.black.ignoresSafeArea()
        if let img = Receipts.image(txn.receipt) { Image(uiImage: img).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: .infinity) }
        Button { showingReceipt = false } label: { Image(systemName: "xmark").font(.headline).padding(12) }
          .buttonStyle(.borderedProminent).tint(.gray).padding()
      }
    }
    .alert("Save as template", isPresented: $savingTemplate) {
      TextField("Name, e.g. Metro", text: $templateName)
      Button("Save") {
        let n = templateName.nilIfEmpty ?? lookups.title(txn)
        context.insert(TxnTemplate(name: n, type: txn.type, amount: txn.amount, accountId: txn.accountId, toAccountId: txn.toAccountId,
                                   categoryId: txn.categoryId, payee: txn.payee, sortOrder: Int(Date.now.timeIntervalSince1970)))
        try? context.save()
        router.show("Template saved")
      }
      Button("Cancel", role: .cancel) {}
    } message: { Text("It shows in Quick Add and on Home for one-tap adding.") }
  }
}
