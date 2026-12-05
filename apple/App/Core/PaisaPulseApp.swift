import AppIntents
import SwiftData
import SwiftUI
import UserNotifications

@main
struct PaisaPulseApp: App {
  @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
  let container: ModelContainer = {
    let c = Store.makeContainer()
    c.mainContext.undoManager = UndoManager() // shake to undo
    Cloud.container = c
    return c
  }()
  @State private var router = Router()
  @AppStorage(PrefKey.theme, store: AppGroup.defaults) private var theme = "system"
  @AppStorage(PrefKey.accent, store: AppGroup.defaults) private var accent = "indigo"
  @AppStorage(PrefKey.customAccent, store: AppGroup.defaults) private var customAccent = "#5E5CE6"
  @Environment(\.scenePhase) private var phase

  init() { PaisaTips.configure() }

  var body: some Scene {
    WindowGroup {
      RootView()
        .environment(router)
        .tint(accent == "custom" ? Color(hex: customAccent) : Palette.accent(accent))
        .preferredColorScheme(theme == "light" ? .light : theme == "dark" ? .dark : nil)
        .onOpenURL { router.handle(url: $0) }
        .onReceive(NotificationCenter.default.publisher(for: QuickActions.notification)) { n in
          if let url = n.object as? URL { _ = PendingRoute.take(); QuickActions.pending = nil; router.handle(url: url) }
        }
        .onChange(of: phase) { _, p in if p == .active, let url = PendingRoute.take() { router.handle(url: url) } }
        .task {
          KeyboardDismiss.shared.install()
          QuickActions.install()
          if let url = QuickActions.pending { QuickActions.pending = nil; router.handle(url: url) }
          if let url = PendingRoute.take() { router.handle(url: url) }
        }
    }
    .modelContainer(container)
  }
}

struct InviteCode: Identifiable { var code: String; var id: String { code } }

/// The four tabs plus the + (`search` is the role iOS gives the separate round button). `browse` is the features hub.
enum AppTab: Hashable { case home, activity, accounts, browse, search }

/// Where the add sheet should open.
struct AddRequest: Identifiable {
  let id = UUID()
  var type: TxnType = .expense
  var editing: Txn? = nil
  var date: Date? = nil
  var accountId: String? = nil
  var tripId: String? = nil
}

struct ToastMessage: Identifiable, Equatable {
  let id = UUID()
  let text: String
  var undo: (() -> Void)? = nil
  var error = false
  static func == (a: ToastMessage, b: ToastMessage) -> Bool { a.id == b.id }
}

@Observable final class Router {
  var tab: AppTab = .home
  var add: AddRequest?
  var toast: ToastMessage?
  /// Screenshot capture sheet (Add button menu, Settings).
  var capture = false
  /// "screenshot" or "alerts" (bank messages from the Shortcuts automation).
  var captureMode = "screenshot"
  /// After saving a split: ask the people who owe you (Messages, QR, link).
  var request: SplitRequest?
  /// Hides the floating tab bar (Activity select mode).
  var hideTabBar = false
  /// Toggled when the selected tab is tapped again.
  var popToRoot = false
  /// paisapulse://invite?c=CODE (a friend's invite link or QR).
  var invite: InviteCode?
  /// A screen to push on the current tab (notification taps); the tab's stack takes it and clears it.
  var route: NavRoute?

  /// paisapulse://add?type=expense|income|transfer (widget, Control Center, Shortcuts).
  func handle(url: URL) {
    guard url.scheme == "paisapulse" else { return }
    if url.host == "add" {
      let type = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "type" })?.value
      add = AddRequest(type: TxnType(rawValue: type ?? "") ?? .expense)
    } else if url.host == "capture" {
      let m = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "mode" }?.value
      captureMode = m == "alerts" || m == "voice" ? m! : "screenshot"
      capture = true
    } else if url.host == "pi" {
      // paisapulse://pi?host=frame.local:8787&token=… from pi-sideload's setup: connects Install Now.
      let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
      if let h = q.first(where: { $0.name == "host" })?.value, let t = q.first(where: { $0.name == "token" })?.value, !h.isEmpty, !t.isEmpty {
        Task { @MainActor in PiInstaller.shared.connect(host: h, token: t) }
        show("Connected to your Pi")
      }
    } else if url.host == "invite" {
      invite = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "c" })?.value.map { InviteCode(code: $0) }
    } else if url.host == "open" {
      // paisapulse://open/insights?period=week, /bills, /budgets, /loans, /loan?id=…, /splits (notifications).
      let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
      func v(_ n: String) -> String? { q.first { $0.name == n }?.value }
      let r: NavRoute? = switch url.lastPathComponent {
      case "insights": .insights(v("period") ?? "week")
      case "bills": .bills
      case "budgets": .budgets
      case "loans": .loans
      case "splits": .splits
      case "inbox": .inbox
      case "ask": .ask(v("q"))
      case "loan": v("id").map { .loan($0) }
      case "account": v("id").map { .account($0) }
      default: nil
      }
      add = nil; capture = false
      if let r { tab = .home; popToRoot.toggle(); route = r }
    } else if url.host == "tab" {
      switch url.lastPathComponent {
      case "activity", "search": tab = .activity
      case "accounts": tab = .accounts
      case "browse": tab = .browse
      // Settings lives in Browse now.
      case "settings": tab = .browse; popToRoot.toggle(); route = .settings
      default: tab = .home
      }
    }
  }

  /// A problem message: shows like a toast with an error tap.
  func showError(_ text: String) { show(text, error: true) }

  func show(_ text: String, undo: (() -> Void)? = nil, error: Bool = false) {
    let msg = ToastMessage(text: text, undo: undo, error: error)
    toast = msg
    Task { @MainActor in
      try? await Task.sleep(for: .seconds(5))
      if self.toast == msg { self.toast = nil }
    }
  }
}

/// Long-press the app icon: Add Expense, Add Income, From Screenshots, Search (same as Android's shortcuts).
enum QuickActions {
  static let notification = Notification.Name("PaisaQuickAction")
  nonisolated(unsafe) static var pending: URL?

  @MainActor static func install() {
    func item(_ type: String, _ title: String, _ icon: String) -> UIApplicationShortcutItem {
      UIApplicationShortcutItem(type: type, localizedTitle: title, localizedSubtitle: nil, icon: UIApplicationShortcutIcon(systemImageName: icon))
    }
    UIApplication.shared.shortcutItems = [
      item("paisapulse://add?type=expense", "Add Expense", "minus.circle"),
      item("paisapulse://add?type=income", "Add Income", "plus.circle"),
      item("paisapulse://capture", "From Screenshots", "photo.on.rectangle"),
      item("paisapulse://capture?mode=voice", "Say It", "mic"),
    ]
  }

  static func fire(_ type: String) {
    guard let url = URL(string: type) else { return }
    NotificationCenter.default.post(name: notification, object: url)
  }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
  func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
    Cloud.registerBackground()
    UNUserNotificationCenter.current().delegate = self
    return true
  }

  func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                   options: UIScene.ConnectionOptions) -> UISceneConfiguration {
    if let item = options.shortcutItem { QuickActions.pending = URL(string: item.type) }
    let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
    config.delegateClass = QuickActionSceneDelegate.self
    return config
  }
}

/// Tapping a notification opens its screen (`userInfo["link"]`, a paisapulse:// URL); shown in the app too.
extension AppDelegate: UNUserNotificationCenterDelegate {
  func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
    guard let link = response.notification.request.content.userInfo["link"] as? String, let url = URL(string: link) else { return }
    await MainActor.run {
      QuickActions.pending = url // cold launch: picked up when the app's first view appears
      QuickActions.fire(link)
    }
  }
  func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
    [.banner, .list, .sound]
  }
}

final class QuickActionSceneDelegate: NSObject, UIWindowSceneDelegate {
  func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
    QuickActions.fire(shortcutItem.type)
    completionHandler(true)
  }
}

/// Shows "Add Expense" and "Add Income" in Shortcuts, Spotlight and the Action Button list without setup.
struct PaisaShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(intent: OpenAddExpenseIntent(), phrases: ["Add an expense in \(.applicationName)", "Log spending in \(.applicationName)"],
                shortTitle: "Add Expense", systemImageName: "minus.circle")
    AppShortcut(intent: OpenAddIncomeIntent(), phrases: ["Add income in \(.applicationName)"],
                shortTitle: "Add Income", systemImageName: "plus.circle")
    AppShortcut(intent: LogBankMessageIntent(), phrases: ["Log a bank message in \(.applicationName)"],
                shortTitle: "Log Bank Message", systemImageName: "message.badge")
    AppShortcut(intent: OpenSayItIntent(), phrases: ["Say it in \(.applicationName)", "Open \(.applicationName) voice", "Talk to \(.applicationName)"],
                shortTitle: "Say It", systemImageName: "mic.fill")
    AppShortcut(intent: AskPaisaPulseIntent(), phrases: ["Ask \(.applicationName)", "Ask \(.applicationName) a question",
                                                         "Check my spending in \(.applicationName)"],
                shortTitle: "Ask", systemImageName: "sparkles")
    AppShortcut(intent: LogSpokenIntent(), phrases: ["Log in \(.applicationName)", "Log spending with \(.applicationName)",
                                                     "Add to \(.applicationName)"],
                shortTitle: "Log Spending", systemImageName: "mic")
  }
}
