{{flutter_js}}
{{flutter_build_config}}

const loading = document.getElementById('loading');
const retry = setTimeout(() => {
  loading.querySelector('a[hidden]').hidden = false;
}, 15000);
window.addEventListener('flutter-first-frame', () => {
  clearTimeout(retry);
  loading.remove();
}, { once: true });

// Serve the current build directly, without a service worker cache.
_flutter.loader.load();
