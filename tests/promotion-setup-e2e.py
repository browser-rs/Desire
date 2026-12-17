#!/usr/bin/env python3
"""Guided session setup: draft fences, guarded save, sign-in and observation."""
import http.server
import importlib.util
import pathlib
import shutil
import sys
import threading
import uuid

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT/'tests'))
from e2e_guard import guard_single_dev_instance
spec = importlib.util.spec_from_file_location('setup_fixture', ROOT/'tests/promotion-identity-e2e.py')
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
call = module.call
checks = []


def check(name, condition, detail=''):
    checks.append(bool(condition))
    print(('✓ ' if condition else '✗ ')+name+('' if condition else ' '+str(detail)), flush=True)


def main():
    if not guard_single_dev_instance(): return 3
    server = http.server.ThreadingHTTPServer(('127.0.0.1',0), module.Forum)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    origin = 'http://127.0.0.1:'+str(server.server_port)
    name = 'setup-'+uuid.uuid4().hex[:8]
    account = call('POST','/promotion/account',{'platform':'Discourse','handle':name})['account']['id']
    containers = {}
    post = None
    try:
        def setup(action='status', baseline=None, **kwargs):
            data = {'op':'setup','action':action,'accountID':account,**kwargs}
            if baseline is not None:
                data.update(expectedBindingHash=baseline['bindingHash'],expectedAccountRevision=baseline['accountRevision'])
            return call('POST','/promotion/accounts/session',data)

        def bindings():
            rows = call('GET','/promotion/accounts/sessions')['sessions']
            for r in rows:
                if r['accountID']==account: containers[r['containerID']] = 'Ops '+account[:8]
            return next((r for r in rows if r['accountID']==account), None)

        draft = {'composerURL':origin+'/compose','identitySelector':'#account','identityAttribute':'data-id','expectedIdentity':name}
        initial = setup()
        check('unbound setup needs save', initial['code']=='setup-needs-save' and not initial['canUseSavedBinding'])
        check('write requires explicit revision guards', 'setup-guards-required' in setup('save',**draft).get('error',''))
        check('unbound open is blocked', not setup('open',initial)['ok'])
        saved = setup('save',initial,**draft)
        check('guided save creates binding', saved['ok'] and saved['canUseSavedBinding'], saved)
        binding = bindings()
        check('save uses a dedicated container', bool(binding))
        before_tabs = len(call('GET','/state')['tabs'])
        dirty = setup(baseline=saved,expectedIdentity='different-user')
        check('unsaved draft cannot claim ready', dirty['code']=='setup-needs-save' and not dirty['canUseSavedBinding'])
        check('unsaved draft cannot open old binding', not setup('open',saved,expectedIdentity='different-user')['ok'])
        check('unsaved draft cannot verify old binding', not setup('verify',saved,expectedIdentity='different-user')['ok'])
        check('blocked draft does not open tabs', len(call('GET','/state')['tabs'])==before_tabs)
        missing_login = setup('verify',saved)
        check('not signed in reports failed observation', not missing_login['ok'] and not missing_login.get('observation',{}).get('identityMatched'), missing_login)
        opened = setup('open',saved)
        check('saved setup opens account tab', opened['ok'] and bool(opened.get('tabID')), opened)
        module.helpers.known_tabs[opened['tabID']] = opened['index']
        # Sign in only on the loopback fixture using the account's own data store.
        logged = call('POST','/promotion/accounts/session',{'op':'open','accountID':account,'url':origin+'/login?who='+name})
        module.helpers.known_tabs[logged['tabID']] = logged['index']
        module.helpers.wait_tab(logged['tabID'])
        verified = setup('verify',saved)
        check('guided identity check succeeds after sign-in', verified['ok'] and verified['observation']['identityMatched'], verified)
        check('guided check reports API and DOM provenance', verified['observation']['source']=='discourse-session-and-visible-dom')
        post = call('POST','/promotion/post',{'platform':'Discourse','title':name,'body':'setup fixture','status':'draft'})['id']
        review = call('POST','/promotion/publication',{'op':'plan','accountID':account,'postID':post,'categoryID':1})['attempt']
        noop = setup('save',saved,**draft)
        check('unchanged save preserves binding hash', noop['bindingHash']==saved['bindingHash'])
        same_review = call('POST','/promotion/publication',{'op':'plan','accountID':account,'postID':post,'categoryID':1})['attempt']
        check('unchanged save preserves review identity', same_review['id']==review['id'] and same_review['contentHash']==review['contentHash'])
        normalized = setup('save',noop,**{k:' '+v+' ' for k,v in draft.items()})
        check('trimmed equivalent save is idempotent', normalized['ok'] and normalized['bindingHash']==saved['bindingHash'], normalized)
        snap = call('GET','/panel/snapshot?name=operationsaccounts&tab='+account+'&w=680&h=900')
        check('guided setup renders offscreen', snap.get('width',0)>=680 and pathlib.Path(snap.get('path','/missing')).exists(), snap)
        if snap.get('path'): shutil.copy2(snap['path'],'/tmp/desire-setup-preview.png')
        call('POST','/promotion/accounts/session',{'op':'bind','accountID':account,**{**draft,'identitySelector':'#changed'}})
        replacement = bindings()
        stale = setup('save',saved,**draft)
        check('stale editor cannot overwrite new binding', not stale['ok'] and 'setup-binding-changed' in stale['error'], stale)
        check('replacement binding unchanged by stale save', bindings()['bindingHash']==replacement['bindingHash'])
        check('stale editor cannot open replacement identity', not setup('open',saved)['ok'])
        fresh = setup()
        restored = setup('save',fresh,**draft)
        check('reopened setup can save fresh configuration', restored['ok'], restored)
        call('POST','/promotion/account',{'platform':'Discourse','handle':name,'note':'updated elsewhere'})
        changed = setup('save',restored,**draft)
        check('account revision change blocks stale setup', not changed['ok'] and 'setup-account-changed' in changed['error'], changed)
        fresh = setup()
        call('POST','/promotion/accounts/session',{'op':'unbind','accountID':account})
        check('unbind blocks stale editor resurrection', not setup('save',fresh,**draft)['ok'] and bindings() is None)
        check('all setup actions zero platform POST', module.Forum.writes==0)
        print(str(sum(checks))+'/'+str(len(checks))+' passed',flush=True)
        return 0 if all(checks) else 1
    finally:
        call('POST','/promotion/account/remove',{'id':account})
        if post: call('POST','/promotion/post/remove',{'id':post})
        for c in call('GET','/containers').get('containers',[]):
            if c.get('id') in containers and c.get('name')==containers[c['id']]:call('POST','/containers/remove',{'name':c['name']})
        server.shutdown(); server.server_close()


if __name__=='__main__':sys.exit(main())
