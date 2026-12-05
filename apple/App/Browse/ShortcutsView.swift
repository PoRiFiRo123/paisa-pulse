import AppIntents
import SwiftUI

/// Every way to add or ask without opening the app, and how to set each one up.
/// Android's page has one-tap tiles, a widget and a home-screen shortcut instead (ui/screens/Browse.kt › ShortcutsScreen).
struct ShortcutsView: View {
  var body: some View {
    List {
      Section {
        SiriTipView(intent: OpenSayItIntent())
      } footer: {
        Text("Siri knows Paisa Pulse already: no setup.")
      }

      Section("Without opening the app") {
        HowRow(title: "Action Button", icon: "button.programmable", color: "#FF9500",
               text: "Settings › Action Button › Controls › Paisa Pulse › Say It. Press it and speak.")
        HowRow(title: "Control Center", icon: "switch.2", color: "#5E5CE6",
               text: "Swipe down from the top right, tap +, then Add a Control › Paisa Pulse: Say It or Add Expense.")
        HowRow(title: "Lock Screen", icon: "lock.fill", color: "#34C759",
               text: "Touch and hold the Lock Screen, tap Customise, then swap a bottom button for Say It or Add Expense.")
        HowRow(title: "Widgets", icon: "apps.iphone", color: "#5856D6",
               text: "Touch and hold the Home Screen or Lock Screen, tap Edit or Customise, then Add Widget › Paisa Pulse.")
      }

      Section {
        HowRow(title: "Siri", icon: "mic.fill", color: "#FF2D55",
               text: "Say \u{201C}Say it in Paisa Pulse\u{201D}, \u{201C}Ask Paisa Pulse\u{201D} or \u{201C}Log in Paisa Pulse\u{201D}.")
        ShortcutsLink()
      } header: {
        Text("Siri and Shortcuts")
      } footer: {
        Text("Shortcuts also has Add Expense, Add Income and Log Bank Message for your own automations.")
      }

      Section("From other apps") {
        HowRow(title: "Share a screenshot", icon: "square.and.arrow.up", color: "#AF52DE",
               text: "In GPay, PhonePe or your bank app, share the payment screenshot to Paisa Pulse.")
        NavigationLink(value: NavRoute.autoCapture) {
          HowRow(title: "Bank messages", icon: "message.badge.filled.fill", color: "#34C759",
                 text: "A Shortcuts automation sends bank SMS here to review.")
        }
        HowRow(title: "App icon", icon: "hand.tap.fill", color: "#007AFF",
               text: "Touch and hold the Paisa Pulse icon for Add Expense, Add Income, From Screenshots and Say It.")
      }
    }
    .navigationTitle("Shortcuts & Widgets")
  }
}

/// One way in, with how to set it up.
private struct HowRow: View {
  let title: String
  let icon: String
  let color: String
  let text: String

  var body: some View {
    HStack(alignment: .top, spacing: 12) {
      CategoryBadge(icon: icon, color: color, size: 30)
      VStack(alignment: .leading, spacing: 2) {
        Text(title).foregroundStyle(.primary)
        Text(text).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
    }
    .padding(.vertical, 2)
    .accessibilityElement(children: .combine)
  }
}
