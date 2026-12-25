import 'package:flutter_test/flutter_test.dart';
import 'package:sona/models/track.dart';
import 'package:sona/providers/youtube_music_provider.dart';
import 'package:sona/services/recommendation_service.dart';

class _FakeYouTubeMusicProvider extends YouTubeMusicProvider {
  int upNextCalls = 0;
  int searchCalls = 0;
  int trendingCalls = 0;
  List<Track> upNextResult = const [];
  List<Track> searchResult = const [];
  List<Track> trendingResult = const [];

  @override
  Future<List<Track>> getUpNextRecommendations(
    String videoId, {
    int limit = 15,
  }) async {
    upNextCalls++;
    return upNextResult;
  }

  @override
  Future<List<Track>> search(String query, {int limit = 20}) async {
    searchCalls++;
    return searchResult;
  }

  @override
  Future<List<Track>> getTrendingPicks({int limit = 15}) async {
    trendingCalls++;
    return trendingResult;
  }
}

Track _ytTrack(String id, String title, String artist) => Track(
      id: id,
      source: MusicSource.youtubeMusic,
      title: title,
      artist: artist,
      duration: const Duration(minutes: 3),
      sourceUrl: 'https://music.youtube.com/watch?v=$id',
    );

Track _localTrack(String id, String title, String artist) => Track(
      id: id,
      source: MusicSource.local,
      title: title,
      artist: artist,
      duration: const Duration(minutes: 4),
      sourceUrl: 'file:///music/$id.flac',
    );

void main() {
  group('YouTubeMusicProvider.parseUpNextPanel', () {
    test('parses playlistPanelVideoRenderer, skips seed, upgrades artwork', () {
      final json = {
        'contents': {
          'tabbedSearchResultsRenderer': [
            {
              'playlistPanelVideoRenderer': {
                'videoId': 'SEED1',
                'title': {
                  'runs': [
                    {'text': 'Seed Song'},
                  ],
                },
                'shortBylineText': {
                  'runs': [
                    {'text': 'Seed Artist'},
                  ],
                },
                'lengthText': {
                  'runs': [
                    {'text': '3:20'},
                  ],
                },
                'thumbnail': {
                  'thumbnails': [
                    {'url': 'https://lh3.googleusercontent.com/seed=w120-h120'},
                  ],
                },
              },
            },
            {
              'playlistPanelVideoRenderer': {
                'videoId': 'REC1',
                'title': {
                  'runs': [
                    {'text': 'Recommended Track'},
                  ],
                },
                'shortBylineText': {
                  'runs': [
                    {'text': 'Cool Artist'},
                  ],
                },
                'lengthText': {
                  'runs': [
                    {'text': '4:05'},
                  ],
                },
                'thumbnail': {
                  'thumbnails': [
                    {'url': 'https://lh3.googleusercontent.com/rec=w120-h120'},
                  ],
                },
              },
            },
          ],
        },
      };

      final tracks = YouTubeMusicProvider.parseUpNextPanel(
        json,
        seedVideoId: 'SEED1',
      );
      expect(tracks.length, 1);
      expect(tracks.first.id, 'REC1');
      expect(tracks.first.title, 'Recommended Track');
      expect(tracks.first.artist, 'Cool Artist');
      expect(tracks.first.duration, const Duration(minutes: 4, seconds: 5));
      expect(tracks.first.artworkUrl, endsWith('=w544-h544'));
    });
  });

  group('RecommendationService', () {
    test('uses YT Radio mix when seeded with a YouTube Music track and caches', () async {
      final fake = _FakeYouTubeMusicProvider()
        ..upNextResult = [
          _ytTrack('SEED', 'My Song', 'Artist A'),
          _ytTrack('R1', 'Next Song', 'Artist B'),
          _ytTrack('R1', 'Duplicate Song', 'Artist B'),
        ];
      final svc = RecommendationService(fake);

      final first = await svc.getRecommendations(
        history: [_ytTrack('SEED', 'My Song', 'Artist A')],
        favorites: const [],
      );
      expect(first.subtitle, 'Based on My Song');
      expect(first.tracks.map((t) => t.id).toList(), ['R1']);
      expect(fake.upNextCalls, 1);

      final second = await svc.getRecommendations(
        history: [_ytTrack('SEED', 'My Song', 'Artist A')],
        favorites: const [],
      );
      expect(second.tracks.length, 1);
      expect(fake.upNextCalls, 1);

      await svc.getRecommendations(
        history: [_ytTrack('SEED', 'My Song', 'Artist A')],
        favorites: const [],
        forceRefresh: true,
      );
      expect(fake.upNextCalls, 2);
    });

    test('uses artist search for Local/SoundCloud seed', () async {
      final fake = _FakeYouTubeMusicProvider()
        ..searchResult = [_ytTrack('A1', 'Similar Song', 'Daft Punk')];
      final svc = RecommendationService(fake);

      final bundle = await svc.getRecommendations(
        history: [_localTrack('loc1', 'Veridis Quo', 'Daft Punk')],
        favorites: const [],
      );
      expect(bundle.subtitle, 'More like Daft Punk');
      expect(fake.upNextCalls, 0);
      expect(fake.searchCalls, 1);
      expect(bundle.tracks.single.id, 'A1');
    });

    test('falls back to trending picks on fresh install', () async {
      final fake = _FakeYouTubeMusicProvider()
        ..trendingResult = [_ytTrack('T1', 'Trending Hit', 'Popular Artist')];
      final svc = RecommendationService(fake);

      final bundle = await svc.getRecommendations(
        history: const [],
        favorites: const [],
      );
      expect(bundle.subtitle, 'Popular picks • No login required');
      expect(fake.trendingCalls, 1);
      expect(bundle.tracks.single.id, 'T1');
    });
  });
}
