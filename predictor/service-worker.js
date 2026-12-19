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
