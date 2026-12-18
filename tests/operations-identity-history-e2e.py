#!/usr/bin/env python3
"""Account identity observation history E2E (v0.9.39 P-11). All fixtures loopback."""
import http.server
import importlib.util
import json
import pathlib
import shutil
import subprocess
import sys
import threading
import time
import urllib.parse
import uuid

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / 'tests'))
from e2e_guard import guard_single_dev_instance, dev_bundle, wait_bridge  # noqa: E402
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

    def log_message(self, *args):
        pass

    def send_json(self, value, code=200):
        data = json.dumps(value).encode()
        self.send_response(code)
        self.send_header('Content-Type', 'application/json')
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def send_html(self, text, cookie=None):
        data = text.encode()
        self.send_response(200)
        self.send_header('Content-Type', 'text/html')
        self.send_header('Content-Length', str(len(data)))
        if cookie:
            self.send_header('Set-Cookie', cookie)
        self.end_headers()
        self.wfile.write(data)

    def do_POST(self):
        type(self).writes += 1
        self.send_response(403)
        self.end_headers()

    def do_GET(self):
        parsed = urllib.parse.urlsplit(self.path)
        params = urllib.parse.parse_qs(parsed.query)
        who = next((v.strip()[4:] for v in self.headers.get('Cookie', '').split(';')
                    if v.strip().startswith('who=')), '')
        if parsed.path == '/login':
            who = params.get('who', ['alpha'])[0]
            self.send_html('<!doctype html><title>Ops Fixture</title><div id="account" data-id="'
                           + who + '">signed in</div>',
                           cookie='who=' + who + '; Path=/; SameSite=Lax')
        elif parsed.path == '/session/current.json':
            if self.mode == 'unavailable':
                self.send_json({}, 404)
            else:
                if self.mode == 'wrong':
                    username, uid = 'forged', 99
                elif self.mode == 'stable-new':
                    username, uid = who, 33
                elif self.mode == 'stable-newer':
                    username, uid = who, 44
                else:
                    username, uid = who, (11 if who == 'alpha' else 22)
                self.send_json({'current_user': {'username': username, 'id': uid,
                                                 'email': 'private@example.invalid',
                                                 'token': 'private-token-marker'}})
        else:
            self.send_html('<!doctype html><title>Ops Fixture</title><div id="account" data-id="'
                           + who + '">signed in</div><input name="title"><textarea></textarea>')


def history(account_id=None, limit=None):
    params = []
    if account_id is not None:
        params.append('account=' + account_id)
    if limit is not None:
        params.append('limit=' + str(limit))
    suffix = ('?' + '&'.join(params)) if params else ''
    return call('GET', '/promotion/accounts/identity-history' + suffix)


def main():
    if not guard_single_dev_instance():
        return 3
    server = http.server.ThreadingHTTPServer(('127.0.0.1', 0), Forum)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    origin = 'http://127.0.0.1:' + str(server.server_port)
    prefix = 'idhist-' + uuid.uuid4().hex[:8]
    accounts = []
    containers = {}
    try:
        startup = call('GET', '/state').get('startup', {})
        check('four hermetic gates', startup.get('dataDir') and startup.get('prefs') == 'isolated'
              and startup.get('secrets') == 'file' and startup.get('windowFrames') == 'blocked')
        saved = call('POST', '/promotion/accounts/manage', {
            'op': 'save', 'domain': 'media', 'platform': 'Discourse', 'handle': prefix, 'note': prefix})
        check('create fixture account', saved.get('ok'), saved)
        rows = call('POST', '/promotion/accounts/manage', {'op': 'list', 'query': prefix}).get('accounts', [])
        check('fixture account listed', len(rows) == 1, rows)
        account = rows[0]['id']
        accounts.append(account)
        bound = call('POST', '/promotion/accounts/session', {
            'op': 'bind', 'accountID': account, 'composerURL': origin + '/compose',
            'identitySelector': '#account', 'identityAttribute': 'data-id', 'expectedIdentity': 'alpha'})
        check('bind dedicated container', 'containerID' in bound, bound)
        containers[bound['containerID']] = 'Ops ' + account[:8]
        opened = call('POST', '/promotion/accounts/session', {
            'op': 'open', 'accountID': account, 'url': origin + '/login?who=alpha'})
        check('open login fixture', bool(opened.get('tabID')), opened)
        if opened.get('tabID'):
            helpers.wait_tab(opened['tabID'])

        first = call('POST', '/promotion/accounts/session', {'op': 'verify', 'accountID': account})
        check('first verify matches and records history',
              first.get('ok') and first.get('identityHistory', {}).get('changeKind') == 'first', first)
        h1 = history(account)
        check('history lists first observation',
              h1.get('ok') and h1.get('count') == 1 and h1['entries'][0]['changeKind'] == 'first'
              and h1['entries'][0]['stableID'] == '11'
              and h1['entries'][0]['source'] == 'discourse-session-and-visible-dom'
              and h1['entries'][0]['code'] == 'session-and-dom-matched'
              and h1['entries'][0]['currentBinding'] is True, h1)
        check('history response carries no private API fields',
              'private-token-marker' not in json.dumps(h1)
              and 'private@example' not in json.dumps(h1))
        second = call('POST', '/promotion/accounts/session', {'op': 'verify', 'accountID': account})
        h2 = history(account)
        check('same result within dedupe window stays one entry',
              second.get('ok') and h2.get('count') == 1 and h2['entries'][0]['changeKind'] == 'first', h2)

        Forum.mode = 'wrong'
        wrong = call('POST', '/promotion/accounts/session', {'op': 'verify', 'accountID': account})
        h3 = history(account)
        check('identity mismatch appends identity-mismatch',
              not wrong.get('ok') and wrong['observation']['code'] == 'session-identity-mismatch'
              and h3.get('count') == 2 and h3['entries'][0]['changeKind'] == 'identity-mismatch'
              and h3['entries'][0]['identityMatched'] is False
              and h3['entries'][0].get('stableID') is None, h3)
        Forum.mode = 'unavailable'
        unavailable = call('POST', '/promotion/accounts/session', {'op': 'verify', 'accountID': account})
        h4 = history(account)
        check('unavailable appends unavailable not mismatch',
              not unavailable.get('ok') and unavailable['observation']['code'] == 'session-identity-unavailable'
              and h4.get('count') == 3 and h4['entries'][0]['changeKind'] == 'unavailable', h4)
        Forum.mode = 'stable-new'
        recovered = call('POST', '/promotion/accounts/session', {'op': 'verify', 'accountID': account})
        h5 = history(account)
        check('matching after failure appends recovered',
              recovered.get('ok') and h5.get('count') == 4
              and h5['entries'][0]['changeKind'] == 'recovered'
              and h5['entries'][0]['stableID'] == '33', h5)
        Forum.mode = 'stable-newer'
        stable = call('POST', '/promotion/accounts/session', {'op': 'verify', 'accountID': account})
        h6 = history(account)
        check('stable ID change appends stable-id-changed',
              stable.get('ok') and h6.get('count') == 5
              and h6['entries'][0]['changeKind'] == 'stable-id-changed'
              and h6['entries'][0]['stableID'] == '44', h6)
        Forum.mode = 'normal'

        rebound = call('POST', '/promotion/accounts/session', {
            'op': 'bind', 'accountID': account, 'composerURL': origin + '/compose?alt=1',
            'identitySelector': '#account', 'identityAttribute': 'data-id', 'expectedIdentity': 'alpha'})
        check('rebind same origin', 'containerID' in rebound, rebound)
        verified = call('POST', '/promotion/accounts/session', {'op': 'verify', 'accountID': account})
        h7 = history(account)
        check('binding change appends binding-changed',
              verified.get('ok') and h7.get('count') == 6
              and h7['entries'][0]['changeKind'] == 'binding-changed'
              and h7['entries'][0]['currentBinding'] is True
              and h7['entries'][-1]['currentBinding'] is False, h7)

        limited = history(account, limit=2)
        check('limit returns newest entries only',
              limited.get('ok') and limited.get('count') == 2
              and limited['entries'][0]['id'] == h7['entries'][0]['id']
              and limited['entries'][1]['id'] == h7['entries'][1]['id'], limited)
        all_history = history()
        check('history without account filter contains account entries',
              all_history.get('ok') and any(e.get('accountID') == account for e in all_history.get('entries', [])))
        check('unknown account returns account-not-found',
              history(str(uuid.uuid4())).get('code') == 'account-not-found')
        check('invalid account UUID returns invalid-input',
              history('not-a-uuid').get('code') == 'invalid-input')
        check('clear without confirm rejected',
              call('POST', '/promotion/accounts/identity-history/clear', {'account': account}).get('code') == 'confirm-required')
        cleared = call('POST', '/promotion/accounts/identity-history/clear', {'account': account, 'confirm': True})
        after_clear = history(account)
        check('clear with confirm removes account history',
              cleared.get('ok') and cleared.get('removed') == 6 and after_clear.get('count') == 0, after_clear)

        # persistence across hermetic restart
        again = call('POST', '/promotion/accounts/session', {'op': 'verify', 'accountID': account})
        check('recreate history after clear', again.get('ok') and history(account).get('count') == 1)
        snap = call('GET', '/panel/snapshot?name=operationsidentityhistory&w=640&h=500')
        check('identity history renders offscreen',
              snap.get('width', 0) >= 640 and snap.get('height', 0) >= 500
              and pathlib.Path(snap.get('path', '/missing')).exists(), snap)
        state = call('GET', '/state')['startup']
        time.sleep(1.3)
        bundle = dev_bundle()
        restarted = subprocess.run(['bash', str(ROOT / 'tools/launch-hermetic.sh'),
                                    state['dataDir'], '--app', bundle], capture_output=True, text=True, timeout=60)
        check('restart same hermetic data', restarted.returncode == 0 and wait_bridge(20) is not None)
        startup2 = call('GET', '/state').get('startup', {})
        check('restart four hermetic gates', startup2.get('dataDir') == state['dataDir']
              and startup2.get('prefs') == 'isolated' and startup2.get('secrets') == 'file'
              and startup2.get('windowFrames') == 'blocked')
        persisted = history(account)
        check('history persists across restart',
              persisted.get('ok') and persisted.get('count') == 1
              and persisted['entries'][0]['changeKind'] == 'first', persisted)

        check('delete account clears local identity history',
              call('POST', '/promotion/accounts/manage', {'op': 'remove', 'id': account}).get('ok'))
        accounts.clear()
        check('deleted account history removed from all listing',
              all(e.get('accountID') != account for e in history().get('entries', [])))
        check('no platform POST occurred', Forum.writes == 0)
        print(str(sum(checks)) + '/' + str(len(checks)) + ' passed', flush=True)
        return 0 if all(checks) else 1
    finally:
        Forum.mode = 'normal'
        for ident in accounts:
            try:
                call('POST', '/promotion/accounts/manage', {'op': 'remove', 'id': ident})
            except Exception:
                pass
        try:
            for c in call('GET', '/containers').get('containers', []):
                if c.get('id') in containers and c.get('name') == containers[c['id']]:
                    call('POST', '/containers/remove', {'name': c['name']})
        except Exception:
            pass
        server.shutdown()
        server.server_close()


if __name__ == '__main__':
    sys.exit(main())
