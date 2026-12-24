// Bump CACHE_NAME for every frontend release. API responses are NEVER cached.
const CACHE_NAME = 'capital-tracker-static-v41-cards-and-charts';
const STATIC = [
  '/',
  '/index.html',
  '/css/app.css',
  '/js/boot.js',
  '/js/app.js',
  '/js/mobile-menu.js',
  '/js/auth.js',
  '/js/router.js',
  '/js/data-actions.js',
  '/js/monthly-actions.js',
  '/js/amount-input.js',
  '/js/guide.js',
  '/js/guide-actions.js',
  '/js/account-actions.js',
  '/js/state.js',
  '/js/messages.js',
  '/js/format.js',
  '/js/api.js',
  '/js/ui.js',
  '/js/dashboard.js',
  '/js/fx-rates.js',
  '/js/chart.js',
  '/js/dashboard-charts.js',
  '/js/accounts.js',
  '/js/monthly.js',
  '/js/incomes.js',
  '/js/entry-editor.js',
  '/js/expenses.js',
  '/js/recurring-expenses.js',
  '/js/recurring-expense-groups.js',
  '/js/entry-groups.js',
  '/js/expense-groups.js',
  '/js/income-math.js',
  '/js/settings.js',
  '/js/backups.js',
  '/js/updates.js',
  '/js/dialogs.js',
  '/js/numbers.js',
  '/js/i18n/en.js',
  '/icons/favicon.svg',
  '/icons/icon-192.png',
  '/icons/icon-512.png',
  '/manifest.webmanifest',
];
self.addEventListener('install', (event) =>
  event.waitUntil(
    caches
      .open(CACHE_NAME)
      .then((c) => c.addAll(STATIC))
      .then(() => self.skipWaiting()),
  ),
);
self.addEventListener('activate', (event) =>
  event.waitUntil(
    caches
      .keys()
      .then((keys) =>
        Promise.all(
          keys
            .filter((k) => k.startsWith('capital-tracker-') && k !== CACHE_NAME)
            .map((k) => caches.delete(k)),
        ),
      )
      .then(() => self.clients.claim()),
  ),
);
self.addEventListener('fetch', (event) => {
  const request = event.request;
  const u = new URL(request.url);
  if (
    request.method !== 'GET' ||
    u.origin !== self.location.origin ||
    u.pathname.startsWith('/api/')
  )
    return;
  // Network first prevents a stale UI when the executable changes without a service worker update.
  event.respondWith(
    fetch(request).catch(
      async () =>
        (await (await caches.open(CACHE_NAME)).match(request)) ||
        Response.error(),
    ),
  );
});
