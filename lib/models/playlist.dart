import 'track.dart';

class UserPlaylist {
  const UserPlaylist({
    required this.id,
    required this.name,
    required this.createdAt,
    this.trackCount = 0,
    this.tracks = const [],
  });

  final String id;
  final String name;
  final DateTime createdAt;
  final int trackCount;
  final List<Track> tracks;

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'created_at': createdAt.millisecondsSinceEpoch,
      };

  factory UserPlaylist.fromMap(
    Map<String, dynamic> map, {
    int trackCount = 0,
    List<Track> tracks = const [],
  }) =>
      UserPlaylist(
        id: map['id'] as String,
        name: map['name'] as String,
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          (map['created_at'] as int?) ?? 0,
        ),
        trackCount: trackCount,
        tracks: tracks,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'createdAt': createdAt.toIso8601String(),
        'tracks': tracks.map((t) => t.toJson()).toList(),
      };

  factory UserPlaylist.fromJson(Map<String, dynamic> json) => UserPlaylist(
        id: json['id'] as String,
        name: json['name'] as String,
        createdAt: DateTime.tryParse((json['createdAt'] as String?) ?? '') ??
            DateTime.now(),
        tracks: ((json['tracks'] as List<dynamic>?) ?? const [])
            .map((e) => Track.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        trackCount: ((json['tracks'] as List<dynamic>?) ?? const []).length,
      );

  UserPlaylist copyWith({
    String? id,
    String? name,
    DateTime? createdAt,
    int? trackCount,
    List<Track>? tracks,
  }) =>
      UserPlaylist(
        id: id ?? this.id,
        name: name ?? this.name,
        createdAt: createdAt ?? this.createdAt,
        trackCount: trackCount ?? this.trackCount,
        tracks: tracks ?? this.tracks,
      );
}
