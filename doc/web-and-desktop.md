# Web, macOS, Windows and Linux

[← Back to the README](../README.md)

Receiving shares outside Android and iOS.

## Web

An installed web app (PWA) can appear in the browser's share sheet through the
[Web Share Target API](https://developer.mozilla.org/docs/Web/Manifest/share_target). The shared
content arrives through the same `sharedFiles` stream.

**Text, links and a title only** — add this to `web/manifest.json` (no service worker needed). The
page is opened with `title`, `text` and `url` query parameters, which the plugin reads once and then
removes from the address bar:

```json
"share_target": {
  "action": "./",
  "method": "GET",
  "params": { "title": "title", "text": "text", "url": "url" }
}
```

**Files as well** — a share with files is a `POST`, which only a service worker can read. Copy
[`example/web/share-target-sw.js`](../example/web/share-target-sw.js) to your `web/` folder, register
it in `web/index.html` (`navigator.serviceWorker.register('share-target-sw.js')`, or
`importScripts` it from your own worker), and use this manifest entry instead:

```json
"share_target": {
  "action": "share-target",
  "method": "POST",
  "enctype": "multipart/form-data",
  "params": {
    "title": "title", "text": "text", "url": "url",
    "files": [{ "name": "files", "accept": ["*/*"] }]
  }
}
```

Files arrive with `value` = a `blob:` URL, `name`, `mimeType` and `type`. Browsers only offer a web
app as a share target once it is **installed**, and only over HTTPS (or `localhost`). Safari and Firefox
do not support the API.

## macOS

Files opened with the app ("Open With", dropped on the Dock icon, `open -a MyApp file.pdf`) arrive
through `sharedFiles` with their path. Declare the types in `macos/Runner/Info.plist`
(`CFBundleDocumentTypes`, as in the iOS snippet above, see
[`example/macos/Runner/Info.plist`](../example/macos/Runner/Info.plist)). Files are used in place (not
copied). Only file URLs are taken; your own deep links are left alone. There is no macOS Share
Extension.

## Windows and Linux

The system passes "Open with" files (and links on the command line) to the app as arguments. Hand them
to the plugin from `main`:

```dart
void main(List<String> args) {
  FlutterSharingIntent.instance.handleLaunchArguments(args);
  runApp(const MyApp());
}
```

Existing files become `IMAGE` / `VIDEO` / `CONTACT` / `FILE` items (type and `mimeType` from the
extension), `http(s)://` and `mailto:` arguments become `URL` items, flags and anything else are
ignored. Registering your app as the handler for a file type is done in your installer / `.desktop`
file. This is plain Dart (no native code); it has not been run on Windows or Linux hardware yet.
