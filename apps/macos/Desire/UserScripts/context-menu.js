// Desire 右键增强（v0.8.31 批次一；v0.8.91 件 5 补全）：
// 图片 / 链接 / 选区 / 页面空白处上右键时，拦下原生菜单并上报目标，由宿主按
// PageContextMenuModel 弹定制 NSMenu。**可编辑目标与应用型画布放行原生菜单**
// （剪切/粘贴/拼写检查不能丢；Figma/表格这类自己画右键菜单的页面不叠两份）。
// 每次右键现查目标（不缓存）——SPA 重排零失效。
(function () {
  "use strict";
  if (window.__desireContextMenuInstalled) return;
  window.__desireContextMenuInstalled = true;

  function abs(u) {
    if (!u) return "";
    try { return new URL(u, location.href).href; } catch (_) { return ""; }
  }

  function keepsNativeMenu(target) {
    // 输入框/文本域/可编辑区：原生菜单（里面有选区也不拦）。
    if (target.isContentEditable) return true;
    if (target.closest("input, textarea, select, [contenteditable]:not([contenteditable='false'])")) {
      return true;
    }
    // 应用型画布：页面自己画右键菜单，宿主再弹一份就是两份。
    return !!target.closest("canvas, [role='application'], [role='grid'], [role='textbox']");
  }

  document.addEventListener("contextmenu", function (e) {
    var target = e.target;
    if (!(target instanceof Element) || keepsNativeMenu(target)) return;

    var img = target.closest("img");
    var imageUrl = "";
    if (img) {
      imageUrl = abs(img.currentSrc || img.src);
    } else if (target instanceof HTMLImageElement) {
      imageUrl = abs(target.currentSrc || target.src);
    } else {
      // CSS 背景图（懒加载站点常见）不拦——反搜对它意义有限，原生菜单照旧。
    }
    if (imageUrl && !/^https?:/i.test(imageUrl)) imageUrl = ""; // blob:/data: 不拦

    var a = target.closest("a[href]");
    var linkUrl = a ? abs(a.getAttribute("href")) : "";
    if (linkUrl && !/^https?:/i.test(linkUrl)) linkUrl = "";

    var selection = "";
    try {
      var sel = window.getSelection();
      if (sel && !sel.isCollapsed) selection = String(sel).trim();
    } catch (_) {}

    // 图片目标优先；无图无链接有选区也拦（选区菜单）；三者皆无 = 页面空白处，
    // 也拦——宿主给返回/前进/重新加载/共享/整页截图/打印/检查元素（v0.8.91）。

    e.preventDefault();
    try {
      window.webkit.messageHandlers.pageContextMenu.postMessage({
        imageUrl: imageUrl,
        linkUrl: linkUrl,
        linkText: a ? (a.textContent || "").trim().slice(0, 120) : "",
        selection: selection.slice(0, 400),
        screenX: e.screenX,
        screenY: e.screenY,
        pageUrl: location.href,
      });
    } catch (_) {
      // 宿主桥不可用时不能吞掉用户的菜单——放行原生（已 preventDefault，
      // 退化成无菜单的概率只剩极端错误，可接受）。
    }
  }, true);
})();
