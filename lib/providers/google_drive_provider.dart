import 'dart:convert';

import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;

import '../models/stream_info.dart';
import '../models/track.dart';
import 'music_provider.dart';

class DriveFolderItem {
  const DriveFolderItem({
    required this.id,
    required this.name,
    required this.isFolder,
    required this.mimeType,
    this.sizeBytes,
  });

  final String id;
  final String name;
  final bool isFolder;
  final String mimeType;
  final int? sizeBytes;
}

/// Supports BOTH:
/// 1) No-login public single-file links (`drive.google.com/file/d/<ID>`)
/// 2) Optional Google Sign-In (`google_sign_in ^7.2.0`) for browsing private
///    folders and streaming/downloading lossless & compressed audio files.
///
/// Note: Listing public folders via Drive API v3 requires either OAuth sign-in
/// or an optional user-supplied Drive API key.
class GoogleDriveProvider implements MusicProvider {
  GoogleDriveProvider({http.Client? httpClient})
      : _http = httpClient ?? http.Client();

  static const List<String> _scopes = [
    'https://www.googleapis.com/auth/drive.readonly',
  ];

  static final RegExp _fileIdRegex = RegExp(
    r'drive\.google\.com/(?:file/d/|open\?id=|uc\?.*id=)([a-zA-Z0-9_-]{10,})',
  );
  static final RegExp _folderIdRegex = RegExp(
    r'drive\.google\.com/drive/(?:u/\d+/)?folders/([a-zA-Z0-9_-]{10,})',
  );

  final http.Client _http;
  bool _initialized = false;
  GoogleSignInAccount? _account;
  String? _optionalApiKey;

  GoogleSignInAccount? get currentAccount => _account;
  bool get isSignedIn => _account != null;

  void setOptionalApiKey(String? key) {
    final trimmed = key?.trim();
    _optionalApiKey = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  @override
  MusicSource get source => MusicSource.googleDrive;

  @override
  bool canHandleUrl(String url) {
    return extractFileId(url) != null || extractFolderId(url) != null;
  }

  static String? extractFileId(String url) =>
      _fileIdRegex.firstMatch(url.trim())?.group(1);

  static String? extractFolderId(String url) =>
      _folderIdRegex.firstMatch(url.trim())?.group(1);

  Future<void> _ensureInitialized() async {
    if (_initialized) return;
    await GoogleSignIn.instance.initialize();
    _initialized = true;
  }

  /// Signs the user in interactively using the `google_sign_in` v7+ API.
  Future<GoogleSignInAccount?> signIn() async {
    await _ensureInitialized();
    final account = await GoogleSignIn.instance.authenticate(
      scopeHint: _scopes,
    );
    // Request Drive readonly scope authorization explicitly.
    await account.authorizationClient.authorizeScopes(_scopes);
    _account = account;
    return account;
  }

  /// Attempts lightweight silent session restore on startup.
  Future<void> tryRestoreSession() async {
    try {
      await _ensureInitialized();
      final account =
          await GoogleSignIn.instance.attemptLightweightAuthentication();
      _account = account;
    } catch (_) {
      // Optional feature — ignore failures so app stays 100% login-free.
    }
  }

  Future<void> signOut() async {
    await _ensureInitialized();
    await GoogleSignIn.instance.signOut();
    _account = null;
  }

  Future<String?> _getAccessToken({bool forceRefresh = false}) async {
    final account = _account;
    if (account == null) return null;
    try {
      if (forceRefresh) {
        final existing =
            await account.authorizationClient.authorizationForScopes(_scopes);
        if (existing != null) {
          await account.authorizationClient
              .clearAuthorizationToken(accessToken: existing.accessToken);
        }
      }
      final auth =
          await account.authorizationClient.authorizationForScopes(_scopes) ??
              await account.authorizationClient.authorizeScopes(_scopes);
      return auth.accessToken;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<List<Track>> search(String query, {int limit = 20}) async {
    // Only searches Drive when the user has optionally connected their account.
    if (!isSignedIn) return const [];
    final items = await listFolder(query: query, limit: limit);
    return items
        .where((i) => !i.isFolder)
        .map((i) => _driveItemToTrack(i, isPrivate: true))
        .toList();
  }

  @override
  Future<List<Track>> importFromUrl(String url) async {
    final folderId = extractFolderId(url);
    if (folderId != null) {
      if (!isSignedIn && _optionalApiKey == null) {
        throw StateError(
          'Listing Google Drive folders requires connecting your Google account '
          '(or setting a Drive API key) in Settings. Single file links work '
          'without login.',
        );
      }
      final items = await listFolder(folderId: folderId);
      return items
          .where((i) => !i.isFolder)
          .map((i) => _driveItemToTrack(i, isPrivate: isSignedIn))
          .toList();
    }

    final fileId = extractFileId(url);
    if (fileId == null) return const [];

    // Try fetching real filename via HEAD/GET metadata when public or signed in.
    final title = await _tryFetchTitle(fileId) ?? 'Drive Audio ($fileId)';
    return [
      Track(
        id: fileId,
        source: MusicSource.googleDrive,
        title: _stripExtension(title),
        artist: 'Google Drive',
        duration: Duration.zero,
        sourceUrl: url.trim(),
      ),
    ];
  }

  Future<List<DriveFolderItem>> listFolder({
    String folderId = 'root',
    String? query,
    int limit = 50,
  }) async {
    final token = await _getAccessToken();
    final apiKey = _optionalApiKey;
    if (token == null && apiKey == null) {
      throw StateError('Sign in to Google Drive or provide an API key.');
    }

    final parts = <String>['trashed = false'];
    if (query != null && query.trim().isNotEmpty) {
      final escaped = query.trim().replaceAll("'", "\\'");
      parts.add("name contains '$escaped'");
      parts.add("mimeType contains 'audio/'");
    } else {
      parts.add("'$folderId' in parents");
      parts.add(
        "(mimeType = 'application/vnd.google-apps.folder' or mimeType contains 'audio/')",
      );
    }

    final uri = Uri.https('www.googleapis.com', '/drive/v3/files', {
      'q': parts.join(' and '),
      'fields': 'files(id,name,mimeType,size)',
      'orderBy': 'folder,name',
      'pageSize': '$limit',
      if (token == null && apiKey != null) 'key': apiKey,
    });

    final headers = <String, String>{
      if (token != null) 'Authorization': 'Bearer $token',
    };

    var response = await _http.get(uri, headers: headers);
    if (response.statusCode == 401 && token != null) {
      final refreshed = await _getAccessToken(forceRefresh: true);
      if (refreshed != null) {
        response = await _http.get(
          uri,
          headers: {'Authorization': 'Bearer $refreshed'},
        );
      }
    }

    if (response.statusCode != 200) {
      throw StateError(
        'Google Drive request failed (${response.statusCode}).',
      );
    }

    final json = jsonDecode(response.body) as Map<String, dynamic>;
    final files = (json['files'] as List<dynamic>?) ?? const [];
    return files.map((raw) {
      final m = raw as Map<String, dynamic>;
      final mime = (m['mimeType'] as String?) ?? '';
      return DriveFolderItem(
        id: m['id'] as String,
        name: (m['name'] as String?) ?? 'Untitled',
        isFolder: mime == 'application/vnd.google-apps.folder',
        mimeType: mime,
        sizeBytes: int.tryParse((m['size'] as String?) ?? ''),
      );
    }).toList();
  }

  @override
  Future<StreamTiers> resolveStreamTiers(String trackId) async {
    final token = await _getAccessToken();
    final expiresAt = DateTime.now().add(const Duration(minutes: 50));

    // Signed-in mode: stream straight from Drive REST API v3.
    if (token != null) {
      final info = StreamInfo(
        url: Uri.https(
          'www.googleapis.com',
          '/drive/v3/files/$trackId',
          {'alt': 'media'},
        ),
        headers: {'Authorization': 'Bearer $token'},
        isHls: false,
        bitrate: 0,
        container: 'm4a',
        codec: 'Drive',
        expiresAt: expiresAt,
      );
      return StreamTiers.single(info);
    }

    // Public no-login single-file mode (confirm=t bypasses large-file warning).
    final publicUrl = Uri.https(
      'drive.usercontent.google.com',
      '/download',
      {'id': trackId, 'export': 'download', 'confirm': 't'},
    );
    return StreamTiers.single(
      StreamInfo(
        url: publicUrl,
        isHls: false,
        bitrate: 0,
        container: 'mp3',
        codec: 'Drive',
        expiresAt: expiresAt,
      ),
    );
  }

  Future<String?> _tryFetchTitle(String fileId) async {
    try {
      final token = await _getAccessToken();
      if (token != null) {
        final uri = Uri.https(
          'www.googleapis.com',
          '/drive/v3/files/$fileId',
          {'fields': 'name'},
        );
        final res = await _http.get(
          uri,
          headers: {'Authorization': 'Bearer $token'},
        );
        if (res.statusCode == 200) {
          return (jsonDecode(res.body) as Map<String, dynamic>)['name']
              as String?;
        }
      }
      final head = await _http.head(Uri.https(
        'drive.usercontent.google.com',
        '/download',
        {'id': fileId, 'export': 'download', 'confirm': 't'},
      ));
      final cd = head.headers['content-disposition'];
      if (cd != null) {
        final match = RegExp(r'filename="?([^";]+)"?').firstMatch(cd);
        return match?.group(1);
      }
    } catch (_) {}
    return null;
  }

  Track _driveItemToTrack(DriveFolderItem item, {required bool isPrivate}) {
    return Track(
      id: item.id,
      source: MusicSource.googleDrive,
      title: _stripExtension(item.name),
      artist: isPrivate ? 'My Drive' : 'Google Drive',
      duration: Duration.zero,
      sourceUrl: 'https://drive.google.com/file/d/${item.id}/view',
    );
  }

  String _stripExtension(String name) {
    final idx = name.lastIndexOf('.');
    if (idx <= 0) return name;
    return name.substring(0, idx);
  }
}
