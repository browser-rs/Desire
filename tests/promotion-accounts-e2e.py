#!/usr/bin/env python3
"""Account administration through the real store, hermetic bridge and renderer."""
import concurrent.futures
import importlib.util
import json
import pathlib
import shutil
import subprocess
import sys
import time
import uuid

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT/'tests'))
from e2e_guard import guard_single_dev_instance, dev_bundle, wait_bridge
spec = importlib.util.spec_from_file_location('account_helpers', ROOT/'tests/promotion-sessions-e2e.py')
helpers = importlib.util.module_from_spec(spec)
spec.loader.exec_module(helpers)
call = helpers.call
checks = []


def check(name, value, detail=''):
    checks.append(bool(value))
    print(('✓ ' if value else '✗ ') + name + ('' if value else ' '+str(detail)), flush=True)


def manage(op, **kwargs):
    return call('POST','/promotion/accounts/manage',{'op':op, **kwargs})


def main():
    if not guard_single_dev_instance():
        return 3
    prefix = 'accounts-' + uuid.uuid4().hex[:8]
    ids, posts, containers = [], [], {}
    try:
        def rows(**kwargs): return manage('list', query=prefix, **kwargs)['accounts']
        for platform in ['Discourse','V2EX']:
            check('create '+platform, manage('save',platform=platform,handle=prefix+platform,note=prefix)['ok'])
        accounts = rows()
        ids.extend(a['id'] for a in accounts)
        check('created distinct UUID records', len(accounts)==2 and len(set(ids))==2)
        a = next(a for a in accounts if a['platform']=='Discourse')
        ident = a['id']
        duplicate = manage('save',platform='discourse',handle=a['handle'].upper())
        check('duplicate rejected without merging', not duplicate['ok'] and len(rows())==2, duplicate)
        check('profile credentials rejected', not manage('save',platform='知乎',handle=prefix,url='https://user:secret@example.invalid')['ok'])
        check('empty identity rejected', not manage('save',platform=' ',handle=prefix)['ok'])
        check('platform filter exact', len(rows(platform='V2EX'))==1)
        check('case insensitive search', len(manage('list',query=prefix.upper())['accounts'])==2)
        call('POST','/promotion/account/metrics',{'idOrHandle':ident,'followers':12,'views':34})
        stale = manage('save',id=ident,revision=a['revision'],platform=a['platform'],handle=a['handle'],note=prefix)
        check('stale editor cannot overwrite new metrics', not stale['ok'] and 'account-changed' in stale.get('error',''), stale)
        a = next(a for a in rows() if a['id']==ident)
        origin = 'http://127.0.0.1:8877'
        binding = call('POST','/promotion/accounts/session',{'op':'bind','accountID':ident,'composerURL':origin+'/compose',
            'identitySelector':'#account','identityAttribute':'data-id','expectedIdentity':a['handle']})
        containers[binding['containerID']] = 'Ops '+ident[:8]
        saved = manage('save',id=ident,revision=a['revision'],platform=a['platform'],handle=a['handle'],note=prefix+' edited',url='https://example.invalid/profile')
        check('edit metadata succeeds', saved['ok'], saved)
        a = next(a for a in rows() if a['id']==ident)
        check('edit preserves metrics ID createdAt and binding', a['snapshots']==1 and a['latest']['followers']==12
              and a['sessionBound'] and a['createdAt']==accounts[0]['createdAt'], a)
        post = call('POST','/promotion/post',{'platform':'Discourse','title':prefix,'body':'management fixture','status':'draft'})['id']
        posts.append(post)
        review = call('POST','/promotion/publication',{'op':'plan','postID':post,'accountID':ident,'categoryID':1})['attempt']
        check('pause account', manage('active',id=ident,active=False)['ok'])
        paused = next(a for a in rows() if a['id']==ident)
        check('pause keeps binding and hides from active filter', not paused['isActive'] and paused['sessionBound']
              and all(x['id']!=ident for x in rows(includeInactive=False)))
        check('paused session cannot open', not call('POST','/promotion/accounts/session',{'op':'open','accountID':ident})['ok'])
        check('paused draft cannot prepare', not call('POST','/promotion/publish/prepare',{'id':post,'accountID':ident})['ok'])
        check('resume account', manage('active',id=ident,active=True)['ok'])
        denied = call('POST','/promotion/publication',{'op':'approve-fixture','attemptID':review['id'],'reviewedHash':review['contentHash']})
        check('resume cannot revive old review approval', 'review-snapshot-changed' in str(denied), denied)
        a = next(a for a in rows() if a['id']==ident)
        renamed = manage('save',id=ident,revision=a['revision'],platform=a['platform'],handle=prefix+'renamed',note='',url='')
        check('rename account', renamed['ok'], renamed)
        a = next(a for a in rows() if a['id']==ident)
        check('rename clears binding and allows clearing fields', not a['sessionBound'] and a['note']=='' and 'url' not in a and a['snapshots']==1, a)
        check('rename retains browser container', any(c['id']==binding['containerID'] for c in call('GET','/containers')['containers']))
        other = next(x for x in rows() if x['id'] != ident)
        other_binding = call('POST','/promotion/accounts/session',{'op':'bind','accountID':other['id'],'composerURL':origin+'/compose',
            'identitySelector':'#account','expectedIdentity':other['handle']})
        containers[other_binding['containerID']] = 'Ops '+other['id'][:8]
        check('explicit unbind through manager', manage('unbind',id=other['id'])['ok']
              and not next(x for x in rows() if x['id']==other['id'])['sessionBound'])
        check('explicit unbind retains container', any(c['id']==other_binding['containerID'] for c in call('GET','/containers')['containers']))
        manage('active',id=other['id'],active=False)
        snap = call('GET','/panel/snapshot?name=operationsaccounts&w=1000&h=720')
        check('account manager renders offscreen', snap.get('width',0)>=1000 and snap.get('accounts',0)>=2 and pathlib.Path(snap.get('path','/missing')).exists(), snap)
        if snap.get('path'):
            shutil.copy2(snap['path'],'/tmp/desire-accounts-preview.png')
        state = call('GET','/state')['startup']
        bundle = dev_bundle()
        restarted = subprocess.run(['bash',str(ROOT/'tools/launch-hermetic.sh'),state['dataDir'],'--app',bundle],capture_output=True,text=True,timeout=60)
        check('restart same hermetic data', restarted.returncode==0 and wait_bridge(20) is not None)
        after = next(a for a in rows() if a['id']==ident)
        check('paused state persists across restart', not next(x for x in rows() if x['id']==other['id'])['isActive'])
        check('account edits persist across restart', after['handle']==prefix+'renamed' and after['snapshots']==1 and not after['sessionBound'], after)
        startup = call('GET','/state')['startup']
        check('restart four hermetic gates', startup['dataDir']==state['dataDir'] and startup['prefs']=='isolated'
              and startup['secrets']=='file' and startup['windowFrames']=='blocked')
        check('remove account', manage('remove',id=ident)['ok'])
        check('removed account absent', all(a['id']!=ident for a in rows()))
        check('stale edit cannot recreate deleted account', not manage('save',id=ident,revision=after['revision'],platform='Discourse',handle=prefix+'renamed')['ok'])
        check('remove retains receipt history', any(a['id']==review['id'] for a in call('GET','/promotion/publications')['attempts']))
        check('invalid ID rejected', not manage('active',id='invalid',active=False)['ok'])
        print(str(sum(checks))+'/'+str(len(checks))+' passed',flush=True)
        return 0 if all(checks) else 1
    finally:
        for ident in ids: call('POST','/promotion/account/remove',{'id':ident})
        for ident in posts: call('POST','/promotion/post/remove',{'id':ident})
        for c in call('GET','/containers').get('containers',[]):
            if c.get('id') in containers and c.get('name')==containers[c['id']]:call('POST','/containers/remove',{'name':c['name']})


if __name__=='__main__':sys.exit(main())
