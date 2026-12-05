import SwiftUI
import TipKit

// One-time hints (TipKit). Each shows once, at the moment it helps, and goes away for good after × or once the
// feature is used (`invalidate(reason: .actionPerformed)`). One per screen, so they never stack.
// Android shows the same words (ui/Tips.kt).

/// Home's mic.
struct VoiceTip: Tip {
  var title: Text { Text("Say it, or hold for Ask") }
  var message: Text? { Text("Tap the mic and say \"Swiggy 450\". Hold it to ask \"How much on food this month?\"") }
  var image: Image? { Image(systemName: "mic.fill") }
}

/// Quick Add's screenshot button.
struct ScreenshotTip: Tip {
  var title: Text { Text("Add from screenshots") }
  var message: Text? { Text("Pick payment screenshots from GPay, PhonePe or your bank app. They're read on this phone.") }
  var image: Image? { Image(systemName: "photo.on.rectangle") }
}

/// Above Activity's list.
struct RowActionsTip: Tip {
  var title: Text { Text("Swipe or hold a transaction") }
  var message: Text? { Text("Swipe right to duplicate, left to delete. Hold it to edit.") }
  var image: Image? { Image(systemName: "hand.tap.fill") }
}

/// Above the budgets list.
struct PaceTip: Tip {
  var title: Text { Text("The tick is where you'll land") }
  var message: Text? { Text("Each bar's tick shows where that budget ends up at your current pace.") }
  var image: Image? { Image(systemName: "gauge.with.dots.needle.33percent") }
}

/// The first time Browse opens.
struct BrowseTip: Tip {
  var title: Text { Text("Everything is here now") }
  var message: Text? { Text("Budgets, splits, insights and the rest live in Browse. Search finds any feature or setting.") }
  var image: Image? { Image(systemName: "square.grid.2x2.fill") }
}

enum PaisaTips {
  /// Call once at launch. CI screenshots: `-PaisaDemo YES` hides tips, `-PaisaTips YES` shows them all.
  static func configure() {
    let d = UserDefaults.standard
    if d.bool(forKey: "PaisaTips") {
      try? Tips.resetDatastore()
      Tips.showAllTipsForTesting()
    } else if d.bool(forKey: "PaisaDemo") {
      Tips.hideAllTipsForTesting()
    }
    try? Tips.configure([.displayFrequency(.immediate)])
  }
}
