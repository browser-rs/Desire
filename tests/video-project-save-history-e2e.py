#!/usr/bin/env python3
"""VideoPro project save validation, .bak/history rotation and restore E2E (v0.9.41 V-13)."""
import hashlib
import json
import os
import pathlib
import shutil
import struct
import sys
import tempfile
import time
import urllib.error
import urllib.request
import zlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / 'tests'))
from e2e_guard import guard_single_dev_instance, instance_data_dir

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
    try:
        with OPENER.open(req, timeout=timeout) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode()
    return json.loads(raw) if raw else {}


def vedit(body):
    return call('POST', '/video/edit', body)


def sha(path):
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def png_bytes(w, h):
    def chunk(tag, data):
        return struct.pack('>I', len(data)) + tag + data + struct.pack('>I', zlib.crc32(tag + data) & 0xFFFFFFFF)
    raw = b''.join(b'\x00' + bytes((40, 100, 140)) * w for _ in range(h))
    return (b'\x89PNG\r\n\x1a\n'
            + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0))
            + chunk(b'IDAT', zlib.compress(raw)) + chunk(b'IEND', b''))


def backups(target):
    return call('POST', '/video/project/backups', {'target': str(target)})


def restore(target, entry_id, confirm=True):
    return call('POST', '/video/project/backups/restore', {
        'target': str(target), 'entryID': entry_id, 'confirm': confirm})


def project_clip_count(path):
    data = json.loads(pathlib.Path(path).read_text())
    return sum(len(t.get('clips') or []) for t in (data.get('tracks') or []))


def main():
    if not guard_single_dev_instance():
        return 3
    startup = call('GET', '/state').get('startup') or {}
    if startup.get('prefs') != 'isolated' or not instance_data_dir():
        print('EnvSkip: requires hermetic instance')
        return 3
    work = pathlib.Path(tempfile.mkdtemp(prefix='desire-v13-'))
    target = work / 'edit.dtl'
    image = work / 'cover.png'
    history_dir = work / '.edit.dtl.history'
    bak = work / 'edit.dtl.bak'
    try:
        image.write_bytes(png_bytes(32, 32))
        image_hash = sha(image)
        call('POST', '/new-tab', {'url': 'desire://tools/videoEditor'})
        deadline = time.time() + 25
        state = {}
        while time.time() < deadline:
            state = vedit({'action': 'state'})
            if state.get('ok') is True:
                break
            time.sleep(.3)
        ok('VideoPro editor ready', state.get('ok') is True, state)
        if state.get('ok') is not True:
            return 1
        vedit({'action': 'new'})

        first = vedit({'action': 'save', 'path': str(target)})
        ok('first save creates verified project file',
           first.get('ok') is True and target.is_file()
           and first.get('bytes') == target.stat().st_size
           and first.get('sha256') == sha(target)
           and len(first.get('sha256') or '') == 64, first)
        ok('first save has no backup or history', not bak.exists() and not history_dir.exists())

        ok('add image clip for later saves', vedit({'action': 'addimage', 'path': str(image), 'duration': 1}).get('ok') is True)
        save2 = vedit({'action': 'save', 'path': str(target)})
        ok('second save writes .bak with previous version',
           save2.get('ok') is True and bak.is_file()
           and save2.get('backup') == str(bak)
           and sha(target) == save2.get('sha256'), save2)
        list2 = backups(target)
        entries2 = list2.get('entries') or []
        ok('backup list reports current .bak valid',
           list2.get('ok') is True and any(e.get('id') == 'bak' and e.get('kind') == 'bak'
                                           and e.get('valid') is True for e in entries2), list2)

        for text in ('A', 'B', 'C', 'D'):
            vedit({'action': 'addtext', 'text': text, 'at': 0, 'duration': 1})
            res = vedit({'action': 'save', 'path': str(target)})
            ok(f'save after addtext {text} succeeds', res.get('ok') is True, res)
        list_after = backups(target)
        entries_after = list_after.get('entries') or []
        hist = [e for e in entries_after if e.get('kind') == 'history']
        ok('history retains at most three generations',
           list_after.get('ok') is True and len(hist) == 3
           and all(e.get('valid') is True for e in entries_after), list_after)
        ok('backup entries expose timestamps/bytes/sha256',
           all(isinstance(e.get('savedAt'), (int, float)) and e.get('bytes', 0) > 0
               and len(e.get('sha256') or '') == 64 for e in entries_after), entries_after)

        snapshot_list = backups(target)
        before_corrupt_count = len(snapshot_list.get('entries') or [])
        target.write_bytes(b'corrupt-project-bytes')
        blocked = vedit({'action': 'save', 'path': str(target)})
        ok('save rejects corrupted target without allowReplaceCorrupt',
           blocked.get('ok') is False and blocked.get('code') == 'target-corrupt'
           and target.read_bytes() == b'corrupt-project-bytes', blocked)
        after_corrupt_count = len((backups(target).get('entries') or []))
        ok('corrupt target refusal leaves .bak/history untouched',
           after_corrupt_count == before_corrupt_count)
        replaced = vedit({'action': 'save', 'path': str(target), 'allowReplaceCorrupt': True})
        ok('allowReplaceCorrupt succeeds with warning and preserves corrupt .bak',
           replaced.get('ok') is True
           and 'previous-target-corrupt' in (replaced.get('warnings') or [])
           and bak.read_bytes() == b'corrupt-project-bytes', replaced)
        after_replace = backups(target)
        ok('corrupt .bak is listed invalid',
           any(e.get('id') == 'bak' and e.get('valid') is False for e in (after_replace.get('entries') or [])),
           after_replace)
        clean_save = vedit({'action': 'save', 'path': str(target)})
        ok('subsequent normal save writes valid .bak',
           clean_save.get('ok') is True and sha(bak) != hashlib.sha256(b'corrupt-project-bytes').hexdigest()
           and any(e.get('id') == 'bak' and e.get('valid') is True for e in (backups(target).get('entries') or [])),
           clean_save)

        bad_ext = vedit({'action': 'save', 'path': str(work / 'edit.json')})
        ok('non-dtl save rejected invalid-extension',
           bad_ext.get('ok') is False and bad_ext.get('code') == 'invalid-extension', bad_ext)
        dir_target = work / 'folder.dtl'
        dir_target.mkdir()
        bad_dir = vedit({'action': 'save', 'path': str(dir_target)})
        link_target = work / 'link.dtl'
        link_target.symlink_to(target)
        bad_link = vedit({'action': 'save', 'path': str(link_target)})
        ok('directory/symlink targets rejected invalid-path',
           bad_dir.get('code') == 'invalid-path' and bad_link.get('code') == 'invalid-path',
           (bad_dir, bad_link))

        # Manual invalid history entry can be listed but not restored.
        history_dir.mkdir(parents=True, exist_ok=True)
        invalid_entry = history_dir / 'backup-20260101-000000-deadbeef.dtl'
        invalid_entry.write_bytes(b'not a project')
        listed_invalid = backups(target)
        ok('invalid history file marked invalid in listing',
           any(e.get('id') == 'backup-20260101-000000-deadbeef' and e.get('valid') is False
               for e in (listed_invalid.get('entries') or [])), listed_invalid)
        before_invalid_restore = sha(target)
        invalid_restore = restore(target, 'backup-20260101-000000-deadbeef')
        ok('restoring invalid history fails invalid-backup with zero change',
           invalid_restore.get('ok') is False and invalid_restore.get('code') == 'invalid-backup'
           and sha(target) == before_invalid_restore, invalid_restore)
        missing_confirm = restore(target, 'bak', confirm=False)
        missing_entry = restore(target, 'backup-19990101-000000-missing')
        ok('restore requires confirm and existing entry',
           missing_confirm.get('code') == 'confirm-required'
           and missing_entry.get('code') == 'backup-not-found', (missing_confirm, missing_entry))

        # Restore a valid history entry; current is saved as pre-restore and session reloads.
        valid_hist = [e for e in (backups(target).get('entries') or [])
                      if e.get('kind') == 'history' and e.get('valid') is True]
        ok('at least one valid history entry exists', bool(valid_hist))
        chosen = valid_hist[0]
        expected_clips = None
        restored = restore(target, chosen['id'], confirm=True)
        ok('restore valid history succeeds and reloads open editor',
           restored.get('ok') is True and restored.get('loaded') is True
           and restored.get('receipt', {}).get('sha256') == chosen.get('sha256')
           and sha(target) == chosen.get('sha256'), restored)
        st = vedit({'action': 'state'})
        expected_clips = project_clip_count(target)
        ok('restored project loaded into editor session',
           st.get('ok') is True and len(st.get('clips') or []) == expected_clips
           and st.get('file') == str(target), (st.get('file'), len(st.get('clips') or []), expected_clips))
        after_restore = backups(target)
        pre = [e for e in (after_restore.get('entries') or []) if e.get('reason') == 'restore' or str(e.get('id')).startswith('pre-restore-')]
        ok('restore saved a pre-restore history entry',
           any(e.get('id') == restored.get('receipt', {}).get('history') and e.get('valid') is True
               for e in (after_restore.get('entries') or [])) and bool(pre), after_restore)

        bak_entries = [e for e in (backups(target).get('entries') or []) if e.get('id') == 'bak' and e.get('valid') is True]
        if bak_entries:
            bak_sha = bak_entries[0].get('sha256')
            restored_bak = restore(target, 'bak', confirm=True)
            ok('restore .bak works',
               restored_bak.get('ok') is True and sha(target) == bak_sha, restored_bak)
        else:
            ok('restore .bak works', False, bak_entries)
        ok('media file untouched by saves/restores', sha(image) == image_hash)

        snap = call('GET', '/panel/snapshot?name=videoprojectbackups')
        path = pathlib.Path(snap.get('path') or '')
        png_ok = path.is_file() and path.read_bytes()[:8] == b'\x89PNG\r\n\x1a\n' and path.stat().st_size > 5000
        ok('videoprojectbackups snapshot produces valid PNG',
           png_ok and snap.get('width', 0) > 0 and snap.get('height', 0) > 0, snap)

        print(f'video-project-save-history: {sum(checks)}/{len(checks)}', flush=True)
        return 0 if all(checks) else 1
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == '__main__':
    raise SystemExit(main())
