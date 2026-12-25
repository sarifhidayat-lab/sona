/// Controls how Sona resolves and plays/downloads YouTube Music tracks on Android.
/// On iOS, direct InnerTube + WKWebView PO Token is always used.
enum YouTubeEngineMode {
  auto('auto', 'Auto', 'Direct + PO Token first, WebView fallback'),
  direct('direct', 'Direct', 'Force Direct InnerTube + PO Token only'),
  webView('webview', 'WebView', 'Force WebView player & MSE recorder');

  const YouTubeEngineMode(this.storageValue, this.label, this.description);

  final String storageValue;
  final String label;
  final String description;

  static const String settingKey = 'yt_engine_mode';

  static YouTubeEngineMode fromStorage(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'direct':
        return YouTubeEngineMode.direct;
      case 'webview':
        return YouTubeEngineMode.webView;
      case 'auto':
      default:
        return YouTubeEngineMode.auto;
    }
  }
}
