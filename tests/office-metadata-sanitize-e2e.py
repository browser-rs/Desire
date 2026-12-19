#!/usr/bin/env python3
"""Office document metadata preview + sanitized copy E2E (v0.9.41 O-14)."""
import hashlib
import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import zipfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / 'tests'))
from e2e_guard import guard_single_dev_instance, instance_data_dir

BASE = 'http://127.0.0.1:8799'
import urllib.error
import urllib.request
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


CORE_XML = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties"
 xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/">
 <dc:title>Quarterly Report</dc:title>
 <dc:subject>Finance</dc:subject>
 <dc:creator>Alice Author</dc:creator>
 <cp:lastModifiedBy>Bob Editor</cp:lastModifiedBy>
 <dcterms:created>2026-12-18T10:00:00Z</dcterms:created>
 <dcterms:modified>2026-12-19T02:10:00Z</dcterms:modified>
 <cp:revision>12</cp:revision>
 <cp:keywords>internal,secret</cp:keywords>
 <dc:description>Internal description</dc:description>
</cp:coreProperties>'''

APP_XML = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Properties xmlns="http://schemas.openxmlformats.org/officeDocument/2006/extended-properties">
 <Application>Microsoft Office Word</Application>
 <Company>Internal Co</Company>
 <Manager>Carol Manager</Manager>
 <HyperlinkBase>https://intranet.example/</HyperlinkBase>
 <Template>secret.dotx</Template>
</Properties>'''

CUSTOM_XML = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Properties xmlns="http://schemas.openxmlformats.org/officeDocument/2006/custom-properties"
 xmlns:vt="http://schemas.openxmlformats.org/officeDocument/2006/docPropsVTypes">
 <property fmtid="{D5CDD505-2E9C-101B-9397-08002B2CF9AE}" pid="2" name="project"><vt:lpwstr>SecretCustomValue</vt:lpwstr></property>
 <property fmtid="{D5CDD505-2E9C-101B-9397-08002B2CF9AE}" pid="3" name="customerCode"><vt:lpwstr>CustomerSecret42</vt:lpwstr></property>
</Properties>'''


def make_office(path, kind='docx', core=CORE_XML, app=APP_XML, custom=CUSTOM_XML,
                macro=False, signature=False, empty_meta=False):
    part = {'docx': 'word/document.xml', 'pptx': 'ppt/presentation.xml',
            'xlsx': 'xl/workbook.xml'}[kind]
    types = ('<?xml version="1.0" encoding="UTF-8"?>'
             '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
             '<Default Extension="xml" ContentType="application/xml"/>'
             + ('<Override PartName="/docProps/custom.xml" ContentType="application/vnd.openxmlformats-officedocument.custom-properties+xml"/>' if custom else '')
             + '</Types>')
    rels = ('<?xml version="1.0" encoding="UTF-8"?>'
            '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
            '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="' + part + '"/>'
            + ('<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/custom-properties" Target="docProps/custom.xml"/>' if custom else '')
            + '</Relationships>')
    body = '<?xml version="1.0" encoding="UTF-8"?><document><body><p>BODY-SENTINEL-KEEP</p></body></document>'
    with zipfile.ZipFile(path, 'w', zipfile.ZIP_DEFLATED) as z:
        z.writestr('[Content_Types].xml', types)
        z.writestr('_rels/.rels', rels)
        z.writestr(part, body)
        if not empty_meta:
            if core is not None:
                z.writestr('docProps/core.xml', core)
            if app is not None:
                z.writestr('docProps/app.xml', app)
            if custom is not None:
                z.writestr('docProps/custom.xml', custom)
        if macro:
            z.writestr('word/vbaProject.bin', b'FAKE-MACRO-BYTES')
        if signature:
            z.writestr('_xmlsignatures/sig1.xml', '<Signature>fake</Signature>')


def zip_text(path):
    with zipfile.ZipFile(path) as z:
        return {n: z.read(n).decode('utf-8', errors='replace') for n in z.namelist()}


def inspect(path):
    return call('POST', '/documents/metadata/inspect', {'path': str(path)})


def sanitize(path, output, **kw):
    body = {'path': str(path), 'output': str(output)}
    body.update(kw)
    return call('POST', '/documents/metadata/sanitize', body)


def main():
    if not guard_single_dev_instance():
        return 3
    startup = call('GET', '/state').get('startup') or {}
    if startup.get('prefs') != 'isolated' or not instance_data_dir():
        print('EnvSkip: requires hermetic instance')
        return 3
    work = pathlib.Path(tempfile.mkdtemp(prefix='desire-o14-'))
    try:
        docx = work / 'report.docx'
        make_office(docx, 'docx', macro=True, signature=True)
        src_bytes = docx.read_bytes()
        src_sha = hashlib.sha256(src_bytes).hexdigest()
        src_mtime = os.stat(docx).st_mtime_ns

        info = inspect(docx)
        fields = {f.get('key'): f for f in (info.get('fields') or [])}
        ok('inspect previews personal fields without writing source',
           info.get('ok') is True and info.get('kind') == 'docx'
           and info.get('readOnly') is True and info.get('hasPersonalMetadata') is True
           and fields.get('creator', {}).get('valuePreview') == 'Alice Author'
           and fields.get('lastModifiedBy', {}).get('valuePreview') == 'Bob Editor'
           and fields.get('company', {}).get('valuePreview') == 'Internal Co'
           and fields.get('manager', {}).get('valuePreview') == 'Carol Manager'
           and fields.get('title', {}).get('present') is True, info)
        ok('inspect lists custom property names/counts but never values',
           [p.get('name') for p in (info.get('customProperties') or [])] == ['project', 'customerCode']
           and all(isinstance(p.get('valueLength'), int) for p in info.get('customProperties') or [])
           and 'SecretCustomValue' not in json.dumps(info)
           and 'CustomerSecret42' not in json.dumps(info), info.get('customProperties'))
        ok('inspect source unchanged', docx.read_bytes() == src_bytes
           and os.stat(docx).st_mtime_ns == src_mtime)

        out = work / 'report-sanitized.docx'
        res = sanitize(docx, out)
        ok('sanitize writes new verified copy',
           res.get('ok') is True and out.is_file()
           and res.get('bytes') == out.stat().st_size
           and res.get('sha256') == hashlib.sha256(out.read_bytes()).hexdigest()
           and 'macros-preserved' in (res.get('warnings') or [])
           and 'signature-invalidated' in (res.get('warnings') or []), res)
        ok('source bytes and mtime untouched by sanitize',
           docx.read_bytes() == src_bytes and os.stat(docx).st_mtime_ns == src_mtime)
        unzip = subprocess.run(['/usr/bin/unzip', '-t', '-q', str(out)],
                               capture_output=True, text=True)
        ok('sanitized copy passes unzip -t', unzip.returncode == 0, unzip.stderr[-200:])
        parts = zip_text(out)
        all_xml = '\n'.join(parts.values())
        ok('sanitized body/macros preserved, personal/custom values removed',
           'BODY-SENTINEL-KEEP' in all_xml
           and 'FAKE-MACRO-BYTES' in parts.get('word/vbaProject.bin', '')
           and all(x not in all_xml for x in ('Alice Author', 'Bob Editor', 'Internal Co',
                                               'Carol Manager', 'Internal description',
                                               'SecretCustomValue', 'CustomerSecret42'))
           and 'Quarterly Report' in all_xml and 'Finance' in all_xml
           and 'docProps/custom.xml' not in parts, list(parts))
        ok('custom relationship and content-type override removed',
           'docProps/custom.xml' not in parts.get('_rels/.rels', '')
           and 'custom-properties' not in parts.get('_rels/.rels', '')
           and 'docProps/custom.xml' not in parts.get('[Content_Types].xml', '')
           and 'docProps/custom.xml' not in out.read_bytes().decode('latin-1', errors='ignore'))
        verified = inspect(out)
        ok('sanitized copy reinspects clean',
           verified.get('ok') is True and verified.get('hasPersonalMetadata') is False
           and verified.get('customProperties') == [], verified)

        out_no_title = work / 'report-min.docx'
        res2 = sanitize(docx, out_no_title, keepTitle=False, keepSubject=False)
        parts2 = zip_text(out_no_title)
        ok('keepTitle/keepSubject false drops title and subject',
           res2.get('ok') is True and 'Quarterly Report' not in '\n'.join(parts2.values())
           and 'Finance' not in '\n'.join(parts2.values()), res2)

        again = sanitize(docx, out)
        ok('existing output requires overwrite',
           again.get('ok') is False and again.get('code') == 'output-exists', again)
        overwrite = sanitize(docx, out, overwrite=True)
        ok('overwrite true replaces existing output atomically',
           overwrite.get('ok') is True and inspect(out).get('hasPersonalMetadata') is False,
           overwrite)

        bad_same = sanitize(docx, docx)
        bad_bak = sanitize(docx, work / 'report.docx.bak')
        bad_ext = sanitize(docx, work / 'report.pdf')
        bad_parent = sanitize(docx, work / 'missing' / 'report.docx')
        bad_hist = sanitize(docx, work / '.report.docx.history' / 'report.docx')
        folder_out = work / 'folder.docx'
        folder_out.mkdir()
        link_out = work / 'link.docx'
        link_out.symlink_to(docx)
        ok('invalid output paths rejected with zero writes',
           all(r.get('code') == 'invalid-output' for r in
               (bad_same, bad_bak, bad_ext, bad_parent, bad_hist, sanitize(docx, folder_out),
                sanitize(docx, link_out)))
           and docx.read_bytes() == src_bytes,
           (bad_same, bad_bak, bad_ext, bad_parent, bad_hist))

        missing = inspect(work / 'missing.docx')
        ok('missing source returns not-found',
           missing.get('ok') is False and missing.get('code') == 'not-found', missing)
        txt = work / 'note.txt'
        txt.write_text('plain')
        ok('unsupported type rejected',
           inspect(txt).get('code') == 'unsupported-type')
        legacy = work / 'old.doc'
        legacy.write_bytes(b'\xd0\xcf\x11\xe0\xa1\xb1\x1a\xe1' + b'\0' * 32)
        old_docx = work / 'legacy.docx'
        old_docx.write_bytes(legacy.read_bytes())
        ok('legacy/OLE format rejected',
           inspect(legacy).get('code') == 'encrypted-or-legacy-format'
           and inspect(old_docx).get('code') == 'encrypted-or-legacy-format')
        bogus = work / 'bogus.docx'
        bogus.write_bytes(b'not a zip')
        ok('corrupt zip rejected invalid-package',
           inspect(bogus).get('code') == 'invalid-package')

        malformed = work / 'malformed.docx'
        make_office(malformed, 'docx', core='<cp:coreProperties><dc:creator>Broken')
        malformed_inspect = inspect(malformed)
        malformed_out = work / 'malformed-clean.docx'
        malformed_sanitize = sanitize(malformed, malformed_out)
        ok('malformed core warns on inspect and refuses sanitize',
           malformed_inspect.get('ok') is True
           and 'malformed-core' in (malformed_inspect.get('warnings') or [])
           and malformed_sanitize.get('ok') is False
           and malformed_sanitize.get('code') == 'invalid-package'
           and not malformed_out.exists(),
           (malformed_inspect, malformed_sanitize))

        empty = work / 'nodocprops.docx'
        make_office(empty, 'docx', core=None, app=None, custom=None, empty_meta=True)
        empty_inspect = inspect(empty)
        empty_out = work / 'nodocprops-clean.docx'
        empty_sanitize = sanitize(empty, empty_out)
        ok('documents without docProps inspect/sanitize cleanly',
           empty_inspect.get('ok') is True
           and empty_inspect.get('hasPersonalMetadata') is False
           and empty_inspect.get('customProperties') == []
           and empty_sanitize.get('ok') is True and empty_out.is_file(),
           (empty_inspect, empty_sanitize))

        for kind in ('pptx', 'xlsx'):
            src = work / f'deck.{kind}'
            out_k = work / f'deck-clean.{kind}'
            make_office(src, kind)
            r = sanitize(src, out_k)
            v = inspect(out_k)
            ok(f'{kind} metadata sanitize supported',
               r.get('ok') is True and v.get('ok') is True
               and v.get('hasPersonalMetadata') is False and v.get('customProperties') == [],
               (r, v))

        snap = call('GET', '/panel/snapshot?name=officemetadata')
        path = pathlib.Path(snap.get('path') or '')
        png_ok = path.is_file() and path.read_bytes()[:8] == b'\x89PNG\r\n\x1a\n' and path.stat().st_size > 5000
        ok('officemetadata snapshot produces valid PNG',
           png_ok and snap.get('width', 0) > 0 and snap.get('height', 0) > 0, snap)

        print(f'office-metadata-sanitize: {sum(checks)}/{len(checks)}', flush=True)
        return 0 if all(checks) else 1
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == '__main__':
    raise SystemExit(main())
