#!/usr/bin/env python3
"""ImagePro batch linked-source relink E2E (v0.9.41 I-12)."""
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
          + ('' if cond else f' — {str(detail)[:420]}'), flush=True)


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


def edit(body):
    return call('POST', '/image/edit', body)


def png_bytes(w, h, color):
    def chunk(tag, data):
        return struct.pack('>I', len(data)) + tag + data + struct.pack('>I', zlib.crc32(tag + data) & 0xFFFFFFFF)
    raw = b''.join(b'\x00' + bytes(color) * w for _ in range(h))
    return (b'\x89PNG\r\n\x1a\n'
            + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0))
            + chunk(b'IDAT', zlib.compress(raw)) + chunk(b'IEND', b''))


def sha(path):
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def state(base):
    return edit({'action': 'state', 'file': str(base)})


def layers(base):
    return {l.get('id'): l for l in (state(base).get('layers') or [])}


def source_status(base, layer_id):
    edit({'action': 'layer', 'op': 'select', 'id': layer_id, 'file': str(base)})
    src = edit({'action': 'layer', 'op': 'smartsource', 'file': str(base)})
    return src.get('status'), src


def preview(base, folder):
    return call('POST', '/image/project/sources/relink/preview',
                {'folder': str(folder), 'file': str(base)})


def apply(base, plan_id, mappings, accept=False):
    return call('POST', '/image/project/sources/relink/apply', {
        'planID': plan_id, 'file': str(base),
        'acceptChanged': accept, 'mappings': mappings})


def main():
    if not guard_single_dev_instance():
        return 3
    startup = call('GET', '/state').get('startup') or {}
    if startup.get('prefs') != 'isolated' or not instance_data_dir():
        print('EnvSkip: requires hermetic instance')
        return 3
    work = pathlib.Path(tempfile.mkdtemp(prefix='desire-i12-'))
    try:
        orig = work / 'orig'
        backup = work / 'backup'
        orig.mkdir()
        backup.mkdir()
        base = work / 'base.png'
        base.write_bytes(png_bytes(24, 20, (20, 40, 60)))
        hero = orig / 'hero.png'
        logo = orig / 'logo.png'
        icon = orig / 'icon.png'
        hero.write_bytes(png_bytes(40, 30, (200, 30, 30)))
        logo.write_bytes(png_bytes(50, 25, (30, 200, 30)))
        icon.write_bytes(png_bytes(30, 30, (30, 30, 200)))

        opened = call('POST', '/open-file', {'path': str(base)})
        ok('base image opens in editor', opened.get('ok') is not False, opened)
        time.sleep(1.0)
        initial_layers = layers(base)
        ok('base layer available', bool(initial_layers))
        first_id = next(iter(initial_layers))
        edit({'action': 'layer', 'op': 'select', 'id': first_id, 'file': str(base)})
        link1 = edit({'action': 'layer', 'op': 'smart', 'mode': 'link',
                      'path': str(hero), 'file': str(base)})
        edit({'action': 'layer', 'op': 'add', 'name': 'Logo', 'file': str(base)})
        logo_layer = next(l['id'] for l in (state(base).get('layers') or []) if l.get('name') == 'Logo')
        edit({'action': 'layer', 'op': 'select', 'id': logo_layer, 'file': str(base)})
        link2 = edit({'action': 'layer', 'op': 'smart', 'mode': 'link',
                      'path': str(logo), 'file': str(base)})
        edit({'action': 'layer', 'op': 'add', 'name': 'Icon', 'file': str(base)})
        icon_layer = next(l['id'] for l in (state(base).get('layers') or []) if l.get('name') == 'Icon')
        edit({'action': 'layer', 'op': 'select', 'id': icon_layer, 'file': str(base)})
        link3 = edit({'action': 'layer', 'op': 'smart', 'mode': 'link',
                      'path': str(icon), 'file': str(base)})
        ok('three linked layers created',
           link1.get('ok') is True and link2.get('ok') is True and link3.get('ok') is True,
           (link1, link2, link3))

        # Move originals to backup folder so linked paths become missing.
        for name in ('hero.png', 'logo.png', 'icon.png'):
            shutil.move(str(orig / name), str(backup / name))
        shutil.rmtree(orig)
        ok('sources are missing after moving',
           source_status(base, logo_layer)[0] == 'missing')

        bad_folder = preview(base, work / 'missing-folder')
        file_folder = preview(base, base)
        no_session = call('POST', '/image/project/sources/relink/preview', {
            'folder': str(backup), 'file': str(work / 'no-such-editor.png')})
        ok('preview validates folder and editor target',
           bad_folder.get('code') == 'folder-not-found'
           and file_folder.get('code') == 'not-directory'
           and no_session.get('code') == 'editor-not-open',
           (bad_folder, file_folder, no_session))

        scan = preview(base, backup)
        rows = {r.get('fileName'): r for r in (scan.get('rows') or [])}
        ok('preview classifies all three missing sources matched',
           scan.get('ok') is True and scan.get('planID')
           and rows.get('hero.png', {}).get('state') == 'matched'
           and rows.get('logo.png', {}).get('state') == 'matched'
           and rows.get('icon.png', {}).get('state') == 'matched', scan)
        ok('preview rows expose candidates without image bytes',
           all(r.get('candidates') and all('path' in c and 'sha256' in c and 'bytes' in c
                                           for c in r.get('candidates'))
               for r in rows.values()) and 'imageData' not in json.dumps(scan))

        source_hashes = {p.name: sha(p) for p in backup.iterdir()}
        mappings = [{'layerID': rows[n]['layerID'], 'path': rows[n]['candidates'][0]['path']}
                    for n in ('hero.png', 'logo.png', 'icon.png')]
        applied = apply(base, scan.get('planID'), mappings)
        ok('apply matched batch updates all three layers',
           applied.get('ok') is True and applied.get('applied') == 3
           and applied.get('acceptedChanged') == 0, applied)
        ok('relinked layers report unchanged',
           source_status(base, logo_layer)[0] == 'unchanged'
           and source_status(base, icon_layer)[0] == 'unchanged'
           and source_status(base, first_id)[0] == 'unchanged')
        ok('source files unchanged by apply',
           all(sha(backup / name) == h for name, h in source_hashes.items()))
        after_scan = preview(base, backup)
        ok('unchanged sources disappear from next preview',
           after_scan.get('ok') is True and after_scan.get('rows') == [], after_scan)

        # Changed content: same dimensions, different bytes -> changed requiring accept.
        backup.joinpath('logo.png').write_bytes(png_bytes(50, 25, (220, 220, 20)))
        changed_scan = preview(base, backup)
        changed_row = next((r for r in (changed_scan.get('rows') or []) if r.get('fileName') == 'logo.png'), {})
        ok('changed same-size candidate classified changed',
           changed_row.get('state') == 'changed', changed_row)
        changed_mapping = [{'layerID': logo_layer, 'path': changed_row['candidates'][0]['path']}]
        rev_before = state(base).get('revision')
        refused = apply(base, changed_scan.get('planID'), changed_mapping, accept=False)
        ok('changed source rejected until acceptChanged',
           refused.get('ok') is False and refused.get('code') == 'changed-not-accepted'
           and state(base).get('revision') == rev_before, refused)
        # Candidate changed after preview -> candidate-changed.
        backup.joinpath('logo.png').write_bytes(png_bytes(50, 25, (230, 230, 60)))
        candidate_changed = apply(base, changed_scan.get('planID'), changed_mapping, accept=True)
        ok('candidate modified after preview rejected candidate-changed',
           candidate_changed.get('ok') is False and candidate_changed.get('code') == 'candidate-changed',
           candidate_changed)
        re_scan = preview(base, backup)
        changed_row2 = next((r for r in (re_scan.get('rows') or []) if r.get('fileName') == 'logo.png'), {})
        accepted = apply(base, re_scan.get('planID'),
                         [{'layerID': logo_layer, 'path': changed_row2['candidates'][0]['path']}],
                         accept=True)
        ok('accepted changed source applies and updates hash',
           accepted.get('ok') is True and accepted.get('applied') == 1
           and accepted.get('acceptedChanged') == 1
           and source_status(base, logo_layer)[0] == 'unchanged', accepted)

        # Undo restores old source metadata/status and bitmap.
        undo = edit({'action': 'undo', 'file': str(base)})
        status_after_undo = source_status(base, logo_layer)[0]
        ok('single batch apply is one undo step',
           undo.get('ok') is True and status_after_undo == 'changed', (undo, status_after_undo))

        # Dimension mismatch -> invalid; ambiguous with extra candidate -> ambiguous & rejected.
        backup.joinpath('icon.png').write_bytes(png_bytes(10, 10, (10, 200, 200)))
        extra = backup / 'dup'
        extra.mkdir()
        backup.joinpath('hero.png').write_bytes(png_bytes(40, 30, (210, 40, 40)))
        extra.joinpath('hero.png').write_bytes(png_bytes(40, 30, (30, 200, 200)))
        final_scan = preview(base, backup)
        final_rows = {r.get('fileName'): r for r in (final_scan.get('rows') or [])}
        ok('dimension mismatch classified invalid',
           final_rows.get('icon.png', {}).get('state') == 'invalid'
           and final_rows.get('icon.png', {}).get('messageCode') == 'dimension-mismatch', final_rows)
        ok('multiple different candidates classified ambiguous',
           final_rows.get('hero.png', {}).get('state') == 'ambiguous'
           and len(final_rows.get('hero.png', {}).get('candidates') or []) == 2, final_rows)
        ambiguous_refused = apply(base, final_scan.get('planID'), [{
            'layerID': final_rows['hero.png']['layerID'],
            'path': final_rows['hero.png']['candidates'][0]['path']}], accept=True)
        ok('ambiguous source cannot be batch applied',
           ambiguous_refused.get('ok') is False, ambiguous_refused)
        empty_apply = apply(base, final_scan.get('planID'), [])
        bad_plan = apply(base, '00000000-0000-4000-8000-000000000000', [{
            'layerID': logo_layer, 'path': changed_row2['candidates'][0]['path']}], accept=True)
        ok('empty mappings and unknown plan rejected',
           empty_apply.get('code') == 'invalid-input'
           and bad_plan.get('code') == 'plan-not-found', (empty_apply, bad_plan))

        snap = call('GET', '/panel/snapshot?name=imagesourcerelink')
        path = pathlib.Path(snap.get('path') or '')
        png_ok = path.is_file() and path.read_bytes()[:8] == b'\x89PNG\r\n\x1a\n' and path.stat().st_size > 5000
        ok('imagesourcerelink snapshot produces valid PNG',
           png_ok and snap.get('width', 0) > 0 and snap.get('height', 0) > 0, snap)

        print(f'image-source-relink: {sum(checks)}/{len(checks)}', flush=True)
        return 0 if all(checks) else 1
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == '__main__':
    raise SystemExit(main())
