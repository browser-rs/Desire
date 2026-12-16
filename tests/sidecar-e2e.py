#!/usr/bin/env python3
"""Rust 扩展宿主 E2E（v0.8.97 件 3）：包内二进制协议 + 桥客户端 + 兜底。

前置：应用以 --automation 运行（Debug 构建；/sidecar/* 只在桥里存在）。
用 tests/e2e_guard.py 找到开发实例的 .app，直接跑包里的 desire-tools 做协议断言；
再经桥验证 SidecarClient 的定位、调用与覆盖兜底。不占前台。
用法：python3 tests/sidecar-e2e.py
"""
import json
import os
import subprocess
import sys
import time
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import e2e_guard  # noqa: E402

BASE = os.environ.get("DESIRE_BASE", "http://127.0.0.1:8799")
res = []


def call(path, payload=None, timeout=60):
    data = json.dumps(payload).encode() if payload is not None else None
    request = urllib.request.Request(BASE + path, data=data,
                                     headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(request, timeout=timeout) as response:
        return json.load(response)


def check(name, ok, detail=""):
    res.append((name, bool(ok)))
    print(("PASS " if ok else "FAIL ") + name + (" — " + str(detail) if detail else ""))


def main():
    try:
        call("/state", timeout=5)
    except Exception as exc:
        print("app is not running with --automation:", exc)
        return 2

    bundle = e2e_guard.dev_bundle(BASE)
    check("开发实例有 bundle 路径", bool(bundle), bundle)
    binary = os.path.join(bundle or "", "Contents/MacOS/desire-tools")
    check("包内有 desire-tools", os.access(binary, os.X_OK), binary)

    def run_binary(argv, stdin_text):
        process = subprocess.run([binary] + argv, input=stdin_text.encode(),
                                 capture_output=True, timeout=30)
        return process.returncode, process.stdout.decode(), process.stderr.decode()

    code, out, _ = run_binary(["info"], "")
    info = json.loads(out.splitlines()[0]) if out.strip() else {}
    check("info 握手", code == 0 and info.get("protocol") == 1, out[:200])
    commands = {command.get("name"): command for command in info.get("commands", [])}
    check("info 列出内置 ping", "ping" in commands, sorted(commands))
    check("info 列出 fetch / document / run / download",
          all(name in commands for name in ("fetch", "document", "run", "download")),
          sorted(commands))
    download = commands.get("download") or {}
    check("契约：download 是长驻服务、要求 url/path",
          download.get("mode") == "service"
          and {"url", "path"} <= set(((download.get("params") or {}).get("required") or [])),
          (download.get("mode"), download.get("params")))
    run = commands.get("run") or {}
    check("契约：run 要求 tool、可写",
          "tool" in ((run.get("params") or {}).get("required") or [])
          and run.get("effect") == "writes", run.get("params"))
    proxy = commands.get("proxy") or {}
    proxy_params = proxy.get("params") or {}
    check("契约：proxy 是长驻服务、参数含节流、规则与 MITM",
          proxy.get("mode") == "service"
          and {"throttle", "rules", "upstream", "mitm"} <= set((proxy_params.get("properties") or {}).keys()),
          (proxy.get("mode"), proxy_params.get("properties")))
    mitm_ca = commands.get("mitm-ca") or {}
    check("契约：mitm-ca 是一次性写命令",
          mitm_ca.get("mode") == "oneshot" and mitm_ca.get("effect") == "writes", mitm_ca)
    code, out, _ = run_binary([], '{"protocol":1,"command":"mitm-ca","args":{},"timeoutMs":10000}\n')
    lines = [json.loads(line) for line in out.splitlines() if line.strip()]
    generated = (lines[-1].get("result") or {}) if lines else {}
    check("mitm-ca 生成证书与私钥",
          code == 0
          and (generated.get("certPem") or "").startswith("-----BEGIN CERTIFICATE-----")
          and (generated.get("keyPem") or "").startswith("-----BEGIN PRIVATE KEY-----"),
          (code, out[:120]))
    fetch = commands.get("fetch") or {}
    document = commands.get("document") or {}
    check("契约：fetch 要求 url、只读",
          "url" in ((fetch.get("params") or {}).get("required") or [])
          and fetch.get("effect") == "readonly", fetch.get("params"))
    check("契约：document 要求 path、只读",
          "path" in ((document.get("params") or {}).get("required") or [])
          and document.get("effect") == "readonly", document.get("params"))

    code, out, _ = run_binary([], json.dumps({"protocol": 1, "command": "ping", "args": {"x": 1}}))
    result = json.loads(out.splitlines()[-1]) if out.strip() else {}
    check("ping 往返", code == 0 and result.get("ok") is True
          and (result.get("result") or {}).get("pong") is True, out[:200])

    code, out, _ = run_binary([], json.dumps({"protocol": 1, "command": "nope"}))
    result = json.loads(out.splitlines()[-1]) if out.strip() else {}
    check("未知命令退出码 2 + usage", code == 2
          and (result.get("error") or {}).get("code") == "usage", (code, out[:160]))

    code, out, _ = run_binary([], json.dumps({"protocol": 99, "command": "ping"}))
    check("协议不匹配退出码 5", code == 5, (code, out[:120]))

    # 流式事件：事件行必须在结果行之前（后台任务将来靠它写全量日志）
    proc = subprocess.Popen([binary], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                            stderr=subprocess.PIPE, text=True)
    out, _ = proc.communicate(json.dumps({"protocol": 1, "command": "run", "args": {
        "tool": "/bin/sh", "args": ["-c", "echo one; sleep 0.1; echo two"]}}) + "\n",
        timeout=30)
    lines = [json.loads(line) for line in out.splitlines() if line.strip()]
    check("run 流式事件在结果行之前",
          len(lines) >= 3 and lines[-1].get("type") == "result"
          and any(line.get("type") == "event" and line.get("event") == "output"
                  and "one" in json.dumps(line.get("data")) for line in lines),
          [line.get("type") for line in lines][:6])

    # 宿主被杀 → 整组带走（客户端超时/应用退出不留孤儿）
    orphan = "/var/tmp/desire-orphan-marker-%d.txt" % os.getpid()
    if os.path.exists(orphan):
        os.remove(orphan)
    proc = subprocess.Popen([binary], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                            stderr=subprocess.PIPE, text=True)
    proc.stdin.write(json.dumps({"protocol": 1, "command": "run", "args": {
        "tool": "/bin/sh", "args": ["-c", "sleep 1; touch %s" % orphan],
        "timeoutMs": 60000}}) + "\n")
    proc.stdin.flush()
    time.sleep(0.4)
    proc.terminate()
    try:
        proc.wait(timeout=5)
    except subprocess.TimeoutExpired:
        proc.kill()
    time.sleep(1.6)
    check("宿主被杀时整组带走（不留孤儿）", not os.path.exists(orphan), orphan)
    if os.path.exists(orphan):
        os.remove(orphan)

    # 扩展本体：本地 fixture（不联网）走桥调用
    import http.server
    import tempfile
    import threading
    import zipfile

    article = ("<!doctype html><html lang=\"zh-CN\"><head><title>侧车测试文章</title></head>"
               "<body><nav><a href=\"/\">首页</a></nav><article><h1>正文标题</h1>"
               "<p>这是第一段正文，长度足够让正文抽取算法判断这里才是主要内容所在。</p>"
               "<p>这是第二段正文，继续补充细节，并带一个<a href=\"/ref\">参考链接</a>。</p>"
               "<p>这是第三段正文，段落越多，候选容器的得分越集中。</p></article>"
               "<footer>版权所有 · 页脚</footer></body></html>")

    class ArticleFixture(http.server.BaseHTTPRequestHandler):
        def do_GET(self):  # noqa: N802
            body = article.encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *args):  # noqa: D401
            pass

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), ArticleFixture)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        url = "http://127.0.0.1:%d/post" % server.server_address[1]
        r = call("/sidecar/run", {"command": "fetch", "args": {"url": url}}, timeout=30)
        result = r.get("result") or {}
        check("fetch 抽正文", r.get("ok") is True and "第一段正文" in (result.get("text") or ""), r)
        check("fetch 去掉页脚", "版权所有" not in (result.get("text") or ""), (result.get("text") or "")[:120])
        check("fetch 带标题与链接",
              result.get("title") == "侧车测试文章"
              and any("/ref" in (link.get("href") or "") for link in (result.get("links") or [])),
              (result.get("title"), result.get("links")))
    finally:
        server.shutdown()

    with tempfile.TemporaryDirectory() as tmp:
        docx = os.path.join(tmp, "sample.docx")
        with zipfile.ZipFile(docx, "w") as archive:
            archive.writestr("word/document.xml",
                             '<?xml version="1.0" encoding="UTF-8"?>'
                             '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"'
                             ' xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
                             '<w:body><w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr>'
                             '<w:r><w:t>标题一</w:t></w:r></w:p>'
                             '<w:p><w:r><w:t>正文段落</w:t></w:r>'
                             '<w:hyperlink r:id="rId9"><w:r><w:t>文档</w:t></w:r></w:hyperlink></w:p>'
                             '</w:body></w:document>')
            archive.writestr("word/_rels/document.xml.rels",
                             '<?xml version="1.0" encoding="UTF-8"?>'
                             '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
                             '<Relationship Id="rId9" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/hyperlink"'
                             ' Target="https://example.com/a?x=1&amp;y=2" TargetMode="External"/>'
                             '</Relationships>')
            archive.writestr("word/footnotes.xml",
                             '<?xml version="1.0" encoding="UTF-8"?>'
                             '<w:footnotes xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
                             '<w:footnote w:type="separator" w:id="0"><w:p><w:r><w:t>分隔</w:t></w:r></w:p></w:footnote>'
                             '<w:footnote w:id="1"><w:p><w:r><w:t>脚注一</w:t></w:r></w:p></w:footnote>'
                             '</w:footnotes>')
            archive.writestr("word/endnotes.xml",
                             '<?xml version="1.0" encoding="UTF-8"?>'
                             '<w:endnotes xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
                             '<w:endnote w:id="1"><w:p><w:r><w:t>尾注一</w:t></w:r></w:p></w:endnote>'
                             '</w:endnotes>')
            archive.writestr("word/header1.xml",
                             '<?xml version="1.0" encoding="UTF-8"?>'
                             '<w:hdr xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
                             '<w:p><w:r><w:t>机密页眉</w:t></w:r></w:p></w:hdr>')
            archive.writestr("word/footer2.xml",
                             '<?xml version="1.0" encoding="UTF-8"?>'
                             '<w:ftr xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
                             '<w:p><w:r><w:t>页脚二</w:t></w:r></w:p></w:ftr>')
        r = call("/sidecar/run", {"command": "document", "args": {"path": docx}}, timeout=30)
        text = ((r.get("result") or {}).get("text") or "")
        check("document 读 docx 标题与段落", r.get("ok") is True and "# 标题一" in text and "正文段落" in text, text[:200])
        check("document 读 docx 超链接（URL 反转义）",
              "[文档](https://example.com/a?x=1&y=2)" in text, text[:400])
        check("document 读 docx 脚注/尾注并跳过分隔符",
              "## Footnotes" in text and "[1] 脚注一" in text
              and "## Endnotes" in text and "[1] 尾注一" in text
              and "分隔" not in text, text[:600])
        check("document 读 docx 页眉/页脚",
              "## Headers" in text and "[header1] 机密页眉" in text
              and "## Footers" in text and "[footer2] 页脚二" in text, text[:800])

        csv_path = os.path.join(tmp, "gb.csv")
        with open(csv_path, "w", encoding="gb18030") as handle:
            handle.write("姓名,城市\n张三,北京\n")
        r = call("/sidecar/run", {"command": "document", "args": {"path": csv_path}}, timeout=30)
        text = ((r.get("result") or {}).get("text") or "")
        check("document 读 GB18030 表格", r.get("ok") is True and "| 姓名 | 城市 |" in text, text[:200])

    # HTML / MHTML（v0.9.18 ⑫）：取文 + 链接 + 表格，跳过脚本/导航。
    with tempfile.TemporaryDirectory() as tmp:
        html_path = os.path.join(tmp, "page.html")
        with open(html_path, "w", encoding="utf-8") as handle:
            handle.write("<!doctype html><html><head><title>本地文章</title></head>"
                         "<body><nav>导航噪声</nav><h1>正文</h1>"
                         "<p>段落一，带 <a href=\"/ref\">参考链接</a>。</p>"
                         "<table><tr><th>名称</th><th>值</th></tr>"
                         "<tr><td>A</td><td>1</td></tr></table>"
                         "<script>alert(1)</script></body></html>")
        r = call("/sidecar/run", {"command": "document", "args": {"path": html_path}}, timeout=30)
        text = ((r.get("result") or {}).get("text") or "")
        check("document 读 HTML 标题/段落",
              r.get("ok") is True and text.startswith("# 本地文章")
              and "# 正文" in text and "段落一" in text, text[:240])
        check("document 读 HTML 链接与表格",
              "[参考链接](/ref)" in text and "| 名称 | 值 |" in text, text[:400])
        check("document 跳过 HTML 脚本/导航",
              "导航噪声" not in text and "alert(1)" not in text, text[:400])

        mhtml_path = os.path.join(tmp, "saved.mhtml")
        with open(mhtml_path, "w", encoding="utf-8") as handle:
            handle.write("MIME-Version: 1.0\r\n"
                         "Content-Type: multipart/related; boundary=\"BOUND\"\r\n\r\n"
                         "--BOUND\r\nContent-Type: text/html; charset=utf-8\r\n"
                         "Content-Transfer-Encoding: quoted-printable\r\n\r\n"
                         "<html><head><title>保存的页面</title></head><body>"
                         "<h1>标题</h1><p>Hello =E4=B8=96=E7=95=8C</p>"
                         "</body></html>\r\n--BOUND--\r\n")
        r = call("/sidecar/run", {"command": "document", "args": {"path": mhtml_path}}, timeout=30)
        text = ((r.get("result") or {}).get("text") or "")
        check("document 读 MHTML 内嵌 HTML",
              r.get("ok") is True and text.startswith("# 保存的页面")
              and "# 标题" in text and "Hello 世界" in text, text[:240])

    # email attachments（v0.9.23 ⑫-1）：attachmentsDir 落盘（消毒命名/重名 -1/不覆盖）
    with tempfile.TemporaryDirectory() as tmp:
        mail = os.path.join(tmp, "mail.eml")
        with open(mail, "w", encoding="utf-8") as handle:
            handle.write(
                "From: a@example.com\nSubject: files\nMIME-Version: 1.0\n"
                "Content-Type: multipart/mixed; boundary=\"b\"\n\n"
                "--b\nContent-Type: text/plain\n\nbody\n"
                "--b\nContent-Type: application/octet-stream; name=\"report.txt\"\n"
                "Content-Disposition: attachment; filename=\"../evil/report.txt\"\n"
                "Content-Transfer-Encoding: base64\n\naGVsbG8gYXR0YWNobWVudCE=\n--b--\n")
        out_dir = os.path.join(tmp, "out")
        r = call("/sidecar/run", {"command": "document", "args": {
            "path": mail, "attachmentsDir": out_dir}}, timeout=30)
        items = (r.get("result") or {}).get("attachments") or []
        saved = items[0].get("path") if items else ""
        check("document attachmentsDir 落盘（消毒文件名）",
              r.get("ok") is True and len(items) == 1
              and os.path.basename(saved or "") == "report.txt"
              and os.path.exists(saved or "")
              and open(saved, "rb").read() == b"hello attachment!", (r, saved))
        r2 = call("/sidecar/run", {"command": "document", "args": {
            "path": mail, "attachmentsDir": out_dir}}, timeout=30)
        items2 = (r2.get("result") or {}).get("attachments") or []
        saved2 = items2[0].get("path") if items2 else ""
        check("document 重名不覆盖（追加 -1）",
              os.path.basename(saved2 or "") == "report-1.txt"
              and os.path.exists(saved2 or "")
              and open(saved, "rb").read() == b"hello attachment!"
              and open(saved2, "rb").read() == b"hello attachment!", (saved, saved2))
        r3 = call("/sidecar/run", {"command": "document", "args": {"path": mail}}, timeout=30)
        items3 = (r3.get("result") or {}).get("attachments") or []
        check("document 不带 attachmentsDir 时只列名（无 path）",
              r3.get("ok") is True and len(items3) == 1
              and "path" not in items3[0], items3)

    # xlsx：最小工作簿（inlineStr），验证 calamine 路径
    with tempfile.TemporaryDirectory() as tmp:
        xlsx = os.path.join(tmp, "sample.xlsx")
        with zipfile.ZipFile(xlsx, "w") as archive:
            archive.writestr("[Content_Types].xml",
                             '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
                             '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
                             '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
                             '<Default Extension="xml" ContentType="application/xml"/>'
                             '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
                             '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
                             '</Types>')
            archive.writestr("_rels/.rels",
                             '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
                             '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
                             '</Relationships>')
            archive.writestr("xl/workbook.xml",
                             '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
                             'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
                             '<sheets><sheet name="Sheet1" sheetId="1" r:id="rId1"/></sheets></workbook>')
            archive.writestr("xl/_rels/workbook.xml.rels",
                             '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
                             '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
                             '</Relationships>')
            archive.writestr("xl/worksheets/sheet1.xml",
                             '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>'
                             '<row r="1"><c r="A1" t="inlineStr"><is><t>姓名</t></is></c>'
                             '<c r="B1" t="inlineStr"><is><t>城市</t></is></c></row>'
                             '<row r="2"><c r="A2" t="inlineStr"><is><t>张三</t></is></c>'
                             '<c r="B2" t="inlineStr"><is><t>北京</t></is></c></row>'
                             '</sheetData></worksheet>')
        r = call("/sidecar/run", {"command": "document", "args": {"path": xlsx}}, timeout=30)
        result = r.get("result") or {}
        text = result.get("text") or ""
        rows = ((result.get("sheets") or [{}])[0]).get("rows") or []
        check("document 读 xlsx 单元格", r.get("ok") is True and rows[:2] == [["姓名", "城市"], ["张三", "北京"]],
              (r, rows[:2]))
        check("document xlsx 输出 Markdown 表", "| 姓名 | 城市 |" in text, text[:200])

    # odt / epub（v0.9.3 可选轨道 ③）：zip + ODF/OPF/XHTML 取文
    with tempfile.TemporaryDirectory() as tmp:
        odt = os.path.join(tmp, "sample.odt")
        with zipfile.ZipFile(odt, "w") as archive:
            archive.writestr(
                "content.xml",
                '<?xml version="1.0" encoding="UTF-8"?>'
                '<office:document-content xmlns:office="urn:oasis" '
                'xmlns:text="urn:oasis:text" xmlns:table="urn:oasis:table">'
                '<office:body><office:text>'
                '<text:h text:outline-level="1">ODT 标题</text:h>'
                '<text:p>ODT 正文</text:p>'
                '<table:table><table:table-row>'
                '<table:table-cell><text:p>列一</text:p></table:table-cell>'
                '<table:table-cell><text:p>列二</text:p></table:table-cell>'
                '</table:table-row></table:table>'
                '</office:text></office:body></office:document-content>')
        r = call("/sidecar/run", {"command": "document", "args": {"path": odt}}, timeout=30)
        text = ((r.get("result") or {}).get("text") or "")
        check("document 读 odt 标题/段落/表格行",
              r.get("ok") is True and "ODT 标题" in text and "ODT 正文" in text
              and "列一 | 列二" in text, text[:240])

        # ODP / ODG（v0.9.25 ⑫-1）：按 draw:page 分页；跳过批注/脚本；不读 styles
        odp = os.path.join(tmp, "sample.odp")
        with zipfile.ZipFile(odp, "w") as archive:
            archive.writestr(
                "content.xml",
                '<?xml version="1.0" encoding="UTF-8"?>'
                '<office:document-content xmlns:office="urn:oasis" '
                'xmlns:text="urn:oasis:text" xmlns:draw="urn:oasis:draw" '
                'xmlns:table="urn:oasis:table" xmlns:script="urn:oasis:script">'
                '<office:body><office:presentation>'
                '<draw:page draw:name="封面"><text:h>ODP 第一页</text:h>'
                '<text:p>演示要点</text:p>'
                '<office:annotation><text:p>ODP 批注隐藏</text:p></office:annotation>'
                '<script:event-listener><script:script>evil()</script:script>'
                '</script:event-listener></draw:page>'
                '<draw:page draw:name="数据"><text:p>第二页</text:p>'
                '<table:table><table:table-row>'
                '<table:table-cell><text:p>列甲</text:p></table:table-cell>'
                '<table:table-cell><text:p>42</text:p></table:table-cell>'
                '</table:table-row></table:table></draw:page>'
                '</office:presentation></office:body></office:document-content>')
        r = call("/sidecar/run", {"command": "document", "args": {"path": odp}}, timeout=30)
        result = r.get("result") or {}
        text = result.get("text") or ""
        check("document 读 odp 分页（Slide 1/2、表格、跳过批注与脚本）",
              r.get("ok") is True and result.get("kind") == "odp"
              and result.get("slideCount") == 2
              and "ODP 第一页" in text and "演示要点" in text and "第二页" in text
              and "列甲 | 42" in text
              and "ODP 批注隐藏" not in text and "evil()" not in text,
              (r.get("ok"), result.get("slideCount"), text[:240]))

        odg = os.path.join(tmp, "sample.odg")
        with zipfile.ZipFile(odg, "w") as archive:
            archive.writestr(
                "styles.xml",
                '<office:document-styles xmlns:text="urn:oasis:text">'
                '<text:p>STYLES-SECRET</text:p></office:document-styles>')
            archive.writestr(
                "content.xml",
                '<?xml version="1.0" encoding="UTF-8"?>'
                '<office:document-content xmlns:office="urn:oasis" '
                'xmlns:text="urn:oasis:text" xmlns:draw="urn:oasis:draw">'
                '<office:body><office:drawing><draw:page draw:name="Page 1">'
                '<draw:frame><draw:text-box><text:p>ODG 图形标题</text:p></draw:text-box></draw:frame>'
                '</draw:page></office:drawing></office:body></office:document-content>')
        r = call("/sidecar/run", {"command": "document", "args": {"path": odg}}, timeout=30)
        result = r.get("result") or {}
        text = result.get("text") or ""
        check("document 读 odg 图形文本且不读 styles.xml",
              r.get("ok") is True and result.get("kind") == "odg"
              and "ODG 图形标题" in text and "STYLES-SECRET" not in text,
              (r.get("ok"), result.get("kind"), text[:240]))

        # XPS / OpenXPS（v0.9.26 ⑫-1）：fdseq → fdoc → fpage，Glyphs 按 XML 顺序；忽略媒体。
        xps = os.path.join(tmp, "sample.xps")
        with zipfile.ZipFile(xps, "w") as archive:
            archive.writestr(
                "FixedDocumentSequence.fdseq",
                '<FixedDocumentSequence xmlns="http://schemas.microsoft.com/xps/2005/06">'
                '<DocumentReference Source="/Documents/1/FixedDocument.fdoc"/></FixedDocumentSequence>')
            archive.writestr(
                "Documents/1/FixedDocument.fdoc",
                '<FixedDocument xmlns="http://schemas.microsoft.com/xps/2005/06">'
                '<PageContent Source="/Documents/1/Pages/1.fpage"/>'
                '<PageContent Source="/Documents/1/Pages/2.fpage"/></FixedDocument>')
            archive.writestr(
                "Documents/1/Pages/1.fpage",
                '<FixedPage xmlns="http://schemas.microsoft.com/xps/2005/06">'
                '<Glyphs UnicodeString="XPS 第一页"/></FixedPage>')
            archive.writestr(
                "Documents/1/Pages/2.fpage",
                '<FixedPage xmlns="http://schemas.microsoft.com/xps/2005/06">'
                '<Glyphs UnicodeString="Second page"/></FixedPage>')
            archive.writestr("Resources/evil.js", "evil()")
        r = call("/sidecar/run", {"command": "document", "args": {"path": xps}}, timeout=30)
        result = r.get("result") or {}
        text = result.get("text") or ""
        check("document 读 xps 分页与 Glyphs、忽略脚本",
              r.get("ok") is True and result.get("kind") == "xps"
              and result.get("pageCount") == 2
              and "## Page 1" in text and "XPS 第一页" in text
              and "## Page 2" in text and "Second page" in text
              and "evil()" not in text,
              (r.get("ok"), result.get("pageCount"), text[:240]))
        oxps = os.path.join(tmp, "sample.oxps")
        with zipfile.ZipFile(oxps, "w") as archive:
            archive.writestr(
                "FixedDocumentSequence.fdseq",
                '<FixedDocumentSequence><DocumentReference Source="/Documents/1/FixedDocument.fdoc"/></FixedDocumentSequence>')
            archive.writestr(
                "Documents/1/FixedDocument.fdoc",
                '<FixedDocument><PageContent Source="/Documents/1/Pages/1.fpage"/></FixedDocument>')
            archive.writestr(
                "Documents/1/Pages/1.fpage",
                '<FixedPage><Glyphs UnicodeString="OpenXPS 文本"/></FixedPage>')
        r = call("/sidecar/run", {"command": "document", "args": {"path": oxps}}, timeout=30)
        result = r.get("result") or {}
        text = result.get("text") or ""
        check("document 读 oxps",
              r.get("ok") is True and result.get("kind") == "oxps"
              and result.get("pageCount") == 1 and "OpenXPS 文本" in text,
              (r.get("ok"), result.get("kind"), text[:200]))

        # Visio VSDX / VSDM（v0.9.27 ⑫-1）：按 pages.xml 顺序读 pageN.xml 的 Text；忽略 media/vba。
        vsdx = os.path.join(tmp, "sample.vsdx")
        with zipfile.ZipFile(vsdx, "w") as archive:
            archive.writestr(
                "visio/pages/pages.xml",
                '<Pages xmlns="http://schemas.microsoft.com/office/visio/2012/main">'
                '<Page ID="0" NameU="Flow" Name="流程"/>'
                '<Page ID="1" NameU="Detail" Name="细节"/></Pages>')
            archive.writestr(
                "visio/pages/page1.xml",
                '<PageContents xmlns="http://schemas.microsoft.com/office/visio/2012/main">'
                '<Shapes><Shape ID="1"><Text>开始 &amp; 初始化</Text></Shape>'
                '<Shape ID="2"><Text>下一步</Text></Shape></Shapes></PageContents>')
            archive.writestr(
                "visio/pages/page2.xml",
                '<PageContents><Shapes><Shape ID="3"><Text>Detail node</Text></Shape></Shapes></PageContents>')
            archive.writestr("visio/media/image1.png", "MEDIA-SECRET")
            archive.writestr("visio/solutions/sol.xml", "<x>SOLUTION-SECRET</x>")
            archive.writestr("visio/validation.xml", "<x>VALIDATION-SECRET</x>")
            archive.writestr("vbaProject.bin", "VBA-SECRET")
        r = call("/sidecar/run", {"command": "document", "args": {"path": vsdx}}, timeout=30)
        result = r.get("result") or {}
        text = result.get("text") or ""
        state = call("/state", timeout=5)
        data_dir = (state.get("startup") or {}).get("dataDir") or ""
        workspace_fixture = os.path.join(data_dir, "agent-workspace", "sidecar-e2e")
        agent_text = ""
        if data_dir:
            os.makedirs(workspace_fixture, exist_ok=True)
            with open(vsdx, "rb") as src, open(os.path.join(workspace_fixture, "sample.vsdx"), "wb") as dst:
                dst.write(src.read())
            chain_res = call("/diag/tool-chain", {"steps": [
                {"tool": "readDocument", "args": {"path": "sidecar-e2e/sample.vsdx"}}]}, timeout=60)
            agent_text = chain_res.get("text") or ""
            try:
                os.remove(os.path.join(workspace_fixture, "sample.vsdx"))
            except OSError:
                pass
        check("document 读 vsdx 分页与 Text、忽略 media/vba；readDocument 路由带 Pages",
              r.get("ok") is True and result.get("kind") == "vsdx"
              and result.get("pageCount") == 2
              and "## Page 1 — 流程" in text and "开始 & 初始化" in text
              and "## Page 2 — 细节" in text and "Detail node" in text
              and all(secret not in text for secret in
                      ("MEDIA-SECRET", "SOLUTION-SECRET", "VALIDATION-SECRET", "VBA-SECRET"))
              and "Document text (vsdx, sample.vsdx)" in agent_text
              and "Pages: 2" in agent_text,
              (r.get("ok"), result.get("kind"), result.get("pageCount"), text[:200], agent_text[:200]))

        vsdm = os.path.join(tmp, "sample.vsdm")
        with zipfile.ZipFile(vsdm, "w") as archive:
            archive.writestr(
                "visio/pages/pages.xml",
                '<Pages><Page ID="0" Name="Macro page"/></Pages>')
            archive.writestr(
                "visio/pages/page1.xml",
                '<PageContents><Shapes><Shape ID="1"><Text>Macro deck text &lt;ok&gt;</Text>'
                '</Shape></Shapes></PageContents>')
            archive.writestr("vbaProject.bin", "VBA-SECRET-2")
        r = call("/sidecar/run", {"command": "document", "args": {"path": vsdm}}, timeout=30)
        result = r.get("result") or {}
        text = result.get("text") or ""
        check("document 读 vsdm（只读 pages，不碰 vba）",
              r.get("ok") is True and result.get("kind") == "vsdm"
              and result.get("pageCount") == 1
              and "## Page 1 — Macro page" in text
              and "Macro deck text <ok>" in text
              and "VBA-SECRET-2" not in text,
              (r.get("ok"), result.get("kind"), result.get("pageCount"), text[:200]))

        epub = os.path.join(tmp, "sample.epub")
        with zipfile.ZipFile(epub, "w") as archive:
            archive.writestr(
                "META-INF/container.xml",
                '<?xml version="1.0"?>'
                '<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container" version="1.0">'
                '<rootfiles><rootfile full-path="OEBPS/content.opf" '
                'media-type="application/oebps-package+xml"/></rootfiles></container>')
            archive.writestr(
                "OEBPS/content.opf",
                '<?xml version="1.0"?>'
                '<package xmlns="http://www.idpf.org/2007/opf" version="2.0">'
                '<manifest><item id="ch1" href="text/ch1.xhtml" media-type="application/xhtml+xml"/>'
                '</manifest><spine><itemref idref="ch1"/></spine></package>')
            archive.writestr(
                "OEBPS/text/ch1.xhtml",
                '<html><body><h2>EPUB 章节</h2><p>第一段正文</p>'
                '<script>ignore()</script></body></html>')
        r = call("/sidecar/run", {"command": "document", "args": {"path": epub}}, timeout=30)
        text = ((r.get("result") or {}).get("text") or "")
        check("document 读 epub 章节（含标题、跳过脚本）",
              r.get("ok") is True and "EPUB 章节" in text and "第一段正文" in text
              and "ignore()" not in text, text[:240])

    # 字幕 / 笔记本 / 日历与联系人（v0.9.21 ⑫）：纯文本格式的三种提取器
    with tempfile.TemporaryDirectory() as tmp:
        srt = os.path.join(tmp, "ep01.srt")
        with open(srt, "w", encoding="utf-8") as handle:
            handle.write("1\r\n00:00:01,000 --> 00:00:03,500\r\n第一句\r\n续写\r\n\r\n"
                         "2\r\n00:00:04,000 --> 00:00:06,000\r\n第二句\r\n")
        r = call("/sidecar/run", {"command": "document", "args": {"path": srt}}, timeout=30)
        result = r.get("result") or {}
        text = result.get("text") or ""
        check("document 读 SRT：时间归一到毫秒、多行并成一句",
              r.get("ok") is True and result.get("kind") == "subtitles"
              and result.get("format") == "srt" and result.get("cues") == 2
              and "[00:00:01.000 → 00:00:03.500] 第一句 续写" in text, text[:200])

        vtt = os.path.join(tmp, "ep02.vtt")
        with open(vtt, "w", encoding="utf-8") as handle:
            handle.write("WEBVTT\n\nNOTE 注释块\n\n00:01.500 --> 00:03.000 align:start\n"
                         "<v 张三>Hello &amp; <i>world</i>\n")
        r = call("/sidecar/run", {"command": "document", "args": {"path": vtt}}, timeout=30)
        result = r.get("result") or {}
        text = result.get("text") or ""
        check("document 读 WebVTT：说话人保留、内联标签与 NOTE 去掉",
              r.get("ok") is True and result.get("format") == "vtt"
              and "张三: Hello & world" in text and "注释块" not in text
              and "align:start" not in text, text[:200])

        ass = os.path.join(tmp, "ep03.ass")
        with open(ass, "w", encoding="utf-8") as handle:
            handle.write("[Script Info]\nTitle: demo\n\n[Events]\n"
                         "Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\n"
                         "Dialogue: 0,0:00:01.00,0:00:03.50,Default,Alice,0,0,0,,{\\i1}Hello, world\\Nsecond\n")
        r = call("/sidecar/run", {"command": "document", "args": {"path": ass}}, timeout=30)
        result = r.get("result") or {}
        text = result.get("text") or ""
        check("document 读 ASS：按 Format 列取值、\\N 变空格、样式标签去掉",
              r.get("ok") is True and result.get("format") == "ass"
              and "Alice: Hello, world second" in text and "{\\i1}" not in text, text[:200])

        ipynb = os.path.join(tmp, "analysis.ipynb")
        with open(ipynb, "w", encoding="utf-8") as handle:
            handle.write(json.dumps({
                "nbformat": 4,
                "metadata": {"kernelspec": {"language": "python"}},
                "cells": [
                    {"cell_type": "markdown", "source": ["# 结论\n", "说明"]},
                    {"cell_type": "code", "source": "print(2 + 2)",
                     "outputs": [
                         {"output_type": "stream", "name": "stdout", "text": ["4\n"]},
                         {"output_type": "display_data", "data": {"image/png": "iVBORw0KGgo="}},
                     ]},
                ],
            }, ensure_ascii=False))
        r = call("/sidecar/run", {"command": "document", "args": {"path": ipynb}}, timeout=30)
        result = r.get("result") or {}
        text = result.get("text") or ""
        check("document 读 ipynb：markdown / 代码 / 文本输出",
              r.get("ok") is True and result.get("kind") == "notebook" and result.get("cells") == 2
              and "# 结论" in text and "```python\nprint(2 + 2)\n```" in text
              and "Output:\n```\n4\n```" in text, text[:240])
        check("document 读 ipynb：图片输出不进正文", "iVBORw0KGgo" not in text, text[-120:])

        ics = os.path.join(tmp, "meeting.ics")
        with open(ics, "w", encoding="utf-8") as handle:
            handle.write("BEGIN:VCALENDAR\r\nVERSION:2.0\r\nBEGIN:VEVENT\r\nUID:1\r\n"
                         "DTSTART;TZID=Asia/Shanghai:20240501T100000\r\n"
                         "DTEND;TZID=Asia/Shanghai:20240501T110000\r\n"
                         "SUMMARY:周会\r\nLOCATION:会议室 A\r\n"
                         "ATTENDEE:mailto:bob@example.com\r\n"
                         "DESCRIPTION:讨论\\,排期\\n下一步\r\n 续写\r\n"
                         "END:VEVENT\r\nEND:VCALENDAR\r\n")
        r = call("/sidecar/run", {"command": "document", "args": {"path": ics}}, timeout=30)
        result = r.get("result") or {}
        text = result.get("text") or ""
        check("document 读 ics：事件时间 / 地点 / 参与人",
              r.get("ok") is True and result.get("kind") == "calendar" and result.get("events") == 1
              and "2024-05-01 10:00 (Asia/Shanghai)" in text and "会议室 A" in text
              and "bob@example.com" in text, text[:260])
        check("document 读 ics：折行接上、转义还原",
              "讨论,排期 下一步续写" in text, text[:260])

        vcf = os.path.join(tmp, "contacts.vcf")
        with open(vcf, "w", encoding="utf-8") as handle:
            handle.write("BEGIN:VCARD\r\nVERSION:3.0\r\nFN:张三\r\nORG:Acme;研发\r\n"
                         "TEL;TYPE=cell:+86 138 0000 0000\r\nEMAIL;TYPE=work:z@example.com\r\n"
                         "END:VCARD\r\nBEGIN:VCARD\r\nVERSION:2.1\r\n"
                         "FN;CHARSET=UTF-8;ENCODING=QUOTED-PRINTABLE:=E6=9D=8E=E5=9B=9B\r\n"
                         "END:VCARD\r\n")
        r = call("/sidecar/run", {"command": "document", "args": {"path": vcf}}, timeout=30)
        result = r.get("result") or {}
        text = result.get("text") or ""
        check("document 读 vcf：联系人字段与 quoted-printable",
              r.get("ok") is True and result.get("kind") == "contacts" and result.get("cards") == 2
              and "## 张三" in text and "Acme / 研发" in text
              and "+86 138 0000 0000 (cell)" in text and "## 李四" in text, text[:260])

        # FictionBook .fb2（v0.9.28 ⑫-1）：标题/作者/两节/实体解码/忽略 binary；
        # readDocument 走 Rust 侧车并带 Sections 计数。
        fb2 = os.path.join(tmp, "sample.fb2")
        with open(fb2, "w", encoding="utf-8") as handle:
            handle.write("""<?xml version="1.0" encoding="UTF-8"?>
<FictionBook xmlns="http://www.gribuser.ru/xml/fictionbook/2.0">
<description><title-info>
<book-title>Test &amp; Book</book-title>
<author><first-name>Alice</first-name><last-name>Smith</last-name></author>
</title-info></description>
<body>
<section><title><p>Chapter One</p></title><p>First &amp; paragraph.</p></section>
<section><title><p>Chapter Two</p></title><p>Second &lt;text&gt;.</p></section>
</body>
<binary id="cover" content-type="image/png">QkFTRTY0U0VDUkVU</binary>
</FictionBook>""")
        r = call("/sidecar/run", {"command": "document", "args": {"path": fb2}}, timeout=30)
        result = r.get("result") or {}
        text = result.get("text") or ""
        fb2_agent = ""
        data_dir = (call("/state", timeout=5).get("startup") or {}).get("dataDir") or ""
        workspace_fixture = os.path.join(data_dir, "agent-workspace", "sidecar-e2e")
        if data_dir:
            os.makedirs(workspace_fixture, exist_ok=True)
            with open(fb2, "rb") as src, open(os.path.join(workspace_fixture, "sample.fb2"), "wb") as dst:
                dst.write(src.read())
            chain_res = call("/diag/tool-chain", {"steps": [
                {"tool": "readDocument", "args": {"path": "sidecar-e2e/sample.fb2"}}]}, timeout=60)
            fb2_agent = chain_res.get("text") or ""
            try:
                os.remove(os.path.join(workspace_fixture, "sample.fb2"))
            except OSError:
                pass
        check("document 读 fb2：标题/作者/两节/实体/忽略 binary + readDocument 路由",
              r.get("ok") is True and result.get("kind") == "fb2"
              and result.get("sectionCount") == 2
              and "## Test & Book" in text and "Author: Alice Smith" in text
              and "## Chapter One" in text and "First & paragraph." in text
              and "## Chapter Two" in text and "Second <text>." in text
              and "QkFTRTY0U0VDUkVU" not in text
              and "Document text (fb2, sample.fb2)" in fb2_agent
              and "Sections: 2" in fb2_agent,
              (r.get("ok"), result.get("kind"), result.get("sectionCount"), text[:200], fb2_agent[:200]))

        # 扁平 ODF .fodt/.fodp/.fods（v0.9.28 ⑫-1）：单 XML 解析；fodp/fods 走
        # readDocument 路由并带 Slides:/Sheets: 计数。
        fodt = os.path.join(tmp, "sample.fodt")
        with open(fodt, "w", encoding="utf-8") as handle:
            handle.write("""<?xml version="1.0" encoding="UTF-8"?>
<office:document xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
 xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" office:version="1.3">
<office:body><office:text>
<text:h text:outline-level="1">Flat Heading</text:h>
<text:p>Flat paragraph &amp; text.</text:p>
<office:binary-data>QkFTRTY0U0VDUkVU</office:binary-data>
</office:text></office:body></office:document>""")
        fodp = os.path.join(tmp, "sample.fodp")
        with open(fodp, "w", encoding="utf-8") as handle:
            handle.write("""<?xml version="1.0" encoding="UTF-8"?>
<office:document xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
 xmlns:draw="urn:oasis:names:tc:opendocument:xmlns:drawing:1.0"
 xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" office:version="1.3">
<office:body><office:presentation>
<draw:page draw:name="One"><draw:frame><draw:text-box><text:p>Page One</text:p></draw:text-box></draw:frame></draw:page>
<draw:page draw:name="Two"><draw:frame><draw:text-box><text:p>Page Two</text:p></draw:text-box></draw:frame></draw:page>
</office:presentation></office:body></office:document>""")
        fods = os.path.join(tmp, "sample.fods")
        with open(fods, "w", encoding="utf-8") as handle:
            handle.write("""<?xml version="1.0" encoding="UTF-8"?>
<office:document xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
 xmlns:table="urn:oasis:names:tc:opendocument:xmlns:table:1.0"
 xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" office:version="1.3">
<office:body><office:spreadsheet>
<table:table table:name="Data"><table:table-row>
<table:table-cell><text:p>Name</text:p></table:table-cell>
<table:table-cell><text:p>Qty</text:p></table:table-cell>
</table:table-row><table:table-row>
<table:table-cell><text:p>Apple</text:p></table:table-cell>
<table:table-cell><text:p>3</text:p></table:table-cell>
</table:table-row></table:table>
<table:table table:name="Other"><table:table-row>
<table:table-cell><text:p>X</text:p></table:table-cell>
</table:table-row></table:table>
</office:spreadsheet></office:body></office:document>""")
        r_fodt = call("/sidecar/run", {"command": "document", "args": {"path": fodt}}, timeout=30)
        res_fodt = r_fodt.get("result") or {}
        r_fodp = call("/sidecar/run", {"command": "document", "args": {"path": fodp}}, timeout=30)
        res_fodp = r_fodp.get("result") or {}
        r_fods = call("/sidecar/run", {"command": "document", "args": {"path": fods}}, timeout=30)
        res_fods = r_fods.get("result") or {}
        fodp_agent = ""
        fods_agent = ""
        if data_dir:
            for name, src in (("sample.fodp", fodp), ("sample.fods", fods)):
                with open(src, "rb") as fsrc, open(os.path.join(workspace_fixture, name), "wb") as fdst:
                    fdst.write(fsrc.read())
            chain_res = call("/diag/tool-chain", {"steps": [
                {"tool": "readDocument", "args": {"path": "sidecar-e2e/sample.fodp"}}]}, timeout=60)
            fodp_agent = chain_res.get("text") or ""
            chain_res = call("/diag/tool-chain", {"steps": [
                {"tool": "readDocument", "args": {"path": "sidecar-e2e/sample.fods"}}]}, timeout=60)
            fods_agent = chain_res.get("text") or ""
            for name in ("sample.fodp", "sample.fods"):
                try:
                    os.remove(os.path.join(workspace_fixture, name))
                except OSError:
                    pass
        fodt_text = res_fodt.get("text") or ""
        fodp_text = res_fodp.get("text") or ""
        fods_text = res_fods.get("text") or ""
        check("document 读扁平 ODF（fodt 段落/标题、fodp 两页、fods 两表）+ readDocument 计数",
              r_fodt.get("ok") is True and res_fodt.get("kind") == "fodt"
              and "Flat Heading" in fodt_text and "Flat paragraph & text." in fodt_text
              and "QkFTRTY0U0VDUkVU" not in fodt_text
              and r_fodp.get("ok") is True and res_fodp.get("kind") == "fodp"
              and res_fodp.get("slideCount") == 2
              and "## Slide 1" in fodp_text and "Page One" in fodp_text
              and "## Slide 2" in fodp_text and "Page Two" in fodp_text
              and r_fods.get("ok") is True and res_fods.get("kind") == "fods"
              and len(res_fods.get("sheets") or []) == 2
              and "## Sheet 1 — Data" in fods_text and "| Apple | 3 |" in fods_text
              and "## Sheet 2 — Other" in fods_text
              and "Slides: 2" in fodp_agent and "Sheets: 2" in fods_agent,
              (res_fodt.get("kind"), fodt_text[:120], res_fodp.get("slideCount"),
               res_fods.get("kind"), fods_text[:120], fodp_agent[:120], fods_agent[:120]))

        # Kindle e-books .mobi/.azw3（v0.9.29 ⑫-1）：未加密 PalmDOC/KF8 取文；
        # DRM/HUFF 明确拒绝；readDocument 走 Rust 侧车并带 Book 摘要。
        import struct

        def exth_item(kind, data):
            return struct.pack(">II", kind, 8 + len(data)) + data

        def make_mobi(records, *, encoding=65001, version=6, encryption=0,
                      compression=1, title="Kindle Book", author="Ada Lovelace",
                      text_length=None):
            total = text_length if text_length is not None else (
                sum(len(r) for r in records) if compression == 1 else 0)
            rec0 = bytearray(16 + 232)
            struct.pack_into(">H", rec0, 0, compression)
            struct.pack_into(">I", rec0, 4, total)
            struct.pack_into(">H", rec0, 8, len(records))
            struct.pack_into(">H", rec0, 10, 4096)
            struct.pack_into(">H", rec0, 12, encryption)
            rec0[16:20] = b"MOBI"
            struct.pack_into(">I", rec0, 20, 232)
            struct.pack_into(">I", rec0, 24, 2)
            struct.pack_into(">I", rec0, 28, encoding)
            struct.pack_into(">I", rec0, 36, version)
            struct.pack_into(">I", rec0, 16 + 112, 0x40)
            title_b = title.encode("utf-8" if encoding == 65001 else "windows-1252")
            author_b = author.encode("utf-8" if encoding == 65001 else "windows-1252")
            body = exth_item(503, title_b) + exth_item(100, author_b)
            rec0.extend(b"EXTH" + struct.pack(">II", 12 + len(body), 2) + body)
            struct.pack_into(">I", rec0, 16 + 68, len(rec0))
            struct.pack_into(">I", rec0, 16 + 72, len(title_b))
            rec0.extend(title_b)
            all_records = [bytes(rec0)] + [bytes(r) for r in records]
            table_end = 78 + len(all_records) * 8
            out = bytearray(b"\x00" * 78)
            struct.pack_into(">H", out, 76, len(all_records))
            offset = table_end
            table = bytearray()
            for index, rec in enumerate(all_records):
                table.extend(struct.pack(">I", offset))
                table.extend(bytes([0, 0, 0, index & 0xFF]))
                offset += len(rec)
            out.extend(table)
            for rec in all_records:
                out.extend(rec)
            return bytes(out)

        mobi_path = os.path.join(tmp, "kindle.mobi")
        mobi_html = b"<html><body><h1>Chapter One</h1><p>PalmDOC body text.</p></body></html>"
        with open(mobi_path, "wb") as handle:
            handle.write(make_mobi([mobi_html], title="Pocket Book", author="Grace Hopper"))
        r = call("/sidecar/run", {"command": "document", "args": {"path": mobi_path}}, timeout=30)
        result = r.get("result") or {}
        text = result.get("text") or ""
        check("document 读 mobi：标题/作者/正文与 format=mobi",
              r.get("ok") is True and result.get("kind") == "mobi"
              and result.get("format") == "mobi" and result.get("title") == "Pocket Book"
              and result.get("author") == "Grace Hopper"
              and "Chapter One" in text and "PalmDOC body text." in text,
              (result.get("kind"), result.get("format"), result.get("title"), text[:160]))

        azw3_path = os.path.join(tmp, "kindle.azw3")
        part_one = b"<p>Part One</p>"
        part_two = b"<p>Part Two</p>"
        with open(azw3_path, "wb") as handle:
            handle.write(make_mobi([part_one, part_two], version=8,
                                   title="KF8 Book", author="Alan Turing",
                                   text_length=len(part_one)))
        r = call("/sidecar/run", {"command": "document", "args": {"path": azw3_path}}, timeout=30)
        result = r.get("result") or {}
        text = result.get("text") or ""
        check("document 读 azw3：KF8/UTF-8/跨记录截断",
              r.get("ok") is True and result.get("kind") == "azw3"
              and result.get("format") == "kf8" and result.get("title") == "KF8 Book"
              and "Part One" in text and "Part Two" not in text,
              (result.get("kind"), result.get("format"), text[:120]))

        drm_path = os.path.join(tmp, "locked.azw")
        with open(drm_path, "wb") as handle:
            handle.write(make_mobi([mobi_html], encryption=1, title="Locked"))
        r = call("/sidecar/run", {"command": "document", "args": {"path": drm_path}}, timeout=30)
        check("document 拒绝加密/DRM MOBI（不崩）",
              r.get("ok") is False and ("DRM" in json.dumps(r) or "encrypted" in json.dumps(r)),
              json.dumps(r, ensure_ascii=False)[:240])

        huff_path = os.path.join(tmp, "huff.mobi")
        with open(huff_path, "wb") as handle:
            handle.write(make_mobi([mobi_html], compression=17480, title="Huff"))
        r = call("/sidecar/run", {"command": "document", "args": {"path": huff_path}}, timeout=30)
        check("document 拒绝 HUFF/CDIC MOBI（不崩）",
              r.get("ok") is False and "HUFF/CDIC" in json.dumps(r),
              json.dumps(r, ensure_ascii=False)[:240])

        data_dir = (call("/state", timeout=5).get("startup") or {}).get("dataDir") or ""
        mobi_agent = ""
        if data_dir:
            ws_dir = os.path.join(data_dir, "agent-workspace", "sidecar-e2e")
            os.makedirs(ws_dir, exist_ok=True)
            with open(mobi_path, "rb") as src, open(os.path.join(ws_dir, "sample.mobi"), "wb") as dst:
                dst.write(src.read())
            chain = call("/diag/tool-chain", {"steps": [
                {"tool": "readDocument", "args": {"path": "sidecar-e2e/sample.mobi"}}]}, timeout=60)
            mobi_agent = chain.get("text") or ""
            try:
                os.remove(os.path.join(ws_dir, "sample.mobi"))
            except OSError:
                pass
        check("readDocument 读 .mobi 并附 Book 摘要",
              "Document text (mobi, sample.mobi)" in mobi_agent
              and "Book: Pocket Book · Grace Hopper · mobi" in mobi_agent
              and "PalmDOC body text." in mobi_agent,
              mobi_agent[:260])

        odd = os.path.join(tmp, "notes.xyz")
        with open(odd, "w", encoding="utf-8") as handle:
            handle.write("x")
        r = call("/sidecar/run", {"command": "document", "args": {"path": odd}}, timeout=30)
        message = json.dumps(r, ensure_ascii=False)
        check("document 对不认识的扩展名报出新增格式",
              r.get("ok") is False and "ipynb" in message and "ics" in message, message[:240])

    # run：超时整组击杀 / 大输出留尾 / 沙箱两档（目标放在临时目录之外）
    marker = "/var/tmp/desire-run-marker-%d.txt" % os.getpid()
    if os.path.exists(marker):
        os.remove(marker)
    r = call("/sidecar/run", {"command": "run", "args": {
        "tool": "/bin/sh", "args": ["-c", "sleep 1; touch %s" % marker], "timeoutMs": 300}}, timeout=20)
    result = r.get("result") or {}
    check("run 超时", r.get("ok") is True and result.get("timedOut") is True, r)
    time.sleep(1.6)
    check("run 超时杀整组（孙进程没跑完）", not os.path.exists(marker), marker)

    r = call("/sidecar/run", {"command": "run", "args": {
        "tool": "/bin/sh",
        "args": ["-c", "i=0; while [ $i -lt 20000 ]; do echo line$i; i=$((i+1)); done"]}}, timeout=30)
    result = r.get("result") or {}
    stdout = result.get("stdout") or {}
    check("run 大输出留尾",
          stdout.get("truncated") is True and "line19999" in (stdout.get("tail") or ""),
          (stdout.get("totalBytes"), (stdout.get("tail") or "")[-40:]))

    denied = "/var/tmp/desire-sandbox-denied-%d.txt" % os.getpid()
    if os.path.exists(denied):
        os.remove(denied)
    r = call("/sidecar/run", {"command": "run", "args": {
        "tool": "/bin/sh", "args": ["-c", "echo x > %s" % denied], "sandbox": "readonly"}}, timeout=20)
    result = r.get("result") or {}
    check("run 只读沙箱拒绝临时目录之外的写入",
          r.get("ok") is True and result.get("sandboxApplied") == "readonly"
          and result.get("exitCode") != 0 and not os.path.exists(denied),
          (result.get("exitCode"), os.path.exists(denied)))

    ws = "/var/tmp/desire-sandbox-ws-%d" % os.getpid()
    os.makedirs(ws, exist_ok=True)
    allowed = os.path.join(ws, "allowed.txt")
    r = call("/sidecar/run", {"command": "run", "args": {
        "tool": "/bin/sh", "args": ["-c", "echo x > %s" % allowed],
        "sandbox": "workspace", "workspace": ws}}, timeout=20)
    result = r.get("result") or {}
    check("run 工作区沙箱允许写工作区",
          r.get("ok") is True and result.get("exitCode") == 0 and os.path.exists(allowed),
          (result.get("exitCode"), os.path.exists(allowed)))
    for path in (allowed, denied):
        if os.path.exists(path):
            os.remove(path)
    if os.path.isdir(ws):
        os.rmdir(ws)

    # 桥：SidecarClient 定位 + 调用 + 覆盖兜底
    r = call("/sidecar/info", timeout=15)
    check("桥握手 available", r.get("available") is True, r)
    check("桥握手路径指向包内二进制", r.get("path") == binary, (r.get("path"), binary))
    check("桥握手命令含 ping", "ping" in (r.get("commands") or []), r.get("commands"))

    r = call("/sidecar/run", {"command": "ping", "args": {"from": "bridge"}}, timeout=20)
    check("桥跑 ping", r.get("ok") is True
          and (r.get("result") or {}).get("pong") is True, r)
    r = call("/sidecar/run", {"command": "nope"}, timeout=20)
    check("桥跑未知命令报错", r.get("ok") is False and "usage" in str(r.get("error")), r)

    r = call("/sidecar/override", {"path": "/nonexistent/desire-tools"}, timeout=15)
    check("覆盖到不存在的二进制即不可用", r.get("available") is False, r)
    r = call("/sidecar/run", {"command": "ping"}, timeout=20)
    check("不可用时调用失败但不崩桥", r.get("ok") is False, r)
    r = call("/sidecar/override", {"path": ""}, timeout=15)
    check("恢复随包二进制", r.get("available") is True, r)

    failed = [item for item in res if not item[1]]
    print("\nRESULT %d/%d" % (len(res) - len(failed), len(res)))
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
