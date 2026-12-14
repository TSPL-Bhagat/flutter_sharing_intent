import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_sharing_intent/model/sharing_file.dart';

/// Shows what was shared: the image itself, a video thumbnail with its length,
/// a file's name, type and size, the text / link (with its page title), or a
/// contact card. Below it, the title / share target / media id when present.
class SharedFilePreview extends StatelessWidget {
  const SharedFilePreview({super.key, required this.file});

  final SharedFile file;

  @override
  Widget build(BuildContext context) {
    final details = [
      if (file.isViewAction) 'opened with the app',
      if (file.target != null) 'target: ${file.target}',
      if (file.mediaId != null) 'media id: ${file.mediaId}',
    ];
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Always show what kind of content this is, and its mime type.
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                Chip(
                  key: const Key('type-chip'),
                  avatar: const Icon(Icons.category, size: 16),
                  label: Text('type: ${file.type.name}'),
                  visualDensity: VisualDensity.compact,
                ),
                Chip(
                  key: const Key('mime-chip'),
                  avatar: const Icon(Icons.description, size: 16),
                  label: Text('mime: ${file.resolvedMimeType}'),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          ),
          switch (file.type) {
            SharedMediaType.IMAGE => _imageBody(context),
            SharedMediaType.VIDEO => _videoBody(context),
            SharedMediaType.TEXT || SharedMediaType.URL => _textBody(context),
            SharedMediaType.CONTACT => _ContactBody(file: file),
            _ => _fileBody(context),
          },
          if (details.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Text(details.join(' · '),
                  style: Theme.of(context).textTheme.bodySmall),
            ),
        ],
      ),
    );
  }

  Widget _imageBody(BuildContext context) {
    final path = file.value;
    if (path == null) return _fileBody(context);
    return _withCaption(
      context,
      // On the web the value is a blob: URL, not a file path.
      (kIsWeb
          ? Image.network(
              path,
              fit: BoxFit.cover,
              width: double.infinity,
              height: 220,
              errorBuilder: (_, __, ___) => _fileBody(context),
            )
          : Image.file(
              File(path),
              fit: BoxFit.cover,
              width: double.infinity,
              height: 220,
              // Large photos are decoded at a smaller size for the preview.
              cacheWidth: 800,
              errorBuilder: (_, __, ___) => _fileBody(context),
            )),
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
      // The page title that came with a shared link, else just the kind.
      subtitle: Text(file.title ?? file.type.name),
    );
  }

  Widget _fileBody(BuildContext context) {
    final path = file.value;
    return ListTile(
      leading: const Icon(Icons.insert_drive_file, size: 40),
      title:
          Text(path == null ? 'Unknown file' : (file.name ?? fileNameOf(path))),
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
                file.name ?? fileNameOf(path),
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

/// A shared contact card: name, organisation, phones and emails from the vCard.
class _ContactBody extends StatefulWidget {
  const _ContactBody({required this.file});

  final SharedFile file;

  @override
  State<_ContactBody> createState() => _ContactBodyState();
}

class _ContactBodyState extends State<_ContactBody> {
  // Read once: a future created inside build() would restart on every rebuild.
  late final Future<List<SharedContact>> _contacts = widget.file.readContacts();

  @override
  Widget build(BuildContext context) {
    final file = widget.file;
    return FutureBuilder<List<SharedContact>>(
      future: _contacts,
      builder: (context, snapshot) {
        final contacts = snapshot.data ?? const <SharedContact>[];
        if (contacts.isEmpty) {
          return ListTile(
            leading: const Icon(Icons.contact_page, size: 40),
            title: Text(file.name ??
                (file.value == null ? 'Contact' : fileNameOf(file.value!))),
            subtitle: Text(file.mimeType ?? 'contact'),
          );
        }
        return Column(
          children: [
            for (final c in contacts)
              ListTile(
                leading: const Icon(Icons.person, size: 40),
                title: Text(c.displayName ?? 'Unnamed contact'),
                subtitle: Text([
                  if (c.organization != null) c.organization!,
                  ...c.phones.map((e) => e.toString()),
                  ...c.emails.map((e) => e.toString()),
                ].join('\n')),
                isThreeLine: c.phones.length + c.emails.length > 0,
              ),
          ],
        );
      },
    );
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
