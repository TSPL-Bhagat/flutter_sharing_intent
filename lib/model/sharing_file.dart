// ignore_for_file: constant_identifier_names

import '../src/file_kind.dart';
import 'shared_contact.dart';
import 'shared_contact_reader_stub.dart'
    if (dart.library.io) 'shared_contact_reader_io.dart'
    as reader;

export 'shared_contact.dart';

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

  /// Title that came with the share. For a web page this is the page title
  /// (Chrome / Safari send it next to the link); for other shares it is the
  /// subject the sender attached. `null` when the sender gave none.
  final String? title;

  /// Identifier of the item in the device's media library, when the sender
  /// shared one: the MediaStore id on Android (e.g. `1000012345`), which can
  /// be used with `MediaStore` / `ContentUris` to reach the original.
  /// `null` for text, links and files that do not live in the media library.
  /// iOS never provides one: a Share Extension is not given the Photos asset.
  final String? mediaId;

  /// The file's original name. Set on the web, where [value] is an opaque `blob:` URL; on the other
  /// platforms the name is the last part of the [value] path.
  final String? name;

  /// Which share target received this item, when the app declares several
  /// (Android `activity-alias` with a `TARGET` meta-data entry, iOS
  /// `FSIShareTarget` in the extension's Info.plist). `null` for the default
  /// target and on platforms without targets.
  final String? target;

  /// True when this was OPENED with the app instead of shared to it: an Android app link, deep
  /// link or `tel:` link, "Open with" on a file, an iOS "Open in" file, or a file opened with the
  /// app on macOS. Use it to tell an app link from a shared URL. False for ordinary shares.
  final bool isViewAction;

  SharedFile({
    required this.value,
    this.thumbnail,
    this.duration,
    this.type = SharedMediaType.OTHER,
    this.mimeType,
    this.message,
    this.title,
    this.mediaId,
    this.target,
    this.name,
    this.isViewAction = false,
  });

  SharedFile.fromJson(Map<String, dynamic> json)
    : value = json['value'] ?? json['path'],
      thumbnail = json['thumbnail'],
      duration = (json['duration'] as num?)?.toInt(),
      type = _typeFromIndex(json['type']),
      mimeType = json['mimeType'],
      message = json['message'],
      title = json['title'],
      mediaId = json['mediaId']?.toString(),
      target = json['target'],
      name = json['name'],
      isViewAction = json['isViewAction'] == true;

  /// Maps the native type index to [SharedMediaType]. An unknown or missing
  /// index (e.g. a newer native side) becomes [SharedMediaType.OTHER] instead
  /// of throwing a [RangeError].
  static SharedMediaType _typeFromIndex(Object? index) {
    if (index is int && index >= 0 && index < SharedMediaType.values.length) {
      return SharedMediaType.values[index];
    }
    return SharedMediaType.OTHER;
  }

  /// Reads the contact(s) of a [SharedMediaType.CONTACT] share (a `.vcf` file).
  /// Returns an empty list for any other type, when the file cannot be read,
  /// and on the web, where the shared file is not on a file system.
  Future<List<SharedContact>> readContacts() async {
    if (type != SharedMediaType.CONTACT || value == null) return const [];
    final text = await reader.readVCardFile(value!);
    return text == null ? const [] : SharedContact.parseVCards(text);
  }

  /// The mime type, never null: [mimeType] when the platform gave one, else a
  /// best guess from [type] and the file name (`text/plain` for text,
  /// `text/uri-list` for a link, the extension's type for a file, and
  /// `application/octet-stream` when nothing is known). [mimeType] itself is
  /// unchanged and stays null when the platform did not report one.
  String get resolvedMimeType {
    final given = mimeType;
    if (given != null && given.isNotEmpty) return given;
    switch (type) {
      case SharedMediaType.TEXT:
      case SharedMediaType.WEB_SEARCH:
        return 'text/plain';
      case SharedMediaType.URL:
        return 'text/uri-list';
      case SharedMediaType.CONTACT:
        return 'text/vcard';
      default:
        final guess = FileKind.mimeTypeOf(name ?? value ?? '');
        if (guess != null) return guess;
        if (type == SharedMediaType.IMAGE) return 'image/*';
        if (type == SharedMediaType.VIDEO) return 'video/*';
        return 'application/octet-stream';
    }
  }

  /// True when [value] is the path of a file on this device (an image, video,
  /// file or contact card), false for text, links and web searches.
  bool get isFile =>
      type == SharedMediaType.IMAGE ||
      type == SharedMediaType.VIDEO ||
      type == SharedMediaType.FILE ||
      type == SharedMediaType.CONTACT;

  /// True for a contact card ([SharedMediaType.CONTACT]).
  bool get isContact => type == SharedMediaType.CONTACT;

  /// True for a PDF, judged by [mimeType] and falling back to the file
  /// extension. PDFs keep arriving as [SharedMediaType.FILE]; this is the check
  /// to use instead of a separate type.
  bool get isPdf =>
      _mime == 'application/pdf' ||
      (isFile && (value ?? name ?? '').toLowerCase().endsWith('.pdf'));

  /// True for a calendar event or invite (`.ics` / `.vcs`), judged by
  /// [mimeType] and falling back to the file extension.
  bool get isCalendar {
    const mimes = {
      'text/calendar',
      'text/x-vcalendar',
      'application/ics',
      'application/x-ics',
    };
    if (mimes.contains(_mime)) return true;
    final path = (value ?? name ?? '').toLowerCase();
    return isFile && (path.endsWith('.ics') || path.endsWith('.vcs'));
  }

  /// True for a `mailto:` link, which arrives as a [SharedMediaType.URL].
  bool get isMailto =>
      type == SharedMediaType.URL &&
      (value ?? '').trimLeft().toLowerCase().startsWith('mailto:');

  String? get _mime => mimeType?.toLowerCase().split(';').first.trim();

  Map<String, dynamic> toMap() {
    return {
      'value': value,
      'thumbnail': thumbnail,
      'duration': duration,
      'type': type.index,
      'mimeType': mimeType,
      'message': message,
      'title': title,
      'mediaId': mediaId,
      'target': target,
      'name': name,
      'isViewAction': isViewAction,
    };
  }

  @override
  String toString() {
    return "{ value:$value, thumbnail:$thumbnail, duration:$duration, type:$type, mimeType:$mimeType, message:$message, title:$title, mediaId:$mediaId, target:$target, name:$name, isViewAction:$isViewAction }";
  }
}

/// The order is part of the native contract (the index is sent as an int), so
/// new values are only ever appended.
enum SharedMediaType {
  TEXT,
  URL,
  IMAGE,
  VIDEO,
  FILE,
  WEB_SEARCH,
  OTHER,

  /// A contact card (vCard, `.vcf`). [SharedFile.value] is the file path; use
  /// [SharedFile.readContacts] to get the name, phones and emails.
  CONTACT,
}
