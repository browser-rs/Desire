#!/usr/bin/env python3
"""Web App manifest update/check/apply/history/restore E2E (v0.9.41 B-12).

Self-hosted loopback fixture with versioned manifest + icons. Uses the
hermetic bridge; no external network or user data.
"""
import json
import pathlib
import shutil
import struct
import sys
import threading
import time
import urllib.parse
import urllib.request
import uuid
import zlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / 'tests'))
from e2e_guard import guard_single_dev_instance, instance_data_dir

BASE = 'http://127.0.0.1:8799'
OPENER = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks, apps_created, icon_paths = [], [], []


def call(method, path, body=None, timeout=60):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={'Content-Type': 'application/json'} if data else {})
    with OPENER.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def check(label, cond, detail=''):
    checks.append(bool(cond))
    print(('✓ ' if cond else '✗ ') + label + ('' if cond else ' ' + str(detail)), flush=True)


def png_bytes(rgb):
    def chunk(kind, data):
        return (struct.pack('>I', len(data)) + kind + data
                + struct.pack('>I', zlib.crc32(kind + data) & 0xFFFFFFFF))
    raw = b''.join(b'\x00' + bytes(rgb) * 2 for _ in range(2))
    return (b'\x89PNG\r\n\x1a\n'
            + chunk(b'IHDR', struct.pack('>IIBBBBB', 2, 2, 8, 2, 0, 0, 0))
            + chunk(b'IDAT', zlib.compress(raw))
            + chunk(b'IEND', b''))


PNG1 = png_bytes((51, 102, 153))
PNG2 = png_bytes((192, 0, 0))
PNG_V4 = png_bytes((0, 0, 255))


class Fixture(BaseHTTPRequestHandler):
    mode = 'v1'
    cookies = []
    requests = []

    def log_message(self, *args):
        pass

    def _send(self, body, ctype, status=200):
        self.send_response(status)
        self.send_header('Content-Type', ctype)
        self.send_header('Cache-Control', 'no-store')
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _manifest(self, origin):
        if self.mode == 'v2':
            return {
                'name': 'Desire Update Fixture v2',
                'start_url': './app2/start', 'scope': './app2/',
                'display': 'minimal-ui', 'theme_color': '#C00000',
                'background_color': '#111111',
                'icons': [{'src': '/icons/v2.png', 'sizes': '192x192', 'type': 'image/png'}],
            }
        if self.mode == 'v3':
            return {
                'name': 'Desire Update Fixture v3',
                'start_url': './app2/start', 'scope': './app2/',
                'display': 'minimal-ui', 'theme_color': '#00AA00',
                'background_color': '#111111',
                'icons': [{'src': '/icons/missing.png', 'sizes': '192x192', 'type': 'image/png'}],
            }
        if self.mode == 'v4':
            return {
                'name': 'Desire Update Fixture v4',
                'start_url': './app2/start', 'scope': './app2/',
                'display': 'minimal-ui', 'theme_color': '#0000FF',
                'background_color': '#111111',
                'icons': [{'src': '/icons/v4.png', 'sizes': '192x192', 'type': 'image/png'}],
            }
        return {
            'name': 'Desire Update Fixture',
            'start_url': './app/start', 'scope': './app/',
            'display': 'standalone', 'theme_color': '#336699',
            'background_color': '#FFFFFF',
            'icons': [{'src': '/icons/v1.png', 'sizes': '192x192', 'type': 'image/png'}],
        }

    def do_GET(self):
        cls = type(self)
        cls.cookies.append(self.headers.get('Cookie', ''))
        parsed = urllib.parse.urlsplit(self.path)
        origin = f'http://127.0.0.1:{self.server.server_port}'
        cls.requests.append(parsed.path)
        path = parsed.path
        if path in ('/page', '/badpage', '/crosspage', '/plain'):
            links = ''
            if path == '/page':
                links = '<link rel="manifest" href="/manifest.json">'
            elif path == '/badpage':
                links = '<link rel="manifest" href="/bad.json">'
            elif path == '/crosspage':
                links = '<link rel="manifest" href="http://127.0.0.1:1/manifest.json">'
            body = (f'<!doctype html><html><head><title>Update Fixture</title>{links}</head>'
                    f'<body><h1>{path}</h1></body></html>').encode()
            self._send(body, 'text/html; charset=utf-8')
            return
        if path == '/manifest.json':
            self._send(json.dumps(self._manifest(origin)).encode(),
                       'application/manifest+json')
            return
        if path == '/bad.json':
            self._send(b'{not-json', 'application/manifest+json')
            return
        images = {'/icons/v1.png': PNG1, '/icons/v2.png': PNG2, '/icons/v4.png': PNG_V4}
        if path in images:
            self._send(images[path], 'image/png')
            return
        self._send(b'not found', 'text/plain', 404)


def app_row(app_id):
    for row in call('GET', '/webapps').get('apps', []):
        if row.get('id') == app_id:
            return row
    return {}


def wait_icon(app_id, expected):
    deadline = time.time() + 15
    last = None
    while time.time() < deadline:
        row = app_row(app_id)
        path = row.get('iconPath') or ''
        if path:
            try:
                data = pathlib.Path(path).read_bytes()
                last = data
                if data == expected:
                    return row
            except OSError:
                pass
        time.sleep(0.2)
    return {'row': app_row(app_id), 'bytes': len(last) if last else 0}


def icon_bytes(row):
    path = row.get('iconPath') or ''
    return pathlib.Path(path).read_bytes() if path and pathlib.Path(path).is_file() else b''


def changes_map(response):
    return {c['field']: c for c in response.get('changes', [])}


def main():
    if not guard_single_dev_instance():
        return 3
    if not instance_data_dir():
        print('EnvSkip: webapp manifest update requires hermetic dataDir')
        return 3
    state = call('GET', '/state')
    startup = state.get('startup', {})
    isolated = (startup.get('prefs') == 'isolated' and startup.get('secrets') == 'file'
                and startup.get('windowFrames') == 'blocked' and bool(startup.get('dataDir')))
    if not isolated:
        print('EnvSkip: webapp manifest update requires hermetic isolation')
        return 3
    data_dir = pathlib.Path(instance_data_dir())
    server = ThreadingHTTPServer(('127.0.0.1', 0), Fixture)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    origin = f'http://127.0.0.1:{server.server_port}'
    try:
        installed = call('POST', '/webapps/install', {
            'url': origin + '/page', 'name': '', 'addToLaunchpad': False})
        app = installed.get('app') or {}
        app_id = app.get('id')
        if app_id:
            apps_created.append(app_id)
        check('install from v1 manifest', installed.get('ok') is True and bool(app_id)
              and app.get('name') == 'Desire Update Fixture'
              and app.get('startURL') == origin + '/app/start'
              and app.get('manifestScope') == origin + '/app/'
              and app.get('manifestDisplay') == 'standalone', installed)
        row = wait_icon(app_id, PNG1)
        check('v1 manifest icon installed', row.get('id') == app_id and icon_bytes(row) == PNG1,
              row.get('iconPath', ''))
        icon_paths.append(row.get('iconPath') or '')
        share_session = row.get('shareSession')
        original_frame = row.get('windowFrame')

        unchanged = call('POST', '/webapps/manifest/check', {'id': app_id})
        check('same manifest reports no update and no plan',
              unchanged.get('ok') is True and unchanged.get('updateAvailable') is False
              and unchanged.get('changes') == [] and not unchanged.get('planID'), unchanged)
        check('check leaves app and icon unchanged',
              app_row(app_id).get('startURL') == origin + '/app/start'
              and icon_bytes(app_row(app_id)) == PNG1)

        Fixture.mode = 'v2'
        checked = call('POST', '/webapps/manifest/check', {'id': app_id})
        changes = changes_map(checked)
        plan_id = checked.get('planID')
        check('v2 check reports update with all seven changes',
              checked.get('ok') is True and checked.get('updateAvailable') is True
              and bool(plan_id) and set(changes) == {'name', 'startURL', 'scope', 'display',
                                                    'themeColor', 'backgroundColor', 'icon'},
              checked)
        check('breaking risk flagged for startURL/scope/display only',
              all(changes.get(f, {}).get('risk') == 'breaking'
                  for f in ('startURL', 'scope', 'display'))
              and all(changes.get(f, {}).get('risk') == 'normal'
                      for f in ('name', 'themeColor', 'backgroundColor', 'icon')))
        check('check does not mutate app or icon',
              app_row(app_id).get('name') == 'Desire Update Fixture'
              and app_row(app_id).get('startURL') == origin + '/app/start'
              and icon_bytes(app_row(app_id)) == PNG1, app_row(app_id))

        no_confirm = call('POST', '/webapps/manifest/apply', {
            'id': app_id, 'planID': plan_id, 'confirm': False})
        check('apply requires explicit confirm',
              no_confirm.get('ok') is False and no_confirm.get('code') == 'confirm-required'
              and app_row(app_id).get('name') == 'Desire Update Fixture', no_confirm)
        bad_plan = call('POST', '/webapps/manifest/apply', {
            'id': app_id, 'planID': str(uuid.uuid4()), 'confirm': True})
        check('apply rejects unknown plan',
              bad_plan.get('ok') is False and bad_plan.get('code') == 'plan-not-found', bad_plan)
        bad_app = call('POST', '/webapps/manifest/apply', {
            'id': str(uuid.uuid4()), 'planID': plan_id, 'confirm': True})
        check('apply rejects unknown app',
              bad_app.get('ok') is False and bad_app.get('code') == 'webapp-not-found', bad_app)

        applied = call('POST', '/webapps/manifest/apply', {
            'id': app_id, 'planID': plan_id, 'confirm': True})
        updated = app_row(app_id)
        check('apply updates fields and icon',
              applied.get('ok') is True and updated.get('name') == 'Desire Update Fixture v2'
              and updated.get('startURL') == origin + '/app2/start'
              and updated.get('manifestScope') == origin + '/app2/'
              and updated.get('manifestDisplay') == 'minimal-ui'
              and updated.get('themeColor') == '#C00000'
              and updated.get('backgroundColor') == '#111111'
              and icon_bytes(updated) == PNG2, (applied, updated))
        check('apply preserves identity, session choice and frame',
              updated.get('id') == app_id and updated.get('shareSession') == share_session
              and updated.get('windowFrame') == original_frame, updated)
        check('apply reports changes and no icon warning', applied.get('ok') is True
              and len(applied.get('changes', [])) == 7
              and 'icon-kept-old' not in applied.get('warnings', []), applied)

        history = call('GET', '/webapps/manifest/history?id=' + urllib.parse.quote(app_id))
        entries = history.get('entries', [])
        check('history contains previous v1 snapshot',
              history.get('ok') is True and history.get('cap') == 3
              and history.get('invalidCount') == 0 and len(entries) >= 1
              and entries[0].get('reason') == 'update' and entries[0].get('valid') is True
              and entries[0].get('name') == 'Desire Update Fixture'
              and entries[0].get('iconAvailable') is True, history)
        check('webapps row exposes history presence', app_row(app_id).get('hasManifestHistory') is True,
              app_row(app_id))
        old_entry = entries[0]
        old_entry_id = old_entry.get('id')

        restore_no = call('POST', '/webapps/manifest/restore', {
            'id': app_id, 'entryID': old_entry_id, 'confirm': False})
        check('restore requires confirm', restore_no.get('ok') is False
              and restore_no.get('code') == 'confirm-required', restore_no)
        restore_bad = call('POST', '/webapps/manifest/restore', {
            'id': app_id, 'entryID': str(uuid.uuid4()), 'confirm': True})
        check('restore rejects missing entry', restore_bad.get('ok') is False
              and restore_bad.get('code') == 'invalid-history', restore_bad)
        restored = call('POST', '/webapps/manifest/restore', {
            'id': app_id, 'entryID': old_entry_id, 'confirm': True})
        after_restore = app_row(app_id)
        check('restore returns app to v1 fields and icon',
              restored.get('ok') is True
              and after_restore.get('name') == 'Desire Update Fixture'
              and after_restore.get('startURL') == origin + '/app/start'
              and after_restore.get('manifestDisplay') == 'standalone'
              and after_restore.get('themeColor') == '#336699'
              and icon_bytes(after_restore) == PNG1, (restored, after_restore))
        history2 = call('GET', '/webapps/manifest/history?id=' + urllib.parse.quote(app_id))
        names = [e.get('reason') for e in history2.get('entries', [])]
        check('restore saves pre-restore entry first',
              names and names[0] == 'pre-restore' and 'update' in names
              and history2.get('entries', [{}])[0].get('name') == 'Desire Update Fixture v2', history2)

        Fixture.mode = 'v3'
        icon_fail_check = call('POST', '/webapps/manifest/check', {'id': app_id})
        check('icon fetch failure is warning not check failure',
              icon_fail_check.get('ok') is True and icon_fail_check.get('updateAvailable') is True
              and 'icon-fetch-failed' in icon_fail_check.get('warnings', [])
              and 'icon' not in changes_map(icon_fail_check), icon_fail_check)
        icon_fail_apply = call('POST', '/webapps/manifest/apply', {
            'id': app_id, 'planID': icon_fail_check.get('planID'), 'confirm': True})
        after_fail = app_row(app_id)
        check('apply with failed icon updates fields and keeps old icon',
              icon_fail_apply.get('ok') is True
              and after_fail.get('name') == 'Desire Update Fixture v3'
              and after_fail.get('themeColor') == '#00AA00'
              and icon_bytes(after_fail) == PNG1
              and 'icon-kept-old' in icon_fail_apply.get('warnings', []),
              (icon_fail_apply, after_fail))

        Fixture.mode = 'v4'
        plan4 = call('POST', '/webapps/manifest/check', {'id': app_id})
        check('v4 check creates fresh plan with icon change',
              plan4.get('ok') is True and plan4.get('updateAvailable') is True
              and 'icon' in changes_map(plan4) and bool(plan4.get('planID')), plan4)
        reinstalled = call('POST', '/webapps/install', {
            'url': origin + '/page', 'name': '', 'addToLaunchpad': False})
        check('reinstall applies v4 directly to app',
              reinstalled.get('ok') is True and reinstalled.get('app', {}).get('id') == app_id
              and reinstalled.get('app', {}).get('name') == 'Desire Update Fixture v4',
              reinstalled)
        stale = call('POST', '/webapps/manifest/apply', {
            'id': app_id, 'planID': plan4.get('planID'), 'confirm': True})
        check('changed app makes old plan stale with zero mutation',
              stale.get('ok') is False and stale.get('code') == 'plan-stale'
              and app_row(app_id).get('name') == 'Desire Update Fixture v4', stale)

        bad_plain = call('POST', '/webapps/add', {
            'url': origin + '/plain', 'name': 'Plain Fixture', 'shareSession': False})
        plain_id = (bad_plain.get('app') or {}).get('id')
        if plain_id:
            apps_created.append(plain_id)
        check('plain web app added for unavailable manifest test',
              bad_plain.get('ok') is True and bool(plain_id), bad_plain)
        no_manifest = call('POST', '/webapps/manifest/check', {'id': plain_id})
        check('page without manifest returns manifest-unavailable',
              no_manifest.get('ok') is False
              and no_manifest.get('code') == 'manifest-unavailable', no_manifest)
        bad_page = call('POST', '/webapps/add', {
            'url': origin + '/badpage', 'name': 'Bad Manifest', 'shareSession': False})
        bad_page_id = (bad_page.get('app') or {}).get('id')
        if bad_page_id:
            apps_created.append(bad_page_id)
        bad_json = call('POST', '/webapps/manifest/check', {'id': bad_page_id})
        check('bad manifest JSON returns manifest-unavailable',
              bad_json.get('ok') is False and bad_json.get('code') == 'manifest-unavailable',
              bad_json)
        cross_page = call('POST', '/webapps/add', {
            'url': origin + '/crosspage', 'name': 'Cross Manifest', 'shareSession': False})
        cross_id = (cross_page.get('app') or {}).get('id')
        if cross_id:
            apps_created.append(cross_id)
        cross = call('POST', '/webapps/manifest/check', {'id': cross_id})
        check('cross-origin manifest fetch fails closed',
              cross.get('ok') is False and cross.get('code') == 'manifest-unavailable', cross)

        snap = call('GET', '/panel/snapshot?name=webappmanifestupdate')
        png_path = snap.get('path', '')
        png_ok = False
        if png_path and pathlib.Path(png_path).is_file():
            data = pathlib.Path(png_path).read_bytes()
            png_ok = data[:8] == b'\x89PNG\r\n\x1a\n' and len(data) > 5000
        check('webappmanifestupdate snapshot produces valid PNG',
              png_ok and snap.get('width', 0) > 0 and snap.get('height', 0) > 0, snap)

        deleted = call('POST', '/webapps/delete', {'id': app_id})
        history_dir = data_dir / 'WebApps' / 'manifest-history' / app_id
        check('delete app removes history directory and icon',
              deleted.get('ok') is True and not history_dir.exists()
              and not any(a.get('id') == app_id for a in call('GET', '/webapps').get('apps', [])),
              deleted)
        for other in (plain_id, bad_page_id, cross_id):
            if other:
                call('POST', '/webapps/delete', {'id': other})
        while app_id in apps_created:
            apps_created.remove(app_id)
        stale_history = call('GET', '/webapps/manifest/history?id=' + urllib.parse.quote(app_id))
        check('history query for deleted app fails webapp-not-found',
              stale_history.get('ok') is False
              and stale_history.get('code') == 'webapp-not-found', stale_history)

        check('all fixture requests were cookie-free',
              bool(Fixture.cookies) and all(not c for c in Fixture.cookies),
              Fixture.cookies[:3])
        check('fixture saw manifest and icon traffic',
              '/manifest.json' in Fixture.requests
              and any(p.startswith('/icons/') for p in Fixture.requests), Fixture.requests)

        print(f'webapp-manifest-update: {sum(checks)}/{len(checks)}', flush=True)
        return 0 if all(checks) else 1
    finally:
        Fixture.mode = 'v1'
        for app_id in list(apps_created):
            try:
                call('POST', '/webapps/delete', {'id': app_id})
            except Exception:
                shutil.rmtree(data_dir / 'WebApps' / 'manifest-history' / app_id,
                              ignore_errors=True)
        for path in icon_paths:
            if path and path.startswith(str(data_dir)):
                p = pathlib.Path(path)
                if p.is_file():
                    try:
                        p.unlink()
                    except OSError:
                        pass
        server.shutdown()
        server.server_close()


if __name__ == '__main__':
    raise SystemExit(main())
