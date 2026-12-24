import 'package:flutter_test/flutter_test.dart';
import 'package:sona/core/track_matcher.dart';
import 'package:sona/models/track.dart';

void main() {
  test('TrackMatcher normalizes noise tags cleanly', () {
    expect(
      TrackMatcher.normalize('Midnight City (Official Music Video) [HD]'),
      'midnight city',
    );
  });

  test('TrackMatcher prefers exact studio version over slowed/cover variants', () {
    const target = Track(
      id: 'yt1',
      source: MusicSource.youtubeMusic,
      title: 'Blinding Lights (Official Audio)',
      artist: 'The Weeknd',
      duration: Duration(seconds: 200),
      sourceUrl: 'https://youtube.com/watch?v=yt1',
    );

    const exact = Track(
      id: 'sc1',
      source: MusicSource.soundCloud,
      title: 'Blinding Lights',
      artist: 'The Weeknd',
      duration: Duration(seconds: 201),
      sourceUrl: 'https://soundcloud.com/weeknd/blinding-lights',
    );

    const slowed = Track(
      id: 'sc2',
      source: MusicSource.soundCloud,
      title: 'Blinding Lights (Slowed + Reverb)',
      artist: 'Random User',
      duration: Duration(seconds: 260),
      sourceUrl: 'https://soundcloud.com/random/blinding-slowed',
    );

    final best = TrackMatcher.pickBest(target, const [slowed, exact]);
    expect(best, isNotNull);
    expect(best!.track.id, 'sc1');
    expect(best.score, greaterThan(85));
  });
}
