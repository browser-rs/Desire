// Desire — Global Privacy Control signal (v0.8.95 item 6).
// Injected only when the user turned on "Global Privacy Control" (see
// UserScriptLoader.builtinScripts). Defines the spec'd JS property on every
// frame; the request header has no public WKWebView API, so the property is
// the whole signal.
(() => {
  try {
    Object.defineProperty(Navigator.prototype, "globalPrivacyControl", {
      get() { return true; },
      configurable: true,
      enumerable: true
    });
  } catch (e) {}
})();
