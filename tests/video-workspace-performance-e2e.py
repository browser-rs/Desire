#!/usr/bin/env python3
"""Background-only transport fanout, seek/grade burst and real workspace render."""
import importlib.util
import json
import pathlib
import shutil
import subprocess
import sys
import time
import uuid

ROOT=pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0,str(ROOT/'tests'))
from e2e_guard import guard_single_dev_instance
spec=importlib.util.spec_from_file_location('workspace_helpers',ROOT/'tests/video-preview-lifecycle-e2e.py')
h=importlib.util.module_from_spec(spec);spec.loader.exec_module(h)
checks=[]


def check(name,ok,detail=''):
    checks.append(bool(ok));print(('✓ ' if ok else '✗ ')+name+('' if ok else ' '+str(detail)),flush=True)


def main():
    if not guard_single_dev_instance():return 3
    startup=h.call('GET','/state')['startup']
    check('four hermetic gates',startup.get('dataDir') and startup['prefs']=='isolated' and startup['secrets']=='file' and startup['windowFrames']=='blocked')
    source=pathlib.Path(startup['dataDir'])/('workspace-'+uuid.uuid4().hex[:8]+'.mp4')
    subprocess.run([h.FFMPEG,'-y','-v','error','-f','lavfi','-i','testsrc2=s=960x540:r=30:d=6',
        '-f','lavfi','-i','sine=frequency=440:sample_rate=48000:duration=6',
        '-c:v','libx264','-preset','ultrafast','-pix_fmt','yuv420p','-c:a','aac','-shortest',str(source)],check=True,timeout=90)
    try:
        denied=h.call('POST','/video/workspace/probe',{'source':'/outside/data-dir.mp4'})
        check('probe rejects user files outside isolated data',denied.get('error','').startswith('Error: source-outside-data-dir'))
        report=h.call('POST','/video/workspace/probe',{'source':str(source)})
        print('PERF '+json.dumps(report,ensure_ascii=False),flush=True)
        check('probe uses 1000 clip project',report.get('ok') and report.get('clips')==1000,report)
        check('1000 clock ticks observed independently',report.get('clockTicks')==1000,report)
        check('playhead does not notify whole document',report.get('documentEventsDuringClock')==0,report)
        check('transport does not mutate edit project',report.get('projectUnchangedDuringClock'),report)
        seek=report.get('seekQueue',{})
        check('1000 scrubs admitted',seek.get('requested')==1000,seek)
        check('scrub burst coalesces pending targets',seek.get('coalesced',0)>=990 and 1<=seek.get('started',0)<=10,seek)
        check('seek completes without pending work',seek.get('completed',0)>=1 and seek.get('pending') is False and seek.get('inFlight') is False,seek)
        check('latest target wins actual AVPlayer seek',abs(report.get('seekLanded',-100)-report.get('seekTarget',100))<0.15,report)
        check('100 grade events use bounded preview builds',report.get('gradeRequests')==100 and report.get('gradeBuildsBeforeWait')==0 and 1<=report.get('gradeBuilds',100)<=2,report)
        check('last grade survives coalescing',abs(report.get('lastExposure',0)-1)<.001,report)
        check('color drag remains a single undo transaction',report.get('undoAvailable') and report.get('undoRestored'),report)
        check('duration cache agrees with core',report.get('cachedDuration')==report.get('coreDuration')==1000,report)
        check('viewport limits 1000 clips to visible plus overscan',0<report.get('viewportVisible',1000)<30,report)
        check('viewport retains both visible boundaries',report.get('viewportContainsBounds'),report)
        check('viewport retains crossing long clip',report.get('viewportCrossing'),report)
        check('invalid viewport geometry has safe initial window',report.get('viewportInvalidGeometry'),report)
        check('invalid clip geometry is excluded',report.get('viewportRejectsInvalid'),report)
        st=h.open_editor();check('editor opens in background',st.get('ok'),st)
        h.edit({'action':'new'})
        clip=h.edit({'action':'addclip','path':str(source),'track':'video'})
        check('real media added',clip.get('ok'),clip)
        st=h.state();video=next(c for c in st.get('clips',[]) if c.get('kind')=='video')
        h.edit({'action':'select','id':video['id']})
        h.edit({'action':'addtext','text':'VideoPro workspace • test fixture','at':0,'duration':5})
        h.edit({'action':'select','id':video['id']})
        time.sleep(.4)
        snap=h.call('GET','/video/workspace/snapshot')
        check('full workspace renders offscreen',snap.get('width',0)>=1440 and snap.get('tracks',0)>=3 and pathlib.Path(snap.get('path','/missing')).exists(),snap)
        if snap.get('path'):shutil.copy2(snap['path'],'/tmp/desire-videopro-workspace.png')
        h.edit({'action':'play','seek':2.5})
        time.sleep(.4)
        diag=h.call('GET','/videopro/diag')
        check('live session exposes transport diagnostics','clockUpdates' in diag.get('playback',{}) and 'seekQueue' in diag.get('playback',{}),diag)
        print(str(sum(checks))+'/'+str(len(checks))+' passed',flush=True)
        return 0 if all(checks) else 1
    finally:
        h.edit({'action':'new'})
        source.unlink(missing_ok=True)


if __name__=='__main__':sys.exit(main())
