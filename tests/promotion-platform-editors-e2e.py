#!/usr/bin/env python3
"""Platform-shaped drafts + real pinned CodeMirror 5, no real platform writes."""
import hashlib
import http.server
import importlib.util
import json
import pathlib
import sys
import threading
import urllib.parse
import uuid

ROOT=pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0,str(ROOT/'tests'))
from e2e_guard import guard_single_dev_instance
spec=importlib.util.spec_from_file_location('platform_helpers',ROOT/'tests/promotion-sessions-e2e.py')
h=importlib.util.module_from_spec(spec);spec.loader.exec_module(h)
call=h.call
VENDOR=ROOT/'tests/fixtures/codemirror5-5.65.16'
checks=[]


def check(name,ok,detail=''):
    checks.append(bool(ok));print(('✓ ' if ok else '✗ ')+name+('' if ok else ' '+str(detail)),flush=True)


class Site(http.server.BaseHTTPRequestHandler):
    posts=0
    def log_message(self,*args):pass
    def send(self,data,kind='text/html; charset=utf-8',cookie=None):
        if isinstance(data,str):data=data.encode()
        self.send_response(200);self.send_header('Content-Type',kind);self.send_header('Content-Length',str(len(data)))
        if cookie:self.send_header('Set-Cookie',cookie)
        self.end_headers();self.wfile.write(data)
    def do_POST(self):
        type(self).posts+=1;self.send('{}','application/json')
    def do_GET(self):
        u=urllib.parse.urlsplit(self.path);q=urllib.parse.parse_qs(u.query);mode=q.get('mode',['normal'])[0]
        if u.path in ['/cm.js','/cm.css']:
            filename='codemirror.js' if u.path.endswith('.js') else 'codemirror.css'
            self.send((VENDOR/filename).read_bytes(),'text/javascript' if filename.endswith('.js') else 'text/css');return
        if u.path=='/login':self.send('<title>Ops Fixture</title>',cookie='who=alpha; Path=/; SameSite=Lax');return
        who=next((v.strip()[4:] for v in self.headers.get('Cookie','').split(';') if v.strip().startswith('who=')),'')
        if mode=='wrong':who='beta'
        title='<input class="headline" name="title">'
        js=''
        if u.path.startswith('/juejin/article'):
            if mode=='missing':editor='<div class="CodeMirror" style="height:100px">No CM5 instance</div>'
            else:
                editor='<textarea class="source"></textarea>'
                if mode=='ambiguous':editor+='<textarea class="source"></textarea>'
                js="window.editors=Array.from(document.querySelectorAll('.source')).map(e=>CodeMirror.fromTextArea(e,{readOnly:"+('true' if mode=='readonly' else 'false')+"}));window.cm=editors[0];"
                if mode=='async':js+="var edited=false;cm.on('change',()=>{if(!edited){edited=true;setTimeout(()=>cm.setValue('changed later'),30);}});"
            body=title+editor
        elif u.path.startswith('/zhihu') or u.path.startswith('/juejin/note'):
            body=('' if u.path.startswith(('/juejin/note','/zhihu/answer')) else '<textarea class="headline"></textarea>')+'<div class="body" contenteditable="true" style="min-height:100px"></div>'
            if mode=='async':js="document.querySelector('.body').addEventListener('input',()=>setTimeout(()=>document.querySelector('.body').innerText='changed later',30));"
        else:
            body=title+'<textarea class="body" name="content"></textarea>'
            if mode=='replace':js="document.querySelector('.body').addEventListener('input',function(){let e=this;setTimeout(()=>e.replaceWith(e.cloneNode(true)),30);});"
        if mode=='identity':js+="document.querySelector('#editor').addEventListener('input',()=>setTimeout(()=>document.querySelector('#account').dataset.id='beta',30));"
        self.send('<!doctype html><meta charset="utf-8"><title>Ops Fixture</title><link rel="stylesheet" href="/cm.css"><script src="/cm.js"></script><div id="account" data-id="'+who+'">account</div><section id="editor">'+body+'</section><button onclick="fetch(\'/submit\',{method:\'POST\'})">Publish</button><script>'+js+'</script>')


def main():
    if not guard_single_dev_instance():return 3
    manifest=json.loads((VENDOR/'provenance.json').read_text())
    check('pinned CM5 fixture hashes verified',all(hashlib.sha256((VENDOR/r['file']).read_bytes()).hexdigest()==r['sha256'] for r in manifest['files']))
    server=http.server.ThreadingHTTPServer(('127.0.0.1',0),Site);threading.Thread(target=server.serve_forever,daemon=True).start()
    origin='http://127.0.0.1:'+str(server.server_port);tag=uuid.uuid4().hex[:8]
    accounts=[];posts=[];containers={};adapters=[];body='# 标题\n\n段落🙂\n第二行'
    try:
        def account(platform):
            a=call('POST','/promotion/account',{'platform':platform,'handle':'editor-'+tag+platform})['account']['id'];accounts.append(a)
            row=call('POST','/promotion/accounts/session',{'op':'bind','accountID':a,'composerURL':origin+'/login','identitySelector':'#account','identityAttribute':'data-id','expectedIdentity':'alpha'})
            containers[row['containerID']]='Ops '+a[:8]
            t=call('POST','/promotion/accounts/session',{'op':'open','accountID':a});h.wait_tab(t['tabID']);return a
        by_platform={p:account(p) for p in ['V2EX','知乎','掘金']}
        specs=[('v2ex-topic-draft','/v2ex','V2EX','.headline','.body'),('zhihu-article-draft','/zhihu/article','知乎','.headline','.body'),('zhihu-answer-draft','/zhihu/answer','知乎',None,'.body'),('juejin-article-codemirror5-draft','/juejin/article','掘金','.headline','.CodeMirror'),('juejin-note-draft','/juejin/note','掘金',None,'.body')]
        def install(name,path,title,content,context=None):
            d=json.loads((ROOT/'docs/operations-templates'/ (name+'.json')).read_text())
            check(name+' template has no publication action',not d['protocolBody'].get('actions'))
            proto=d['protocolBody'];proto['views']['opsComposer']={'item':'#editor','fields':{'body':content,**({'title':title} if title else {})}}
            if context:proto['context'].update(context)
            unique=name+'-'+tag;adapters.append(unique)
            r=call('POST','/dpp/adapters/draft',{'name':unique,'hosts':['127.0.0.1'],'pathPrefixes':[path],'enabled':True,'protocolBody':proto})
            check(name+' DPP fixture installed',r.get('ok'),r);return unique
        installed={}
        for name,path,p,title,content in specs:installed[path]=install(name,path,title,content)
        def prepare(platform,path,query=''):
            post=call('POST','/promotion/post',{'platform':platform,'title':'Fixture title','body':body,'status':'draft'})['id'];posts.append(post)
            r=call('POST','/promotion/publish/prepare',{'id':post,'accountID':by_platform[platform],'composerURL':origin+path+query})
            return r,post
        for name,path,p,title,content in specs:
            r,post=prepare(p,path)
            check(p+path+' draft prepared and read back',r.get('ok') and r.get('filledBody') and r.get('filledTitle')==(title is not None),r)
            check(p+path+' explicit editor mode',r.get('bodyEditor')==('codemirror5' if 'article' in path and p=='掘金' else 'native'),r)
            if path=='/juejin/article':check('real CM5 state receives full Markdown',h.execute(r['tabID'],'cm.getValue()')==body)
            check(p+path+' remains local draft',next(p['status'] for p in call('GET','/promotion/state')['posts'] if p['id']==post)=='draft')
        for mode,code in [('readonly','composer-editor-read-only'),('missing','composer-editor-unsupported'),('ambiguous','composer-fields-missing-or-ambiguous')]:
            r,_=prepare('掘金','/juejin/article','?mode='+mode)
            check('CM5 '+mode+' rejected before title write',r.get('code')==code and h.execute(r['tabID'],"document.querySelector('.headline').value")=='',r)
        r,_=prepare('掘金','/juejin/article','?mode=async')
        check('CM5 async normalization not falsely accepted',r.get('code')=='composer-readback-mismatch',r)
        r,_=prepare('知乎','/zhihu/article','?mode=async')
        check('rich text async normalization not falsely accepted',r.get('code')=='composer-readback-mismatch',r)
        r,_=prepare('V2EX','/v2ex','?mode=replace')
        check('hydrated replacement target rejected',r.get('code')=='composer-target-changed',r)
        r,_=prepare('知乎','/zhihu/article','?mode=identity')
        check('identity changes during settle rejected',r.get('code')=='account-identity-changed',r)
        r,_=prepare('掘金','/juejin/article','?mode=wrong')
        check('wrong account cannot write CodeMirror',r.get('code')=='account-identity-mismatch' and h.execute(r['tabID'],'cm.getValue()')=='',r)
        call('POST','/dpp/adapters/toggle',{'name':installed['/juejin/article'],'enabled':False})
        r,_=prepare('掘金','/juejin/article')
        check('disabled adapter does not guess CM5 access',not r.get('ok') and h.execute(r['tabID'],'cm.getValue()')=='',r)
        install('v2ex-topic-draft','/unsupported','.headline','.body',{'opsBodyEditor':'monaco'})
        r,_=prepare('V2EX','/unsupported')
        check('unknown editor strategy fails closed',r.get('code')=='composer-editor-unsupported',r)
        check('all platform-shaped previews zero publish POST',Site.posts==0)
        print(str(sum(checks))+'/'+str(len(checks))+' passed',flush=True)
        return 0 if all(checks) else 1
    finally:
        for name in set(adapters):call('POST','/dpp/adapters/remove',{'name':name})
        for ident in posts:call('POST','/promotion/post/remove',{'id':ident})
        for ident in accounts:call('POST','/promotion/account/remove',{'id':ident})
        for c in call('GET','/containers')['containers']:
            if c.get('id') in containers and c.get('name')==containers[c['id']]:call('POST','/containers/remove',{'name':c['name']})
        server.shutdown();server.server_close()


if __name__=='__main__':sys.exit(main())
