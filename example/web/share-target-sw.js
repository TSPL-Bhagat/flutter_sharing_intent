// Web Share Target service worker for flutter_sharing_intent.
//
// A share that contains FILES reaches a web app as a POST, which only a service worker can read.
// This worker saves the shared fields and files in the Cache API (cache "flutter-sharing-intent"),
// then redirects to "<app>/?fsi-share=<id>". The plugin reads that cache on start-up, hands the
// content to Dart through FlutterSharingIntent.instance.sharedFiles and clears it.
//
// Use it as your service worker, or add `importScripts('share-target-sw.js');` to the one you have.
// The manifest's share_target "action" must be "share-target" (see manifest.json).

const FSI_CACHE = 'flutter-sharing-intent';

self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (event) => event.waitUntil(self.clients.claim()));

self.addEventListener('fetch', (event) => {
  const url = new URL(event.request.url);
  const scope = self.registration.scope;
  if (event.request.method !== 'POST' || url.href !== new URL('share-target', scope).href) return;

  event.respondWith((async () => {
    try {
      const form = await event.request.formData();
      const id = Date.now() + '-' + Math.random().toString(36).slice(2, 10);
      const cache = await caches.open(FSI_CACHE);
      const files = form.getAll('files').filter((f) => typeof f !== 'string');
      const text = (key) => {
        const value = form.get(key);
        return typeof value === 'string' ? value : null;
      };
      const meta = {
        title: text('title'),
        text: text('text'),
        url: text('url'),
        files: files.map((f) => ({ name: f.name, type: f.type })),
      };
      const key = (name) => new URL('__fsi/' + id + '/' + name, scope).href;
      await cache.put(key('meta'), new Response(JSON.stringify(meta), {
        headers: { 'content-type': 'application/json' },
      }));
      await Promise.all(files.map((f, i) => cache.put(key(String(i)), new Response(f, {
        headers: { 'content-type': f.type || 'application/octet-stream' },
      }))));
      return Response.redirect(new URL('?fsi-share=' + id, scope).href, 303);
    } catch (e) {
      return Response.redirect(scope, 303);
    }
  })());
});
