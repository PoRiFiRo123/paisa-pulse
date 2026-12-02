import AVFoundation
import Foundation
import Speech

/// Listens with Apple's speech recognition in Indian English, on the phone when the phone supports it
/// (nothing is sent to Apple then). Used by "Say It" (voice entries) and Ask.
@MainActor @Observable final class SpeechListener {
  var text = ""
  private(set) var listening = false
  var error: String?
  /// Called once with the final text when listening stops.
  var onFinish: ((String) -> Void)?

  private let engine = AVAudioEngine()
  private var request: SFSpeechAudioBufferRecognitionRequest?
  private var task: SFSpeechRecognitionTask?
  private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-IN")) ?? SFSpeechRecognizer()
  private var finished = false

  var onDevice: Bool { recognizer?.supportsOnDeviceRecognition ?? false }

  func toggle() {
    if listening { stop() } else { Task { await start() } }
  }

  func start() async {
    error = nil
    let auth = await withCheckedContinuation { (c: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>) in
      SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) }
    }
    guard auth == .authorized else { error = "Allow Speech Recognition for Paisa Pulse in Settings to use your voice."; return }
    guard await AVAudioApplication.requestRecordPermission() else { error = "Allow the microphone for Paisa Pulse in Settings to use your voice."; return }
    guard let recognizer, recognizer.isAvailable else { error = "Speech recognition isn't available right now. Type it instead."; return }
    do {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.record, mode: .measurement, options: .duckOthers)
      try session.setActive(true, options: .notifyOthersOnDeactivation)
      let req = SFSpeechAudioBufferRecognitionRequest()
      req.shouldReportPartialResults = true
      req.addsPunctuation = true // commas help split "chai 40, auto 120"
      if recognizer.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
      request = req
      let input = engine.inputNode
      input.removeTap(onBus: 0)
      input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buffer, _ in req.append(buffer) }
      engine.prepare()
      try engine.start()
      text = ""; finished = false; listening = true
      Haptic.soft()
      task = recognizer.recognitionTask(with: req) { [weak self] result, err in
        let said = result?.bestTranscription.formattedString
        let final = result?.isFinal ?? false
        Task { @MainActor in
          guard let self else { return }
          if let said { self.text = said }
          if final || err != nil { self.finish() }
        }
      }
    } catch {
      self.error = "Couldn't start the microphone."
      stop()
    }
  }

  /// Stop listening; the final text arrives through `onFinish`.
  func stop() {
    guard listening else { return }
    engine.stop()
    engine.inputNode.removeTap(onBus: 0)
    request?.endAudio()
    listening = false
    // Give the recogniser a moment to deliver the final result, then finish anyway.
    Task { try? await Task.sleep(for: .milliseconds(700)); finish() }
  }

  private func finish() {
    guard !finished else { return }
    finished = true
    if engine.isRunning { engine.stop(); engine.inputNode.removeTap(onBus: 0) }
    listening = false
    task?.cancel(); task = nil; request = nil
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    let said = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if !said.isEmpty { onFinish?(said) }
  }
}
