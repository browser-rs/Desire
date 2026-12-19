#!/usr/bin/env python3
"""DPP selector health evidence E2E (v0.9.41 F-12).

Local fixture page + installed draft adapter: explicit preview records
sanitized selector snapshots (counts/states), ignores mismatched/uninstalled
drafts, never stores page text/input values/URL query/rect, clear requires
confirm, corrupt file warns without blocking preview, replace/restore/delete
clear evidence, snapshot PNG. Hermetic only.
"""
import http.server
import json
import pathlib
import subprocess
import sys
import threading
import time
import urllib.parse
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / 'tests'))
from e2e_guard import (guard_single_dev_instance, instance_data_dir,
                       dev_bundle, wait_bridge)

BASE = 'http://127.0.0.1:8799'
OPENER = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []

PAGE = """<!doctype html><html><head><title>Selector Health Fixture</title></head>
<body>
<div id="sentinel-text">PAGE-TEXT-SENTINEL-XYZ</div>
<input id="secret-input" value="INPUT-VALUE-SENTINEL-XYZ">
<div class="job-card"><h2 class="job-title">Alpha</h2></div>
<div class="dup">d1</div><div class="dup">d2</div>
<div class="hidden-card" style="display:none">hidden</div>
</body></html>"""


def ok(label, cond, detail=''):
    checks.append(bool(cond))
    print(('✓ ' if cond else '✗ ') + label
          + ('' if cond else f' — {str(detail)[:400]}'), flush=True)


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={'Content-Type': 'application/json'} if data else {})
    with OPENER.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


class Fixture(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        body = PAGE.encode()
        self.send_response(200)
        self.send_header('Content-Type', 'text/html; charset=utf-8')
        self.send_header('Cache-Control', 'no-store')
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


def open_page(origin):
    url = origin + '/compose?token=URL-QUERY-SECRET-XYZ#frag'
    call('POST', '/new-tab', {'url': url})
    deadline = time.time() + 15
    while time.time() < deadline:
        tabs = call('GET', '/state').get('tabs') or []
        for i, tab in enumerate(tabs):
            if tab.get('title') == 'Selector Health Fixture':
                call('POST', '/switch-tab', {'index': i})
                ready = call('POST', '/execute', {
                    'index': i,
                    'js': "document.readyState === 'complete'"}).get('result')
                if ready:
                    return True
        time.sleep(.2)
    return False


def protocol(extra=True):
    fields = {
        'title': '.job-title',
        'dup': '.dup',
        'hidden': '.hidden-card',
        'missing': '.does-not-exist',
    }
    if extra:
        fields['bad'] = '##bad'
    return {
        'protocolVersion': 'desire/1', 'profile': 'ops',
        'views': {'list': {'item': '.job-card', 'fields': fields}},
    }


def install_draft(name, proto):
    return call('POST', '/dpp/adapters/draft', {
        'name': name, 'hosts': ['127.0.0.1'], 'pathPrefixes': ['/compose'],
        'protocolBody': proto, 'enabled': True})


def preview(name, proto):
    return call('POST', '/dpp/studio/preview', {
        'protocol': proto, 'name': name, 'hosts': ['127.0.0.1'],
        'pathPrefixes': ['/compose']})


def health(name=None, limit=None):
    q = {}
    if name is not None:
        q['name'] = urllib.parse.quote(name)
    if limit is not None:
        q['limit'] = str(limit)
    query = ('?' + '&'.join(f'{k}={v}' for k, v in q.items())) if q else ''
    return call('GET', '/dpp/adapters/selector-health' + query)


def main():
    if not guard_single_dev_instance():
        return 3
    startup = call('GET', '/state').get('startup') or {}
    data_dir = instance_data_dir()
    if startup.get('prefs') != 'isolated' or not data_dir:
        print('EnvSkip: requires hermetic instance')
        return 3
    server = http.server.ThreadingHTTPServer(('127.0.0.1', 0), Fixture)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    origin = f'http://127.0.0.1:{server.server_port}'
    name = f'e2e-selector-health-{int(time.time())}'
    installed = False
    try:
        installed_draft = install_draft(name, protocol(extra=True))
        installed = installed_draft.get('ok') is True
        ok('draft adapter installed enabled', installed, installed_draft)
        ok('fixture page loaded and selected', open_page(origin))

        # Mismatched draft protocol (same name, different fingerprint) is not recorded.
        mismatched = preview(name, protocol(extra=False))
        h_mismatch = health(name)
        ok('mismatched draft preview succeeds but is not recorded',
           mismatched.get('ok') is True and h_mismatch.get('ok') is True
           and h_mismatch.get('entries') == [], (mismatched, h_mismatch))

        first = preview(name, protocol(extra=True))
        rows = {t.get('path'): t for t in (first.get('targets') or [])}
        ok('installed exact preview returns all five states',
           first.get('ok') is True
           and rows.get('views.list.item', {}).get('state') == 'visible'
           and rows.get('views.list.fields.dup', {}).get('state') == 'ambiguous'
           and rows.get('views.list.fields.hidden', {}).get('state') == 'hidden'
           and rows.get('views.list.fields.missing', {}).get('state') == 'missing'
           and rows.get('views.list.fields.bad', {}).get('state') == 'invalid',
           rows)
        h1 = health(name)
        entries1 = h1.get('entries') or []
        ok('preview records sanitized snapshot with counts',
           h1.get('ok') is True and len(entries1) == 1 and h1.get('staleCount') == 0
           and entries1[0].get('fresh') is True
           and entries1[0].get('adapterName') == name
           and entries1[0].get('pageHost') == '127.0.0.1'
           and (entries1[0].get('counts') or {}) == {
               'visible': 2, 'hidden': 1, 'ambiguous': 1, 'missing': 1, 'invalid': 1},
           h1)
        targets1 = entries1[0].get('targets') or []
        bad = next((t for t in targets1 if t.get('selector') == '##bad'), {})
        ok('invalid selector normalized to code without raw error',
           bad.get('state') == 'invalid' and bad.get('errorCode') == 'invalid-selector'
           and len(targets1) == 6, bad)
        blob1 = json.dumps(h1)
        ok('health bridge contains no page text/input/query sentinel or rect',
           'PAGE-TEXT-SENTINEL' not in blob1
           and 'INPUT-VALUE-SENTINEL' not in blob1
           and 'URL-QUERY-SECRET' not in blob1
           and 'rect' not in blob1 and '"x"' not in blob1)
        persisted_path = pathlib.Path(data_dir) / 'dpp' / 'selector-health.json'
        persisted = persisted_path.read_text(encoding='utf-8') if persisted_path.exists() else ''
        ok('persisted selector-health file is sanitized',
           persisted_path.is_file() and 'PAGE-TEXT-SENTINEL' not in persisted
           and 'INPUT-VALUE-SENTINEL' not in persisted
           and 'URL-QUERY-SECRET' not in persisted and 'rect' not in persisted,
           str(persisted_path))

        preview(name, protocol(extra=True))
        h2 = health(name)
        ok('second explicit preview appends history',
           len(h2.get('entries') or []) == 2, h2)
        h_summary = health()
        summary_entries = h_summary.get('entries') or []
        ok('no-name health payload lists latest per installed adapter',
           h_summary.get('ok') is True and any(
               e.get('adapterName') == name and e.get('fresh') is True
               for e in summary_entries), h_summary)
        limited = health(name, limit=1)
        ok('limit bounds returned entries',
           len(limited.get('entries') or []) == 1, limited)

        no_confirm = call('POST', '/dpp/adapters/selector-health/clear', {
            'name': name})
        ok('clear requires confirm',
           no_confirm.get('ok') is False
           and no_confirm.get('code') == 'confirm-required', no_confirm)
        cleared = call('POST', '/dpp/adapters/selector-health/clear', {
            'name': name, 'confirm': True})
        after_clear = health(name)
        adapters_after = call('GET', '/dpp/adapters').get('adapters') or []
        ok('confirmed clear removes evidence but keeps adapter',
           cleared.get('ok') is True and cleared.get('cleared') == 2
           and after_clear.get('entries') == []
           and any(a.get('name') == name for a in adapters_after),
           (cleared, after_clear))

        # Corrupt file: load warns but DPP preview still works and rewrites valid file.
        preview(name, protocol(extra=True))
        persisted_path.parent.mkdir(parents=True, exist_ok=True)
        persisted_path.write_text('{broken', encoding='utf-8')
        restart = subprocess.run(
            ['bash', str(ROOT / 'tools/launch-hermetic.sh'), data_dir,
             '--app', dev_bundle()], cwd=ROOT, capture_output=True, text=True, timeout=60)
        ok('hermetic restart for corrupt health file',
           restart.returncode == 0 and wait_bridge(15) is not None, restart.stderr[-300:])
        corrupt_health = health(name)
        ok('corrupt selector-health file loads as warning, not fatal',
           corrupt_health.get('ok') is True
           and corrupt_health.get('loadWarning') == 'corrupt-selector-health'
           and corrupt_health.get('entries') == [], corrupt_health)
        ok('fixture page reloaded after restart', open_page(origin))
        recovered_preview = preview(name, protocol(extra=True))
        recovered_health = health(name)
        ok('preview works after corrupt load and rewrites clean evidence',
           recovered_preview.get('ok') is True
           and len(recovered_health.get('entries') or []) == 1
           and not recovered_health.get('loadWarning')
           and recovered_health.get('entries', [{}])[0].get('fresh') is True,
           recovered_health)

        # Replacing adapter clears old evidence; restore also clears.
        replaced = install_draft(name, protocol(extra=False))
        after_replace = health(name)
        ok('replacing adapter clears old selector evidence',
           replaced.get('ok') is True and after_replace.get('entries') == [],
           (replaced, after_replace))
        preview(name, protocol(extra=False))
        h_replace = health(name)
        ok('new fingerprint preview records fresh evidence',
           len(h_replace.get('entries') or []) == 1
           and h_replace.get('entries', [{}])[0].get('fresh') is True,
           h_replace)
        history = call('GET', '/dpp/adapters/history?name=' + urllib.parse.quote(name))
        hist_entries = history.get('entries') or history.get('snapshots') or []
        entry_id = (hist_entries[0] or {}).get('id') if hist_entries else None
        if entry_id:
            restored = call('POST', '/dpp/adapters/history/restore', {
                'name': name, 'id': entry_id, 'confirm': True})
            after_restore = health(name)
            ok('restoring adapter snapshot clears selector evidence',
               restored.get('ok') is True and after_restore.get('entries') == [],
               (restored, after_restore))
        else:
            ok('restoring adapter snapshot clears selector evidence', False,
               history)

        snap = call('GET', '/panel/snapshot?name=dppselectorhealth')
        path = pathlib.Path(snap.get('path') or '')
        png_ok = False
        if path.is_file():
            data = path.read_bytes()
            png_ok = data[:8] == b'\x89PNG\r\n\x1a\n' and len(data) > 5000
        ok('dppselectorhealth snapshot produces valid PNG',
           png_ok and snap.get('width', 0) > 0 and snap.get('height', 0) > 0, snap)

        removed = call('POST', '/dpp/adapters/remove', {'name': name})
        installed = False
        missing_health = health(name)
        ok('deleting adapter removes health evidence and query fails closed',
           removed.get('ok') is True
           and missing_health.get('ok') is False
           and missing_health.get('code') == 'adapter-not-found'
           and all(e.get('adapterName') != name for e in (health().get('entries') or [])),
           (removed, missing_health))

        print(f'dpp-selector-health: {sum(checks)}/{len(checks)}', flush=True)
        return 0 if all(checks) else 1
    finally:
        if installed:
            try:
                call('POST', '/dpp/adapters/remove', {'name': name})
            except Exception:
                pass
        try:
            call('POST', '/dpp/adapters/selector-health/clear',
                 {'name': name, 'confirm': True})
        except Exception:
            pass
        server.shutdown()
        server.server_close()


if __name__ == '__main__':
    raise SystemExit(main())
