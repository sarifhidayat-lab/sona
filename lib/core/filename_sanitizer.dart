/// Sanitizes track filenames safely for Android MediaStore and iOS Files app.
class FilenameSanitizer {
  static final RegExp _invalidChars = RegExp(r'[<>:"/\\|?*\x00-\x1F]');
  static final RegExp _multiSpace = RegExp(r'\s+');
  static final RegExp _trailingDotsSpaces = RegExp(r'[\s.]+$');

  static String sanitizeTrackFilename({
    required String artist,
    required String title,
    required String extension,
    int maxBaseLength = 120,
  }) {
    final cleanArtist = _cleanSegment(artist);
    final cleanTitle = _cleanSegment(title);
    final cleanExt = extension.replaceAll('.', '').toLowerCase().trim();
    final ext = cleanExt.isEmpty ? 'm4a' : cleanExt;

    String base;
    if (cleanArtist.isEmpty && cleanTitle.isEmpty) {
      base = 'track';
    } else if (cleanArtist.isEmpty ||
        cleanTitle.toLowerCase().startsWith(cleanArtist.toLowerCase())) {
      base = cleanTitle.isEmpty ? cleanArtist : cleanTitle;
    } else {
      base = '$cleanArtist - $cleanTitle';
    }

    if (base.length > maxBaseLength) {
      base = base.substring(0, maxBaseLength).replaceAll(_trailingDotsSpaces, '');
    }
    if (base.isEmpty) base = 'track';

    return '$base.$ext';
  }

  static String _cleanSegment(String value) {
    return value
        .replaceAll(_invalidChars, '')
        .replaceAll(_multiSpace, ' ')
        .replaceAll(_trailingDotsSpaces, '')
        .trim();
  }
}
