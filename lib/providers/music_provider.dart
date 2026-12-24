import '../models/stream_info.dart';
import '../models/track.dart';

abstract interface class MusicProvider {
  MusicSource get source;

  Future<List<Track>> search(String query, {int limit = 20});

  bool canHandleUrl(String url);

  Future<List<Track>> importFromUrl(String url);

  /// Resolves available audio-only stream tiers (low/medium/high) for [trackId].
  Future<StreamTiers> resolveStreamTiers(String trackId);
}
