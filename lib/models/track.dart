enum MusicSource {
  youtubeMusic('yt', 'YouTube Music'),
  soundCloud('sc', 'SoundCloud'),
  googleDrive('gd', 'Google Drive'),
  local('loc', 'Local File');

  const MusicSource(this.badge, this.label);
  final String badge;
  final String label;

  static MusicSource fromName(String value) {
    return MusicSource.values.firstWhere(
      (s) => s.name == value,
      orElse: () => MusicSource.youtubeMusic,
    );
  }
}

class Track {
  const Track({
    required this.id,
    required this.source,
    required this.title,
    required this.artist,
    this.album,
    required this.duration,
    this.artworkUrl,
    required this.sourceUrl,
  });

  final String id;
  final MusicSource source;
  final String title;
  final String artist;
  final String? album;
  final Duration duration;
  final String? artworkUrl;
  final String sourceUrl;

  /// Stable unique key across all providers.
  String get key => '${source.name}:$id';

  Map<String, dynamic> toMap() => {
        'id': id,
        'source': source.name,
        'title': title,
        'artist': artist,
        'album': album,
        'duration_ms': duration.inMilliseconds,
        'artwork_url': artworkUrl,
        'source_url': sourceUrl,
      };

  factory Track.fromMap(Map<String, dynamic> map) => Track(
        id: map['id'] as String,
        source: MusicSource.fromName(map['source'] as String),
        title: map['title'] as String,
        artist: map['artist'] as String,
        album: map['album'] as String?,
        duration: Duration(milliseconds: (map['duration_ms'] as int?) ?? 0),
        artworkUrl: map['artwork_url'] as String?,
        sourceUrl: map['source_url'] as String,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'source': source.name,
        'title': title,
        'artist': artist,
        'album': album,
        'durationMs': duration.inMilliseconds,
        'artworkUrl': artworkUrl,
        'sourceUrl': sourceUrl,
      };

  factory Track.fromJson(Map<String, dynamic> json) => Track(
        id: json['id'] as String,
        source: MusicSource.fromName(json['source'] as String),
        title: json['title'] as String,
        artist: json['artist'] as String,
        album: json['album'] as String?,
        duration: Duration(milliseconds: (json['durationMs'] as int?) ?? 0),
        artworkUrl: json['artworkUrl'] as String?,
        sourceUrl: json['sourceUrl'] as String,
      );

  Track copyWith({
    String? id,
    MusicSource? source,
    String? title,
    String? artist,
    String? album,
    Duration? duration,
    String? artworkUrl,
    String? sourceUrl,
  }) =>
      Track(
        id: id ?? this.id,
        source: source ?? this.source,
        title: title ?? this.title,
        artist: artist ?? this.artist,
        album: album ?? this.album,
        duration: duration ?? this.duration,
        artworkUrl: artworkUrl ?? this.artworkUrl,
        sourceUrl: sourceUrl ?? this.sourceUrl,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Track && other.id == id && other.source == source;

  @override
  int get hashCode => Object.hash(id, source);
}
