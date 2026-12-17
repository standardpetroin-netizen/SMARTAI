// The web app is served by the colony server, which must never hand a stale shell to a resident.
// Any service worker that survives here would keep serving an old bundle, so this one unregisters
// itself and clears its caches the moment it runs.
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (event) => {
  event.waitUntil((async () => {
    const keys = await caches.keys();
    await Promise.all(keys.map((k) => caches.delete(k)));
    await self.registration.unregister();
    const clients = await self.clients.matchAll({ type: 'window' });
    clients.forEach((client) => client.navigate(client.url));
  })());
});
