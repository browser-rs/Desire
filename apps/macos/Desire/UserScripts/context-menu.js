// Desire 右键增强（v0.8.31 批次一；v0.8.91 件 5 补全）：
// 图片 / 链接 / 选区 / 页面空白处上右键时，拦下原生菜单并上报目标，由宿主按
// PageContextMenuModel 弹定制 NSMenu。**可编辑目标与应用型画布放行原生菜单**
// （剪切/粘贴/拼写检查不能丢；Figma/表格这类自己画右键菜单的页面不叠两份）。
// 每次右键现查目标（不缓存）——SPA 重排零失效。
//
// 页面自己处理过的右键不接管：决定放在**整条派发路径的末尾**——页面的处理器
// 先跑，它调了 preventDefault / stopPropagation 就是"页面自己管菜单"（自定义右键
// 菜单、禁右键站、编辑器），宿主不再叠一份。此前在 document 的捕获阶段就
// preventDefault + 上报，排在页面处理器前面：Agent 的 rightClick 走真实事件链
// （isTrusted），190 套件的 fixture 明明自己 preventDefault 了，宿主菜单照样弹出
// ——菜单是模态跟踪，主队列停摆，桥失联 7 分钟直到进程被杀（v0.8.91 实测）。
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

  // 末尾监听：派发途中新增的监听在同一目标的同一阶段不触发、下一阶段才触发——
  // 捕获阶段（window）挂一个冒泡监听，它就排在页面所有冒泡监听之后（含 window 上
  // 晚于本脚本注册的）。页面 stopPropagation 了，它自然不会被调用。
  var tail = null;
  function arm(e) {
    if (!(e.target instanceof Element) || keepsNativeMenu(e.target)) return;
    if (tail) window.removeEventListener("contextmenu", tail);
    tail = decide;
    window.addEventListener("contextmenu", tail);
  }

  function decide(e) {
    window.removeEventListener("contextmenu", decide);
    tail = null;
    if (e.defaultPrevented) return; // 页面已处理

    var target = e.target;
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

    // 脚本合成的事件（isTrusted=false）只上报、不拦：WebKit 本就不为它弹原生
    // 菜单，宿主也只拿它做干跑记录，不弹菜单。
    if (e.isTrusted) e.preventDefault();
    try {
      window.webkit.messageHandlers.pageContextMenu.postMessage({
        imageUrl: imageUrl,
        linkUrl: linkUrl,
        linkText: a ? (a.textContent || "").trim().slice(0, 120) : "",
        selection: selection.slice(0, 400),
        screenX: e.screenX,
        screenY: e.screenY,
        pageUrl: location.href,
        trusted: e.isTrusted,
      });
    } catch (_) {
      // 宿主桥不可用时不能吞掉用户的菜单——放行原生（已 preventDefault，
      // 退化成无菜单的概率只剩极端错误，可接受）。
    }
  }

  window.addEventListener("contextmenu", arm, true);
})();
