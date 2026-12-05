# Product

<!-- impeccable:product-schema 1 -->

## Platform

ios

## Users

People in India who manage their own money on their phone: salaried, a couple of bank accounts, a credit card, UPI for everyday spending, and costs shared with friends and family. The job is to know where the money went, stay inside budgets, and keep track of who owes whom, with as little typing as possible. The builder is the first user.

## Product Purpose

Paisa Pulse is a free, private personal finance app for India. It makes four things quick:

- Logging money: type it, say it (English or Hinglish), share a payment screenshot, let bank SMS and notifications fill it in, or import a statement.
- Seeing where it went: insights, budget pace, the monthly recap and net worth.
- Planning ahead: budgets, bills, subscriptions, goals and trips.
- Settling with people: splits, and Lent & Borrowed.

Success means every feature can be found in a couple of taps and gets used, not just shipped.

## Positioning

- Everything stays on the phone. There is no bank linking, and the personal ledger never goes to a server. Only shared splits sync, and only when the user signs in.
- Indian money conventions throughout: lakh and crore, UPI, Indian bank formats, and Hinglish voice.
- More than a tracker: splits, Lent & Borrowed, trips and spending pace live in one app.
- Never name competitors.

## Operating Context

- Used one-handed on a phone, often right after paying: UPI at a shop, or splitting a dinner.
- Installed by sideloading:
  - iPhone: free Apple ID, over USB.
  - Android: APK from GitHub Releases.
- The user's devices are an iPhone 17 Pro and a Redmi Note 13 5G.

## Capabilities and Constraints

- **Two native apps, one product.**
  - iOS is SwiftUI (`apple/`); Android is Kotlin + Jetpack Compose (`androidApp/`).
  - Every feature and UX change ships on both apps, looking and behaving the same.
  - Android mirrors the iOS design, using Inter and rounded Material Symbols in place of SF Pro and SF Symbols.
- **iOS uses native components first:** system TabView and Liquid Glass, no custom look-alikes. Glass is only for floating controls; content stays solid.
- **Free Apple ID limits:**
  - All three app slots are used (app, widget, share), so no new extensions without asking.
  - No remote push notifications.
- **Money rules:**
  - Amounts are stored as integer paise.
  - No minus signs anywhere. Use colour (red, green, grey) and "₹X due" instead.
- **Wording:**
  - Always "Lent & Borrowed", never "loan", in the UI.
  - The UI is English only; voice and Ask also understand Hinglish.
- **Cards:** never store full card numbers or CVVs.

## Brand Commitments

- The name is Paisa Pulse, and the mark is a ₹ logo.
- The voice is plain and short Indian English, without jargon.

## Evidence on Hand

- Simulator screenshots from every CI run are on the `ci-screenshots` branch: light, dark and AX5 text size.
- There are no testimonials, user counts or metrics. Don't invent any.

## Product Principles

1. The fastest path to a logged rupee wins: voice, screenshots, SMS and templates come before forms.
2. Private by default: data stays on the phone unless the user chooses to share.
3. Every feature can be found from where you'd look for it, and shows its state before you tap.
4. Nothing automatic is saved without a review, and one Undo reverses it.
5. It's the same product on both phones.

## Accessibility & Inclusion

- Dynamic Type up to AX5 (checked in CI screenshots).
- VoiceOver and TalkBack labels.
- Respect Reduce Motion, Reduce Transparency and Increase Contrast.
