import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sona/models/track.dart';
import 'package:sona/services/app_audio_handler.dart';
import 'package:sona/ui/widgets/mini_player.dart';

void main() {
  testWidgets('MiniPlayer renders track info and handles play/next taps', (tester) async {
    var toggled = false;
    var nextTapped = false;

    const snap = PlaybackSnapshot(
      currentTrack: Track(
        id: 't1',
        source: MusicSource.youtubeMusic,
        title: 'Test Song',
        artist: 'Test Artist',
        duration: Duration(seconds: 180),
        sourceUrl: 'https://youtube.com/watch?v=t1',
      ),
      isPlaying: true,
      position: Duration(seconds: 60),
      duration: Duration(seconds: 180),
      activeQualityLabel: 'AAC • 160 kbps',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MiniPlayer(
            snapshot: snap,
            onTap: () {},
            onTogglePlay: () => toggled = true,
            onNext: () => nextTapped = true,
          ),
        ),
      ),
    );

    expect(find.text('Test Song'), findsOneWidget);
    expect(find.textContaining('Test Artist'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.pause_rounded));
    await tester.tap(find.byIcon(Icons.skip_next_rounded));

    expect(toggled, isTrue);
    expect(nextTapped, isTrue);
  });
}
