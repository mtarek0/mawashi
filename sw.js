/* MAWASHI — service worker
 *
 * غرضه حاجتين: إن الصفحة تفتح لو النت قطع، وإن كروم يعتبر الموقع تطبيق يتثبت.
 * بيانات Supabase لا تُخزَّن هنا أبدًا — كل طلب عليها يروح للشبكة على طول،
 * عشان الأرقام ما تبقاش قديمة من غير ما حد ياخد باله.
 */
const CACHE = 'mawashi-shell-v2';
const SHELL = [
  './',
  './index.html',
  './manifest.webmanifest',
  './icons/icon-192.png',
  './icons/icon-512.png',
  './icons/icon-192-maskable.png',
  './icons/icon-512-maskable.png',
  './icons/apple-touch-icon.png',
];
/* مكتبات الصفحة من CDN: تتخزن مرة واحدة عشان التطبيق يفتح أوفلاين */
const CDN = [
  'https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2/dist/umd/supabase.js',
  'https://cdn.jsdelivr.net/npm/xlsx@0.18.5/dist/xlsx.full.min.js',
];

self.addEventListener('install', (event) => {
  event.waitUntil(
    caches.open(CACHE)
      .then((cache) => Promise.all([
        cache.addAll(SHELL).catch(() => {}),
        cache.addAll(CDN.map((u) => new Request(u, { mode: 'cors' }))).catch(() => {}),
      ]))
      .then(() => self.skipWaiting())
  );
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys()
      .then((keys) => Promise.all(keys.filter((k) => k !== CACHE).map((k) => caches.delete(k))))
      .then(() => self.clients.claim())
  );
});

self.addEventListener('fetch', (event) => {
  const req = event.request;
  if (req.method !== 'GET') return;

  let url;
  try { url = new URL(req.url); } catch { return; }
  if (url.protocol !== 'http:' && url.protocol !== 'https:') return;

  const sameOrigin = url.origin === self.location.origin;
  const isCdn = CDN.some((u) => url.href.split('?')[0] === u);

  /* Supabase وأي خدمة تانية: شبكة على طول، ولا حاجة تتخزن */
  if (!sameOrigin && !isCdn) return;

  /* الصفحة نفسها: الشبكة الأول (التحديثات توصل فورًا)، والكاش لو النت قطع */
  if (req.mode === 'navigate') {
    event.respondWith(
      fetch(req)
        .then((res) => {
          const copy = res.clone();
          caches.open(CACHE).then((c) => c.put('./index.html', copy)).catch(() => {});
          return res;
        })
        .catch(() => caches.match('./index.html').then((hit) => hit || caches.match('./')))
    );
    return;
  }

  /* الأيقونات ومكتبات CDN والملفات الثابتة: الكاش الأول */
  event.respondWith(
    caches.match(req, { ignoreSearch: isCdn }).then((hit) => {
      if (hit) return hit;
      return fetch(req).then((res) => {
        if (res && (res.ok || res.type === 'opaque')) {
          const copy = res.clone();
          caches.open(CACHE).then((c) => c.put(req, copy)).catch(() => {});
        }
        return res;
      }).catch(() => hit);
    })
  );
});
