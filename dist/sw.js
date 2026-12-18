/* SMARTAI service worker.
 *
 * OWNER 18 Dec 2026: residents should be able to put the society app on their home screen and still
 * see their flat when the lift lobby has no signal. Two jobs only, kept deliberately small:
 *
 *   1. install: cache the shell and the icons, so the app opens instantly and works offline for reads
 *      the app already made.
 *   2. fetch: network first for anything live (bills, OTPs, alarms must never be stale), and the cache
 *      only as a fallback when the network is gone.
 *
 * No API response is ever cached: a stale bill or a stale gate OTP is worse than no answer.
 */
const CACHE = 'smartai-shell-v1';
const SHELL = [
  '/',
  '/manifest.webmanifest',
  '/icon-192.png',
  '/icon-512.png',
  '/apple-touch-icon.png',
  '/favicon32.png',
];

self.addEventListener('install', (event) => {
  event.waitUntil(
    caches
      .open(CACHE)
      .then((cache) => cache.addAll(SHELL).catch(() => undefined))
      .then(() => self.skipWaiting())
  );
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches
      .keys()
      .then((keys) => Promise.all(keys.filter((key) => key !== CACHE).map((key) => caches.delete(key))))
      .then(() => self.clients.claim())
  );
});

self.addEventListener('fetch', (event) => {
  const request = event.request;
  if (request.method !== 'GET') return;

  const url = new URL(request.url);
  if (url.origin !== self.location.origin) return;
  // Never serve a cached API answer: money, OTPs and alarms have to be live.
  if (url.pathname.startsWith('/api/')) return;

  event.respondWith(
    fetch(request)
      .then((response) => {
        if (response && response.ok && (request.destination === 'image' || request.destination === 'script' || request.destination === 'style' || request.mode === 'navigate')) {
          const copy = response.clone();
          caches.open(CACHE).then((cache) => cache.put(request, copy)).catch(() => undefined);
        }
        return response;
      })
      .catch(() => caches.match(request).then((hit) => hit || caches.match('/')))
  );
});
