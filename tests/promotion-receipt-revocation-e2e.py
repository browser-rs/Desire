#!/usr/bin/env python3
"""Delayed readback must not verify a revoked account context. Loopback only."""
import concurrent.futures
import http.server
import importlib.util
import pathlib
import sys
import threading
import uuid

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT/'tests'))
from e2e_guard import guard_single_dev_instance
spec = importlib.util.spec_from_file_location('revoke_fixture',ROOT/'tests/promotion-publication-e2e.py')
fixture = importlib.util.module_from_spec(spec)
spec.loader.exec_module(fixture)
call = fixture.call
checks = []


def check(name, ok, detail=''):
    checks.append(bool(ok))
    print(('✓ ' if ok else '✗ ')+name+('' if ok else ' '+str(detail)),flush=True)


class Forum(fixture.Forum):
    records = {}
    modes = {}
    calls = 0
    before_send = []
    public_cookie_headers = []
    delay_title = ''
    object_reads = 0
    get_started = threading.Event()
    release_get = threading.Event()
    slow_started = threading.Event()
    release_slow = threading.Event()

    def do_GET(self):
        if self.path.startswith('/posts/'):
            type(self).object_reads += 1
            ident = int(self.path.rsplit('/',1)[1].split('.')[0])
            row = type(self).records.get(ident,{})
            if row.get('title') == type(self).delay_title:
                type(self).get_started.set()
                type(self).release_get.wait(10)
        super().do_GET()


def main():
    if not guard_single_dev_instance(): return 3
    server = http.server.ThreadingHTTPServer(('127.0.0.1',0),Forum)
    threading.Thread(target=server.serve_forever,daemon=True).start()
    origin = 'http://127.0.0.1:'+str(server.server_port)
    Forum.data_dir = call('GET','/state')['startup']['dataDir']
    marker = 'receipt-revoke-'+uuid.uuid4().hex[:8]
    account, posts, containers = None, [], {}
    try:
        created = call('POST','/promotion/accounts/manage',{'op':'save','platform':'Discourse','handle':'alpha','note':marker})
        if not created.get('ok'):
            print('EnvSkip: fixture identity already exists; no existing account modified')
            return 3
        account = next(a['id'] for a in call('POST','/promotion/accounts/manage',{'op':'list','query':marker})['accounts'] if a['note']==marker)

        def bind():
            row = call('POST','/promotion/accounts/session',{'op':'bind','accountID':account,'composerURL':origin+'/compose',
                'identitySelector':'#account','identityAttribute':'data-id','expectedIdentity':'alpha'})
            containers[row['containerID']] = 'Ops '+account[:8]
            login = call('POST','/promotion/accounts/session',{'op':'open','accountID':account,'url':origin+'/login?who=alpha'})
            fixture.wait_tab(login['tabID'])

        def make(mode):
            title = marker+'-'+mode
            post = call('POST','/promotion/post',{'platform':'Discourse','title':title,'body':'Revocation fixture body','status':'draft'})['id']
            posts.append(post)
            a = call('POST','/promotion/publication',{'op':'plan','accountID':account,'postID':post,'categoryID':1})['attempt']
            Forum.modes[title] = mode
            return a

        def approve(a):
            return call('POST','/promotion/publication',{'op':'approve-fixture','attemptID':a['id'],'reviewedHash':a['contentHash']})

        def post_is_draft(a):
            return next(p['status'] for p in call('GET','/promotion/state')['posts'] if p['id']==a['postID'])=='draft'

        bind()
        a = make('disconnect')
        check('lost ack starts unknown',approve(a)['attempt']['state']=='outcomeUnknown')
        record = next(r for r in Forum.records.values() if r['title']==a['title'])
        Forum.delay_title = a['title']
        count = Forum.calls
        with concurrent.futures.ThreadPoolExecutor(max_workers=1) as pool:
            future = pool.submit(call,'POST','/promotion/publication',{'op':'reconcile','attemptID':a['id'],'candidatePostID':record['id']})
            check('reconciliation GET in flight',Forum.get_started.wait(10))
            call('POST','/promotion/accounts/manage',{'op':'active','id':account,'active':False})
            Forum.release_get.set()
            result = future.result(timeout=20)['attempt']
        check('pause during GET does not verify',result['state']=='outcomeUnknown' and result['code']=='receipt-context-changed',result)
        check('revoked reconciliation ledger remains unknown',result['ledgerStatus']=='unknown')
        check('wrong-time evidence does not publish draft',post_is_draft(a))
        check('revoked reconciliation never resends',Forum.calls==count)
        call('POST','/promotion/accounts/manage',{'op':'active','id':account,'active':True})
        reads = Forum.object_reads
        again = call('POST','/promotion/publication',{'op':'reconcile','attemptID':a['id'],'candidatePostID':record['id']})
        check('resume does not revive stale attempt',not again['ok'] and Forum.object_reads==reads and Forum.calls==count,again)

        Forum.get_started.clear(); Forum.release_get.clear()
        a = make('ok')
        Forum.delay_title = a['title']
        count = Forum.calls
        with concurrent.futures.ThreadPoolExecutor(max_workers=1) as pool:
            future = pool.submit(approve,a)
            check('immediate-submit readback GET in flight',Forum.get_started.wait(10))
            call('POST','/promotion/accounts/session',{'op':'unbind','accountID':account})
            Forum.release_get.set()
            result = future.result(timeout=20)['attempt']
        check('unbind during submit readback does not verify',result['state']=='outcomeUnknown' and result['code']=='receipt-context-changed',result)
        check('real submitted object references retained',isinstance(result.get('remotePostID'),int) and isinstance(result.get('remoteTopicID'),int))
        check('submitted but revoked result stays draft and ledger unknown',post_is_draft(a) and result['ledgerStatus']=='unknown')
        approve(a)
        check('unknown attempt cannot be resubmitted',Forum.calls==count+1)

        bind()
        a = make('slow')
        reads, count = Forum.object_reads, Forum.calls
        with concurrent.futures.ThreadPoolExecutor(max_workers=1) as pool:
            future = pool.submit(approve,a)
            check('submission accepted but response delayed',Forum.slow_started.wait(10))
            call('POST','/promotion/accounts/manage',{'op':'remove','id':account})
            Forum.release_slow.set()
            result = future.result(timeout=20)['attempt']
        check('deletion before readback skips object GET',Forum.object_reads==reads)
        check('deleted account cannot verify late submission',result['state']=='outcomeUnknown' and result['code']=='receipt-context-changed',result)
        check('deleted account keeps unknown journal and draft',result['ledgerStatus']=='unknown' and post_is_draft(a))
        check('only explicitly approved fixture submissions occurred',Forum.calls==count+1 and Forum.calls==3)
        check('all submissions had durable started journal',all(Forum.before_send) and len(Forum.before_send)==3)
        print(str(sum(checks))+'/'+str(len(checks))+' passed',flush=True)
        return 0 if all(checks) else 1
    finally:
        Forum.release_get.set();Forum.release_slow.set()
        if account:call('POST','/promotion/account/remove',{'id':account})
        for ident in posts:call('POST','/promotion/post/remove',{'id':ident})
        for c in call('GET','/containers').get('containers',[]):
            if c.get('id') in containers and c.get('name')==containers[c['id']]:call('POST','/containers/remove',{'name':c['name']})
        server.shutdown();server.server_close()


if __name__=='__main__':sys.exit(main())
