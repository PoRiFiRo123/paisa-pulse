import SwiftUI
import WidgetKit

/// Home's "Get started" card: a few steps that tick themselves off from your data (FeatureIndex.startSteps).
/// Hide puts it away for good; it also goes once every step is done. Android: getStartedGroup in ui/screens/Browse.kt.
struct GetStartedSection: View {
  let done: Set<String>
  @Environment(Router.self) private var router
  @AppStorage(PrefKey.getStartedHidden, store: AppGroup.defaults) private var hiddenCard = false

  var body: some View {
    Section {
      ForEach(FeatureIndex.startSteps) { step in
        let isDone = done.contains(step.id)
        if let route = FeatureNav.route(step.feature) {
          NavigationLink(value: route) { StepRow(step: step, done: isDone) }
        } else {
          Button { FeatureNav.run(step.feature, router: router) } label: { StepRow(step: step, done: isDone) }
        }
      }
    } header: {
      HStack {
        Text("Get started")
        Spacer()
        Text("\(done.count) of \(FeatureIndex.startSteps.count)").font(.subheadline).foregroundStyle(.secondary).monospacedDigit().textCase(nil)
        Button("Hide") { withAnimation(.quick) { hiddenCard = true } }.font(.subheadline).textCase(nil).padding(.leading, 8)
      }
    }
  }
}

private struct StepRow: View {
  let step: FeatureIndex.StartStep
  let done: Bool

  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: done ? "checkmark.circle.fill" : "circle")
        .font(.title3)
        .foregroundStyle(done ? Color.income : Color(.tertiaryLabel))
        .contentTransition(.symbolEffect(.replace))
      // Plain colours, not .primary/.secondary: inside a Button those resolve to the tint.
      VStack(alignment: .leading, spacing: 1) {
        Text(step.title).foregroundStyle(done ? Color.secondary : Color.primary)
        if !done { Text(step.subtitle).font(.footnote).foregroundStyle(Color.secondary) }
      }
    }
    .padding(.vertical, 1)
    .accessibilityElement(children: .combine)
    .accessibilityValue(done ? "Done" : "Not done yet")
  }
}

/// Whether a Paisa Pulse widget or control is on this phone (Get started's last step). Once seen, it stays done.
enum WidgetPresence {
  @MainActor static func refresh() async {
    guard !AppGroup.defaults.bool(forKey: PrefKey.hasWidget) else { return }
    let widgets: Int = await withCheckedContinuation { c in
      WidgetCenter.shared.getCurrentConfigurations { result in c.resume(returning: (try? result.get())?.count ?? 0) }
    }
    var found = widgets > 0
    if !found, let controls = try? await ControlCenter.shared.currentControls() { found = !controls.isEmpty }
    if found { AppGroup.defaults.set(true, forKey: PrefKey.hasWidget) }
  }
}
