import Foundation
import UIKit
import WebKit

private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
  weak var delegate: WKScriptMessageHandler?

  init(delegate: WKScriptMessageHandler) {
    self.delegate = delegate
    super.init()
  }

  func userContentController(
    _ userContentController: WKUserContentController,
    didReceive message: WKScriptMessage
  ) {
    delegate?.userContentController(userContentController, didReceive: message)
  }
}

/// On-device YouTube Web BotGuard PO Token generator for iOS using a hidden
/// 1x1 WKWebView. Mirrors the Android `PoTokenGenerator.kt` protocol.
final class PoTokenGenerator: NSObject, WKScriptMessageHandler {
  private static let waaRequestKey = "O43z0dpjhgX20SCx4KAo"
  private static let waaApiKey = "AIzaSyDyT5W0Jh49F30Pqqtyfdf7pDLFKLJoAnw"
  private static let waaCreateUrl =
    "https://jnn-pa.googleapis.com/$rpc/google.internal.waa.v1.Waa/Create"
  private static let waaGenerateItUrl =
    "https://jnn-pa.googleapis.com/$rpc/google.internal.waa.v1.Waa/GenerateIT"
  private static let visitorIdUrl =
    "https://www.youtube.com/youtubei/v1/visitor_id?prettyPrint=false"
  private static let webUA =
    "Mozilla/5.0 (iPhone; CPU iPhone OS 18_3 like Mac OS X) AppleWebKit/605.1.15 " +
    "(KHTML, like Gecko) Version/18.3 Mobile/15E148 Safari/604.1"
  private static let initTimeoutSec: TimeInterval = 8.5
  private static let mintTimeoutSec: TimeInterval = 3.0
  private static let defaultTtlSec: TimeInterval = 43200
  private static let ttlSafetyMarginSec: TimeInterval = 300

  private struct ChallengeData {
    let program: String
    let globalName: String
    let interpreterUrl: String?
    let interpreterInlineJs: String?
  }

  private struct PendingMint {
    let videoId: String
    let includeCookies: Bool
    let callback: ([String: Any]?) -> Void
    let timeoutWork: DispatchWorkItem
  }

  private var webView: WKWebView?
  private var isDisposed = false
  private var isInitializing = false
  private var isReady = false
  private var visitorData: String?
  private var expiresAt: Date = .distantPast
  private var initGeneration: Int = 0
  private var initTimeoutWork: DispatchWorkItem?
  private var waitingForInit: [() -> Void] = []
  private var pendingMints: [String: PendingMint] = [:]

  func prewarm() {
    DispatchQueue.main.async { [weak self] in
      guard let self = self, !self.isDisposed, !self.isReady, !self.isInitializing else {
        return
      }
      self.startInitialization()
    }
  }

  func getPoToken(
    videoId: String,
    includeCookies: Bool,
    completion: @escaping ([String: Any]?) -> Void
  ) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self, !self.isDisposed else {
        completion(nil)
        return
      }
      if self.isReady, Date() < self.expiresAt, let vd = self.visitorData, !vd.isEmpty {
        self.mintPair(videoId: videoId, includeCookies: includeCookies, completion: completion)
        return
      }
      if self.isReady, Date() >= self.expiresAt {
        self.resetState()
      }

      self.waitingForInit.append { [weak self] in
        guard let self = self, !self.isDisposed, self.isReady,
              let vd = self.visitorData, !vd.isEmpty else {
          completion(nil)
          return
        }
        self.mintPair(videoId: videoId, includeCookies: includeCookies, completion: completion)
      }
      if !self.isInitializing {
        self.startInitialization()
      }
    }
  }

  func invalidate() {
    DispatchQueue.main.async { [weak self] in
      self?.resetState()
    }
  }

  func dispose() {
    DispatchQueue.main.async { [weak self] in
      guard let self = self, !self.isDisposed else { return }
      self.isDisposed = true
      self.resetState()
      self.destroyWebView()
    }
  }

  private func resetState() {
    initGeneration += 1
    isInitializing = false
    isReady = false
    visitorData = nil
    expiresAt = .distantPast
    initTimeoutWork?.cancel()
    initTimeoutWork = nil

    let waiters = waitingForInit
    waitingForInit.removeAll()
    waiters.forEach { $0() }

    let mints = Array(pendingMints.values)
    pendingMints.removeAll()
    mints.forEach {
      $0.timeoutWork.cancel()
      $0.callback(nil)
    }
  }

  private func startInitialization() {
    isInitializing = true
    isReady = false
    initGeneration += 1
    let gen = initGeneration

    initTimeoutWork?.cancel()
    let timeout = DispatchWorkItem { [weak self] in
      guard let self = self, gen == self.initGeneration, self.isInitializing else { return }
      self.failInitialization(gen: gen)
    }
    initTimeoutWork = timeout
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.initTimeoutSec, execute: timeout)

    fetchVisitorData { [weak self] vd in
      guard let self = self, let vd = vd, !vd.isEmpty else {
        DispatchQueue.main.async { self?.failInitialization(gen: gen) }
        return
      }
      self.fetchWaaChallenge { [weak self] challenge in
        DispatchQueue.main.async {
          guard let self = self, !self.isDisposed, gen == self.initGeneration else { return }
          guard let challenge = challenge else {
            self.failInitialization(gen: gen)
            return
          }
          self.visitorData = vd
          self.runBotGuardInWebView(gen: gen, challenge: challenge)
        }
      }
    }
  }

  private func failInitialization(gen: Int) {
    guard gen == initGeneration else { return }
    isInitializing = false
    isReady = false
    initTimeoutWork?.cancel()
    initTimeoutWork = nil
    let waiters = waitingForInit
    waitingForInit.removeAll()
    waiters.forEach { $0() }
  }

  private func ensureWebView() -> WKWebView {
    if let existing = webView { return existing }
    let config = WKWebViewConfiguration()
    let controller = WKUserContentController()
    controller.add(WeakScriptMessageHandler(delegate: self), name: "SonaPoBg")
    config.userContentController = controller

    let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: config)
    wv.isHidden = true
    wv.customUserAgent = Self.webUA
    if let window = Self.activeWindow() {
      window.addSubview(wv)
    }
    webView = wv
    return wv
  }

  private func destroyWebView() {
    if let wv = webView {
      wv.configuration.userContentController.removeScriptMessageHandler(forName: "SonaPoBg")
      wv.removeFromSuperview()
    }
    webView = nil
  }

  private static func activeWindow() -> UIWindow? {
    if #available(iOS 13.0, *) {
      return UIApplication.shared.connectedScenes
        .compactMap { $0 as? UIWindowScene }
        .flatMap { $0.windows }
        .first { $0.isKeyWindow } ?? UIApplication.shared.windows.first
    }
    return UIApplication.shared.keyWindow
  }

  private func runBotGuardInWebView(gen: Int, challenge: ChallengeData) {
    let wv = ensureWebView()
    let scriptTag: String
    if let url = challenge.interpreterUrl {
      scriptTag = "<script src=\"\(url)\"></script>"
    } else {
      scriptTag = "<script>\(challenge.interpreterInlineJs ?? "")</script>"
    }

    let progJson = Self.jsQuote(challenge.program)
    let globalJson = Self.jsQuote(challenge.globalName)

    let html = """
<!doctype html>
<html>
<head>
<meta charset="utf-8">
\(scriptTag)
</head>
<body>
<script>
(function() {
  var gen = \(gen);
  var program = \(progJson);
  var globalName = \(globalJson);
  window.__sonaWebPoSignalOutput = [];
  window.__sonaMintFn = null;

  function post(payload) {
    try { window.webkit.messageHandlers.SonaPoBg.postMessage(payload); } catch (e) {}
  }

  function b64ToU8(b64) {
    var norm = b64.replace(/-/g, '+').replace(/_/g, '/');
    while (norm.length % 4) norm += '=';
    var bin = atob(norm);
    var out = new Uint8Array(bin.length);
    for (var i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
    return out;
  }

  function u8ToB64Url(u8) {
    var s = '';
    for (var i = 0; i < u8.length; i++) s += String.fromCharCode(u8[i]);
    return btoa(s).replace(/\\+/g, '-').replace(/\\//g, '_').replace(/=+$/, '');
  }

  window.__sonaInitMinter = function(itB64) {
    try {
      var fn = window.__sonaWebPoSignalOutput && window.__sonaWebPoSignalOutput[0];
      if (typeof fn !== 'function') {
        post({ type: 'minterError', gen: gen, error: 'Missing webPoSignalOutput minter' });
        return;
      }
      var itBytes = b64ToU8(itB64);
      Promise.resolve(fn(itBytes)).then(function(minter) {
        if (typeof minter !== 'function') {
          post({ type: 'minterError', gen: gen, error: 'Invalid minter result' });
          return;
        }
        window.__sonaMintFn = minter;
        post({ type: 'minterReady', gen: gen });
      }).catch(function(e) {
        post({ type: 'minterError', gen: gen, error: '' + e });
      });
    } catch (e) {
      post({ type: 'minterError', gen: gen, error: '' + e });
    }
  };

  window.__sonaMintPair = function(reqId, vd, vid) {
    try {
      if (typeof window.__sonaMintFn !== 'function') {
        post({ type: 'mintResult', reqId: reqId, gvs: '', player: '' });
        return;
      }
      var enc = new TextEncoder();
      Promise.all([
        Promise.resolve(window.__sonaMintFn(enc.encode(vd))),
        Promise.resolve(window.__sonaMintFn(enc.encode(vid)))
      ]).then(function(res) {
        var gvs = res[0] ? u8ToB64Url(res[0]) : '';
        var player = res[1] ? u8ToB64Url(res[1]) : '';
        post({ type: 'mintResult', reqId: reqId, gvs: gvs, player: player });
      }).catch(function() {
        post({ type: 'mintResult', reqId: reqId, gvs: '', player: '' });
      });
    } catch (e) {
      post({ type: 'mintResult', reqId: reqId, gvs: '', player: '' });
    }
  };

  function runVm() {
    try {
      var bg = window[globalName];
      if (!bg || typeof bg.a !== 'function') {
        post({ type: 'snapshotError', gen: gen, error: 'BotGuard VM global not found' });
        return;
      }
      var vmResult = bg.a(
        program,
        function(asyncSnapshotFunction) {
          if (typeof asyncSnapshotFunction !== 'function') {
            post({ type: 'snapshotError', gen: gen, error: 'No asyncSnapshotFunction' });
            return;
          }
          try {
            asyncSnapshotFunction(
              function(botguardResponse) {
                post({ type: 'snapshot', gen: gen, response: '' + botguardResponse });
              },
              [undefined, undefined, window.__sonaWebPoSignalOutput, undefined]
            );
          } catch (e) {
            post({ type: 'snapshotError', gen: gen, error: '' + e });
          }
        },
        true,
        undefined,
        function() {},
        [[], []]
      );
      if (vmResult && typeof vmResult.then === 'function') {
        vmResult.catch(function(e) { post({ type: 'snapshotError', gen: gen, error: '' + e }); });
      }
    } catch (e) {
      post({ type: 'snapshotError', gen: gen, error: '' + e });
    }
  }

  if (document.readyState === 'complete') {
    runVm();
  } else {
    window.addEventListener('load', runVm, { once: true });
  }
})();
</script>
</body>
</html>
"""

    wv.loadHTMLString(html, baseURL: URL(string: "https://www.youtube.com/"))
  }

  private func mintPair(
    videoId: String,
    includeCookies: Bool,
    completion: @escaping ([String: Any]?) -> Void
  ) {
    guard let wv = webView, let vd = visitorData, !vd.isEmpty, isReady else {
      completion(nil)
      return
    }
    let reqId = UUID().uuidString
    let timeout = DispatchWorkItem { [weak self] in
      if let removed = self?.pendingMints.removeValue(forKey: reqId) {
        removed.callback(nil)
      }
    }
    pendingMints[reqId] = PendingMint(
      videoId: videoId,
      includeCookies: includeCookies,
      callback: completion,
      timeoutWork: timeout
    )
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.mintTimeoutSec, execute: timeout)

    let js = "window.__sonaMintPair(\(Self.jsQuote(reqId)), \(Self.jsQuote(vd)), \(Self.jsQuote(videoId)));"
    wv.evaluateJavaScript(js, completionHandler: nil)
  }

  func userContentController(
    _ userContentController: WKUserContentController,
    didReceive message: WKScriptMessage
  ) {
    guard !isDisposed, let body = message.body as? [String: Any],
          let type = body["type"] as? String else { return }

    switch type {
    case "snapshot":
      let gen = body["gen"] as? Int ?? -1
      let resp = body["response"] as? String ?? ""
      guard gen == initGeneration, !resp.isEmpty else { return }
      exchangeIntegrityToken(botguardResponse: resp) { [weak self] token, ttl in
        DispatchQueue.main.async {
          guard let self = self, !self.isDisposed, gen == self.initGeneration else { return }
          guard let token = token, !token.isEmpty else {
            self.failInitialization(gen: gen)
            return
          }
          self.expiresAt = Date().addingTimeInterval(max(300, ttl - Self.ttlSafetyMarginSec))
          self.webView?.evaluateJavaScript(
            "window.__sonaInitMinter(\(Self.jsQuote(token)));",
            completionHandler: nil
          )
        }
      }

    case "snapshotError", "minterError":
      let gen = body["gen"] as? Int ?? -1
      failInitialization(gen: gen)

    case "minterReady":
      let gen = body["gen"] as? Int ?? -1
      guard gen == initGeneration else { return }
      isInitializing = false
      isReady = true
      initTimeoutWork?.cancel()
      initTimeoutWork = nil
      let waiters = waitingForInit
      waitingForInit.removeAll()
      waiters.forEach { $0() }

    case "mintResult":
      let reqId = body["reqId"] as? String ?? ""
      guard let pending = pendingMints.removeValue(forKey: reqId) else { return }
      pending.timeoutWork.cancel()
      let gvs = body["gvs"] as? String ?? ""
      let player = body["player"] as? String ?? ""
      guard !gvs.isEmpty, !player.isEmpty, let vd = visitorData, !vd.isEmpty else {
        pending.callback(nil)
        return
      }
      pending.callback([
        "gvsPoToken": gvs,
        "playerPoToken": player,
        "visitorData": vd,
        "cookie": ""
      ])

    default:
      break
    }
  }

  private func fetchVisitorData(completion: @escaping (String?) -> Void) {
    let payload: [String: Any] = [
      "context": [
        "client": [
          "clientName": "MWEB",
          "clientVersion": "2.20250201.01.00",
          "hl": "en",
          "gl": "US"
        ]
      ]
    ]
    guard let data = try? JSONSerialization.data(withJSONObject: payload) else {
      completion(nil)
      return
    }
    httpPost(
      urlStr: Self.visitorIdUrl,
      body: data,
      headers: [
        "Content-Type": "application/json",
        "User-Agent": Self.webUA,
        "Origin": "https://m.youtube.com",
        "Referer": "https://m.youtube.com/"
      ]
    ) { respData in
      guard let respData = respData,
            let obj = try? JSONSerialization.jsonObject(with: respData) as? [String: Any],
            let ctx = obj["responseContext"] as? [String: Any],
            let vd = ctx["visitorData"] as? String, !vd.isEmpty else {
        completion(nil)
        return
      }
      completion(vd)
    }
  }

  private func fetchWaaChallenge(completion: @escaping (ChallengeData?) -> Void) {
    guard let data = try? JSONSerialization.data(withJSONObject: [Self.waaRequestKey]) else {
      completion(nil)
      return
    }
    httpPost(
      urlStr: Self.waaCreateUrl,
      body: data,
      headers: [
        "Content-Type": "application/json+protobuf",
        "X-Goog-Api-Key": Self.waaApiKey,
        "X-User-Agent": "grpc-web-javascript/0.1",
        "User-Agent": Self.webUA,
        "Origin": "https://www.youtube.com",
        "Referer": "https://www.youtube.com/"
      ]
    ) { respData in
      guard let respData = respData else {
        completion(nil)
        return
      }
      completion(Self.parseChallengeResponse(respData))
    }
  }

  private static func parseChallengeResponse(_ respData: Data) -> ChallengeData? {
    guard let raw = try? JSONSerialization.jsonObject(with: respData) as? [Any] else {
      return nil
    }
    let data: [Any]
    if raw.count > 1, let scrambled = raw[1] as? String,
       let decoded = Data(base64Encoded: scrambled, options: .ignoreUnknownCharacters) {
      let shifted = Data(decoded.map { UInt8((Int($0) + 97) & 0xFF) })
      guard let parsed = try? JSONSerialization.jsonObject(with: shifted) as? [Any] else {
        return nil
      }
      data = parsed
    } else {
      data = raw
    }

    guard data.count > 5,
          let program = data[4] as? String, !program.isEmpty,
          let globalName = data[5] as? String, !globalName.isEmpty else {
      return nil
    }

    var interpreterUrl: String?
    var inlineJs: String?
    if data.count > 1 {
      if let interp = data[1] as? [Any] {
        for item in interp {
          guard let s = item as? String else { continue }
          if s.hasPrefix("http://") || s.hasPrefix("https://") || s.hasPrefix("//") {
            interpreterUrl = s.hasPrefix("//") ? "https:\(s)" : s
            break
          } else if s.count > 200 {
            inlineJs = s
          }
        }
      } else if let s = data[1] as? String {
        if s.hasPrefix("http") || s.hasPrefix("//") {
          interpreterUrl = s.hasPrefix("//") ? "https:\(s)" : s
        } else if s.count > 200 {
          inlineJs = s
        }
      }
    }

    guard interpreterUrl != nil || inlineJs != nil else { return nil }
    return ChallengeData(
      program: program,
      globalName: globalName,
      interpreterUrl: interpreterUrl,
      interpreterInlineJs: inlineJs
    )
  }

  private func exchangeIntegrityToken(
    botguardResponse: String,
    completion: @escaping (String?, TimeInterval) -> Void
  ) {
    guard let data = try? JSONSerialization.data(
      withJSONObject: [Self.waaRequestKey, botguardResponse]
    ) else {
      completion(nil, Self.defaultTtlSec)
      return
    }
    httpPost(
      urlStr: Self.waaGenerateItUrl,
      body: data,
      headers: [
        "Content-Type": "application/json+protobuf",
        "X-Goog-Api-Key": Self.waaApiKey,
        "X-User-Agent": "grpc-web-javascript/0.1",
        "User-Agent": Self.webUA,
        "Origin": "https://www.youtube.com",
        "Referer": "https://www.youtube.com/"
      ]
    ) { respData in
      guard let respData = respData,
            let arr = try? JSONSerialization.jsonObject(with: respData) as? [Any],
            let token = arr.first as? String, !token.isEmpty else {
        completion(nil, Self.defaultTtlSec)
        return
      }
      let rawTtl = (arr.count > 1 ? (arr[1] as? NSNumber)?.doubleValue : nil) ?? Self.defaultTtlSec
      let ttl = min(max(rawTtl, 600), 86400)
      completion(token, ttl)
    }
  }

  private func httpPost(
    urlStr: String,
    body: Data,
    headers: [String: String],
    completion: @escaping (Data?) -> Void
  ) {
    guard let url = URL(string: urlStr) else {
      completion(nil)
      return
    }
    var req = URLRequest(url: url)
    req.httpMethod = "POST"
    req.timeoutInterval = 6.0
    req.httpBody = body
    headers.forEach { req.setValue($1, forHTTPHeaderField: $0) }

    URLSession.shared.dataTask(with: req) { data, response, error in
      guard error == nil,
            let http = response as? HTTPURLResponse,
            (200...299).contains(http.statusCode),
            let data = data else {
        completion(nil)
        return
      }
      completion(data)
    }.resume()
  }

  private static func jsQuote(_ value: String) -> String {
    guard let data = try? JSONSerialization.data(withJSONObject: [value]),
          var str = String(data: data, encoding: .utf8),
          str.count >= 2 else {
      return "\"\""
    }
    str.removeFirst()
    str.removeLast()
    return str
  }
}
