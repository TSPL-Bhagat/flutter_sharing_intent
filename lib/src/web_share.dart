import 'package:flutter_sharing_intent/model/sharing_file.dart';

/// Files and fields a service worker saved for one share (see `share-target-sw.js`).
class StoredShare {
  StoredShare({this.title, this.text, this.url, this.files = const []});

  final String? title;
  final String? text;
  final String? url;
  final List<SharedFile> files;
}

/// Query parameters a Web Share Target adds to the page URL.
const webShareParameters = ['title', 'text', 'url', 'fsi-share'];

/// Whether [query] looks like a share (a `title` alone does not count: apps use it for other things).
bool hasWebShareParameters(Map<String, String> query) =>
    query.containsKey('fsi-share') ||
    query.containsKey('text') ||
    query.containsKey('url');

/// Builds the shared items from a page's query parameters. [loadStored] turns a service-worker
/// share id into its files. Pure Dart, so it can be tested without a browser.
Future<List<SharedFile>> parseWebShare(
  Map<String, String> query, {
  required Future<StoredShare?> Function(String id) loadStored,
}) async {
  if (!hasWebShareParameters(query)) return const [];
  final files = <SharedFile>[];
  var title = query['title'];
  var text = query['text'];
  var url = query['url'];

  final id = query['fsi-share'];
  if (id != null && RegExp(r'^[\w.-]+$').hasMatch(id)) {
    final stored = await loadStored(id);
    if (stored != null) {
      title ??= stored.title;
      text ??= stored.text;
      url ??= stored.url;
      files.addAll(stored.files);
    }
  }

  // Android Chrome and many apps put the link in `text` rather than `url`.
  if ((url == null || url.isEmpty) && text != null && _isWebUrl(text.trim())) {
    url = text.trim();
    text = null;
  }
  final cleanTitle = (title == null || title.trim().isEmpty)
      ? null
      : title.trim();
  final items = <SharedFile>[
    if (url != null && url.isNotEmpty)
      SharedFile(value: url, type: SharedMediaType.URL, title: cleanTitle),
    if (text != null && text.isNotEmpty && text != url)
      SharedFile(value: text, type: SharedMediaType.TEXT, title: cleanTitle),
    for (final f in files)
      SharedFile(
        value: f.value,
        type: f.type,
        mimeType: f.mimeType,
        name: f.name,
        title: cleanTitle,
      ),
  ];
  return items;
}

bool _isWebUrl(String s) {
  final uri = Uri.tryParse(s);
  return uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.host.isNotEmpty;
}
