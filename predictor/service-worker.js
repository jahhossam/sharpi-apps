// Predictor - service-worker.js
const cacheName = 'SHARPI predictor pro-v2';
const cachePrefix = 'SHARPI predictor pro-';
const assets = [
  '.', // The index.html file
  'manifest.json',
  'p-icon1.png',
  'p-icon2.png'
];

// Install Event - Cache the core assets
self.addEventListener('install', event => {
  event.waitUntil(
    caches.open(cacheName)
      .then(cache => {
        console.log('[Service Worker] Caching all: app shell and content');
        return cache.addAll(assets);
      })
      .then(() => {
        console.log('[Service Worker] Cache is ready.');
        // Skip the waiting phase to immediately activate the new service worker
        return self.skipWaiting();
      })
  );
});

// Activate Event - Clean up old caches
self.addEventListener('activate', event => {
  event.waitUntil(
    caches.keys()
      .then(cacheNames => {
        return Promise.all(
          cacheNames.map(cache => {
            if (cache.startsWith(cachePrefix) && cache !== cacheName) {
              console.log('[Service Worker] Removing old cache:', cache);
              return caches.delete(cache);
            }
          })
        );
      })
      .then(() => {
        console.log('[Service Worker] Claiming clients for', cacheName);
        return self.clients.claim();
      })
  );
});

// Fetch Event - network-first for app navigations so installed PWAs
// cannot remain stuck on an old index.html after a deployment.
self.addEventListener('fetch', event => {
  if (event.request.mode === 'navigate') {
    event.respondWith(
      fetch(event.request)
        .then(networkResponse => {
          if (networkResponse && networkResponse.ok) {
            const responseCopy = networkResponse.clone();
            caches.open(cacheName).then(cache => cache.put('.', responseCopy));
          }
          return networkResponse;
        })
        .catch(() => caches.match(event.request).then(cachedResponse =>
          cachedResponse || caches.match('./') || new Response(
            'You are offline. Please check your internet connection.',
            { status: 503, statusText: 'Service Unavailable' }
          )
        ))
    );
    return;
  }

  // Cache-first for static assets; fetch uncached assets normally.
  event.respondWith(
    caches.match(event.request).then(cachedResponse => {
      if (cachedResponse) return cachedResponse;
      return fetch(event.request).catch(() => new Response(
        'You are offline. Please check your internet connection.',
        { status: 503, statusText: 'Service Unavailable' }
      ));
    })
  );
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
