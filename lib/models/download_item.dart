import 'track.dart';

enum DownloadStatus {
  queued,
  downloading,
  paused,
  completed,
  failed;

  static DownloadStatus fromName(String value) {
    return DownloadStatus.values.firstWhere(
      (s) => s.name == value,
      orElse: () => DownloadStatus.queued,
    );
  }
}

class DownloadItem {
  const DownloadItem({
    required this.trackId,
    required this.track,
    required this.status,
    this.progress = 0.0,
    this.bytesReceived = 0,
    this.totalBytes = 0,
    this.filePath,
    this.mediaUri,
    this.format = 'm4a',
    this.bitrate = 0,
    this.isHighestQuality = true,
    this.upgradePending = false,
    this.error,
    required this.createdAt,
  });

  final String trackId;
  final Track track;
  final DownloadStatus status;
  final double progress;
  final int bytesReceived;
  final int totalBytes;
  final String? filePath;
  final String? mediaUri;
  final String format;
  final int bitrate;
  final bool isHighestQuality;
  final bool upgradePending;
  final String? error;
  final DateTime createdAt;

  bool get isActive =>
      status == DownloadStatus.queued || status == DownloadStatus.downloading;

  Map<String, dynamic> toMap() => {
        'track_id': trackId,
        'status': status.name,
        'progress': progress,
        'bytes_received': bytesReceived,
        'total_bytes': totalBytes,
        'file_path': filePath,
        'media_uri': mediaUri,
        'format': format,
        'bitrate': bitrate,
        'is_highest_quality': isHighestQuality ? 1 : 0,
        'upgrade_pending': upgradePending ? 1 : 0,
        'error': error,
        'created_at': createdAt.millisecondsSinceEpoch,
      };

  factory DownloadItem.fromMap(Map<String, dynamic> map, Track track) =>
      DownloadItem(
        trackId: map['track_id'] as String,
        track: track,
        status: DownloadStatus.fromName(map['status'] as String),
        progress: ((map['progress'] as num?) ?? 0).toDouble(),
        bytesReceived: (map['bytes_received'] as int?) ?? 0,
        totalBytes: (map['total_bytes'] as int?) ?? 0,
        filePath: map['file_path'] as String?,
        mediaUri: map['media_uri'] as String?,
        format: (map['format'] as String?) ?? 'm4a',
        bitrate: (map['bitrate'] as int?) ?? 0,
        isHighestQuality: ((map['is_highest_quality'] as int?) ?? 1) == 1,
        upgradePending: ((map['upgrade_pending'] as int?) ?? 0) == 1,
        error: map['error'] as String?,
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          (map['created_at'] as int?) ?? 0,
        ),
      );

  DownloadItem copyWith({
    DownloadStatus? status,
    double? progress,
    int? bytesReceived,
    int? totalBytes,
    String? filePath,
    String? mediaUri,
    String? format,
    int? bitrate,
    bool? isHighestQuality,
    bool? upgradePending,
    String? error,
    bool clearError = false,
  }) =>
      DownloadItem(
        trackId: trackId,
        track: track,
        status: status ?? this.status,
        progress: progress ?? this.progress,
        bytesReceived: bytesReceived ?? this.bytesReceived,
        totalBytes: totalBytes ?? this.totalBytes,
        filePath: filePath ?? this.filePath,
        mediaUri: mediaUri ?? this.mediaUri,
        format: format ?? this.format,
        bitrate: bitrate ?? this.bitrate,
        isHighestQuality: isHighestQuality ?? this.isHighestQuality,
        upgradePending: upgradePending ?? this.upgradePending,
        error: clearError ? null : (error ?? this.error),
        createdAt: createdAt,
      );
}
