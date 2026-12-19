#!/usr/bin/env python3
"""Resident queue pending dedupe + per-source quota E2E (v0.9.41 W-13).

Hermetic loopback only: duplicate-queued/source-queue-limit/queue-full,
cancel-then-reenqueue, legacy Entry JSON load after restart, snapshot PNG.
"""
import json
import os
import pathlib
import subprocess
import sys
import time
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / 'tests'))
from e2e_guard import (guard_single_dev_instance, instance_data_dir,
                       dev_bundle, wait_bridge)

BASE = 'http://127.0.0.1:8799'
OPENER = urllib.request.build_opener(urllib.request.ProxyHandler({}))
checks = []


def ok(label, cond, detail=''):
    checks.append(bool(cond))
    print(('✓ ' if cond else '✗ ') + label
          + ('' if cond else f' — {str(detail)[:400]}'), flush=True)


def call(method, path, body=None, timeout=120):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={'Content-Type': 'application/json'} if data else {})
    with OPENER.open(req, timeout=timeout) as resp:
        raw = resp.read().decode()
    return json.loads(raw) if raw else {}


def queue():
    return call('GET', '/resident/queue')


def clear_queue():
    call('POST', '/resident/queue/debug', {'action': 'clear'})


def main():
    if not guard_single_dev_instance():
        return 3
    startup = call('GET', '/state').get('startup') or {}
    if startup.get('prefs') != 'isolated' or not instance_data_dir():
        print('EnvSkip: requires hermetic instance')
        return 3
    tag = f'w13-{int(time.time())}'
    try:
        clear_queue()
        secret = f'PROMPT-SECRET-{tag}'
        first = call('POST', '/resident/queue/simulate', {'entries': [
            {'title': f'Dedupe A {tag}', 'prompt': secret,
             'sourceKey': f'scheduled:weekly-{tag}', 'dedupeKey': f'rq-dup-{tag}'},
            {'title': f'Dedupe B {tag}', 'prompt': secret,
             'sourceKey': f'scheduled:weekly-{tag}', 'dedupeKey': f'rq-dup-{tag}'},
        ]})
        first_ids = first.get('ids') or []
        ok('same-batch duplicate rejected as duplicate-queued',
           first.get('ok') is False and first.get('code') == 'duplicate-queued'
           and len(first_ids) == 1 and first.get('existingID') == first_ids[0], first)
        q1 = queue()
        items1 = q1.get('items') or []
        ok('rejected duplicate adds no second queue entry',
           q1.get('count') == 1 and len(items1) == 1
           and q1.get('perSourceCap') == 5
           and (q1.get('sourceCounts') or {}).get(f'scheduled:weekly-{tag}') == 1,
           q1)
        ok('queue response never echoes prompt sentinel',
           secret not in json.dumps(first) and secret not in json.dumps(q1))
        item1 = items1[0]
        ok('queue row exposes sourceKey/dedupeKey metadata',
           item1.get('sourceKey') == f'scheduled:weekly-{tag}'
           and item1.get('dedupeKey') == f'rq-dup-{tag}', item1)
        ok('queue response exposes global capacity and ordered row state',
           q1.get('cap') == 50 and q1.get('paused') is False
           and item1.get('position') == 1 and item1.get('state') == 'queued'
           and item1.get('stale') is False and item1.get('cancellable') is True,
           (q1.get('cap'), q1.get('paused'), item1))

        across = call('POST', '/resident/queue/simulate', {'entries': [
            {'title': f'Dedupe C {tag}', 'prompt': secret,
             'sourceKey': f'event:other-{tag}', 'dedupeKey': f'rq-dup-{tag}'}]})
        ok('cross-source same dedupeKey still duplicate',
           across.get('ok') is False and across.get('code') == 'duplicate-queued'
           and across.get('existingID') == first_ids[0]
           and queue().get('count') == 1, across)

        five_entries = [
            {'title': f'Source A {i} {tag}', 'prompt': f'{secret}-{i}',
             'sourceKey': f'scheduled:bulk-{tag}', 'dedupeKey': f'rq-bulk-{tag}-{i}'}
            for i in range(5)
        ]
        batch = call('POST', '/resident/queue/simulate', {'entries': five_entries})
        ok('five pending entries for one source accepted',
           batch.get('ok') is True and len(batch.get('ids') or []) == 5, batch)
        sixth = call('POST', '/resident/queue/simulate', {'entries': [
            {'title': 'Sixth', 'prompt': secret,
             'sourceKey': f'scheduled:bulk-{tag}', 'dedupeKey': f'rq-bulk-{tag}-5'}]})
        ok('sixth pending entry blocked by source-queue-limit',
           sixth.get('ok') is False and sixth.get('code') == 'source-queue-limit'
           and queue().get('count') == 6, sixth)
        other_source = call('POST', '/resident/queue/simulate', {'entries': [
            {'title': f'Other source {tag}', 'prompt': secret,
             'sourceKey': f'scheduled:other-{tag}', 'dedupeKey': f'rq-other-{tag}'}]})
        counts = queue().get('sourceCounts') or {}
        ok('other source remains enqueueable and counted independently',
           other_source.get('ok') is True and counts.get(f'scheduled:bulk-{tag}') == 5
           and counts.get(f'scheduled:other-{tag}') == 1, (other_source, counts))

        cancelled = call('POST', '/resident/queue/cancel', {'id': first_ids[0]})
        again = call('POST', '/resident/queue/simulate', {'entries': [
            {'title': f'Dedupe Re {tag}', 'prompt': secret,
             'sourceKey': f'scheduled:weekly-{tag}', 'dedupeKey': f'rq-dup-{tag}'}]})
        new_ids = again.get('ids') or []
        ok('cancelled pending entry frees dedupeKey for re-enqueue',
           cancelled.get('ok') is True and again.get('ok') is True
           and len(new_ids) == 1 and new_ids[0] != first_ids[0], (cancelled, again))

        invalid_long = call('POST', '/resident/queue/simulate', {'entries': [
            {'title': 'Long key', 'prompt': secret, 'dedupeKey': 'x' * 129}]})
        invalid_control = call('POST', '/resident/queue/simulate', {'entries': [
            {'title': 'Ctl key', 'prompt': secret, 'sourceKey': 'a\nb'}]})
        invalid_type = call('POST', '/resident/queue/simulate', {'entries': [
            {'title': 'Bad key', 'prompt': secret, 'dedupeKey': 42}]})
        ok('invalid/oversize/control keys rejected invalid-input with zero write',
           all(r.get('code') == 'invalid-input' for r in
               (invalid_long, invalid_control, invalid_type))
           and queue().get('count') == 7,
           (invalid_long, invalid_control, invalid_type))

        clear_queue()
        legacy_prompt = f'PROMPT-LEGACY-{tag}'
        no_key_batch = [{'title': f'NoKey {i}', 'prompt': f'{secret}-{i}'}
                        for i in range(50)]
        filled = call('POST', '/resident/queue/simulate', {'entries': no_key_batch})
        overflow = call('POST', '/resident/queue/simulate', {'entries': [
            {'title': 'NoKey Overflow', 'prompt': secret}]})
        ok('no-key callers retain legacy 50 cap behavior',
           filled.get('ok') is True and len(filled.get('ids') or []) == 50
           and overflow.get('ok') is False and overflow.get('code') == 'queue-full',
           (len(filled.get('ids') or []), overflow))

        snap = call('GET', '/panel/snapshot?name=residentqueuededupe')
        ok('residentqueuededupe snapshot produces PNG',
           snap.get('width', 0) > 100 and snap.get('height', 0) > 100
           and os.path.exists(snap.get('path', ''))
           and os.path.getsize(snap.get('path', '')) > 1000, snap)

        # Legacy Entry JSON (no sourceKey/dedupeKey) loads after hermetic restart.
        clear_queue()
        data_dir = instance_data_dir()
        storage = pathlib.Path(data_dir) / 'storage'
        storage.mkdir(parents=True, exist_ok=True)
        legacy_id = '11111111-2222-4333-8444-555555555555'
        storage.joinpath('jobs.residentQueue.json').write_text(json.dumps([{
            'id': legacy_id, 'title': 'Legacy queued row',
            'prompt': legacy_prompt, 'taskName': 'legacy-task',
            'originRaw': 'background', 'priority': 0,
            'enqueuedAt': 700000000.0,
        }]), encoding='utf-8')
        restart = subprocess.run(
            ['bash', str(ROOT / 'tools/launch-hermetic.sh'), data_dir,
             '--app', dev_bundle()], cwd=ROOT, capture_output=True, text=True, timeout=60)
        ok('hermetic restart for legacy queue JSON', restart.returncode == 0
           and wait_bridge(15) is not None, restart.stderr[-300:])
        legacy_queue = queue()
        legacy_items = legacy_queue.get('items') or []
        ok('legacy Entry JSON without keys decodes and lists',
           legacy_queue.get('ok') is True and legacy_queue.get('count') == 1
           and legacy_items and legacy_items[0].get('id') == legacy_id
           and 'sourceKey' not in legacy_items[0]
           and legacy_prompt not in json.dumps(legacy_queue), legacy_queue)
        print(f'resident-queue-dedupe: {sum(checks)}/{len(checks)}', flush=True)
        return 0 if all(checks) else 1
    finally:
        try:
            clear_queue()
        except Exception:
            pass


if __name__ == '__main__':
    raise SystemExit(main())
