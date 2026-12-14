import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:flutter_sharing_intent/model/sharing_file.dart';
import 'package:flutter_web_plugins/flutter_web_plugins.dart';
import 'package:web/web.dart' as web;

import 'flutter_sharing_intent_platform_interface.dart';
import 'src/file_kind.dart';
import 'src/web_share.dart';

/// Web: content shared into an installed PWA through the
/// [Web Share Target API](https://developer.mozilla.org/docs/Web/Manifest/share_target).
///
/// * Text, links and a title arrive as `title`, `text` and `url` query parameters of the page URL
///   (a `GET` share target) and need only a `share_target` entry in `manifest.json`.
/// * Files arrive in a `POST`; a small service worker (`share-target-sw.js`, see the README) saves
///   them in the Cache API and redirects to `?fsi-share=<id>`, which this class reads.
///
/// A share is read once, then the parameters are removed from the address bar so a reload does not
/// deliver it again.
class FlutterSharingIntentWeb extends FlutterSharingIntentPlatform {
  /// Registered automatically by Flutter on the web.
  static void registerWith(Registrar registrar) {
    FlutterSharingIntentPlatform.instance = FlutterSharingIntentWeb();
  }

  /// Name of the Cache API cache the service worker writes to.
  static const cacheName = 'flutter-sharing-intent';

  final _controller = StreamController<List<SharedFile>>.broadcast();
  var _launchRead = false;

  @override
  Future<String?> getPlatformVersion() async =>
      'Web ${web.window.navigator.userAgent}';

  @override
  Future<List<SharedFile>> getInitialSharing() async {
    if (_launchRead) return const [];
    _launchRead = true;
    final uri = Uri.base;
    final files = await parseWebShare(
      uri.queryParameters,
      loadStored: _loadStored,
    );
    if (hasWebShareParameters(uri.queryParameters)) _clearShareParams(uri);
    return files;
  }

  @override
  void reset() {}

  @override
  Stream<List<SharedFile>> getMediaStream() => _controller.stream;

  @override
  Future<String> getDebugLogs() async => '';

  @override
  Future<void> clearDebugLogs() async {}

  @override
  Future<void> shareDebugLogs() async {}

  // Removes the share parameters (keeping any others) without adding a history entry.
  static void _clearShareParams(Uri uri) {
    final rest = Map<String, String>.of(uri.queryParameters)
      ..removeWhere((k, _) => webShareParameters.contains(k));
    final clean = uri.replace(queryParameters: rest.isEmpty ? null : rest);
    web.window.history.replaceState(
      null,
      '',
      clean.toString().replaceFirst(RegExp(r'\?$'), ''),
    );
  }

  // Files the service worker saved for [id]: the meta entry, then each file as a blob URL.
  static Future<StoredShare?> _loadStored(String id) async {
    try {
      final cache = await web.window.caches.open(cacheName).toDart;
      final base = Uri.parse(web.document.baseURI);
      Future<web.Response?> fetch(String path) async {
        final response = await cache
            .match(base.resolve('__fsi/$id/$path').toString().toJS)
            .toDart;
        return response;
      }

      final metaResponse = await fetch('meta');
      if (metaResponse == null) return null;
      final meta =
          jsonDecode((await metaResponse.text().toDart).toDart)
              as Map<String, dynamic>;
      final files = <SharedFile>[];
      final names = (meta['files'] as List?) ?? const [];
      for (var i = 0; i < names.length; i++) {
        final response = await fetch('$i');
        if (response == null) continue;
        final blob = await response.blob().toDart;
        final name = (names[i]['name'] as String?) ?? 'file$i';
        final mime = (names[i]['type'] as String?)?.isNotEmpty == true
            ? names[i]['type'] as String
            : FileKind.mimeTypeOf(name);
        files.add(
          SharedFile(
            value: web.URL.createObjectURL(blob),
            name: name,
            mimeType: mime,
            type: FileKind.typeOf(name, mimeType: mime),
          ),
        );
      }
      // The blob URLs keep their data; the cache entries are no longer needed.
      for (final key in ['meta', for (var i = 0; i < names.length; i++) '$i']) {
        await cache
            .delete(base.resolve('__fsi/$id/$key').toString().toJS)
            .toDart;
      }
      return StoredShare(
        title: meta['title'] as String?,
        text: meta['text'] as String?,
        url: meta['url'] as String?,
        files: files,
      );
    } catch (_) {
      return null;
    }
  }
}
