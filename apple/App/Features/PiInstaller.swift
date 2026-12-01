import Foundation
import SwiftUI

/// "Install Now" through the user's Raspberry Pi (pi-sideload's trigger service, repo PoRiFiRo123/pi-sideload).
/// The Pi signs and installs builds over Wi-Fi; this asks it to do so right away, while the phone is unlocked.
/// Connected once by opening the paisapulse://pi?host=…&token=… link the Pi's setup prints. The key lives in the Keychain.
@MainActor @Observable final class PiInstaller {
  static let shared = PiInstaller()

  struct Status: Decodable, Equatable {
    var build: Int; var tag: String?; var lastInstall: Double?; var expires: Double?; var nextResign: Double?
    var lastError: String?; var running: Bool
  }

  private(set) var host: String? = UserDefaults.standard.string(forKey: "piHost")
  var status: Status?
  var error: String?
  var busy = false
  /// Set while a tap on Install Now is being followed.
  private(set) var waiting = false

  var connected: Bool { host != nil && Keychain.get("piToken") != nil }

  func connect(host: String, token: String) {
    self.host = host
    UserDefaults.standard.set(host, forKey: "piHost")
    Keychain.set("piToken", token)
    error = nil
    Task { await refresh() }
  }

  func disconnect() {
    host = nil; status = nil; error = nil
    UserDefaults.standard.removeObject(forKey: "piHost")
    Keychain.set("piToken", nil)
  }

  private func request(_ path: String, method: String = "GET") -> URLRequest? {
    guard let host, let token = Keychain.get("piToken"), let url = URL(string: "http://\(host)\(path)") else { return nil }
    var r = URLRequest(url: url, timeoutInterval: 6)
    r.httpMethod = method
    r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    return r
  }

  @discardableResult func refresh() async -> Status? {
    guard let r = request("/status") else { return nil }
    do {
      let (data, resp) = try await URLSession.shared.data(for: r)
      if (resp as? HTTPURLResponse)?.statusCode == 401 { error = "The Pi didn't accept the key. Open the link from its setup again."; return nil }
      let s = try JSONDecoder().decode(Status.self, from: data)
      status = s; error = nil
      return s
    } catch {
      self.error = "Can't reach the Pi. Be on your home Wi-Fi and allow Local Network for Paisa Pulse in Settings."
      return nil
    }
  }

  /// Asks the Pi to install the latest build now, then follows its progress for a few minutes.
  func installNow(expecting build: Int?) async {
    guard let r = request("/install", method: "POST") else { return }
    busy = true; defer { busy = false }
    do {
      let (_, resp) = try await URLSession.shared.data(for: r)
      guard let code = (resp as? HTTPURLResponse)?.statusCode, code == 200 || code == 202 else {
        error = "The Pi didn't accept the key. Open the link from its setup again."; return
      }
    } catch {
      self.error = "Can't reach the Pi. Be on your home Wi-Fi and allow Local Network for Paisa Pulse in Settings."
      return
    }
    error = nil; waiting = true; defer { waiting = false }
    Haptic.soft()
    // Installing replaces this app, so iOS closes it when the new build lands; until then show progress.
    for _ in 0..<60 {
      try? await Task.sleep(for: .seconds(5))
      guard let s = await refresh() else { continue }
      if !s.running {
        if let e = s.lastError, build.map({ s.build < $0 }) ?? true { error = "The Pi couldn't install: \(e)" }
        return
      }
    }
  }
}
