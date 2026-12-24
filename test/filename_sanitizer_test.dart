import 'package:flutter_test/flutter_test.dart';
import 'package:sona/core/filename_sanitizer.dart';

void main() {
  test('FilenameSanitizer strips invalid filesystem characters', () {
    final name = FilenameSanitizer.sanitizeTrackFilename(
      artist: 'AC/DC',
      title: 'Back: In *Black*?',
      extension: '.M4A',
    );
    expect(name, 'ACDC - Back In Black.m4a');
  });

  test('FilenameSanitizer avoids duplicating artist prefix', () {
    final name = FilenameSanitizer.sanitizeTrackFilename(
      artist: 'Niki',
      title: 'NIKI - Lowkey',
      extension: 'webm',
    );
    expect(name, 'NIKI - Lowkey.webm');
  });

  test('FilenameSanitizer clamps very long titles', () {
    final longTitle = 'A' * 200;
    final name = FilenameSanitizer.sanitizeTrackFilename(
      artist: 'Artist',
      title: longTitle,
      extension: 'm4a',
      maxBaseLength: 60,
    );
    expect(name.endsWith('.m4a'), isTrue);
    expect(name.length, lessThanOrEqualTo(64));
  });
}
