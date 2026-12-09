// Web Notifications bridge (v0.9.8 item 1-1).
// Injected at documentStart in the page world. WebKit has no public Web Push
// or notification-permission API for embedders, so this is a *page* bridge:
// Notification.permission / requestPermission / new Notification are forwarded
// to the host, which applies per-site rules and posts a local notification
// only while Desire is running. PushManager is intentionally left untouched.
(function () {
  if (window.__desireNotifyInstalled) return;
  window.__desireNotifyInstalled = true;

  var state = 'default';
  var pending = [];
  var counter = 0;
  var objects = {};

  function send(payload) {
    try {
      window.webkit.messageHandlers.desireNotify.postMessage(payload);
    } catch (e) {}
  }

  function resolvePermission(next) {
    state = (next === 'granted' || next === 'denied') ? next : 'default';
    var waiters = pending;
    pending = [];
    for (var i = 0; i < waiters.length; i++) {
      try { waiters[i](state); } catch (e) {}
    }
  }
  window.__desireNotifyResolve = resolvePermission;

  // 宿主点击通知后回注：把事件交给页面保留的 Notification 对象。
  window.__desireNotifyClick = function (id) {
    var n = objects[id];
    if (!n) return;
    if (typeof n.onclick === 'function') {
      try { n.onclick({ target: n, currentTarget: n, type: 'click' }); } catch (e) {}
    }
  };

  function PickNotification(title, options) {
    options = options || {};
    this.title = String(title || '');
    this.body = String(options.body || '');
    this.tag = String(options.tag || '');
    this.icon = String(options.icon || '');
    this.onclick = null;
    this.onshow = null;
    this.onclose = null;
    this.onerror = null;
    this.__desireId = 'n' + (++counter) + '.' + Date.now();
    objects[this.__desireId] = this;
    send({
      type: 'show', id: this.__desireId, title: this.title,
      body: this.body, tag: this.tag, icon: this.icon,
      url: location.href
    });
  }
  PickNotification.prototype.close = function () {
    delete objects[this.__desireId];
    send({ type: 'close', id: this.__desireId });
    if (typeof this.onclose === 'function') {
      try { this.onclose(); } catch (e) {}
    }
  };
  Object.defineProperty(PickNotification, 'permission', {
    get: function () { return state; }
  });
  PickNotification.requestPermission = function (callback) {
    return new Promise(function (resolve) {
      function done(next) {
        if (typeof callback === 'function') {
          try { callback(next); } catch (e) {}
        }
        resolve(next);
      }
      if (state !== 'default') {
        done(state);
        return;
      }
      pending.push(done);
      send({ type: 'request', url: location.href });
    });
  };
  window.Notification = PickNotification;

  // Service-worker registration notifications invoked from the page context.
  // (True push from a background SW cannot be bridged by a page script.)
  try {
    if (window.ServiceWorkerRegistration &&
        window.ServiceWorkerRegistration.prototype &&
        !window.ServiceWorkerRegistration.prototype.__desireNotifyPatched) {
      window.ServiceWorkerRegistration.prototype.__desireNotifyPatched = true;
      window.ServiceWorkerRegistration.prototype.showNotification = function (title, options) {
        options = options || {};
        send({
          type: 'show', id: 'sw' + (++counter) + '.' + Date.now(),
          title: String(title || ''), body: String(options.body || ''),
          tag: String(options.tag || ''), icon: String(options.icon || ''),
          url: location.href
        });
        return Promise.resolve();
      };
    }
  } catch (e) {}

  send({ type: 'permission', url: location.href });
})();
