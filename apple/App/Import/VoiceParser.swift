import Foundation

/// Spoken (or typed) sentences → entries: "250 lunch, 80 auto and 40 chai yesterday", "chai 40 aur auto 120 kal",
/// "moved 5000 from axis to baroda". A Swift port of Android's VoiceParser (logic/Capture.kt): the two must
/// give the same drafts (same cases in Android GoldenTest/AskTest and iOS VoiceTests).
enum VoiceParser {
  private static let day: TimeInterval = 86_400
  private static let units: [String: Int] = ["zero": 0, "one": 1, "a": 1, "an": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7,
    "eight": 8, "nine": 9, "ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15, "sixteen": 16,
    "seventeen": 17, "eighteen": 18, "nineteen": 19]
  private static let tens: [String: Int] = ["twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90]
  private static let scales: [String: Double] = ["hundred": 100, "thousand": 1000, "k": 1000, "lakh": 1e5, "lakhs": 1e5, "lac": 1e5, "lacs": 1e5,
    "crore": 1e7, "crores": 1e7,
    // Hinglish: "2 hazaar", "5 sau".
    "hazaar": 1000, "hazar": 1000, "hajar": 1000, "hazzar": 1000, "sau": 100]
  private static func isNumWord(_ w: String) -> Bool { units[w] != nil || tens[w] != nil || scales[w] != nil || w == "and" || w == "half" }

  /// Splits keeping whitespace tokens, like JS text.split(/(\s+)/).
  private static func tokens(_ text: String) -> [String] {
    var out: [String] = []; var current = ""; var inSpace: Bool?
    for ch in text {
      let sp = ch.isWhitespace
      if inSpace == nil || inSpace == sp { current.append(ch) } else { out.append(current); current = String(ch) }
      inSpace = sp
    }
    // JS split always starts with a non-space token (possibly empty).
    if let first = text.first, first.isWhitespace { out.insert("", at: 0) }
    out.append(current)
    if let last = text.last, last.isWhitespace { out.append("") }
    return text.isEmpty ? [""] : out
  }

  private static func fmt(_ v: Double) -> String { v == v.rounded(.down) ? String(Int64(v)) : String(v) }
  private static func isSpace(_ s: String) -> Bool { !s.isEmpty && s.allSatisfy(\.isWhitespace) }

  static func wordsToDigits(_ text: String) -> String {
    let words = tokens(text)
    var out = ""; var i = 0
    func lw(_ k: Int) -> String? { k < words.count ? words[k].lowercased() : nil }
    while i < words.count {
      let w = words[i].lowercased()
      let starts = (units[w] != nil && w != "a" && w != "an") || tens[w] != nil || ((w == "a" || w == "an") && lw(i + 2).map { scales[$0] != nil } == true)
      if !starts { out += words[i]; i += 1; continue }
      var run: [String] = []; var j = i
      while j < words.count {
        let t = words[j].lowercased()
        if isSpace(t) { j += 1; continue }
        let next = lw(j + 2)
        if !isNumWord(t) || (t == "and" && !(next.map { units[$0] != nil || tens[$0] != nil } ?? false)) { break }
        run.append(t); j += 1
      }
      var end = j
      while end > i && isSpace(words[end - 1]) { end -= 1 }
      out += fmt(evaluate(run)); i = end
    }
    return out
  }

  private static func evaluate(_ run: [String]) -> Double {
    let nums = run.filter { $0 != "and" }
    if nums.count >= 2, let u = units[nums[0]], u < 10, tens[nums[1]] != nil || (units[nums[1]] ?? 0) >= 10 {
      return Double(u * 100) + evaluate(Array(nums.dropFirst()))
    }
    var total = 0.0; var current = 0.0
    for w in nums {
      if let u = units[w] { current += Double(u) }
      else if let t = tens[w] { current += Double(t) }
      else if w == "half" { current += 0.5 }
      else if w == "hundred" { current = (current == 0 ? 1 : current) * 100 }
      else if let s = scales[w] { total += (current == 0 ? 1 : current) * s; current = 0 }
    }
    return total + current
  }

  private static let amountRe = Rx("(?:₹|rs\\.?|inr)?\\s*(\\d+(?:,\\d{2,3})*(?:\\.\\d+)?)\\s*(k|thousand|hundred|lakhs?|lacs?|crores?|cr|hazaa?r|hajar|hazzar|sau)?\\b\\s*(?:rupees?|rupaye|rupay|rs\\.?|bucks|inr|/-)?")

  static func findAmount(_ text: String) -> (paise: Int, match: String)? {
    guard let m = amountRe.first(text), let value = Double(m[1].replacingOccurrences(of: ",", with: "")) else { return nil }
    let unit = m[2].lowercased()
    let scale = unit.isEmpty ? 1 : scales[unit] ?? (unit == "cr" ? 1e7 : 1)
    let paise = Int((value * scale * 100).rounded())
    return paise > 0 ? (paise, m[0]) : nil
  }

  static func splitPhrases(_ text: String) -> [String] {
    let coarse = Rx(",(?!\\d)|;|\n|\\.(?!\\d)|\\b(?:and then|then|also|plus|after that|phir|uske baad)\\b").split(text)
      .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    var out: [String] = []
    for part in coarse {
      let pieces = Rx("\\b(?:and|aur)\\b").split(part).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
      if pieces.filter({ findAmount($0) != nil }).count < 2 { out.append(part); continue }
      var buffer = ""
      for p in pieces {
        if findAmount(p) != nil && findAmount(buffer) != nil { out.append(buffer.trimmingCharacters(in: .whitespaces)); buffer = p }
        else { buffer = buffer.isEmpty ? p : "\(buffer) and \(p)" }
      }
      if !buffer.isEmpty { out.append(buffer.trimmingCharacters(in: .whitespaces)) }
    }
    return out
  }

  private static let weekdays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]

  private static func atHour(_ d: Date, _ h: Int) -> Date { Calendar.current.date(bySettingHour: h, minute: 0, second: 0, of: d) ?? d }

  static func findDate(_ text: String, now: Date) -> (date: Date, match: String)? {
    let lower = text.lowercased()
    if let m = Rx("\\b(?:on\\s+)?day before yesterday\\b", caseInsensitive: false).first(lower) { return (atHour(now - 2 * day, 12), m[0]) }
    if let m = Rx("\\blast night\\b|\\bkal raat\\b", caseInsensitive: false).first(lower) { return (atHour(now - day, 21), m[0]) }
    // Hinglish: parso (day before yesterday), kal (yesterday, in a past-tense sentence), aaj (today).
    if let m = Rx("\\bparso[n]?\\b", caseInsensitive: false).first(lower) { return (atHour(now - 2 * day, 12), m[0]) }
    if let m = Rx("\\bkal\\b", caseInsensitive: false).first(lower) { return (now - day, m[0]) }
    if let m = Rx("\\baaj\\b", caseInsensitive: false).first(lower) { return (now, m[0]) }
    if let m = Rx("\\byesterday(?:\\s+(?:morning|afternoon|evening|night))?\\b", caseInsensitive: false).first(lower) {
      let parts = m[0].split(separator: " ")
      let hour = parts.count > 1 ? ["morning": 9, "afternoon": 14, "evening": 19, "night": 21][String(parts[1])] : nil
      return (hour.map { atHour(now - day, $0) } ?? now - day, m[0])
    }
    if let m = Rx("\\b(this morning|this afternoon|this evening|tonight|today)\\b", caseInsensitive: false).first(lower) {
      let hour = ["this morning": 9, "this afternoon": 14, "this evening": 19, "tonight": 20][m[1]]
      return (hour.map { min(now, atHour(now, $0)) } ?? now, m[0])
    }
    if let m = Rx("\\b(\\d{1,2}|a|one|two|three|four|five|six|seven)\\s+days?\\s+ago\\b", caseInsensitive: false).first(lower) {
      let n = Int(m[1]).flatMap { $0 > 0 ? $0 : nil } ?? units[m[1]].flatMap { $0 > 0 ? $0 : nil } ?? 1
      return (atHour(now - Double(n) * day, 12), m[0])
    }
    if let m = Rx("\\b(?:on\\s+|last\\s+)?(sunday|monday|tuesday|wednesday|thursday|friday|saturday)\\b", caseInsensitive: false).first(lower) {
      let target = weekdays.firstIndex(of: m[1]) ?? 0
      let today = Calendar.current.component(.weekday, from: now) - 1
      var back = (today - target + 7) % 7
      if back == 0 && m[0].contains("last") { back = 7 }
      return (back == 0 ? now : atHour(now - Double(back) * day, 12), m[0])
    }
    if let m = Rx("\\bon\\s+(?:the\\s+)?(\\d{1,2})(?:st|nd|rd|th)\\b", caseInsensitive: false).first(lower), let dayN = Int(m[1]) {
      let cal = Calendar.current
      let today = cal.component(.day, from: now)
      var comps = cal.dateComponents([.year, .month], from: dayN > today ? cal.date(byAdding: .month, value: -1, to: now)! : now)
      comps.day = dayN; comps.hour = 12
      if let d = cal.date(from: comps), cal.component(.day, from: d) == dayN { return (d, m[0]) }
      return (now, m[0])
    }
    return nil
  }

  private static let income = Rx("\\b(received|receive|earned|salary|credited|refund(?:ed)?|cashback|income|bonus|stipend|got paid|got back|mila|mile|aaya|aaye|aayi)\\b|\\bgot\\b.*\\bfrom\\b")
  private static let cardBill = Rx("\\b(?:paid|pay|cleared|clear)\\b.*\\b(?:credit\\s+)?card\\s+bill\\b|\\bcard\\s+(?:bill\\s+)?payment\\b")
  private static let transfer = Rx("\\b(?:transfer(?:red)?|moved?|sent|shift(?:ed)?|deposited|withdrew|withdrawn)\\b")
  private static let filler = Rx("\\b(?:i|i've|ive|i have|just|spent|spend|paid|pay|bought|buy|for|on|at|to|the|a|an|my|of|got|gave|give|was|is|it|some|from|today|rupees?|rs|bucks|expense|income|transferred|transfer|moved|sent|received|earned|credited|added|add|log|record|ka|ke|ki|ko|mein|me|pe|par|liye|diya|diye|kiya|kiye|ne|kharcha|kharch|rupaye|rupay|mila|mile)\\b")

  private static func tidy(_ t: String) -> String {
    let collapsed = Rx("\\s+").replace(t, with: " ")
    return Rx("^[\\s,.\\-–]+|[\\s,.\\-–]+$").replace(collapsed, with: "").trimmingCharacters(in: .whitespaces)
  }
  private static func replaceFirstLiteral(_ s: String, _ find: String, _ with: String) -> String {
    guard !find.isEmpty, let r = s.range(of: find) else { return s }
    return s.replacingCharacters(in: r, with: with)
  }
  private static func replaceFirst(_ s: String, pattern: String, with: String) -> String {
    guard let r = Rx(pattern).firstRange(s) else { return s }
    return (s as NSString).replacingCharacters(in: r, with: with)
  }

  static func parse(_ sentence: String, ctx: CaptureContext) -> (drafts: [CaptureDraft], skipped: [String]) {
    let text = wordsToDigits(Rx("[“”\"]").replace(sentence, with: ""))
    var drafts: [CaptureDraft] = []; var skipped: [String] = []
    let phrases = splitPhrases(text)
    let ownDates = phrases.map { p in findDate(findAmount(p).map { replaceFirstLiteral(p, $0.match, " ") } ?? p, now: ctx.now) }
    let closing = ownDates.compactMap { $0 }.first?.date
    var carryDate: Date?; var carryAccount: String?
    for (index, phrase) in phrases.enumerated() {
      let amount = findAmount(phrase)
      let date = ownDates[index]
      if let date { carryDate = date.date }
      guard let amount else { if !phrase.trimmingCharacters(in: .whitespaces).isEmpty { skipped.append(phrase.trimmingCharacters(in: .whitespaces)) }; continue }
      var rest = replaceFirstLiteral(phrase, amount.match, " ")
      if let date { rest = replaceFirst(rest, pattern: NSRegularExpression.escapedPattern(for: date.match), with: " ") }
      var type: TxnType = income.test(phrase) ? .income : .expense
      var accountId: String?; var toAccountId: String?
      if let fromTo = Rx("\\bfrom\\s+(.+?)\\s+(?:to|into)\\s+(.+)$").first(rest), transfer.test(phrase),
         let a = CaptureDrafts.findAccount(fromTo[1], ctx.accounts), let b = CaptureDrafts.findAccount(fromTo[2], ctx.accounts), a.account.id != b.account.id {
        type = .transfer; accountId = a.account.id; toAccountId = b.account.id; rest = replaceFirstLiteral(rest, fromTo[0], " ")
      }
      if type != .transfer && cardBill.test(phrase) {
        let cards = ctx.accounts.filter { $0.type == .card }
        let named = CaptureDrafts.findAccount(Rx("\\bcard\\s+bill\\b|\\bbill\\b").replace(rest, with: " "), ctx.accounts)
        let card = named?.account.type == .card ? named?.account : (cards.count == 1 ? cards[0] : nil)
        let from = named.flatMap { $0.account.type != .card ? $0.account : nil }
          ?? ctx.accounts.first { $0.id == ctx.defaultAccountId && $0.type != .card } ?? ctx.accounts.first { $0.type == .bank }
        if let card, let from { type = .transfer; accountId = from.id; toAccountId = card.id; rest = " " }
      }
      if type != .transfer, let acc = CaptureDrafts.findAccount(rest, ctx.accounts) {
        accountId = acc.account.id; carryAccount = acc.account.id
        rest = replaceFirst(rest, pattern: "(^|\\s)\(NSRegularExpression.escapedPattern(for: acc.phrase))(?=$|\\s|[,.;!?])", with: " ")
      }
      var payee: String?
      let namedRe = type == .income ? Rx("\\bfrom\\s+([a-z][\\w&'.-]*(?:\\s+[a-z][\\w&'.-]*){0,2})") : Rx("\\b(?:to|at)\\s+([a-z][\\w&'.-]*(?:\\s+[a-z][\\w&'.-]*){0,2})")
      if let named = namedRe.first(rest) { payee = CaptureDrafts.displayName(named[1]); rest = replaceFirstLiteral(rest, named[0], " ") }
      let description = tidy(filler.replace(rest, with: " "))
      var remainder = description
      let brand = payee != nil ? nil : Brands.match(description)
      if let brand { payee = brand.name; remainder = tidy(replaceFirst(description, pattern: brand.pattern, with: " ")) }
      if payee == nil && !description.isEmpty && type != .transfer { payee = CaptureDrafts.displayName(description); remainder = "" }
      let note = !remainder.isEmpty && remainder.lowercased() != payee?.lowercased() ? CaptureDrafts.displayName(remainder) : nil
      drafts.append(CaptureDraft(
        key: "voice-\(index)", type: type, amount: amount.paise,
        accountId: accountId ?? carryAccount ?? ctx.defaultAccountId ?? ctx.accounts.first?.id, toAccountId: toAccountId,
        categoryId: CaptureDrafts.guessCategory(description, payee: payee, type: type, ctx: ctx),
        payee: type == .transfer ? nil : payee,
        note: type == .transfer ? (description.isEmpty ? nil : CaptureDrafts.displayName(description)) : note,
        occurredAt: carryDate ?? closing ?? ctx.now, source: phrase.trimmingCharacters(in: .whitespaces), include: true, warning: nil))
    }
    return (drafts, skipped)
  }
}
