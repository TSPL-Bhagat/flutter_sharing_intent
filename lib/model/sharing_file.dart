// ignore_for_file: constant_identifier_names

class SharedFile {
  /// Image or Video path or text
  /// NOTE. for iOS only the file is always copied
  String? value;

  /// Video thumbnail
  String? thumbnail;

  /// Video duration in milliseconds
  int? duration;

  /// Whether its a video or image or file
  SharedMediaType type = SharedMediaType.OTHER;

  /// Mime type of the file.
  /// i.e. image/jpeg, video/mp4, text/plain
  final String? mimeType;

  /// Post message iOS ONLY
  final String? message;

  SharedFile({
    required this.value,
    this.thumbnail,
    this.duration,
    this.type = SharedMediaType.OTHER,
    this.mimeType,
    this.message,
  });

  SharedFile.fromJson(Map<String, dynamic> json)
    : value = json['value'] ?? json['path'],
      thumbnail = json['thumbnail'],
      duration = (json['duration'] as num?)?.toInt(),
      type = _typeFromIndex(json['type']),
      mimeType = json['mimeType'],
      message = json['message'];

  /// Maps the native type index to [SharedMediaType]. An unknown or missing
  /// index (e.g. a newer native side) becomes [SharedMediaType.OTHER] instead
  /// of throwing a [RangeError].
  static SharedMediaType _typeFromIndex(Object? index) {
    if (index is int && index >= 0 && index < SharedMediaType.values.length) {
      return SharedMediaType.values[index];
    }
    return SharedMediaType.OTHER;
  }

  Map<String, dynamic> toMap() {
    return {
      'value': value,
      'thumbnail': thumbnail,
      'duration': duration,
      'type': type.index,
      'mimeType': mimeType,
      'message': message,
    };
  }

  @override
  String toString() {
    return "{ value:$value, thumbnail:$thumbnail, duration:$duration, type:$type, mimeType:$mimeType, message:$message }";
  }
}

enum SharedMediaType { TEXT, URL, IMAGE, VIDEO, FILE, WEB_SEARCH, OTHER }
