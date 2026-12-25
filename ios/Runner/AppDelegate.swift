import Flutter
import UIKit
import WidgetKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var homeWidgetChannel: FlutterMethodChannel?
  private var ytExtractorChannel: FlutterMethodChannel?
  private var poTokenGenerator: PoTokenGenerator?
  private var pendingWidgetAction: String?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if let url = launchOptions?[.url] as? URL,
       url.scheme == "sona",
       let host = url.host, !host.isEmpty {
      pendingWidgetAction = host
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    if url.scheme == "sona", let host = url.host, !host.isEmpty {
      if let channel = homeWidgetChannel {
        channel.invokeMethod("onWidgetAction", arguments: host)
      } else {
        pendingWidgetAction = host
      }
      return true
    }
    return super.application(app, open: url, options: options)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let channel = FlutterMethodChannel(
      name: "com.local.sona/home_widget",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    homeWidgetChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "updateWidget":
        guard let args = call.arguments as? [String: Any] else {
          result(nil)
          return
        }
        let appGroupId = (args["appGroupId"] as? String) ?? "group.com.local.sona"
        let iosWidgetName = (args["iosWidgetName"] as? String) ?? "SonaWidget"
        if let defaults = UserDefaults(suiteName: appGroupId) {
          defaults.set(args["title"] as? String ?? "Sona", forKey: "title")
          defaults.set(args["artist"] as? String ?? "Tap to play", forKey: "artist")
          defaults.set(args["source"] as? String ?? "", forKey: "source")
          defaults.set(args["quality"] as? String ?? "", forKey: "quality")
          defaults.set(args["isPlaying"] as? Bool ?? false, forKey: "isPlaying")
          defaults.set(args["artworkPath"] as? String ?? "", forKey: "artworkPath")
        }
        if #available(iOS 14.0, *) {
          WidgetCenter.shared.reloadTimelines(ofKind: iosWidgetName)
        }
        result(nil)
      case "getInitialAction":
        let action = self?.pendingWidgetAction
        self?.pendingWidgetAction = nil
        result(action)
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    let ytChannel = FlutterMethodChannel(
      name: "com.local.sona/yt_extractor",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    ytExtractorChannel = ytChannel
    let generator = PoTokenGenerator()
    poTokenGenerator = generator
    ytChannel.setMethodCallHandler { [weak self] call, result in
      guard let gen = self?.poTokenGenerator else {
        result(nil)
        return
      }
      switch call.method {
      case "prewarmPoToken":
        gen.prewarm()
        result(true)
      case "getPoToken":
        let args = call.arguments as? [String: Any]
        let videoId = (args?["videoId"] as? String) ?? ""
        let includeCookies = (args?["includeCookies"] as? Bool) ?? false
        if videoId.isEmpty {
          result(nil)
        } else {
          gen.getPoToken(videoId: videoId, includeCookies: includeCookies) { bundle in
            result(bundle)
          }
        }
      case "invalidatePoToken":
        gen.invalidate()
        result(true)
      case "isSignedIn":
        result(false)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
