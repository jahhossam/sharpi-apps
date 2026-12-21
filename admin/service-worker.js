// SHARPI Admin offline app-shell cache. Never cache Supabase/API responses.
const CACHE_NAME = 'sharpi-admin-v7';
const APP_SHELL = ['./index.html', './manifest.json', './icon.svg'];

self.addEventListener('install', event => {
  event.waitUntil(
    caches.open(CACHE_NAME)
      .then(cache => cache.addAll(APP_SHELL))
      .then(() => self.skipWaiting())
  );
});

self.addEventListener('activate', event => {
  event.waitUntil(
    caches.keys()
      .then(keys => Promise.all(keys.filter(key => key.startsWith('sharpi-admin') && key !== CACHE_NAME).map(key => caches.delete(key))))
      .then(() => self.clients.claim())
  );
});

self.addEventListener('fetch', event => {
  const request = event.request;
  if (request.method !== 'GET') return;

  const url = new URL(request.url);
  const isAppNavigation = request.mode === 'navigate' && url.origin === self.location.origin;

  if (isAppNavigation) {
    event.respondWith(
      fetch(request).then(response => {
        if (response && response.ok) {
          const copy = response.clone();
          caches.open(CACHE_NAME).then(cache => cache.put('./index.html', copy));
        }
        return response;
      }).catch(async () => {
        const cached = await caches.match('./index.html');
        return cached || new Response('SHARPI Admin is offline. Reconnect to load the app.', {status: 503, headers: {'Content-Type': 'text/plain; charset=utf-8'}});
      })
    );
    return;
  }

  // Only serve explicitly precached same-origin app assets from cache.
  if (url.origin === self.location.origin) {
    event.respondWith(caches.match(request).then(cached => cached || fetch(request)));
  }
});

self.addEventListener('push', event => {
  let payload = {};
  try { payload = event.data ? event.data.json() : {}; } catch (_) {}
  const title = payload.title || 'SHARPI notification';
  const options = {
    body: payload.body || 'You have a new SHARPI update.',
    icon: payload.icon || './icon.svg',
    badge: payload.badge || './icon.svg',
    tag: payload.tag || 'sharpi-update',
    data: { url: payload.url || './' },
    requireInteraction: true,
    silent: false,
    vibrate: Array.isArray(payload.vibrate) ? payload.vibrate : [250, 100, 250]
  };
  event.waitUntil(self.registration.showNotification(title, options));
});
self.addEventListener('notificationclick', event => {
  event.notification.close();
  const target = event.notification.data && event.notification.data.url ? event.notification.data.url : './';
  event.waitUntil((async () => {
    const windows = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    for (const client of windows) {
      if ('focus' in client) { await client.focus(); if ('navigate' in client) await client.navigate(target); return; }
    }
    if (self.clients.openWindow) await self.clients.openWindow(target);
  })());
});
