import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/appearance_config.dart';
import '../models/eq_profile.dart';
import '../models/playlist.dart';
import '../models/track.dart';
import 'database_service.dart';

class BackupImportResult {
  const BackupImportResult({
    required this.playlistsImported,
    required this.favoritesImported,
    this.eqProfilesImported = 0,
    this.appearanceRestored = false,
  });

  final int playlistsImported;
  final int favoritesImported;
  final int eqProfilesImported;
  final bool appearanceRestored;
}

class BackupService {
  BackupService(this._db);

  static const int schemaVersion = 2;
  final DatabaseService _db;

  Future<String> buildBackupJson() async {
    final favorites = await _db.getFavorites();
    final playlists = await _db.getPlaylists(includeTracks: true);
    final eqProfiles = await _db.getEqProfiles();
    final appearance = await _readAppearance();

    final payload = {
      'app': 'sona',
      'version': schemaVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'favorites': favorites.map((t) => t.toJson()).toList(),
      'playlists': playlists.map((pl) => pl.toJson()).toList(),
      'eqProfiles': eqProfiles.map((e) => e.toJson()).toList(),
      'appearance': appearance.toJson(),
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  Future<AppearanceConfig> _readAppearance() async {
    final mode = await _db.getSetting('theme_mode');
    final accent = await _db.getSetting('accent_hex');
    final bg = await _db.getSetting('bg_mode');
    final blur = await _db.getSetting('bg_blur_sigma');
    final dim = await _db.getSetting('bg_dim_opacity');
    return AppearanceConfig(
      themeMode: SonaThemeMode.fromName(mode),
      accentHex: int.tryParse(accent ?? '') ?? 0xFFE10600,
      backgroundMode: SonaBackgroundMode.fromName(bg),
      blurSigma: double.tryParse(blur ?? '') ?? 36,
      dimOpacity: double.tryParse(dim ?? '') ?? 0.62,
    );
  }

  Future<void> exportAndShare() async {
    final jsonString = await buildBackupJson();
    final dir = await getTemporaryDirectory();
    final date = DateTime.now().toIso8601String().split('T').first;
    final file = File(p.join(dir.path, 'sona_backup_$date.json'));
    await file.writeAsString(jsonString);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path)],
        subject: 'Sona Full Backup',
      ),
    );
  }

  Future<BackupImportResult> importFromJson(String jsonString) async {
    final decoded = jsonDecode(jsonString) as Map<String, dynamic>;
    final existingPlaylists = await _db.getPlaylists();
    final existingNames =
        existingPlaylists.map((pl) => pl.name.toLowerCase()).toSet();

    var favCount = 0;
    final favs = (decoded['favorites'] as List<dynamic>?) ?? const [];
    for (final raw in favs) {
      final track = Track.fromJson(Map<String, dynamic>.from(raw as Map));
      final already = await _db.isFavorite(track.key);
      if (!already) {
        await _db.toggleFavorite(track);
        favCount++;
      }
    }

    var plCount = 0;
    final lists = (decoded['playlists'] as List<dynamic>?) ?? const [];
    for (final raw in lists) {
      final pl = UserPlaylist.fromJson(Map<String, dynamic>.from(raw as Map));
      if (existingNames.contains(pl.name.toLowerCase())) continue;
      final created = await _db.createPlaylist(pl.name);
      for (final track in pl.tracks) {
        await _db.addTrackToPlaylist(created.id, track);
      }
      plCount++;
    }

    // v2 fields (backwards-compatible with v1 backups)
    var eqCount = 0;
    final rawEqs = (decoded['eqProfiles'] as List<dynamic>?) ?? const [];
    for (final raw in rawEqs) {
      final profile = EqProfile.fromJson(Map<String, dynamic>.from(raw as Map));
      await _db.upsertEqProfile(profile);
      eqCount++;
    }

    var appearanceRestored = false;
    final rawAppearance = decoded['appearance'];
    if (rawAppearance is Map) {
      final cfg = AppearanceConfig.fromJson(
        Map<String, dynamic>.from(rawAppearance),
      );
      await _db.setSetting('theme_mode', cfg.themeMode.name);
      await _db.setSetting('accent_hex', cfg.accentHex.toString());
      await _db.setSetting('bg_mode', cfg.backgroundMode.name);
      await _db.setSetting('bg_blur_sigma', cfg.blurSigma.toStringAsFixed(1));
      await _db.setSetting('bg_dim_opacity', cfg.dimOpacity.toStringAsFixed(2));
      appearanceRestored = true;
    }

    return BackupImportResult(
      playlistsImported: plCount,
      favoritesImported: favCount,
      eqProfilesImported: eqCount,
      appearanceRestored: appearanceRestored,
    );
  }

  Future<BackupImportResult?> pickAndImport() async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (picked.isEmpty) return null;
    final path = picked.single.path;
    if (path == null) return null;
    final content = await File(path).readAsString();
    return importFromJson(content);
  }
}
