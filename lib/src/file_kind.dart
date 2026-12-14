import 'package:flutter_sharing_intent/model/sharing_file.dart';

/// Guesses what a file is from its name or mime type, for platforms where the native side does
/// not classify it (web, Windows, Linux).
class FileKind {
  const FileKind._();

  static const _imageExt = {
    'png',
    'jpg',
    'jpeg',
    'gif',
    'webp',
    'bmp',
    'heic',
    'heif',
    'tif',
    'tiff',
    'svg',
  };
  static const _videoExt = {'mp4', 'mov', 'm4v', 'mkv', 'avi', 'webm', '3gp'};

  static const _mimeByExt = {
    'png': 'image/png',
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'gif': 'image/gif',
    'webp': 'image/webp',
    'bmp': 'image/bmp',
    'heic': 'image/heic',
    'heif': 'image/heif',
    'tif': 'image/tiff',
    'tiff': 'image/tiff',
    'svg': 'image/svg+xml',
    'mp4': 'video/mp4',
    'mov': 'video/quicktime',
    'm4v': 'video/x-m4v',
    'mkv': 'video/x-matroska',
    'avi': 'video/x-msvideo',
    'webm': 'video/webm',
    '3gp': 'video/3gpp',
    'pdf': 'application/pdf',
    'txt': 'text/plain',
    'csv': 'text/csv',
    'html': 'text/html',
    'json': 'application/json',
    'zip': 'application/zip',
    'ics': 'text/calendar',
    'vcf': 'text/vcard',
    'doc': 'application/msword',
    'docx':
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'xls': 'application/vnd.ms-excel',
    'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'mp3': 'audio/mpeg',
    'wav': 'audio/wav',
    'm4a': 'audio/mp4',
  };

  static String _extension(String name) {
    final dot = name.lastIndexOf('.');
    return dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  }

  /// The mime type for a file name, or null when unknown.
  static String? mimeTypeOf(String name) => _mimeByExt[_extension(name)];

  /// The [SharedMediaType] for a file, preferring the [mimeType] when there is one.
  static SharedMediaType typeOf(String name, {String? mimeType}) {
    final mime = mimeType?.toLowerCase();
    final ext = _extension(name);
    if (mime != null && mime.isNotEmpty) {
      if (mime.startsWith('image/')) return SharedMediaType.IMAGE;
      if (mime.startsWith('video/')) return SharedMediaType.VIDEO;
      if (mime == 'text/vcard' ||
          mime == 'text/x-vcard' ||
          mime == 'text/directory') {
        return SharedMediaType.CONTACT;
      }
    }
    if (_imageExt.contains(ext)) return SharedMediaType.IMAGE;
    if (_videoExt.contains(ext)) return SharedMediaType.VIDEO;
    if (ext == 'vcf') return SharedMediaType.CONTACT;
    return SharedMediaType.FILE;
  }
}
