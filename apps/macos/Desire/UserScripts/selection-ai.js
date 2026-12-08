// selection-ai.js
// Injected as: WKUserScript @ atDocumentEnd, forMainFrameOnly: true
//
// Watches text selections and reports them to Swift so the AI selection bar
// can appear next to the highlighted text. Posts {text:''} when the
// selection collapses (click-away) so the bar dismisses itself.
(function() {
    var debounce = null;
    document.addEventListener('selectionchange', function() {
        if (debounce) clearTimeout(debounce);
        debounce = setTimeout(function() {
            var sel = window.getSelection();
            var text = sel ? (sel.toString() || '').trim() : '';
            if (!sel || !sel.rangeCount || text.length < 2) {
                window.webkit.messageHandlers.selectionAI.postMessage({ text: '' });
                return;
            }
            var rect = sel.getRangeAt(0).getBoundingClientRect();
            if (!rect || (rect.width < 2 && rect.height < 2)) { return; }
            var payload = {
                text: text.substring(0, 4000),
                x: rect.left,
                y: rect.top,
                h: rect.height
            };
            // 就地改写（v0.9.4 件 3-1）：选区落在可编辑元素里时附带锚点，
            // 由 selection-edit.js 采集；不可编辑则不出现改写入口。
            try {
                if (typeof window.__desireSelectionEditAnchor === 'function') {
                    var edit = window.__desireSelectionEditAnchor();
                    if (edit) { payload.edit = edit; }
                }
            } catch (error) {}
            window.webkit.messageHandlers.selectionAI.postMessage(payload);
        }, 250);
    });
})();
