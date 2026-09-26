/// Where the translation catalogue and downloads come from.
///
/// Overridable so the app can be pointed at a proxy:
///
/// ```
/// flutter build web --dart-define=SOLA_API_BASE=
/// ```
///
/// An empty value makes both URLs relative, which is what a browser needs when
/// the API is served from the same origin as the app. The worker sends no
/// `Access-Control-Allow-Origin`, so a cross-origin fetch from a page is
/// discarded by the browser even though the request itself succeeds — until
/// that is fixed at the worker, same-origin is the only way web builds can
/// reach it.
const apiBase = String.fromEnvironment(
  'SOLA_API_BASE',
  defaultValue: 'https://translations.sola-9ee.workers.dev',
);
