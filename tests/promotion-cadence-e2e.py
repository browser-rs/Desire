#!/usr/bin/env python3
"""Hermetic promotion cadence guard E2E (v0.9.41 P-13).

Loopback Discourse fixture reused from promotion-publication-e2e: validates
local policy CRUD, rolling usage, create/approve rechecks, fail-closed config
reset, and the snapshot fixture. No external network.
"""
import importlib.util
import json
import pathlib
import subprocess
import sys
import threading
import time
import uuid

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / 'tests'))
from e2e_guard import guard_single_dev_instance, instance_data_dir, dev_bundle, wait_bridge

spec = importlib.util.spec_from_file_location(
    'publication_fixture', ROOT / 'tests/promotion-publication-e2e.py')
pub = importlib.util.module_from_spec(spec)
spec.loader.exec_module(pub)
call, wait_tab = pub.call, pub.wait_tab
Forum = pub.Forum
checks, accounts, posts, containers = [], [], [], {}
sentinel = 'CADENCE-SENTINEL-' + uuid.uuid4().hex


def check(name, cond, detail=''):
    checks.append(bool(cond))
    print(('✓ ' if cond else '✗ ') + name + ('' if cond else ' ' + str(detail)), flush=True)


def cad_get(account):
    return call('GET', '/promotion/cadence?accountID=' + account)


def cad_set(account, max24, max7, interval):
    return call('POST', '/promotion/cadence', {
        'action': 'set', 'accountID': account, 'maxPer24Hours': max24,
        'maxPer7Days': max7, 'minIntervalMinutes': interval})


def attempts_count():
    return len(call('GET', '/promotion/publications').get('attempts', []))


def make_post(title_prefix):
    title = title_prefix + '-' + uuid.uuid4().hex[:8]
    post = call('POST', '/promotion/post', {
        'platform': 'Discourse', 'title': title,
        'body': 'Cadence fixture body ' + sentinel, 'status': 'draft'})['id']
    posts.append(post)
    return post, title


def main():
    if not guard_single_dev_instance():
        return 3
    startup = call('GET', '/state').get('startup', {})
    isolated = (startup.get('prefs') == 'isolated' and startup.get('secrets') == 'file'
                and startup.get('windowFrames') == 'blocked' and bool(startup.get('dataDir')))
    if not isolated:
        print('EnvSkip: cadence checks require hermetic prefs/secrets/window frames/dataDir')
        return 3
    check('startup isolation gates verified before mutations', isolated)
    data_dir = instance_data_dir()
    Forum.data_dir = data_dir
    bundle = dev_bundle()
    server = pub.http.server.ThreadingHTTPServer(('127.0.0.1', 0), Forum)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    origin = f'http://127.0.0.1:{server.server_port}'
    restarted = False
    try:
        account = call('POST', '/promotion/account', {
            'platform': 'Discourse', 'handle': 'alpha'})['account']['id']
        accounts.append(account)
        bound = call('POST', '/promotion/accounts/session', {
            'op': 'bind', 'accountID': account, 'composerURL': origin + '/',
            'identitySelector': '#account', 'identityAttribute': 'data-id',
            'expectedIdentity': 'alpha'})
        if bound.get('containerID'):
            containers[bound['containerID']] = 'Ops ' + account[:8]
        opened = call('POST', '/promotion/accounts/session', {
            'op': 'open', 'accountID': account, 'url': origin + '/login?who=alpha'})
        wait_tab(opened['tabID'])

        initial = cad_get(account)
        check('initial preview is unconfigured and allowed',
              initial.get('ok') is True and initial.get('configured') is False
              and initial.get('allowed') is True and initial.get('usage', {}).get('used24h') == 0,
              initial)
        missing = call('GET', '/promotion/cadence')
        check('GET without accountID fails invalid request',
              missing.get('ok') is False and missing.get('code') == 'account-id-required', missing)
        unknown_id = call('GET', '/promotion/cadence?accountID=' + str(uuid.uuid4()))
        check('GET unknown account fails account-not-found',
              unknown_id.get('ok') is False and unknown_id.get('code') == 'account-not-found', unknown_id)

        bad_range = cad_set(account, 0, 20, 30)
        check('set rejects out-of-range daily limit with reason',
              bad_range.get('ok') is False and bad_range.get('code') == 'invalid-cadence-policy'
              and bad_range.get('reason') == 'max-per-24-out-of-range', bad_range)
        bad_relation = cad_set(account, 10, 5, 30)
        check('set rejects weekly below daily',
              bad_relation.get('ok') is False and bad_relation.get('code') == 'invalid-cadence-policy'
              and bad_relation.get('reason') == 'max-per-7-below-max-24', bad_relation)
        bad_type = call('POST', '/promotion/cadence', {
            'action': 'set', 'accountID': account, 'maxPer24Hours': '5',
            'maxPer7Days': 20, 'minIntervalMinutes': 30})
        check('set rejects non-integer values with invalid-input',
              bad_type.get('ok') is False and bad_type.get('code') == 'invalid-input', bad_type)
        check('invalid writes leave policy unconfigured and attempts untouched',
              cad_get(account).get('configured') is False and attempts_count() == 0)

        valid = cad_set(account, 5, 20, 0)
        policy = valid.get('policy', {})
        check('valid set persists policy and returns preview',
              valid.get('ok') is True and valid.get('configured') is True
              and policy.get('maxPer24Hours') == 5 and policy.get('maxPer7Days') == 20
              and policy.get('minIntervalMinutes') == 0, valid)

        post1, title1 = make_post('cadence-ok')
        Forum.modes[title1] = 'ok'
        planned = pub.plan(post1, account)
        check('create allowed under initial policy', planned.get('ok') is True, planned)
        approved = pub.approve(planned['attempt'])
        attempt = approved.get('attempt', {})
        check('approved topic verifies with submittedAt timestamp',
              approved.get('ok') is True and attempt.get('state') == 'verified'
              and isinstance(attempt.get('submittedAt'), (int, float))
              and bool(attempt.get('submittedAtISO')), approved)
        check('Forum received exactly one submit', Forum.calls == 1, Forum.calls)
        usage1 = cad_get(account)
        u1 = usage1.get('usage', {})
        check('preview reports rolling usage after first publication',
              usage1.get('allowed') is True and u1.get('used24h') == 1 and u1.get('used7d') == 1
              and u1.get('remaining24h') == 4 and u1.get('remaining7d') == 19
              and isinstance(u1.get('lastSubmittedAt'), (int, float)), usage1)
        check('preview never returns post body/title sentinel',
              sentinel not in json.dumps(usage1) and title1 not in json.dumps(usage1)
              and 'body' not in json.dumps(usage1), usage1)

        interval_policy = cad_set(account, 5, 20, 60)
        iu = interval_policy.get('usage', {})
        check('minimum interval blocks with next allowed time',
              interval_policy.get('ok') is True and interval_policy.get('allowed') is False
              and interval_policy.get('code') == 'cadence-interval'
              and u1.get('lastSubmittedAt', 0) is not None
              and abs(iu.get('nextAllowedAt', 0) - (u1.get('lastSubmittedAt', 0) + 3600)) < 2,
              interval_policy)
        post2, title2 = make_post('cadence-interval-blocked')
        before_attempts = attempts_count()
        blocked_plan = pub.plan(post2, account)
        nested = blocked_plan.get('cadence', {})
        check('create is blocked by interval without appending attempt',
              blocked_plan.get('ok') is False and blocked_plan.get('code') == 'cadence-interval'
              and 'Error: cadence-interval' in blocked_plan.get('error', '')
              and nested.get('allowed') is False and nested.get('code') == 'cadence-interval'
              and attempts_count() == before_attempts, blocked_plan)

        cleared = call('POST', '/promotion/cadence', {
            'action': 'clear', 'accountID': account})
        check('clear restores allowed state',
              cleared.get('ok') is True and cleared.get('configured') is False
              and cleared.get('allowed') is True, cleared)
        pending = pub.plan(post2, account)
        check('create allowed after clear', pending.get('ok') is True
              and pending.get('attempt', {}).get('state') == 'needsApproval', pending)

        strict = cad_set(account, 5, 20, 1440)
        check('strict interval preview blocks', strict.get('allowed') is False
              and strict.get('code') == 'cadence-interval', strict)
        before_calls = Forum.calls
        before_attempts = attempts_count()
        rechecked = pub.approve(pending['attempt'])
        re_attempt = rechecked.get('attempt', {})
        check('approve rechecks cadence and invalidates plan',
              rechecked.get('ok') is False and rechecked.get('code') == 'cadence-interval'
              and re_attempt.get('state') == 'invalidated'
              and re_attempt.get('code') == 'cadence-interval', rechecked)
        check('approve cadence block performs zero POST and zero append',
              Forum.calls == before_calls and attempts_count() == before_attempts,
              (Forum.calls, before_calls, attempts_count(), before_attempts))

        call('POST', '/promotion/cadence', {'action': 'clear', 'accountID': account})
        post3, title3 = make_post('cadence-reject')
        Forum.modes[title3] = 'reject'
        p3 = pub.plan(post3, account)
        r3 = pub.approve(p3['attempt'])
        check('fixture rejection recorded rejected', r3.get('attempt', {}).get('state') == 'rejected', r3)
        after_reject = cad_get(account).get('usage', {})
        check('rejected attempt does not consume quota', after_reject.get('used24h') == 1
              and after_reject.get('used7d') == 1, after_reject)

        post4, title4 = make_post('cadence-unknown')
        Forum.modes[title4] = 'disconnect'
        p4 = pub.plan(post4, account)
        r4 = pub.approve(p4['attempt'])
        check('lost acknowledge recorded outcomeUnknown',
              r4.get('attempt', {}).get('state') == 'outcomeUnknown', r4)
        after_unknown = cad_get(account).get('usage', {})
        check('outcomeUnknown is counted conservatively', after_unknown.get('used24h') == 2
              and after_unknown.get('used7d') == 2, after_unknown)

        daily = cad_set(account, 2, 20, 0)
        du = daily.get('usage', {})
        check('daily cap blocks with zero remaining and next release',
              daily.get('allowed') is False and daily.get('code') == 'cadence-daily-limit'
              and du.get('used24h') == 2 and du.get('remaining24h') == 0
              and du.get('blockedBy') == ['cadence-daily-limit']
              and isinstance(du.get('nextAllowedAt'), (int, float)), daily)
        post5, title5 = make_post('cadence-daily-blocked')
        before_attempts = attempts_count()
        blocked_daily = pub.plan(post5, account)
        check('create blocked at daily cap without new attempt',
              blocked_daily.get('ok') is False and blocked_daily.get('code') == 'cadence-daily-limit'
              and attempts_count() == before_attempts, blocked_daily)

        call('POST', '/promotion/cadence', {'action': 'clear', 'accountID': account})
        Forum.modes[title5] = 'moderation'
        p5 = pub.plan(post5, account)
        r5 = pub.approve(p5['attempt'])
        check('fixture moderation recorded pendingModeration',
              r5.get('attempt', {}).get('state') == 'pendingModeration', r5)
        after_mod = cad_get(account).get('usage', {})
        check('pendingModeration is counted', after_mod.get('used24h') == 3, after_mod)

        both = cad_set(account, 3, 3, 0)
        check('combined daily/weekly cap reports stable primary order',
              both.get('allowed') is False and both.get('code') == 'cadence-daily-limit'
              and both.get('usage', {}).get('blockedBy') == ['cadence-daily-limit', 'cadence-weekly-limit'],
              both)

        call('POST', '/promotion/cadence', {'action': 'clear', 'accountID': account})
        persisted = cad_set(account, 4, 20, 30)
        check('policy persisted before corruption test', persisted.get('configured') is True, persisted)
        cadence_file = pathlib.Path(data_dir) / 'storage/promotion.cadence.local.json'
        check('cadence policy file exists at documented path', cadence_file.exists(), str(cadence_file))
        cadence_file.write_text('{not-json', encoding='utf-8')
        restart = subprocess.run(
            ['bash', str(ROOT / 'tools/launch-hermetic.sh'), data_dir, '--app', bundle],
            cwd=ROOT, capture_output=True, text=True, timeout=60)
        restarted = True
        check('hermetic restart succeeded', restart.returncode == 0 and wait_bridge(15) is not None,
              restart.stderr[-300:])
        after_startup = call('GET', '/state').get('startup', {})
        check('restart preserves hermetic isolation',
              after_startup.get('dataDir') == data_dir and after_startup.get('prefs') == 'isolated'
              and after_startup.get('secrets') == 'file' and after_startup.get('windowFrames') == 'blocked',
              after_startup)
        corrupt = cad_get(account)
        check('corrupt config fails closed with configUnreadable',
              corrupt.get('ok') is True and corrupt.get('configUnreadable') is True
              and corrupt.get('allowed') is False and corrupt.get('code') == 'cadence-config-unreadable',
              corrupt)
        post6, title6 = make_post('cadence-corrupt-blocked')
        before_attempts = attempts_count()
        corrupt_plan = pub.plan(post6, account)
        check('create fails closed while config unreadable',
              corrupt_plan.get('ok') is False and corrupt_plan.get('code') == 'cadence-config-unreadable'
              and attempts_count() == before_attempts, corrupt_plan)
        no_confirm = call('POST', '/promotion/cadence', {
            'action': 'reset-config', 'accountID': account})
        check('reset-config requires explicit confirm',
              no_confirm.get('ok') is False and no_confirm.get('code') == 'confirm-required', no_confirm)
        reset = call('POST', '/promotion/cadence', {
            'action': 'reset-config', 'accountID': account, 'confirm': True})
        check('confirmed reset recovers config',
              reset.get('ok') is True and reset.get('configUnreadable') is False
              and reset.get('allowed') is True, reset)
        recovered = cad_get(account)
        check('preview allowed after reset', recovered.get('ok') is True
              and recovered.get('configUnreadable') is False and recovered.get('allowed') is True,
              recovered)

        p6 = pub.plan(post6, account)
        check('create works again after reset', p6.get('ok') is True
              and p6.get('attempt', {}).get('state') == 'needsApproval', p6)

        snap = call('GET', '/panel/snapshot?name=promotioncadence')
        png_path = snap.get('path', '')
        png_ok = False
        if png_path and pathlib.Path(png_path).exists():
            data = pathlib.Path(png_path).read_bytes()
            png_ok = data[:8] == b'\x89PNG\r\n\x1a\n' and len(data) > 5000
        check('promotioncadence snapshot produces a valid PNG',
              png_ok and snap.get('width', 0) > 0 and snap.get('height', 0) > 0, snap)

        print(f'promotion-cadence: {sum(checks)}/{len(checks)}', flush=True)
        return 0 if all(checks) else 1
    finally:
        try:
            for acc in accounts:
                try:
                    call('POST', '/promotion/cadence', {
                        'action': 'reset-config', 'accountID': acc, 'confirm': True})
                except Exception:
                    pass
                try:
                    call('POST', '/promotion/account/remove', {'id': acc})
                except Exception:
                    pass
            for post in posts:
                try:
                    call('POST', '/promotion/post/remove', {'id': post})
                except Exception:
                    pass
            for c in call('GET', '/containers').get('containers', []):
                if c.get('id') in containers and c.get('name') == containers[c['id']]:
                    try:
                        call('POST', '/containers/remove', {'name': c['name']})
                    except Exception:
                        pass
        finally:
            server.shutdown()
            server.server_close()


if __name__ == '__main__':
    raise SystemExit(main())
