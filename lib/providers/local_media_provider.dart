import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;

import '../models/track.dart';

/// Opens local lossless/compressed/DSD/video files (played audio-only via
/// `media_kit`) or direct network stream URLs.
class LocalMediaProvider {
  static const List<String> supportedExtensions = [
    'flac',
    'wav',
    'alac',
    'm4a',
    'dsf',
    'dff',
    'mp3',
    'aac',
    'ogg',
    'opus',
    'aiff',
    'mp4',
    'mkv',
    'webm',
    'avi',
  ];

  Future<List<Track>> pickLocalFiles() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: supportedExtensions,
    );
    if (files.isEmpty) return const [];

    return files
        .where((f) => f.path != null && f.path!.isNotEmpty)
        .map((f) {
          final path = f.path!;
          final base = p.basenameWithoutExtension(path);
          final ext = p.extension(path).replaceAll('.', '').toUpperCase();
          return Track(
            id: 'local:$path',
            source: MusicSource.local,
            title: base,
            artist: 'Local • $ext',
            duration: Duration.zero,
            sourceUrl: Uri.file(path).toString(),
          );
        })
        .toList();
  }
}
