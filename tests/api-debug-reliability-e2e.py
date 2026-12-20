#!/usr/bin/env python3
"""Local-only cancellation ownership, bounded preview, formatting and WS handshake."""
import concurrent.futures
import json
import pathlib
import shutil
import socketserver
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from v0942_e2e_helpers import call, ok, require_hermetic, finish

LIMIT=2*1024*1024
entered={name:threading.Event() for name in ('old','new','cancel','ws','sse')}
release={name:threading.Event() for name in entered}

class HTTPFixture(BaseHTTPRequestHandler):
    def log_message(self,*args):pass
    def do_GET(self):
        name=self.path.strip('/')
        if name=='sse':
            self.send_response(200);self.send_header('Content-Type','text/event-stream')
            self.send_header('Connection','close');self.end_headers()
            try:
                self.wfile.write(b'data: hello\n\n');self.wfile.flush()
                entered[name].set();release[name].wait(8)
            except (BrokenPipeError,ConnectionResetError):pass
            return
        if name in entered:
            entered[name].set();release[name].wait(8)
        if name=='large':
            data=b'a'*(LIMIT-1)+'中'.encode()+b'z'*1024
        else:data=json.dumps({'request':name,'nested':{'hello':'world'}},separators=(',',':')).encode()
        self.send_response(200);self.send_header('Content-Type','text/plain' if name=='large' else 'application/json')
        self.send_header('Content-Length',str(len(data)));self.end_headers()
        try:self.wfile.write(data)
        except (BrokenPipeError,ConnectionResetError):pass

class DelayedHandshake(socketserver.BaseRequestHandler):
    def handle(self):
        self.request.settimeout(10)
        try:
            data=b''
            while b'\r\n\r\n' not in data:
                chunk=self.request.recv(4096)
                if not chunk:return
                data+=chunk
            entered['ws'].set();release['ws'].wait(8)
            self.request.sendall(b'HTTP/1.1 503 Service Unavailable\r\nContent-Length: 0\r\nConnection: close\r\n\r\n')
        except OSError:pass

class WSServer(socketserver.ThreadingTCPServer):
    allow_reuse_address=True
    daemon_threads=True

def state_until(predicate,timeout=8):
    deadline=time.monotonic()+timeout;last={}
    while time.monotonic()<deadline:
        last=call('GET','/api-debug/state')
        if predicate(last):return last
        time.sleep(.03)
    return last

def main():
    if not require_hermetic():return 3
    startup=call('GET','/state').get('startup') or {}
    ok('four hermetic storage gates',bool(startup.get('dataDir')) and startup.get('prefs')=='isolated' and startup.get('secrets')=='file' and startup.get('windowFrames')=='blocked',startup)
    http=ThreadingHTTPServer(('127.0.0.1',0),HTTPFixture);http.daemon_threads=True
    ws=WSServer(('127.0.0.1',0),DelayedHandshake)
    for server in (http,ws):threading.Thread(target=server.serve_forever,daemon=True).start()
    call('POST','/new-tab',{'url':'desire://apidebug'})
    base='http://127.0.0.1:'+str(http.server_address[1])
    pool=concurrent.futures.ThreadPoolExecutor(max_workers=3)
    def request(path):return call('POST','/api-debug/request',{'url':base+'/'+path,'timeoutSeconds':10})
    try:
        call('POST','/api-debug/history/clear',{})
        request('old');old=pool.submit(call,'POST','/api-debug/send',{})
        ok('old request reaches delayed server',entered['old'].wait(5))
        request('new');new=pool.submit(call,'POST','/api-debug/send',{})
        ok('replacement request reaches server',entered['new'].wait(5))
        old_result=old.result(timeout=4)
        st=call('GET','/api-debug/state')
        ok('cancelled old send returns without stale response',old_result.get('ok') is False and st.get('response') is None,old_result)
        ok('old completion cannot clear replacement sending state',st.get('isSending') is True,st)
        release['old'].set();release['new'].set();new_result=new.result(timeout=5)
        ok('replacement response wins',json.loads((new_result.get('response') or {}).get('body','{}')).get('request')=='new',new_result)
        st=state_until(lambda s:s.get('formattedResponseReady'))
        ok('JSON response formatting becomes cached',st.get('formattedResponseReady') is True,st)
        ok('cancelled request is absent from history',len(st.get('history',[]))==1 and st['history'][0]['url']==base+'/new',st.get('history'))
        request('cancel');cancelled=pool.submit(call,'POST','/api-debug/send',{})
        ok('stop fixture admitted',entered['cancel'].wait(5))
        call('POST','/api-debug/stop',{});cancel_result=cancelled.result(timeout=4)
        st=call('GET','/api-debug/state')
        ok('stop cancels bridge-owned transport promptly',cancel_result.get('ok') is False and not st.get('isSending') and st.get('response') is None,st)
        release['cancel'].set()
        call('POST','/api-debug/request',{'protocol':'sse','url':base+'/sse','timeoutSeconds':10})
        call('POST','/api-debug/sse/start',{})
        ok('SSE stream is open before replacement',entered['sse'].wait(5))
        entered['new'].clear();release['new'].clear()
        request('new');after_stream=pool.submit(call,'POST','/api-debug/send',{})
        ok('HTTP after SSE reaches delayed server',entered['new'].wait(5))
        st=call('GET','/api-debug/state')
        ok('cancelled SSE cannot clear the new HTTP state',st.get('isSending') is True and st.get('isStreaming') is False,st)
        release['new'].set();release['sse'].set();after_stream.result(timeout=5)
        request('large');large=call('POST','/api-debug/send',{}).get('response') or {}
        ok('large response retains full byte count and truncation',large.get('sizeBytes')==LIMIT+1026 and large.get('truncated') is True,large.get('sizeBytes'))
        ok('UTF8 boundary remains text with bounded preview',not large.get('isBinary') and large.get('body')=='a'*(LIMIT-1),{k:v for k,v in large.items() if k!='body'})
        st=call('GET','/api-debug/state')
        ok('truncated JSON is not scheduled for formatting',st.get('formattedResponseReady') is False)
        call('POST','/api-debug/request',{'protocol':'websocket','url':'ws://127.0.0.1:'+str(ws.server_address[1])+'/','timeoutSeconds':5})
        call('POST','/api-debug/ws/connect',{})
        ok('WebSocket handshake reaches server',entered['ws'].wait(5))
        st=call('GET','/api-debug/state')
        ok('pending handshake stays connecting',st.get('isStreaming') is True and st.get('streamConnected') is False,st)
        release['ws'].set();st=state_until(lambda s:not s.get('isStreaming'))
        ok('failed handshake never logs connected',st.get('streamConnected') is False and bool(st.get('error')) and not any(i.get('kind')=='info' for i in st.get('streamItems',[])),st)
        request('snapshot');call('POST','/api-debug/send',{})
        snap=call('GET','/api-debug/snapshot');p=pathlib.Path(snap.get('path','/missing'))
        ok('resizable workspace and native response render offscreen',p.is_file() and snap.get('width',0)>=1440 and snap.get('height',0)>=900,snap)
        if p.is_file():shutil.copy2(p,'/tmp/desire-apidebug-workspace.png')
    finally:
        for event in release.values():event.set()
        call('POST','/api-debug/stop',{})
        pool.shutdown(wait=True,cancel_futures=True)
        for server in (http,ws):server.shutdown();server.server_close()
    return finish()

if __name__=='__main__':sys.exit(main())
