import 'dart:async';
import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/download_item.dart';
import '../models/eq_profile.dart';
import '../models/lyrics.dart';
import '../models/playlist.dart';
import '../models/track.dart';

class DatabaseService {
  DatabaseService._();
  static final DatabaseService instance = DatabaseService._();

  Database? _db;
  final StreamController<void> _changesController =
      StreamController<void>.broadcast();

  Stream<void> get changes => _changesController.stream;

  void _notify() {
    if (!_changesController.isClosed) _changesController.add(null);
  }

  Future<Database> get database async {
    if (_db != null) return _db!;
    final dbDir = await getDatabasesPath();
    final dbPath = p.join(dbDir, 'sona.db');
    _db = await openDatabase(
      dbPath,
      version: 3,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE tracks (
            track_key TEXT PRIMARY KEY,
            id TEXT NOT NULL,
            source TEXT NOT NULL,
            title TEXT NOT NULL,
            artist TEXT NOT NULL,
            album TEXT,
            duration_ms INTEGER NOT NULL DEFAULT 0,
            artwork_url TEXT,
            source_url TEXT NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE favorites (
            track_key TEXT PRIMARY KEY,
            added_at INTEGER NOT NULL,
            FOREIGN KEY (track_key) REFERENCES tracks(track_key) ON DELETE CASCADE
          )
        ''');

        await db.execute('''
          CREATE TABLE playlists (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            created_at INTEGER NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE playlist_tracks (
            playlist_id TEXT NOT NULL,
            track_key TEXT NOT NULL,
            position INTEGER NOT NULL,
            PRIMARY KEY (playlist_id, track_key),
            FOREIGN KEY (playlist_id) REFERENCES playlists(id) ON DELETE CASCADE,
            FOREIGN KEY (track_key) REFERENCES tracks(track_key) ON DELETE CASCADE
          )
        ''');

        await db.execute('''
          CREATE TABLE downloads (
            track_id TEXT PRIMARY KEY,
            status TEXT NOT NULL,
            progress REAL NOT NULL DEFAULT 0,
            bytes_received INTEGER NOT NULL DEFAULT 0,
            total_bytes INTEGER NOT NULL DEFAULT 0,
            file_path TEXT,
            media_uri TEXT,
            format TEXT NOT NULL DEFAULT 'm4a',
            bitrate INTEGER NOT NULL DEFAULT 0,
            is_highest_quality INTEGER NOT NULL DEFAULT 1,
            upgrade_pending INTEGER NOT NULL DEFAULT 0,
            error TEXT,
            created_at INTEGER NOT NULL,
            FOREIGN KEY (track_id) REFERENCES tracks(track_key) ON DELETE CASCADE
          )
        ''');

        await db.execute('''
          CREATE TABLE history (
            track_key TEXT PRIMARY KEY,
            played_at INTEGER NOT NULL,
            FOREIGN KEY (track_key) REFERENCES tracks(track_key) ON DELETE CASCADE
          )
        ''');

        await db.execute('''
          CREATE TABLE settings (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
          )
        ''');

        await _createEqProfilesTable(db);
        await _createV3Tables(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await _createEqProfilesTable(db);
        }
        if (oldVersion < 3) {
          try {
            await db.execute(
              'ALTER TABLE eq_profiles ADD COLUMN is_custom INTEGER NOT NULL DEFAULT 0',
            );
          } catch (_) {
            // Column already present on fresh v2->v3 installs.
          }
          await _createV3Tables(db);
        }
      },
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
    );
    return _db!;
  }

  Future<void> _createEqProfilesTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS eq_profiles (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        device_key TEXT,
        band_count INTEGER NOT NULL DEFAULT 10,
        preamp_db REAL NOT NULL DEFAULT 0.0,
        gains_json TEXT NOT NULL,
        enabled INTEGER NOT NULL DEFAULT 1,
        is_custom INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL
      )
    ''');
  }

  Future<void> _createV3Tables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS playback_session (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        queue_json TEXT NOT NULL,
        current_index INTEGER NOT NULL,
        position_ms INTEGER NOT NULL DEFAULT 0,
        shuffle INTEGER NOT NULL DEFAULT 0,
        repeat_mode TEXT NOT NULL DEFAULT 'off',
        updated_at INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS lyrics_cache (
        track_key TEXT PRIMARY KEY,
        synced_lrc TEXT,
        plain_lyrics TEXT,
        is_instrumental INTEGER NOT NULL DEFAULT 0,
        fetched_at INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS search_history (
        query TEXT PRIMARY KEY,
        searched_at INTEGER NOT NULL
      )
    ''');
  }

  Future<void> upsertTrack(Track track) async {
    final db = await database;
    final map = track.toMap();
    // Use true SQLite UPSERT (ON CONFLICT DO UPDATE) instead of
    // ConflictAlgorithm.replace, because INSERT OR REPLACE deletes the old row
    // first and triggers ON DELETE CASCADE on downloads/favorites/playlists/history.
    await db.rawInsert('''
      INSERT INTO tracks (
        track_key, id, source, title, artist, album, duration_ms, artwork_url, source_url
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(track_key) DO UPDATE SET
        title = excluded.title,
        artist = excluded.artist,
        album = COALESCE(excluded.album, tracks.album),
        duration_ms = CASE
          WHEN excluded.duration_ms > 0 THEN excluded.duration_ms
          ELSE tracks.duration_ms
        END,
        artwork_url = COALESCE(excluded.artwork_url, tracks.artwork_url),
        source_url = excluded.source_url
    ''', [
      track.key,
      map['id'],
      map['source'],
      map['title'],
      map['artist'],
      map['album'],
      map['duration_ms'],
      map['artwork_url'],
      map['source_url'],
    ]);
  }

  // ---- Favorites ----

  Future<bool> isFavorite(String trackKey) async {
    final db = await database;
    final rows = await db.query(
      'favorites',
      columns: ['track_key'],
      where: 'track_key = ?',
      whereArgs: [trackKey],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<bool> toggleFavorite(Track track) async {
    final db = await database;
    await upsertTrack(track);
    final exists = await isFavorite(track.key);
    if (exists) {
      await db.delete(
        'favorites',
        where: 'track_key = ?',
        whereArgs: [track.key],
      );
      _notify();
      return false;
    } else {
      await db.insert('favorites', {
        'track_key': track.key,
        'added_at': DateTime.now().millisecondsSinceEpoch,
      });
      _notify();
      return true;
    }
  }

  Future<List<Track>> getFavorites() async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT t.* FROM tracks t
      INNER JOIN favorites f ON t.track_key = f.track_key
      ORDER BY f.added_at DESC
    ''');
    return rows.map(Track.fromMap).toList();
  }

  // ---- Playlists ----

  Future<UserPlaylist> createPlaylist(String name) async {
    final db = await database;
    final playlist = UserPlaylist(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: name.trim(),
      createdAt: DateTime.now(),
    );
    await db.insert('playlists', playlist.toMap());
    _notify();
    return playlist;
  }

  Future<void> renamePlaylist(String playlistId, String newName) async {
    final db = await database;
    await db.update(
      'playlists',
      {'name': newName.trim()},
      where: 'id = ?',
      whereArgs: [playlistId],
    );
    _notify();
  }

  Future<void> deletePlaylist(String playlistId) async {
    final db = await database;
    await db.delete('playlists', where: 'id = ?', whereArgs: [playlistId]);
    _notify();
  }

  Future<void> addTrackToPlaylist(String playlistId, Track track) async {
    final db = await database;
    await upsertTrack(track);
    final countRow = await db.rawQuery(
      'SELECT COALESCE(MAX(position), -1) + 1 AS next_pos '
      'FROM playlist_tracks WHERE playlist_id = ?',
      [playlistId],
    );
    final nextPos = (countRow.first['next_pos'] as int?) ?? 0;
    await db.insert(
      'playlist_tracks',
      {
        'playlist_id': playlistId,
        'track_key': track.key,
        'position': nextPos,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    _notify();
  }

  Future<void> removeTrackFromPlaylist(
    String playlistId,
    String trackKey,
  ) async {
    final db = await database;
    await db.delete(
      'playlist_tracks',
      where: 'playlist_id = ? AND track_key = ?',
      whereArgs: [playlistId, trackKey],
    );
    _notify();
  }

  Future<List<UserPlaylist>> getPlaylists({bool includeTracks = false}) async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT p.*, COUNT(pt.track_key) AS track_count
      FROM playlists p
      LEFT JOIN playlist_tracks pt ON p.id = pt.playlist_id
      GROUP BY p.id
      ORDER BY p.created_at DESC
    ''');
    final list = <UserPlaylist>[];
    for (final row in rows) {
      final count = (row['track_count'] as int?) ?? 0;
      final tracks = includeTracks
          ? await getPlaylistTracks(row['id'] as String)
          : const <Track>[];
      list.add(UserPlaylist.fromMap(row, trackCount: count, tracks: tracks));
    }
    return list;
  }

  Future<List<Track>> getPlaylistTracks(String playlistId) async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT t.* FROM tracks t
      INNER JOIN playlist_tracks pt ON t.track_key = pt.track_key
      WHERE pt.playlist_id = ?
      ORDER BY pt.position ASC
    ''', [playlistId]);
    return rows.map(Track.fromMap).toList();
  }

  // ---- Downloads ----

  Future<void> upsertDownload(DownloadItem item) async {
    final db = await database;
    await upsertTrack(item.track);
    await db.insert(
      'downloads',
      item.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    _notify();
  }

  Future<DownloadItem?> getDownload(String trackKey) async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT d.*, t.id, t.source, t.title, t.artist, t.album,
             t.duration_ms, t.artwork_url, t.source_url
      FROM downloads d
      INNER JOIN tracks t ON d.track_id = t.track_key
      WHERE d.track_id = ?
      LIMIT 1
    ''', [trackKey]);
    if (rows.isEmpty) return null;
    final r = rows.first;
    return DownloadItem.fromMap(r, Track.fromMap(r));
  }

  Future<List<DownloadItem>> getAllDownloads() async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT d.*, t.id, t.source, t.title, t.artist, t.album,
             t.duration_ms, t.artwork_url, t.source_url
      FROM downloads d
      INNER JOIN tracks t ON d.track_id = t.track_key
      ORDER BY d.created_at DESC
    ''');
    return rows.map((r) => DownloadItem.fromMap(r, Track.fromMap(r))).toList();
  }

  Future<List<DownloadItem>> getUpgradePendingDownloads() async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT d.*, t.id, t.source, t.title, t.artist, t.album,
             t.duration_ms, t.artwork_url, t.source_url
      FROM downloads d
      INNER JOIN tracks t ON d.track_id = t.track_key
      WHERE d.status = 'completed' AND d.upgrade_pending = 1
      ORDER BY d.created_at ASC
    ''');
    return rows.map((r) => DownloadItem.fromMap(r, Track.fromMap(r))).toList();
  }

  Future<void> deleteDownload(String trackKey) async {
    final db = await database;
    await db.delete('downloads', where: 'track_id = ?', whereArgs: [trackKey]);
    _notify();
  }

  // ---- History ----

  Future<void> recordHistory(Track track) async {
    final db = await database;
    await upsertTrack(track);
    await db.insert(
      'history',
      {
        'track_key': track.key,
        'played_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    // Keep most recent 200 entries.
    await db.execute('''
      DELETE FROM history WHERE track_key NOT IN (
        SELECT track_key FROM history ORDER BY played_at DESC LIMIT 200
      )
    ''');
    _notify();
  }

  Future<List<Track>> getHistory({int limit = 50}) async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT t.* FROM tracks t
      INNER JOIN history h ON t.track_key = h.track_key
      ORDER BY h.played_at DESC
      LIMIT ?
    ''', [limit]);
    return rows.map(Track.fromMap).toList();
  }

  Future<void> clearHistory() async {
    final db = await database;
    await db.delete('history');
    _notify();
  }

  // ---- Settings ----

  Future<String?> getSetting(String key) async {
    final db = await database;
    final rows = await db.query(
      'settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['value'] as String;
  }

  Future<void> setSetting(String key, String value) async {
    final db = await database;
    await db.insert(
      'settings',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    _notify();
  }

  // ---- EQ Profiles ----

  Future<List<EqProfile>> getEqProfiles() async {
    final db = await database;
    final rows = await db.query('eq_profiles', orderBy: 'updated_at DESC');
    return rows.map(EqProfile.fromMap).toList();
  }

  Future<void> upsertEqProfile(EqProfile profile) async {
    final db = await database;
    await db.insert(
      'eq_profiles',
      profile.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    _notify();
  }

  Future<void> deleteEqProfile(String id) async {
    final db = await database;
    await db.delete('eq_profiles', where: 'id = ?', whereArgs: [id]);
    _notify();
  }

  // ---- Playlist Track Reordering ----

  Future<void> reorderPlaylistTracks(
    String playlistId,
    List<String> orderedTrackKeys,
  ) async {
    final db = await database;
    await db.transaction((txn) async {
      for (var i = 0; i < orderedTrackKeys.length; i++) {
        await txn.update(
          'playlist_tracks',
          {'position': i},
          where: 'playlist_id = ? AND track_key = ?',
          whereArgs: [playlistId, orderedTrackKeys[i]],
        );
      }
    });
    _notify();
  }

  // ---- Playback Session Persistence ----

  Future<void> savePlaybackSession({
    required List<Track> queue,
    required int currentIndex,
    required Duration position,
    required bool shuffle,
    required String repeatMode,
  }) async {
    final db = await database;
    if (queue.isEmpty) {
      await db.delete('playback_session');
      return;
    }
    await db.insert(
      'playback_session',
      {
        'id': 1,
        'queue_json': jsonEncode(queue.map((t) => t.toJson()).toList()),
        'current_index': currentIndex.clamp(0, queue.length - 1),
        'position_ms': position.inMilliseconds,
        'shuffle': shuffle ? 1 : 0,
        'repeat_mode': repeatMode,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<
      ({
        List<Track> queue,
        int currentIndex,
        Duration position,
        bool shuffle,
        String repeatMode,
      })?> loadPlaybackSession() async {
    final db = await database;
    final rows = await db.query('playback_session', where: 'id = 1', limit: 1);
    if (rows.isEmpty) return null;
    final row = rows.first;
    try {
      final rawList = jsonDecode(row['queue_json'] as String) as List<dynamic>;
      final tracks = rawList
          .map((e) => Track.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      if (tracks.isEmpty) return null;
      return (
        queue: tracks,
        currentIndex: ((row['current_index'] as int?) ?? 0)
            .clamp(0, tracks.length - 1),
        position: Duration(milliseconds: (row['position_ms'] as int?) ?? 0),
        shuffle: ((row['shuffle'] as int?) ?? 0) == 1,
        repeatMode: (row['repeat_mode'] as String?) ?? 'off',
      );
    } catch (_) {
      return null;
    }
  }

  // ---- Lyrics Cache ----

  Future<TrackLyrics?> getCachedLyrics(String trackKey) async {
    final db = await database;
    final rows = await db.query(
      'lyrics_cache',
      where: 'track_key = ?',
      whereArgs: [trackKey],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    final syncedRaw = row['synced_lrc'] as String?;
    final plainRaw = row['plain_lyrics'] as String?;
    final instrumental = ((row['is_instrumental'] as int?) ?? 0) == 1;
    return TrackLyrics(
      syncedLines: syncedRaw != null && syncedRaw.isNotEmpty
          ? TrackLyrics.parseLrc(syncedRaw)
          : const [],
      syncedLrc: syncedRaw,
      plainLyrics: plainRaw,
      isInstrumental: instrumental,
    );
  }

  Future<void> cacheLyrics(String trackKey, TrackLyrics lyrics) async {
    final db = await database;
    await db.insert(
      'lyrics_cache',
      {
        'track_key': trackKey,
        'synced_lrc': lyrics.syncedLrc,
        'plain_lyrics': lyrics.plainLyrics,
        'is_instrumental': lyrics.isInstrumental ? 1 : 0,
        'fetched_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // ---- Search History ----

  Future<void> recordSearchQuery(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    final db = await database;
    await db.insert(
      'search_history',
      {
        'query': trimmed,
        'searched_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await db.execute('''
      DELETE FROM search_history WHERE query NOT IN (
        SELECT query FROM search_history ORDER BY searched_at DESC LIMIT 20
      )
    ''');
    _notify();
  }

  Future<List<String>> getSearchHistory({int limit = 15}) async {
    final db = await database;
    final rows = await db.query(
      'search_history',
      columns: ['query'],
      orderBy: 'searched_at DESC',
      limit: limit,
    );
    return rows.map((r) => r['query'] as String).toList();
  }

  Future<void> removeSearchQuery(String query) async {
    final db = await database;
    await db.delete('search_history', where: 'query = ?', whereArgs: [query]);
    _notify();
  }

  Future<void> clearSearchHistory() async {
    final db = await database;
    await db.delete('search_history');
    _notify();
  }
}
