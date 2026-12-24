import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/playlist.dart';
import '../models/track.dart';
import 'database_service.dart';

class BackupService {
  BackupService(this._db);

  static const int schemaVersion = 1;
  final DatabaseService _db;

  Future<String> buildBackupJson() async {
    final favorites = await _db.getFavorites();
    final playlists = await _db.getPlaylists(includeTracks: true);
    final payload = {
      'app': 'sona',
      'version': schemaVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'favorites': favorites.map((t) => t.toJson()).toList(),
      'playlists': playlists.map((pl) => pl.toJson()).toList(),
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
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
        subject: 'Sona Playlists Backup',
      ),
    );
  }

  Future<({int playlistsImported, int favoritesImported})> importFromJson(
    String jsonString,
  ) async {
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

    return (playlistsImported: plCount, favoritesImported: favCount);
  }

  Future<({int playlistsImported, int favoritesImported})?> pickAndImport() async {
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
