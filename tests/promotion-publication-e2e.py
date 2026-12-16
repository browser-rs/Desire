#!/usr/bin/env python3
"""Discourse-shaped loopback fixture: review -> submit -> public readback.
No real site is contacted. Includes before-send journal and restart/unknown cases.
"""
import concurrent.futures
import fcntl
import http.server
import importlib.util
import json
import pathlib
import socket
import subprocess
import sys
import threading
import time
import urllib.parse
import uuid

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / 'tests'))
from e2e_guard import guard_single_dev_instance, instance_data_dir, dev_bundle, wait_bridge
spec = importlib.util.spec_from_file_location('ops_helpers', ROOT / 'tests/promotion-sessions-e2e.py')
helpers = importlib.util.module_from_spec(spec)
spec.loader.exec_module(helpers)
call, wait_tab = helpers.call, helpers.wait_tab
checks, posts, accounts, containers = [], [], [], {}


def check(name, cond, detail=''):
    checks.append(bool(cond))
    print(('✓ ' if cond else '✗ ') + name + ('' if cond else ' ' + str(detail)), flush=True)


class Forum(http.server.BaseHTTPRequestHandler):
    modes = {}
    records = {}
    calls = 0
    before_send = []
    data_dir = ''
    slow_started = threading.Event()
    release_slow = threading.Event()
    public_cookie_headers = []

    def log_message(self, *args):
        pass

    def send(self, data, status=200, cookie=None):
        payload = json.dumps(data).encode()
        self.send_response(status)
        self.send_header('Content-Type', 'application/json')
        if cookie:
            self.send_header('Set-Cookie', cookie)
        self.send_header('Content-Length', str(len(payload)))
        self.end_headers()
        try:
            self.wfile.write(payload)
        except (BrokenPipeError, ConnectionResetError):
            pass

    def identity(self):
        cookie = self.headers.get('Cookie', '')
        return next((c.strip()[4:] for c in cookie.split(';') if c.strip().startswith('who=')), '')

    def do_GET(self):
        path = urllib.parse.urlsplit(self.path)
        if path.path == '/login':
            who = urllib.parse.parse_qs(path.query).get('who', ['alpha'])[0]
            data = ('<!doctype html><title>Ops Fixture</title><div id="account" data-id="' + who + '">' + who + '</div>').encode()
            self.send_response(200)
            self.send_header('Set-Cookie', 'who=' + who + '; Path=/; SameSite=Lax')
            self.send_header('Content-Type', 'text/html')
            self.send_header('Content-Length', str(len(data)))
            self.end_headers()
            self.wfile.write(data)
        elif path.path == '/session/current.json':
            self.send({'current_user': {'username': self.identity(), 'id': 1}})
        elif path.path == '/session/csrf.json':
            self.send({'csrf': 'fixture-csrf'})
        elif path.path.startswith('/posts/'):
            try:
                ident = int(path.path.rsplit('/', 1)[1].split('.')[0])
            except ValueError:
                self.send({}, 404)
                return
            row = type(self).records.get(ident)
            self.send(row or {}, 200 if row else 404)
        elif path.path.startswith('/t/'):
            type(self).public_cookie_headers.append(self.headers.get('Cookie', ''))
            try:
                ident = int(path.path.rsplit('/', 1)[1].split('.')[0])
            except ValueError:
                self.send({}, 404)
                return
            row = next((r for r in type(self).records.values() if r['topic_id'] == ident), None)
            if not row or row.get('private'):
                self.send({}, 403)
                return
            self.send({'id': ident, 'title': row['title'], 'category_id': row['category_id'],
                       'visible': True, 'archetype': 'regular',
                       'post_stream': {'posts': [{'id': row['id'], 'username': row['username']}]}})
        else:
            payload = b'<!doctype html><title>Ops Forum</title><div>Discourse fixture</div>'
            self.send_response(200)
            self.send_header('Content-Type', 'text/html')
            self.send_header('Content-Length', str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)

    def do_POST(self):
        cls = type(self)
        cls.calls += 1
        if self.path != '/posts.json' or self.identity() != 'alpha' or self.headers.get('X-CSRF-Token') != 'fixture-csrf':
            self.send({}, 403)
            return
        values = urllib.parse.parse_qs(self.rfile.read(int(self.headers.get('Content-Length', '0'))).decode())
        title, raw = values.get('title', [''])[0], values.get('raw', [''])[0]
        mode = cls.modes.get(title, 'ok')
        try:
            journal = json.loads((pathlib.Path(cls.data_dir) / 'storage/promotion.publications.local.json').read_text())
            cls.before_send.append(any(a['title'] == title and a['state'] == 'submitting'
                                       and a.get('ledger', {}).get('status') == 'started' for a in journal))
        except Exception:
            cls.before_send.append(False)
        if mode == 'reject':
            self.send({'errors': ['fixture throttled']}, 429)
            return
        ident = len(cls.records) + 101
        row = {'id': ident, 'topic_id': ident + 1000, 'username': 'alpha', 'raw': raw,
               'title': title, 'category_id': int(values['category'][0]), 'post_number': 1}
        if mode == 'author':
            row['username'] = 'beta'
        if mode == 'body':
            row['raw'] += ' changed'
        if mode == 'category':
            row['category_id'] += 1
        if mode in ('private', 'moderation'):
            row['private'] = True
        cls.records[ident] = row
        if mode == 'slow':
            cls.slow_started.set()
            cls.release_slow.wait(45)
        if mode == 'disconnect':
            self.send_response(200)
            self.send_header('Content-Length', '99')
            self.end_headers()
            try:
                self.connection.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass
            self.connection.close()
        elif mode == 'moderation':
            self.send({'action': 'enqueued', 'success': True})
        else:
            self.send({'id': ident, 'topic_id': row['topic_id']})


def plan(post, account, category=1):
    return call('POST', '/promotion/publication', {'op': 'plan', 'postID': post,
                 'accountID': account, 'categoryID': category})


def approve(attempt, reviewed_hash=None):
    return call('POST', '/promotion/publication', {'op': 'approve-fixture', 'attemptID': attempt['id'],
                 'reviewedHash': reviewed_hash if reviewed_hash is not None else attempt['contentHash']})


def reconcile(attempt, ident=None):
    payload = {'op': 'reconcile', 'attemptID': attempt['id']}
    if ident:
        payload['candidatePostID'] = ident
    return call('POST', '/promotion/publication', payload)


def main():
    if not guard_single_dev_instance():
        return 3
    startup = call('GET', '/state').get('startup', {})
    isolated = (startup.get('prefs') == 'isolated' and startup.get('secrets') == 'file'
                and startup.get('windowFrames') == 'blocked' and bool(startup.get('dataDir')))
    if not isolated:
        print('EnvSkip: publication checks require hermetic prefs/secrets/window frames/dataDir')
        return 3
    check('startup isolation gates verified before mutations', isolated)
    Forum.data_dir = instance_data_dir()
    bundle = dev_bundle()
    server = http.server.ThreadingHTTPServer(('127.0.0.1', 0), Forum)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    origin = f'http://127.0.0.1:{server.server_port}'
    account = None
    try:
        account = call('POST', '/promotion/account', {'platform': 'Discourse', 'handle': 'alpha'})['account']['id']
        accounts.append(account)
        bound = call('POST', '/promotion/accounts/session', {'op': 'bind', 'accountID': account,
            'composerURL': origin + '/', 'identitySelector': '#account', 'identityAttribute': 'data-id', 'expectedIdentity': 'alpha'})
        containers[bound['containerID']] = 'Ops ' + account[:8]
        opened = call('POST', '/promotion/accounts/session', {'op': 'open', 'accountID': account, 'url': origin + '/login?who=alpha'})
        wait_tab(opened['tabID'])

        def make(mode='ok'):
            title = mode + '-' + uuid.uuid4().hex[:8]
            Forum.modes[title] = mode
            post = call('POST', '/promotion/post', {'platform': 'Discourse', 'title': title,
                       'body': 'Frozen body for ' + title, 'status': 'draft'})['id']
            posts.append(post)
            return post, plan(post, account)['attempt']

        post, a = make()
        count = Forum.calls
        check('planning performs no POST', count == 0 and a['state'] == 'needsApproval')
        check('same review is reused without another attempt', plan(post, account)['attempt']['id'] == a['id'])
        lock_path = pathlib.Path(Forum.data_dir) / 'storage/promotion.publications.local.json.lock'
        with lock_path.open('a') as lock:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            locked = plan(post, account)
            check('another process cannot mutate the locked journal', not locked['ok'] and 'journal-locked' in locked['error'], locked)
            fcntl.flock(lock, fcntl.LOCK_UN)

        bad = approve(a, 'wrong')
        check('unreviewed hash blocked before send', not bad['ok'] and Forum.calls == count, bad)
        done = approve(a)
        check('approved topic is independently verified', done.get('attempt', {}).get('state') == 'verified', done)
        check('verified attempt has completed ledger', done.get('attempt', {}).get('ledgerStatus') == 'completed', done)
        check('verification uses canonical same-origin topic URL', done.get('attempt', {}).get('url', '').startswith(origin + '/t/'), done)
        count = Forum.calls
        repeated = approve(a)
        check('approval cannot be reused', not repeated['ok'] and Forum.calls == count, repeated)
        states = call('GET', '/promotion/state')['posts']
        check('only verified publication marks post published', any(p['id'] == post and p['status'] == 'published' for p in states))

        post, a = make()
        call('POST', '/promotion/post', {'id': post, 'title': 'Edited title', 'status': 'draft'})
        count = Forum.calls
        stale = approve(a)
        check('changed draft invalidates review', stale.get('attempt', {}).get('state') == 'invalidated' and Forum.calls == count, stale)
        _, a = make()
        switched = call('POST', '/promotion/accounts/session', {'op': 'open', 'accountID': account, 'url': origin + '/login?who=beta'})
        wait_tab(switched['tabID'])
        count = Forum.calls
        wrong = approve(a)
        check('server identity mismatch blocks POST', not wrong['ok'] and Forum.calls == count, wrong)
        logged = call('POST', '/promotion/accounts/session', {'op': 'open', 'accountID': account, 'url': origin + '/login?who=alpha'})
        wait_tab(logged['tabID'])

        for mode, code in [('author', 'receipt-author-mismatch'), ('body', 'receipt-content-mismatch'),
                           ('category', 'receipt-category-mismatch'), ('private', 'object-or-public-readback-unavailable')]:
            post, a = make(mode)
            result = approve(a)['attempt']
            check(mode + ' receipt does not claim verified', result['state'] == 'outcomeUnknown' and result['code'] == code, result)
            count = Forum.calls
            approve(a)
            check(mode + ' unknown is not resubmitted', Forum.calls == count)
            check(mode + ' post remains draft', any(p['id'] == post and p['status'] == 'draft' for p in call('GET', '/promotion/state')['posts']))

        post, a = make('moderation')
        pending = approve(a)['attempt']
        check('moderation is separate from verified', pending['state'] == 'pendingModeration', pending)
        count = Forum.calls
        approve(a)
        check('moderation is never resent automatically', Forum.calls == count)
        post, a = make('reject')
        rejected = approve(a)['attempt']
        check('HTTP 429 is recorded rejected', rejected['state'] == 'rejected' and rejected['ledgerStatus'] == 'failed', rejected)

        post, a = make('disconnect')
        lost = approve(a)['attempt']
        check('lost response is unknown with no fabricated receipt', lost['state'] == 'outcomeUnknown' and not lost['publicationVerified'], lost)
        count = Forum.calls
        wrong_candidate = reconcile(a, 999999)['attempt']
        check('wrong candidate does not poison server references', wrong_candidate['remotePostID'] is None and wrong_candidate['remoteTopicID'] is None, wrong_candidate)
        record = next(r for r in Forum.records.values() if r['title'] == a['title'])
        recovered = reconcile(a, record['id'])['attempt']
        check('read-only reconciliation recovers lost acknowledgement', recovered['state'] == 'verified', recovered)
        check('reconciliation never repeats POST', Forum.calls == count)

        # Synthetic approval is inaccessible even in hermetic mode for external origins.
        external = call('POST', '/promotion/account', {'platform': 'Discourse', 'handle': 'external-fixture'})['account']['id']
        accounts.append(external)
        ext_binding = call('POST', '/promotion/accounts/session', {'op': 'bind', 'accountID': external,
            'composerURL': 'https://example.com/', 'identitySelector': '#me', 'expectedIdentity': 'external-fixture'})
        containers[ext_binding['containerID']] = 'Ops ' + external[:8]
        ext_post = call('POST', '/promotion/post', {'platform': 'Discourse', 'title': 'External must not send', 'body': 'No external action', 'status': 'draft'})['id']
        posts.append(ext_post)
        ext = plan(ext_post, external)['attempt']
        count = Forum.calls
        blocked = approve(ext)
        check('fixture approval rejects external site', not blocked['ok'] and 'hermetic-loopback' in blocked['error'] and Forum.calls == count, blocked)

        post, a = make('slow')
        pool = concurrent.futures.ThreadPoolExecutor(max_workers=1)
        future = pool.submit(approve, a)
        check('slow fixture received the one submission', Forum.slow_started.wait(15))
        count = Forum.calls
        running = next(x for x in call('GET', '/promotion/publications')['attempts'] if x['id'] == a['id'])
        check('before restart state is submitting', running['state'] == 'submitting' and running['ledgerStatus'] == 'started', running)
        # The repository launcher addresses only the recorded DerivedData bundle,
        # uses TERM before KILL, and preserves this exact hermetic data directory.
        restart = subprocess.run(['bash', str(ROOT / 'tools/launch-hermetic.sh'), Forum.data_dir, '--app', bundle],
                                 cwd=ROOT, capture_output=True, text=True, timeout=60)
        check('hermetic restart succeeded', restart.returncode == 0 and wait_bridge(15) is not None)
        after_startup = call('GET', '/state').get('startup', {})
        check('restart preserves all hermetic gates and data directory',
              after_startup.get('dataDir') == Forum.data_dir and after_startup.get('prefs') == 'isolated'
              and after_startup.get('secrets') == 'file' and after_startup.get('windowFrames') == 'blocked')
        Forum.release_slow.set()
        try:
            future.result(timeout=10)
        except Exception:
            pass
        pool.shutdown(wait=False)
        restored = next(x for x in call('GET', '/promotion/publications')['attempts'] if x['id'] == a['id'])
        check('restart converts in-flight attempt to unknown', restored['state'] == 'outcomeUnknown' and restored['ledgerStatus'] == 'unknown', restored)
        approve(restored)
        check('restart never replays the submission', Forum.calls == count)
        check('every POST had an on-disk started journal beforehand', bool(Forum.before_send) and all(Forum.before_send), Forum.before_send)
        check('public visibility GETs omit session cookies', bool(Forum.public_cookie_headers) and all(not x for x in Forum.public_cookie_headers))
        print(f'promotion-publication: {sum(checks)}/{len(checks)}', flush=True)
        return 0 if all(checks) else 1
    finally:
        Forum.release_slow.set()
        for post in posts:
            call('POST', '/promotion/post/remove', {'id': post})
        for acc in accounts:
            call('POST', '/promotion/account/remove', {'id': acc})
        for c in call('GET', '/containers').get('containers', []):
            if c.get('id') in containers and c.get('name') == containers[c['id']]:
                call('POST', '/containers/remove', {'name': c['name']})
        server.shutdown()
        server.server_close()


if __name__ == '__main__':
    raise SystemExit(main())
