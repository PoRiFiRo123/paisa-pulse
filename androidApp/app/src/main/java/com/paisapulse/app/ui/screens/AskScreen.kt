package com.paisapulse.app.ui.screens

import android.app.Activity
import android.content.Intent
import android.speech.RecognizerIntent
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.unit.dp
import com.paisapulse.app.data.Prefs
import com.paisapulse.app.data.Store
import com.paisapulse.app.logic.Money
import com.paisapulse.app.logic.Ask
import com.paisapulse.app.ui.*

/**
 * Ask about your money: typed or spoken, answered on the phone from your own data (Ask.kt, no AI or cloud).
 * Same as iPhone's AskView (which can also use Apple's on-device model for unusual wording).
 */
@Composable fun AskScreen(initial: String? = null) {
  val db by Store.db.collectAsState()
  val l = remember(db) { Lookups(db) }
  var q by remember { mutableStateOf(initial ?: "") }
  var asked by remember { mutableStateOf(initial) }
  LaunchedEffect(Unit) { Tips.done(Tips.voice.id) }
  val data = remember(db) {
    Ask.Data(db.liveTxns, db.categories, db.accounts, db.budgets, db.friends, db.splitEntries, db.loans, db.loanPayments, db.recurringRules)
  }
  val answer = remember(asked, data) { asked?.takeIf { it.isNotBlank() }?.let { Ask.ask(it, data) } }
  val view = androidx.compose.ui.platform.LocalView.current
  fun ask(text: String) { q = text; asked = text; Haptics.soft(view) }
  val speech = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) { r ->
    if (r.resultCode == Activity.RESULT_OK) r.data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull()?.let { ask(it) }
  }
  fun listen() {
    val i = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
      .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
      .putExtra(RecognizerIntent.EXTRA_LANGUAGE, "en-IN")
      .putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
      .putExtra(RecognizerIntent.EXTRA_PROMPT, "Ask, e.g. how much on food this month?")
    runCatching { speech.launch(i) }.onFailure { Ui.show("Speech isn't available on this phone. Type it instead.") }
  }

  PScreen("Ask", back = true) {
    item {
      Row(Modifier.padding(horizontal = 16.dp, vertical = 6.dp).clip(RoundedCornerShape(14.dp)).background(C.card).padding(start = 4.dp, end = 8.dp),
        verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.weight(1f)) { FieldRow(q, { q = it }, "Ask about your money", onDone = { ask(q) }) }
        Box(Modifier.size(36.dp).clip(CircleShape).background(C.accent).clickable { listen() }, contentAlignment = Alignment.Center) {
          Icon(Sym.of("mic.fill"), "Speak", tint = androidx.compose.ui.graphics.Color.White, modifier = Modifier.size(18.dp))
        }
      }
    }
    item {
      Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 6.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Ask.examples.forEach { e ->
          Text(e, style = T.subhead, color = C.accent, modifier = Modifier.clip(RoundedCornerShape(50)).background(C.card).clickable { ask(e) }
            .padding(horizontal = 12.dp, vertical = 8.dp))
        }
      }
    }
    answer?.let { a ->
      group {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
          a.amount?.takeIf { it != 0L }?.let { RollingText(Money.format(kotlin.math.abs(it), Prefs.hideAmounts), T.amount(30), C.label) }
          Text(a.text, style = T.body, color = C.label)
        }
      }
      val hits = a.txnIds.mapNotNull { id -> db.transactions.firstOrNull { it.id == id } }
      if (hits.isNotEmpty()) group(if (hits.size > 30) "Latest 30 of ${hits.size}" else "Entries") {
        hits.take(30).forEachIndexed { i, t -> if (i > 0) Divider(64.dp); TxnRow(t, l) }
      }
    }
    if (answer == null) item {
      Text("Answers are worked out on this phone from your own entries. Nothing is sent anywhere.", style = T.footnote, color = C.secondary,
        modifier = Modifier.padding(horizontal = 20.dp, vertical = 8.dp))
    }
  }
}
