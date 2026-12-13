import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_sharing_intent/model/sharing_file.dart';

/// Shows what was shared: the image itself, a video thumbnail with its length,
/// a file's name, type and size, or the text / link.
class SharedFilePreview extends StatelessWidget {
  const SharedFilePreview({super.key, required this.file});

  final SharedFile file;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: const EdgeInsets.symmetric(vertical: 8),
      child: switch (file.type) {
        SharedMediaType.IMAGE => _imageBody(context),
        SharedMediaType.VIDEO => _videoBody(context),
        SharedMediaType.TEXT || SharedMediaType.URL => _textBody(context),
        _ => _fileBody(context),
      },
    );
  }

  Widget _imageBody(BuildContext context) {
    final path = file.value;
    if (path == null) return _fileBody(context);
    return _withCaption(
      context,
      Image.file(
        File(path),
        fit: BoxFit.cover,
        width: double.infinity,
        height: 220,
        // Large photos are decoded at a smaller size for the preview.
        cacheWidth: 800,
        errorBuilder: (_, __, ___) => _fileBody(context),
      ),
    );
  }

  Widget _videoBody(BuildContext context) {
    final thumb = file.thumbnail;
    final preview = Stack(
      alignment: Alignment.center,
      children: [
        if (thumb != null)
          Image.file(
            File(thumb),
            fit: BoxFit.cover,
            width: double.infinity,
            height: 220,
            errorBuilder: (_, __, ___) => _placeholder(Icons.videocam),
          )
        else
          _placeholder(Icons.videocam),
        const Icon(Icons.play_circle_fill, size: 56, color: Colors.white70),
        if (file.duration != null)
          Positioned(
            right: 8,
            bottom: 8,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: Text(
                  formatDuration(file.duration!),
                  style: const TextStyle(color: Colors.white),
                ),
              ),
            ),
          ),
      ],
    );
    return _withCaption(context, preview);
  }

  Widget _placeholder(IconData icon) => Container(
        height: 220,
        width: double.infinity,
        color: Colors.black12,
        child: Icon(icon, size: 64),
      );

  Widget _textBody(BuildContext context) {
    return ListTile(
      leading:
          Icon(file.type == SharedMediaType.URL ? Icons.link : Icons.notes),
      title: SelectableText(file.value ?? ''),
      subtitle: Text(file.type.name),
    );
  }

  Widget _fileBody(BuildContext context) {
    final path = file.value;
    return ListTile(
      leading: const Icon(Icons.insert_drive_file, size: 40),
      title: Text(path == null ? 'Unknown file' : fileNameOf(path)),
      subtitle: Text([
        file.mimeType ?? file.type.name,
        if (path != null && _sizeOf(path) != null) formatSize(_sizeOf(path)!),
      ].join(' · ')),
    );
  }

  Widget _withCaption(BuildContext context, Widget preview) {
    final path = file.value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        preview,
        if (path != null)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              [
                fileNameOf(path),
                if (_sizeOf(path) != null) formatSize(_sizeOf(path)!),
              ].join(' · '),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ],
    );
  }

  static int? _sizeOf(String path) {
    try {
      final f = File(path);
      return f.existsSync() ? f.lengthSync() : null;
    } catch (_) {
      return null;
    }
  }
}

String fileNameOf(String path) => path.split(RegExp(r'[/\\]')).last;

String formatDuration(int milliseconds) {
  final total = Duration(milliseconds: milliseconds);
  String two(int n) => n.toString().padLeft(2, '0');
  final h = total.inHours;
  final m = two(total.inMinutes.remainder(60));
  final s = two(total.inSeconds.remainder(60));
  return h > 0 ? '$h:$m:$s' : '${total.inMinutes}:$s';
}

String formatSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  const units = ['KB', 'MB', 'GB'];
  var value = bytes / 1024;
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return '${value.toStringAsFixed(value < 10 ? 1 : 0)} ${units[unit]}';
}
