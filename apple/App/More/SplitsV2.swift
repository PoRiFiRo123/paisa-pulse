import ContactsUI
import CoreImage.CIFilterBuiltins
import MessageUI
import SwiftData
import SwiftUI

// Split v2: contacts, who paid, equal / amounts / shares, groups, requests by Messages + QR + pay link,
// "Pay with…" a UPI app and "Did it go through?". Same screens on Android (ui/screens/Splits2.kt).

struct SplitRequest: Identifiable {
  let id = UUID()
  var note: String?
  /// Friend id → what they owe you (paise).
  var amounts: [String: Int]
}

/// One person to settle with: their balance (> 0 they owe you, < 0 you owe them).
struct SettleItem: Identifiable, Hashable {
  var id: String { friendId }
  let friendId: String
  let name: String
  let balance: Int
}

/// What Settle Up records: the people, their group, the account to suggest, and (for a settle-up a friend sent from
/// Paisa Pulse, already in the balance) the entry to record only the money for.
struct SettleRequest: Identifiable {
  let id = UUID()
  var items: [SettleItem]
  var groupId: String?
  var preferredAccount: String?
  var existingEntryId: String?
  var note = "Settled up"
}

// MARK: - Helpers

/// UPI QR code (any UPI app can scan it).
enum QRCode {
  static func image(_ text: String, size: CGFloat = 600) -> UIImage? {
    let f = CIFilter.qrCodeGenerator()
    f.message = Data(text.utf8)
    f.correctionLevel = "M"
    guard let out = f.outputImage else { return nil }
    let scale = size / out.extent.width
    let ctx = CIContext()
    guard let cg = ctx.createCGImage(out.transformed(by: CGAffineTransform(scaleX: scale, y: scale)), from: CGRect(x: 0, y: 0, width: size, height: size)) else { return nil }
    return UIImage(cgImage: cg)
  }
}

/// Messages composer with recipients and text filled in.
struct MessageComposer: UIViewControllerRepresentable {
  var recipients: [String]
  var body: String
  var onDone: () -> Void

  static var available: Bool { MFMessageComposeViewController.canSendText() }

  func makeCoordinator() -> Coordinator { Coordinator(onDone: onDone) }
  func makeUIViewController(context: Context) -> MFMessageComposeViewController {
    let vc = MFMessageComposeViewController()
    vc.recipients = recipients
    vc.body = body
    vc.messageComposeDelegate = context.coordinator
    return vc
  }
  func updateUIViewController(_ vc: MFMessageComposeViewController, context: Context) {}
  final class Coordinator: NSObject, MFMessageComposeViewControllerDelegate {
    let onDone: () -> Void
    init(onDone: @escaping () -> Void) { self.onDone = onDone }
    func messageComposeViewController(_ controller: MFMessageComposeViewController, didFinishWith result: MessageComposeResult) { onDone() }
  }
}

/// UPI apps that can be asked to pay directly; "Any UPI app" always works when one is installed.
enum UpiApps {
  static let all: [(name: String, scheme: String, prefix: String)] = [
    ("Google Pay", "gpay", "gpay://upi/pay?"), ("PhonePe", "phonepe", "phonepe://pay?"), ("Paytm", "paytmmp", "paytmmp://pay?"),
    ("CRED", "credpay", "credpay://upi/pay?"), ("BHIM", "bhim", "bhim://upi/pay?"),
  ]
  @MainActor static var installed: [(name: String, scheme: String, prefix: String)] {
    all.filter { URL(string: "\($0.scheme)://").map(UIApplication.shared.canOpenURL) ?? false }
  }
  static func url(_ prefix: String, from upi: URL) -> URL? { URL(string: prefix + (upi.query ?? "")) }
}

extension Friend {
  var initial: String { String(name.prefix(1)).uppercased() }
}

struct Avatar: View {
  let name: String
  var size: CGFloat = 34
  var body: some View {
    Text(String(name.prefix(1)).uppercased())
      .font(.system(size: size * 0.45, weight: .semibold)).foregroundStyle(.white)
      .frame(width: size, height: size)
      .background(Color(hex: Palette.avatar(name)).gradient, in: Circle())
  }
}

extension Palette {
  static func avatar(_ name: String) -> String {
    let colors = ["#5E5CE6", "#FF9500", "#34C759", "#FF2D55", "#007AFF", "#AF52DE", "#30B0C7", "#E5484D"]
    return colors[abs(name.unicodeScalars.reduce(0) { $0 &* 31 &+ Int($1.value) }) % colors.count]
  }
}

// MARK: - Split editor (Quick Add › Split)

struct SplitEditorView: View {
  @Binding var setup: SplitSetup
  let total: Int
  @Query(sort: \Friend.name) private var friends: [Friend]
  @Query private var entries: [SplitEntry]
  @Query(sort: \SplitGroup.createdAt) private var groups: [SplitGroup]
  @Environment(\.modelContext) private var context
  @State private var addingPeople = false
  @State private var savingGroup = false
  @State private var groupName = ""

  var body: some View {
    // People you split with most often come first.
    let used = Dictionary(grouping: entries, by: \.friendId).mapValues(\.count)
    let ordered = friends.sorted { (used[$0.id] ?? 0, $1.name) > (used[$1.id] ?? 0, $0.name) }
    let result = SplitMath.compute(total: total, setup)
    List {
      if !groups.isEmpty {
        Section("Groups") {
          ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
              ForEach(groups) { g in
                let on = setup.groupId == g.id
                Button {
                  if on { setup.groupId = nil } else { setup.groupId = g.id; setup.people = g.memberIds.filter { id in friends.contains { $0.id == id } } }
                } label: {
                  Label(g.name, systemImage: "person.3.fill").font(.subheadline.weight(.medium))
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .foregroundStyle(on ? Color.white : Color.primary)
                    .background(on ? Color.accentColor : Color.secondary.opacity(0.15), in: Capsule())
                }
                .buttonStyle(.pressable)
              }
            }
            .padding(.horizontal, 16)
          }
          .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
        }
      }
      Section {
        ForEach(ordered) { f in
          let on = setup.people.contains(f.id)
          Button {
            if on { setup.people.removeAll { $0 == f.id }; if setup.payer == f.id { setup.payer = nil } } else { setup.people.append(f.id) }
          } label: {
            HStack(spacing: 12) {
              Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title3)
                .foregroundStyle(on ? Color.accentColor : Color.secondary)
              Avatar(name: f.name, size: 30)
              Text(f.name).foregroundStyle(.primary)
              if f.userId != nil { Image(systemName: "person.crop.circle.badge.checkmark").font(.caption).foregroundStyle(.secondary).accessibilityLabel("On Paisa Pulse") }
              Spacer()
              if on, total > 0 { Text(Money.format(result.shares[f.id] ?? 0)).font(.subheadline).foregroundStyle(.secondary) }
            }
          }
        }
        Button { addingPeople = true } label: { Label("Add People", systemImage: "person.badge.plus") }
      } header: { Text("With") } footer: {
        if friends.isEmpty { Text("Add by name, from your contacts, or find someone on Paisa Pulse by @username.") }
      }

      if !setup.people.isEmpty {
        Section {
          Picker("Paid by", selection: $setup.payer) {
            Text("You").tag(String?.none)
            ForEach(friends.filter { setup.people.contains($0.id) }) { Text($0.name).tag(String?.some($0.id)) }
          }
          Toggle("Include me", isOn: $setup.includeMe)
          Picker("Split", selection: $setup.mode) { ForEach(SplitMode.allCases) { Text($0.label).tag($0) } }
            .pickerStyle(.segmented)
        }
        if setup.mode != .equal {
          Section {
            let keys = (setup.includeMe ? ["me"] : []) + setup.people
            ForEach(keys, id: \.self) { k in
              HStack {
                Text(k == "me" ? "You" : friends.first { $0.id == k }?.name ?? "Friend")
                Spacer()
                TextField(setup.mode == .amount ? "₹0" : "1", text: Binding(
                  get: {
                    guard let v = setup.values[k] else { return "" }
                    return setup.mode == .amount ? (v % 100 == 0 ? String(v / 100) : String(format: "%.2f", Double(v) / 100)) : String(v)
                  },
                  set: { t in
                    if setup.mode == .amount { setup.values[k] = Money.parse(t) ?? 0 } else { setup.values[k] = Int(t) ?? 0 }
                  }))
                .keyboardType(setup.mode == .amount ? .decimalPad : .numberPad)
                .multilineTextAlignment(.trailing).frame(width: 110)
                if setup.mode == .shares, total > 0 { Text(Money.format(result.shares[k] ?? 0)).font(.caption).foregroundStyle(.secondary).frame(width: 70, alignment: .trailing) }
              }
            }
          } footer: {
            if setup.mode == .amount && result.unassigned != 0 {
              Text(result.unassigned > 0 ? "\(Money.format(result.unassigned)) left to assign" : "\(Money.format(-result.unassigned)) more than the total")
                .foregroundStyle(Color.expense)
            } else if setup.mode == .shares {
              Text("Shares like 2 : 1 for someone who had twice as much.")
            }
          }
        }
        Section {
          LabeledContent("Your share", value: Money.format(result.myShare))
          if let payer = setup.payer {
            LabeledContent("You'll owe \(friends.first { $0.id == payer }?.name ?? "them")", value: Money.format(result.myShare))
          } else {
            LabeledContent("They'll owe you", value: Money.format(result.entries.values.reduce(0, +)))
          }
          if setup.groupId == nil {
            Button { savingGroup = true } label: { Label("Save These People as a Group", systemImage: "person.3") }
          }
        } footer: {
          Text(setup.payer == nil ? "Only your share counts in your spending. After saving you can send everyone a request."
               : "Nothing leaves your account now. Settle up from Splits when you pay them back.")
        }
      }
    }
    .navigationTitle("Split")
    .toolbar { if !setup.people.isEmpty { ToolbarItem(placement: .destructiveAction) { Button("Clear") { setup = SplitSetup() } } } }
    .sheet(isPresented: $addingPeople) {
      NavigationStack {
        AddPeopleSheet(chosen: Set(setup.people)) { f, _ in if !setup.people.contains(f.id) { setup.people.append(f.id) } }
      }
    }
    .alert("Name this group", isPresented: $savingGroup) {
      TextField("Flatmates, Goa trip…", text: $groupName)
      Button("Save") {
        if let n = groupName.nilIfEmpty { let g = SplitGroup(name: n, memberIds: setup.people); context.insert(g); try? context.save(); setup.groupId = g.id }
        groupName = ""
      }
      Button("Cancel", role: .cancel) { groupName = "" }
    }
  }
}

// MARK: - Request (after saving a split, or from a person)

struct RequestView: View {
  let request: SplitRequest
  @Query(sort: \Friend.name) private var friends: [Friend]
  @AppStorage(PrefKey.myUpiId, store: AppGroup.defaults) private var myUpi = ""
  @AppStorage(PrefKey.myName, store: AppGroup.defaults) private var myName = ""
  @Environment(\.dismiss) private var dismiss
  @State private var composing: (recipients: [String], body: String)?
  @State private var qrFor: String?
  @State private var upiDraft = ""

  var body: some View {
    let people = friends.filter { (request.amounts[$0.id] ?? 0) > 0 }
    let name = myName.nilIfEmpty ?? "me"
    List {
      if myUpi.isEmpty {
        Section {
          TextField("Your UPI ID, e.g. you@okaxis", text: $upiDraft)
            .textInputAutocapitalization(.never).keyboardType(.emailAddress).autocorrectionDisabled()
          Button("Save") { myUpi = upiDraft.trimmingCharacters(in: .whitespaces) }.disabled(!upiDraft.contains("@"))
        } footer: { Text("Your UPI ID goes into the request so friends can pay you from any UPI app. It stays on this phone.") }
      }
      Section {
        ForEach(people) { f in
          let amount = request.amounts[f.id] ?? 0
          HStack(spacing: 12) {
            Avatar(name: f.name)
            VStack(alignment: .leading, spacing: 2) {
              Text(f.name)
              Text("owes \(Money.format(amount))").font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            if !myUpi.isEmpty {
              Button { qrFor = f.id } label: { Image(systemName: "qrcode") }.buttonStyle(.bordered).accessibilityLabel("Show QR code")
              Button {
                composing = ([f.phone].compactMap { $0 }, SplitMath.requestMessage(friend: f.name, amount: amount, note: request.note, upiId: myUpi, myName: name))
              } label: { Image(systemName: "message.fill") }
              .buttonStyle(.borderedProminent).accessibilityLabel("Send in Messages")
            }
          }
        }
      } header: { Text(request.note.map { "Split: \($0)" } ?? "Split") } footer: {
        Text("The message has your UPI ID, which works in every UPI app, and a link to a pay page with a QR code (details only in the link).")
      }
      if people.count > 1, !myUpi.isEmpty, MessageComposer.available {
        Section {
          Button {
            composing = (people.compactMap(\.phone), SplitMath.groupRequestMessage(people: people.map { (name: $0.name, amount: request.amounts[$0.id] ?? 0) },
                                                                                  note: request.note, upiId: myUpi, myName: name))
          } label: { Label("Message Everyone", systemImage: "person.3.fill") }
        }
      }
    }
    .navigationTitle("Ask to Pay")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
    .sheet(isPresented: Binding(get: { composing != nil }, set: { if !$0 { composing = nil } })) {
      if let c = composing {
        if MessageComposer.available {
          MessageComposer(recipients: c.recipients, body: c.body) { composing = nil }.ignoresSafeArea()
        } else {
          ShareSheetFallback(text: c.body)
        }
      }
    }
    .sheet(isPresented: Binding(get: { qrFor != nil }, set: { if !$0 { qrFor = nil } })) {
      if let id = qrFor, let f = friends.first(where: { $0.id == id }) {
        QRSheet(title: "\(f.name) pays you", amount: request.amounts[id] ?? 0,
                upi: SplitMath.upiURL(to: myUpi, name: name, amount: request.amounts[id] ?? 0, note: request.note))
      }
    }
  }
}

struct ShareSheetFallback: View {
  let text: String
  var body: some View {
    VStack(spacing: 16) {
      Text("Messages isn't set up on this phone. Share the request another way.").multilineTextAlignment(.center).foregroundStyle(.secondary)
      ShareLink(item: text) { Label("Share Request", systemImage: "square.and.arrow.up") }.buttonStyle(.borderedProminent)
    }
    .padding().presentationDetents([.medium])
  }
}

struct QRSheet: View {
  let title: String
  let amount: Int
  let upi: URL?
  var body: some View {
    VStack(spacing: 14) {
      Text(title).font(.headline)
      Text(Money.format(amount)).font(.system(size: 40, weight: .bold, design: .rounded))
      if let upi, let img = QRCode.image(upi.absoluteString) {
        Image(uiImage: img).interpolation(.none).resizable().scaledToFit().frame(width: 240, height: 240)
          .padding(12).background(.white, in: RoundedRectangle(cornerRadius: 20))
        Text("Scan with any UPI app").font(.footnote).foregroundStyle(.secondary)
        ShareLink(item: Image(uiImage: img), preview: SharePreview("UPI QR", image: Image(uiImage: img))) {
          Label("Share QR", systemImage: "square.and.arrow.up")
        }
      }
    }
    .padding(24)
    .presentationDetents([.medium, .large])
  }
}

// MARK: - Splits home

struct SplitsView: View {
  @Query(sort: \Friend.name) private var friends: [Friend]
  @Query(sort: \SplitEntry.occurredAt, order: .reverse) private var entries: [SplitEntry]
  @Query(sort: \SplitGroup.createdAt) private var groups: [SplitGroup]
  @AppStorage(PrefKey.myUpiId, store: AppGroup.defaults) private var myUpi = ""
  @AppStorage(PrefKey.myName, store: AppGroup.defaults) private var myName = ""
  @Environment(\.modelContext) private var context
  @State private var addingPeople = false
  @State private var addingGroup = false

  var body: some View {
    let balances = Splits.balances(entries)
    let owedToYou = balances.values.filter { $0 > 0 }.reduce(0, +)
    let youOwe = -balances.values.filter { $0 < 0 }.reduce(0, +)
    List {
      Section {
        HStack(spacing: 0) {
          SummaryCell(label: "You're owed", value: owedToYou, color: .income)
          SummaryCell(label: "You owe", value: youOwe, color: .expense)
        }
        .frame(height: 52)
      } footer: {
        Text("Split an expense from Quick Add › Split. Your share is what counts in your spending.")
      }
      Section("Groups") {
        ForEach(groups) { g in
          NavigationLink(value: NavRoute.group(g.id)) {
            HStack(spacing: 12) {
              CategoryBadge(icon: "person.3.fill", color: "#5E5CE6", size: 34)
              VStack(alignment: .leading, spacing: 2) {
                Text(g.name)
                Text(g.memberIds.compactMap { id in friends.first { $0.id == id }?.name }.joined(separator: ", ")).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
              }
            }
          }
        }
        Button { addingGroup = true } label: { Label("New Group", systemImage: "plus") }
      }
      Section {
        if friends.isEmpty {
          VStack(alignment: .leading, spacing: 6) {
            Text("No one yet").font(.headline)
            Text("Add the people you split with: by name, from your contacts, or by their Paisa Pulse @username.").font(.subheadline).foregroundStyle(.secondary)
          }
          .padding(.vertical, 4)
        }
        // People you owe or who owe you first, then everyone else by name.
        let sorted = friends.sorted { a, b in
          let x = abs(balances[a.id] ?? 0), y = abs(balances[b.id] ?? 0)
          return (x == 0) != (y == 0) ? x != 0 : (x != y ? x > y : a.name.lowercased() < b.name.lowercased())
        }
        ForEach(sorted) { f in
          NavigationLink(value: NavRoute.friend(f.id)) {
            HStack(spacing: 12) {
              Avatar(name: f.name)
              VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                  Text(f.name)
                  if f.userId != nil { Image(systemName: "person.crop.circle.badge.checkmark").font(.caption).foregroundStyle(.secondary).accessibilityLabel("On Paisa Pulse") }
                }
                let b = balances[f.id] ?? 0
                Text(b > 0 ? "Owes you" : b < 0 ? "You owe" : "Settled up").font(.caption).foregroundStyle(.secondary)
              }
              Spacer()
              BalanceLabel(balance: balances[f.id] ?? 0)
            }
          }
        }
        Button { addingPeople = true } label: { Label("Add People", systemImage: "person.badge.plus") }
      } header: { Text("People") } footer: {
        Text("People with the badge are on Paisa Pulse: splits with them show up on their phone too.")
      }
      Section {
        TextField("Your name", text: $myName)
        TextField("Your UPI ID, e.g. you@okaxis", text: $myUpi)
          .textInputAutocapitalization(.never).keyboardType(.emailAddress).autocorrectionDisabled()
      } header: { Text("For requests") } footer: {
        Text("Requests include a link to a pay page and a QR code for this UPI ID. It stays on this phone.")
      }
    }
    .navigationTitle("Splits")
    .refreshable { if Cloud.shared.signedIn { await Cloud.shared.syncNow() } }
    .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { addingPeople = true } label: { Image(systemName: "person.badge.plus") }.accessibilityLabel("Add people") } }
    .sheet(isPresented: $addingPeople) { NavigationStack { AddPeopleSheet(title: "Add People") { _, _ in } } }
    .sheet(isPresented: $addingGroup) { NavigationStack { GroupFormView(group: nil) } }
  }
}

struct BalanceLabel: View {
  let balance: Int
  var body: some View {
    if balance == 0 { Text("settled").foregroundStyle(.secondary).font(.subheadline) }
    else {
      VStack(alignment: .trailing, spacing: 0) {
        Text(Money.format(balance)).fontDesign(.rounded).foregroundStyle(balance > 0 ? Color.income : Color.expense)
        Text(balance > 0 ? "owes you" : "you owe").font(.caption2).foregroundStyle(.secondary)
      }
    }
  }
}

// MARK: - A person

struct FriendDetailView: View {
  @Bindable var friend: Friend
  var groupId: String? = nil
  @Query(sort: \SplitEntry.occurredAt, order: .reverse) private var entries: [SplitEntry]
  @Query(filter: #Predicate<Account> { $0.archivedAt == nil }, sort: \Account.sortOrder) private var accounts: [Account]
  @AppStorage(PrefKey.myUpiId, store: AppGroup.defaults) private var myUpi = ""
  @AppStorage(PrefKey.lastAccountId, store: AppGroup.defaults) private var lastAccountId = ""
  @Environment(\.modelContext) private var context
  @Environment(\.openURL) private var openURL
  @Environment(\.scenePhase) private var scenePhase
  @Environment(Router.self) private var router
  @State private var manual: Int? // +1 they owe me, -1 I owe them
  @State private var manualAmount = ""
  @State private var manualNote = ""
  @State private var paying: Int?
  @State private var askPaid = false
  @State private var settling: SettleRequest?

  var body: some View {
    let mine = entries.filter { $0.friendId == friend.id && (groupId == nil || $0.groupId == groupId) }
    let balance = mine.reduce(0) { $0 + $1.amount }
    List {
      Section {
        VStack(spacing: 4) {
          Avatar(name: friend.name, size: 56)
          Text(balance == 0 ? "All settled" : balance > 0 ? "\(friend.name) owes you" : "You owe \(friend.name)")
            .font(.subheadline).foregroundStyle(.secondary).padding(.top, 6)
          Text(Money.format(balance)).font(.system(size: 40, weight: .bold, design: .rounded)).rolling(balance)
            .foregroundStyle(balance > 0 ? Color.income : balance < 0 ? Color.expense : .primary)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8)
        if balance > 0 {
          Button { router.request = SplitRequest(note: nil, amounts: [friend.id: balance]) } label: {
            Label("Ask \(friend.name) to Pay", systemImage: "paperplane.fill")
          }
        }
        if balance < 0 {
          if let id = friend.upiId?.nilIfEmpty, let upi = SplitMath.upiURL(to: id, name: friend.name, amount: -balance, note: "Settle up") {
            Menu {
              ForEach(UpiApps.installed, id: \.scheme) { app in
                Button(app.name) { pay(UpiApps.url(app.prefix, from: upi) ?? upi, amount: -balance) }
              }
              Button("Any UPI App") { pay(upi, amount: -balance) }
            } label: { Label("Pay \(Money.format(-balance)) with…", systemImage: "indianrupeesign.circle.fill") }
            // Many UPI apps decline payment links between people; pasting the UPI ID always works.
            Button { copyUpi(id, amount: -balance) } label: { Label("Copy UPI ID", systemImage: "doc.on.doc") }
          }
        }
        if balance != 0 {
          Button {
            paying = nil // settled here, so don't also ask "Did it go through?"
            settling = SettleRequest(items: [SettleItem(friendId: friend.id, name: friend.name, balance: balance)], groupId: groupId,
                                     preferredAccount: balance > 0 ? lastSplitAccount(mine) : nil)
          } label: { Label("Settle Up…", systemImage: "checkmark.circle") }
        }
      }
      Section {
        Button { manual = 1 } label: { Label("They Owe Me…", systemImage: "arrow.down.left.circle") }
        Button { manual = -1 } label: { Label("I Owe Them…", systemImage: "arrow.up.right.circle") }
      } footer: { Text("For money that isn't a split expense, like cash they handed you.") }
      FriendAccountSection(friend: friend)
      Section {
        TextField("UPI ID, e.g. name@okaxis", text: Binding(get: { friend.upiId ?? "" }, set: { friend.upiId = $0.nilIfEmpty }))
          .textInputAutocapitalization(.never).keyboardType(.emailAddress).autocorrectionDisabled()
        TextField("Phone (for Messages)", text: Binding(get: { friend.phone ?? "" }, set: { friend.phone = $0.nilIfEmpty }))
          .keyboardType(.phonePad)
      } footer: { Text("UPI ID lets you pay them from any UPI app; phone fills in Messages when you send a request.") }
      Section("History") {
        ForEach(mine) { e in
          HStack {
            VStack(alignment: .leading) {
              Text(e.note ?? (e.txnId == nil ? "Settle up" : "Split"))
              Text(e.occurredAt.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(Money.format(e.amount)).fontDesign(.rounded).foregroundStyle(e.amount > 0 ? Color.income : Color.expense)
          }
        }
        // A settle-up's money goes with it.
        .onDelete { idx in idx.map { mine[$0] }.forEach { SplitMoney.remove($0, context: context) }; try? context.save(); WidgetRefresh.now() }
      }
    }
    .navigationTitle(friend.name)
    .onDisappear { try? context.save() }
    .sheet(item: $settling) { r in NavigationStack { SettleSheet(request: r) }.environment(router) }
    .onChange(of: scenePhase) { _, phase in if phase == .active, paying != nil { askPaid = true } }
    .alert("Did it go through?", isPresented: $askPaid) {
      Button("Yes, I Paid") {
        if let amount = paying {
          let accountId = SplitMoney.defaultAccount(accounts, preferred: [lastAccountId])
          let made = SplitMoney.settle(friendId: friend.id, name: friend.name, amount: -amount, groupId: groupId, accountId: accountId,
                                       note: "Paid by UPI", context: context)
          try? context.save()
          WidgetRefresh.now()
          let from = accounts.first { $0.id == accountId }.map { " from \($0.name)" } ?? ""
          router.show("Paid \(friend.name) \(Money.format(amount))\(from)") {
            context.delete(made.entry); if let t = made.txn { context.delete(t) }
            try? context.save(); WidgetRefresh.now()
          }
        }
        paying = nil
      }
      Button("No", role: .cancel) { paying = nil }
    } message: { Text("If the UPI app says it worked, we'll record the payment and settle up.") }
    .alert(manual == 1 ? "\(friend.name) owes you" : "You owe \(friend.name)", isPresented: Binding(get: { manual != nil }, set: { if !$0 { manual = nil } })) {
      TextField("Amount", text: $manualAmount).keyboardType(.decimalPad)
      TextField("What for (optional)", text: $manualNote)
      Button("Add") {
        if let p = Money.parse(manualAmount), let sign = manual {
          context.insert(SplitEntry(friendId: friend.id, amount: sign * p, note: manualNote.nilIfEmpty ?? (sign > 0 ? "They owe me" : "I owe them"), groupId: groupId))
          try? context.save()
        }
        manualAmount = ""; manualNote = ""
      }
      Button("Cancel", role: .cancel) { manualAmount = ""; manualNote = "" }
    }
  }

  private func pay(_ url: URL, amount: Int) {
    paying = amount
    openURL(url)
  }

  /// Many UPI apps decline payment links between people, so copy the UPI ID to paste; we ask "Did it go through?" on return.
  private func copyUpi(_ id: String, amount: Int) {
    UIPasteboard.general.string = id
    paying = amount
    router.show("UPI ID copied. Pay \(Money.format(amount)) in any UPI app, then come back.")
  }

  /// Where money from this person most likely lands: the account their latest split was paid from.
  private func lastSplitAccount(_ mine: [SplitEntry]) -> String? {
    guard let tid = mine.filter({ $0.txnId != nil && $0.amount > 0 }).max(by: { $0.occurredAt < $1.occurredAt })?.txnId else { return nil }
    return ((try? context.fetch(FetchDescriptor<Txn>(predicate: #Predicate { $0.id == tid }))) ?? []).first?.accountId
  }
}

// MARK: - Settle up

/// Settle Up: marks what's owed as paid and records the money, so the account balance stays right (SplitMoney).
/// One person can pay part of it. Also records only the money for a settle-up a friend sent from Paisa Pulse.
/// Same as Android SettleSheet.
struct SettleSheet: View {
  let request: SettleRequest
  @Query(sort: \Account.sortOrder) private var allAccounts: [Account]
  @AppStorage(PrefKey.lastAccountId, store: AppGroup.defaults) private var lastAccountId = ""
  @Environment(\.modelContext) private var context
  @Environment(\.dismiss) private var dismiss
  @Environment(Router.self) private var router
  @State private var amount = ""
  @State private var account = ""
  @State private var date = Date.now

  private var single: SettleItem? { request.items.count == 1 ? request.items[0] : nil }
  private var recordOnly: Bool { request.existingEntryId != nil }
  /// What one person pays now: up to what's owed.
  private var paid: Int? {
    guard let s = single else { return nil }
    if recordOnly { return abs(s.balance) }
    guard let p = Money.parse(amount), p <= abs(s.balance) else { return nil }
    return p
  }

  var body: some View {
    let choices = allAccounts.filter { $0.archivedAt == nil && !$0.isHidden }
    let theyPay = request.items.contains { $0.balance > 0 }
    let youPay = request.items.contains { $0.balance < 0 }
    Form {
      if let s = single {
        Section {
          VStack(spacing: 6) {
            Avatar(name: s.name, size: 52)
            Text(s.balance > 0 ? "\(s.name) paid you" : "You paid \(s.name)").font(.subheadline).foregroundStyle(.secondary)
            if recordOnly {
              Text(Money.format(abs(s.balance))).font(.system(size: 40, weight: .bold, design: .rounded))
            }
          }
          .frame(maxWidth: .infinity).padding(.vertical, 4)
        }
        .listRowBackground(Color.clear)
        if !recordOnly {
          Section {
            TextField("Amount", text: $amount).keyboardType(.decimalPad).font(.title2.weight(.semibold)).fontDesign(.rounded)
          } footer: {
            Text(s.balance > 0 ? "\(s.name) owes you \(Money.format(s.balance)). A smaller amount leaves the rest open."
                 : "You owe \(s.name) \(Money.format(-s.balance)). A smaller amount leaves the rest open.")
          }
        }
      } else {
        Section {
          ForEach(request.items) { i in
            HStack(spacing: 12) {
              Avatar(name: i.name)
              Text(i.name)
              Spacer()
              VStack(alignment: .trailing, spacing: 0) {
                Text(Money.format(abs(i.balance))).fontDesign(.rounded).foregroundStyle(i.balance > 0 ? Color.income : Color.expense)
                Text(i.balance > 0 ? "paid you" : "you paid").font(.caption2).foregroundStyle(.secondary)
              }
            }
          }
        }
      }
      Section {
        Picker(theyPay && youPay ? "Account" : theyPay ? "Received in" : "Paid from", selection: $account) {
          Text("Don't move money").tag("")
          ForEach(choices) { a in Text(a.name).tag(a.id) }
        }
        DatePicker("On", selection: $date, in: ...Date.now, displayedComponents: .date)
      } footer: {
        Text(SplitMoney.footer(theyPay: theyPay, youPay: youPay, recording: !account.isEmpty))
      }
    }
    .navigationTitle(recordOnly ? "Record the Money" : "Settle Up")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
      ToolbarItem(placement: .confirmationAction) {
        Button(recordOnly ? "Add" : "Settle", action: save).disabled(single != nil && paid == nil)
      }
    }
    .onAppear {
      if let s = single, !recordOnly { amount = SplitMoney.amountText(abs(s.balance)) }
      account = SplitMoney.defaultAccount(allAccounts, preferred: [request.preferredAccount, lastAccountId]) ?? ""
    }
  }

  private func save() {
    let accountId = account.nilIfEmpty
    // Today keeps the time; an earlier day is that day.
    let at = Calendar.current.isDateInToday(date) ? Date.now : date
    if recordOnly {
      if let s = single, let entryId = request.existingEntryId, let accountId {
        let t = SplitMoney.record(entryId: entryId, name: s.name, amount: s.balance, accountId: accountId, at: at, note: request.note, context: context)
        try? context.save()
        WidgetRefresh.now()
        router.show(s.balance > 0 ? "\(s.name) paid you \(Money.format(s.balance))" : "Paid \(s.name) \(Money.format(-s.balance))") {
          context.delete(t); try? context.save(); WidgetRefresh.now()
        }
      }
      dismiss()
      return
    }
    var made: [(entry: SplitEntry, txn: Txn?)] = []
    for i in request.items {
      let value = single == nil ? i.balance : (paid ?? 0) * (i.balance > 0 ? 1 : -1)
      guard value != 0 else { continue }
      made.append(SplitMoney.settle(friendId: i.friendId, name: i.name, amount: value, groupId: request.groupId, accountId: accountId,
                                    at: at, note: request.note, context: context))
    }
    try? context.save()
    WidgetRefresh.now()
    var text = "Settled up everyone"
    if let s = single, let p = paid {
      text = p < abs(s.balance) ? (s.balance > 0 ? "\(s.name) paid \(Money.format(p))" : "Paid \(s.name) \(Money.format(p))") : "Settled with \(s.name)"
    }
    router.show(text) {
      for m in made { context.delete(m.entry); if let t = m.txn { context.delete(t) } }
      try? context.save()
      WidgetRefresh.now()
    }
    dismiss()
  }
}

// MARK: - Groups

struct GroupDetailView: View {
  @Bindable var group: SplitGroup
  @Query(sort: \Friend.name) private var friends: [Friend]
  @Query(sort: \SplitEntry.occurredAt, order: .reverse) private var entries: [SplitEntry]
  @Environment(\.modelContext) private var context
  @Environment(\.dismiss) private var dismiss
  @Environment(Router.self) private var router
  @State private var editing = false
  @State private var settling: SettleRequest?

  var body: some View {
    let mine = entries.filter { $0.groupId == group.id }
    let balances = Splits.balances(mine)
    let members = friends.filter { group.memberIds.contains($0.id) }
    List {
      Section {
        HStack(spacing: 0) {
          SummaryCell(label: "Owed to you", value: balances.values.filter { $0 > 0 }.reduce(0, +), color: .income)
          SummaryCell(label: "You owe", value: -balances.values.filter { $0 < 0 }.reduce(0, +), color: .expense)
        }
        .frame(height: 52)
      }
      Section {
        ForEach(members) { f in
          NavigationLink(value: NavRoute.friend(f.id, group: group.id)) {
            HStack {
              Avatar(name: f.name); Text(f.name)
              if f.userId != nil { Image(systemName: "person.crop.circle.badge.checkmark").font(.caption).foregroundStyle(.secondary).accessibilityLabel("On Paisa Pulse") }
              Spacer(); BalanceLabel(balance: balances[f.id] ?? 0)
            }
          }
        }
        Button { editing = true } label: { Label("Add People", systemImage: "person.badge.plus") }
      } header: { Text("Members") } footer: {
        Text("Add a friend, someone new, or someone already on Paisa Pulse (find them by @username, email or phone).")
      }
      if balances.values.contains(where: { $0 != 0 }) {
        Section {
          Button {
            let items = balances.filter { $0.value != 0 }
              .map { f, b in SettleItem(friendId: f, name: friends.first { $0.id == f }?.name ?? "Friend", balance: b) }
              .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            settling = SettleRequest(items: items, groupId: group.id)
          } label: { Label("Settle Up Everyone…", systemImage: "checkmark.circle") }
        } footer: { Text("Marks every balance in this group as paid and records the money.") }
      }
      Section("Activity") {
        ForEach(mine.prefix(50)) { e in
          HStack {
            VStack(alignment: .leading) {
              Text(e.note ?? "Split")
              Text("\(friends.first { $0.id == e.friendId }?.name ?? "Friend") · \(e.occurredAt.formatted(date: .abbreviated, time: .omitted))")
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(Money.format(e.amount)).fontDesign(.rounded).foregroundStyle(e.amount > 0 ? Color.income : Color.expense)
          }
        }
      }
    }
    .navigationTitle(group.name)
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        Menu {
          Button { editing = true } label: { Label("Edit", systemImage: "pencil") }
          Button(role: .destructive) { context.delete(group); try? context.save(); dismiss() } label: { Label("Delete Group", systemImage: "trash") }
        } label: { Image(systemName: "ellipsis") }
      }
    }
    .sheet(isPresented: $editing) { NavigationStack { GroupFormView(group: group) } }
    .sheet(item: $settling) { r in NavigationStack { SettleSheet(request: r) }.environment(router) }
  }
}

struct GroupFormView: View {
  var group: SplitGroup?
  @Query(sort: \Friend.name) private var friends: [Friend]
  @Environment(\.modelContext) private var context
  @Environment(\.dismiss) private var dismiss
  @State private var name = ""
  @State private var members: [String] = []
  @State private var created: [Friend] = []

  var body: some View {
    Form {
      TextField("Name (Flatmates, Goa trip…)", text: $name)
      Section {
        MemberPicker(members: $members, created: $created)
      } header: { Text("Members") } footer: {
        Text("Someone already on Paisa Pulse? Find them by @username, email or phone, and the group's shared expenses show up on their phone too.")
      }
    }
    .navigationTitle(group == nil ? "New Group" : "Edit Group")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .cancellationAction) {
        Button("Cancel") { for f in created { context.delete(f) }; try? context.save(); dismiss() }
      }
      ToolbarItem(placement: .confirmationAction) {
        Button("Save") {
          if let group { group.name = name; group.memberIds = members } else { context.insert(SplitGroup(name: name, memberIds: members)) }
          try? context.save(); dismiss()
        }
        .disabled(name.nilIfEmpty == nil || members.isEmpty)
      }
    }
    .onAppear { if let group { name = group.name; members = group.memberIds } }
  }
}

/// Friends to tick for a group or plan, with "add by name" and "find on Paisa Pulse".
/// Friends linked to an account carry a badge: they see the shared expenses on their phone.
struct MemberPicker: View {
  @Binding var members: [String]
  /// Friends made here, so Cancel can remove them again.
  @Binding var created: [Friend]
  var onChange: () -> Void = {}
  @Query(sort: \Friend.name) private var friends: [Friend]
  @Environment(\.modelContext) private var context
  @State private var finding = false

  var body: some View {
    ForEach(friends) { f in
      Button {
        if members.contains(f.id) { members.removeAll { $0 == f.id } } else { members.append(f.id) }
        onChange()
      } label: {
        HStack {
          Image(systemName: members.contains(f.id) ? "checkmark.circle.fill" : "circle").foregroundStyle(members.contains(f.id) ? Color.accentColor : .secondary)
          Avatar(name: f.name, size: 28)
          Text(f.name).foregroundStyle(.primary)
          Spacer()
          if f.userId != nil {
            Image(systemName: "person.crop.circle.badge.checkmark").foregroundStyle(.secondary).accessibilityLabel("On Paisa Pulse")
          }
        }
      }
    }
    Button { finding = true } label: { Label("Add People", systemImage: "person.badge.plus") }
      .sheet(isPresented: $finding) {
        NavigationStack {
          AddPeopleSheet(chosen: Set(members)) { f, isNew in
            if !members.contains(f.id) { members.append(f.id) }
            if isNew { created.append(f) }
            onChange()
          }
        }
      }
  }
}
