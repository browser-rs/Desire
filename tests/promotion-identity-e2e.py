#!/usr/bin/env python3
"""Read-only scoped identity observation; all targets are loopback fixtures."""
import concurrent.futures
import http.server
import importlib.util
import json
import pathlib
import sys
import threading
import time
import urllib.parse
import uuid

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / 'tests'))
from e2e_guard import guard_single_dev_instance
spec = importlib.util.spec_from_file_location('identity_helpers', ROOT / 'tests/promotion-sessions-e2e.py')
helpers = importlib.util.module_from_spec(spec)
spec.loader.exec_module(helpers)
call = helpers.call
checks = []


def check(name, condition, detail=''):
    checks.append(bool(condition))
    print(('✓ ' if condition else '✗ ') + name + ('' if condition else ' ' + str(detail)), flush=True)


class Forum(http.server.BaseHTTPRequestHandler):
    mode = 'normal'
    writes = 0
    reads = []
    started = threading.Event()
    release = threading.Event()

    def log_message(self, *args):
        pass

    def send(self, value, code=200, content='application/json', cookie=None):
        data = (json.dumps(value) if content == 'application/json' else value).encode()
        self.send_response(code)
        self.send_header('Content-Type', content)
        self.send_header('Content-Length', str(len(data)))
        if cookie:
            self.send_header('Set-Cookie', cookie)
        self.end_headers()
        self.wfile.write(data)

    def do_POST(self):
        type(self).writes += 1
        self.send({}, 403)

    def do_GET(self):
        cls = type(self)
        path = urllib.parse.urlsplit(self.path)
        who = next((v.strip()[4:] for v in self.headers.get('Cookie', '').split(';') if v.strip().startswith('who=')), '')
        if path.path == '/login':
            who = urllib.parse.parse_qs(path.query)['who'][0]
            self.send('<title>Ops Fixture</title>', content='text/html', cookie='who=' + who + '; Path=/; SameSite=Lax')
        elif path.path == '/session/current.json':
            cls.reads.append(who)
            if cls.mode == 'slow':
                cls.started.set()
                cls.release.wait(8)
            if cls.mode == 'unauthenticated':
                self.send({}, 404)
            elif cls.mode == 'redirect':
                self.send_response(302)
                self.send_header('Location', '/redirect-target')
                self.end_headers()
            elif cls.mode == 'malformed':
                self.send('not-json', content='text/plain')
            else:
                value = {'username': 'forged' if cls.mode == 'wrong-user' else who,
                         'id': 0 if cls.mode == 'invalid-id' else (11 if who == 'alpha' else 22),
                         'email': 'private@example.invalid', 'token': 'private-token-marker'}
                self.send({'current_user': value})
        elif path.path == '/redirect-target':
            cls.reads.append('REDIRECT-FOLLOWED')
            self.send({})
        else:
            style = ' style="display:none"' if path.path == '/hidden' else ''
            node = '<div id="account" data-id="' + who + '">signed in</div>'
            self.send('<!doctype html><title>Ops Fixture</title><section' + style + '>' + node
                      + (node if path.path == '/duplicate' else '') + '</section><input name="title"><textarea></textarea>', content='text/html')


def main():
    if not guard_single_dev_instance():
        return 3
    server = http.server.ThreadingHTTPServer(('127.0.0.1', 0), Forum)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    origin = 'http://127.0.0.1:' + str(server.server_port)
    accounts, containers = [], {}
    profile = 'identity-fixture-' + uuid.uuid4().hex[:8]
    old_profile = call('GET', '/profiles/active').get('name', 'Default')
    try:
        startup = call('GET', '/state').get('startup', {})
        check('four hermetic gates', startup.get('dataDir') and startup.get('prefs') == 'isolated'
              and startup.get('secrets') == 'file' and startup.get('windowFrames') == 'blocked')

        def bind(account, who, path='/compose'):
            row = call('POST', '/promotion/accounts/session', {'op':'bind','accountID':account,
                'composerURL':origin + path,'identitySelector':'#account','identityAttribute':'data-id','expectedIdentity':who})
            containers[row['containerID']] = 'Ops ' + account[:8]
            return row

        def verify(account):
            return call('POST', '/promotion/accounts/session', {'op':'verify','accountID':account})

        for who, platform in [('alpha','Discourse'), ('beta','Discourse'), ('alpha','V2EX')]:
            a = call('POST', '/promotion/account', {'platform':platform,'handle':who})['account']['id']
            accounts.append(a)
            bind(a, who)
            tab = call('POST', '/promotion/accounts/session', {'op':'open','accountID':a,'url':origin+'/login?who='+who})
            helpers.wait_tab(tab['tabID'])
        a, b, dom = accounts
        call('POST', '/profiles/add', {'name':profile})
        call('POST', '/profiles/active', {'name':profile})
        check('nondefault window profile', call('GET','/profiles/active').get('profileDataStore') == 'custom')
        before = len(call('GET','/state').get('tabs', []))
        first = verify(a)
        second = verify(b)
        check('alpha API and DOM crosscheck', first.get('ok') and first['observation'].get('stableID') == '11', first)
        check('beta isolated API and DOM crosscheck', second.get('ok') and second['observation'].get('stableID') == '22', second)
        check('API requests use exact account cookie', Forum.reads[:2] == ['alpha','beta'], Forum.reads)
        check('receipt carries origin time binding', first['observation'].get('origin') == origin
              and first['observation'].get('checkedAt') and first['observation'].get('bindingHash'), first)
        check('receipt omits private API fields', 'private-token-marker' not in json.dumps(first) and 'private@example' not in json.dumps(first))
        check('temporary check tabs closed', len(call('GET','/state').get('tabs', [])) == before)
        reads = len(Forum.reads)
        r = verify(dom)
        check('other platform explicitly DOM-only', r.get('ok') and r['observation'].get('source') == 'user-configured-visible-dom'
              and 'stableID' not in r['observation'], r)
        check('DOM-only does not guess an API', len(Forum.reads) == reads)
        for mode, code in [('wrong-user','session-identity-mismatch'),('invalid-id','session-identity-mismatch'),
                           ('malformed','session-identity-unavailable'),('unauthenticated','session-identity-unavailable'),
                           ('redirect','session-identity-unavailable')]:
            Forum.mode = mode
            r = verify(a)
            check(mode + ' fails without cached success', not r.get('ok') and r['observation']['code'] == code
                  and 'stableID' not in r['observation'], r)
        check('redirect is never followed', 'REDIRECT-FOLLOWED' not in Forum.reads)
        Forum.mode = 'normal'
        for path in ['/hidden','/duplicate']:
            bind(a, 'alpha', path)
            reads = len(Forum.reads)
            r = verify(a)
            check(path + ' rejects before API', not r.get('ok') and r['observation']['code'] == 'visible-identity-mismatch'
                  and len(Forum.reads) == reads, r)
        bind(a, 'not-alpha')
        check('wrong expected identity rejected', not verify(a).get('ok'))
        bind(a, 'alpha')
        Forum.mode = 'slow'
        with concurrent.futures.ThreadPoolExecutor(max_workers=1) as pool:
            future = pool.submit(verify, a)
            check('delayed identity check started', Forum.started.wait(10))
            r = verify(a)
            check('duplicate check fails closed', r['observation']['code'] == 'identity-check-in-progress', r)
            bind(a, 'beta')
            Forum.release.set()
            r = future.result(timeout=15)
            check('rebind during GET invalidates evidence', not r.get('ok') and r['observation']['code'] == 'account-session-changed', r)
        call('POST','/promotion/accounts/session',{'op':'unbind','accountID':a})
        reads = len(Forum.reads)
        r = verify(a)
        check('unbound account does not access platform', not r.get('ok') and len(Forum.reads) == reads)
        check('all observations zero platform POST', Forum.writes == 0)
        check('configuration listing never promoted to verified', all(s['verification'] == 'not-checked'
              for s in call('GET','/promotion/accounts/sessions')['sessions']))
    finally:
        Forum.release.set()
        call('POST','/profiles/active',{'name':old_profile})
        call('POST','/profiles/remove',{'name':profile})
        for ident in accounts:
            call('POST','/promotion/account/remove',{'id':ident})
        for c in call('GET','/containers').get('containers',[]):
            if c.get('id') in containers and c.get('name') == containers[c['id']]:
                call('POST','/containers/remove',{'name':c['name']})
        server.shutdown()
        server.server_close()
    print(str(sum(checks)) + '/' + str(len(checks)) + ' passed')
    return 0 if all(checks) else 1


if __name__ == '__main__':
    sys.exit(main())
