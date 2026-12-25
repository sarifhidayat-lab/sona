import 'package:flutter_test/flutter_test.dart';
import 'package:sona/models/lyrics.dart';
import 'package:sona/services/lyrics_service.dart';

void main() {
  test('TrackLyrics.parseLrc parses centiseconds, milliseconds, and multi-tags', () {
    const raw = '''
[00:10.50]First line
[00:25.125]Second line
[00:05.00][01:00.00]Chorus
''';
    final lines = TrackLyrics.parseLrc(raw);
    expect(lines.length, 4);
    expect(lines[0].timestamp, const Duration(seconds: 5));
    expect(lines[0].text, 'Chorus');
    expect(lines[1].timestamp, const Duration(seconds: 10, milliseconds: 500));
    expect(lines[1].text, 'First line');
    expect(lines[2].timestamp, const Duration(seconds: 25, milliseconds: 125));
    expect(lines[3].timestamp, const Duration(minutes: 1));
    expect(lines[3].text, 'Chorus');
  });

  test('TrackLyrics.activeLineIndex uses binary search accurately', () {
    final lyrics = TrackLyrics(
      syncedLines: TrackLyrics.parseLrc('''
[00:05.00]Intro
[00:12.00]Verse 1
[00:20.00]Chorus
'''),
    );

    expect(lyrics.activeLineIndex(const Duration(seconds: 2)), -1);
    expect(lyrics.activeLineIndex(const Duration(seconds: 5)), 0);
    expect(lyrics.activeLineIndex(const Duration(seconds: 15)), 1);
    expect(lyrics.activeLineIndex(const Duration(seconds: 40)), 2);
  });

  test('LyricsService.cleanQueryText strips YouTube noise tags and feat suffixes', () {
    expect(
      LyricsService.cleanQueryText('Blinding Lights (Official Audio) ft. Guest'),
      'Blinding Lights',
    );
    expect(
      LyricsService.cleanQueryText('Numb [Official Music Video] [Remastered 2023]'),
      'Numb',
    );
  });
}
