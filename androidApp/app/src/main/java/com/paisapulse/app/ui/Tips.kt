package com.paisapulse.app.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntRect
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Popup
import androidx.compose.ui.window.PopupPositionProvider
import androidx.compose.ui.window.PopupProperties
import com.paisapulse.app.data.Prefs

/**
 * One-time hints, the same words and rules as the iPhone's TipKit tips (App/Features/Tips.swift). Each shows once,
 * at the moment it helps, and goes away for good after × or once the feature is used ([done]).
 * One tip on screen at a time.
 */
object Tips {
  data class Tip(val id: String, val title: String, val message: String, val icon: String)

  /** Home's mic. */
  val voice = Tip("voice", "Say it, or hold for Ask", "Tap the mic and say \"Swiggy 450\". Hold it to ask \"How much on food this month?\"", "mic.fill")
  /** Quick Add's screenshot button. */
  val screenshot = Tip("screenshot", "Add from screenshots", "Pick payment screenshots from GPay, PhonePe or your bank app. They're read on this phone.", "photo.on.rectangle")
  /** Above Activity's list. */
  val rows = Tip("rows", "Swipe or hold a transaction", "Swipe right to duplicate, left to delete. Hold it to edit.", "hand.tap.fill")
  /** Above the budgets list. */
  val pace = Tip("pace", "The tick is where you'll land", "Each bar's tick shows where that budget ends up at your current pace.", "gauge.with.dots.needle.33percent")
  /** The first time Browse opens. */
  val browse = Tip("browse", "Everything is here now", "Budgets, splits, insights and the rest live in Browse. Search finds any feature or setting.", "square.grid.2x2.fill")

  /** CI screenshots: hidden with sample data unless the launch asks for them. */
  var hideAll by mutableStateOf(false)
  /** The tip on screen now (one at a time). */
  var active by mutableStateOf<String?>(null)

  private fun doneSet() = Prefs.tipsDone.split(',').filter { it.isNotEmpty() }.toSet()
  fun eligible(t: Tip) = !hideAll && t.id !in doneSet()

  /** Never show this tip again (closed, or the feature was used). */
  fun done(id: String) {
    if (active == id) active = null
    val d = doneSet()
    if (id !in d) Prefs.set("tipsDone", (d + id).joinToString(","))
  }

  /** CI: forget every tip so they all show. */
  fun showAll() { hideAll = false; Prefs.set("tipsDone", "") }
}

/** Claims the one tip slot while [tip] can show; frees it when it can't or leaves the screen. */
@Composable private fun rememberTipShown(tip: Tips.Tip, visible: Boolean): Boolean {
  val can = visible && Tips.eligible(tip)
  LaunchedEffect(can, Tips.active) {
    if (can && Tips.active == null) Tips.active = tip.id
    else if (!can && Tips.active == tip.id) Tips.active = null
  }
  DisposableEffect(tip.id) { onDispose { if (Tips.active == tip.id) Tips.active = null } }
  return can && Tips.active == tip.id
}

/** A tip that points at [anchor] (a button), in a bubble under it, like a TipKit popover. */
@Composable fun TipBubble(tip: Tips.Tip, visible: Boolean = true, anchor: @Composable () -> Unit) {
  Box {
    anchor()
    if (rememberTipShown(tip, visible)) {
      val density = LocalDensity.current
      val position = remember(density) { TipPosition(with(density) { 2.dp.roundToPx() }, with(density) { 12.dp.roundToPx() }) }
      Popup(popupPositionProvider = position, onDismissRequest = {}, properties = PopupProperties(focusable = false)) {
        Column(Modifier.widthIn(max = 320.dp)) {
          if (!position.above) Caret(position.caretX, up = true)
          TipCard(tip, Modifier.shadow(12.dp, RoundedCornerShape(18.dp), ambientColor = Color.Black.copy(alpha = 0.18f), spotColor = Color.Black.copy(alpha = 0.18f)))
          if (position.above) Caret(position.caretX, up = false)
        }
      }
    }
  }
}

/** A tip in a list, like a TipKit TipView. */
@Composable fun InlineTip(tip: Tips.Tip, modifier: Modifier = Modifier) {
  if (rememberTipShown(tip, true)) TipCard(tip, modifier.padding(horizontal = 16.dp, vertical = 6.dp))
}

@Composable private fun TipCard(tip: Tips.Tip, modifier: Modifier = Modifier) {
  Row(modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).background(C.card).padding(start = 14.dp, top = 12.dp, bottom = 14.dp, end = 4.dp),
    verticalAlignment = Alignment.Top) {
    Icon(Sym.of(tip.icon), null, tint = C.accent, modifier = Modifier.padding(top = 2.dp).size(26.dp))
    Spacer(Modifier.width(12.dp))
    Column(Modifier.weight(1f).padding(top = 2.dp)) {
      Text(tip.title, style = T.headline, color = C.label)
      Text(tip.message, style = T.subhead, color = C.secondary, modifier = Modifier.padding(top = 2.dp))
    }
    Box(Modifier.size(40.dp).clip(RoundedCornerShape(20.dp)).clickable { Tips.done(tip.id) }.semantics { contentDescription = "Close tip" },
      contentAlignment = Alignment.Center) {
      Icon(Sym.of("xmark"), null, tint = C.secondary, modifier = Modifier.size(16.dp))
    }
  }
}

/** The little triangle that points at the button. [x]: the button's centre from the bubble's left edge, in px. */
@Composable private fun Caret(x: Int, up: Boolean) {
  val fill = C.card
  val w = 18.dp; val h = 9.dp
  Canvas(Modifier.fillMaxWidth().height(h)) {
    val cx = x.toFloat().coerceIn(w.toPx(), size.width - w.toPx())
    val half = w.toPx() / 2
    val p = Path().apply {
      if (up) { moveTo(cx - half, size.height); lineTo(cx, 0f); lineTo(cx + half, size.height) }
      else { moveTo(cx - half, 0f); lineTo(cx, size.height); lineTo(cx + half, 0f) }
      close()
    }
    drawPath(p, fill)
  }
}

/** Under the anchor (above it if there's no room), kept on screen; remembers where the caret goes. */
private class TipPosition(private val gap: Int, private val margin: Int) : PopupPositionProvider {
  var caretX by mutableIntStateOf(0)
  var above by mutableStateOf(false)
  override fun calculatePosition(anchorBounds: IntRect, windowSize: IntSize, layoutDirection: LayoutDirection, popupContentSize: IntSize): IntOffset {
    val x = (anchorBounds.center.x - popupContentSize.width / 2).coerceIn(margin, maxOf(margin, windowSize.width - popupContentSize.width - margin))
    val below = anchorBounds.bottom + gap
    val up = below + popupContentSize.height > windowSize.height - margin
    val y = if (up) anchorBounds.top - gap - popupContentSize.height else below
    val c = anchorBounds.center.x - x
    if (c != caretX) caretX = c
    if (up != above) above = up
    return IntOffset(x, y)
  }
}
