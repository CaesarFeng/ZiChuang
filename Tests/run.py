"""Run the isolated WebKit UI test in a normal macOS desktop session, after ./build.sh --test."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import subprocess
import threading

ROOT = Path(__file__).resolve().parent.parent
APP = ROOT / ".build/ReaderTest.app/Contents/MacOS/ZiChuang"
DYNAMIC = """<!doctype html><meta charset="UTF-8"><title>动态页面</title>
<nav>首页</nav><main><h1>今天的湖面</h1><div id="news"></div></main>
<script>
setTimeout(() => {
    const news = document.getElementById('news');
    for (let i=1; i<=40; ++i) {
        const item = document.createElement("p");
        item.textContent = "第" + i + "段，湖面起了涟漪。";
        news.appendChild(item);
    }
    document.title = '加载完毕';
}, 100);
</script>
<footer><a href="/fixture" target="_blank">前往测试文章</a></footer>""".encode()

PAGES = """<!doctype html><meta charset="utf-8"><title>阅读跳转</title>
<article><h1>阅读跳转</h1>
<p>🍃   重名 <a href="/fixture" target="_blank"><em>重</em>名</a> 和 <a href="#target">页内</a>。</p>
<p><a href="javascript:void(0)">无效</a><a href="file:///tmp/no">本地</a></p>
<ol><li>列表中的<a href="/dynamic">动态页</a></li></ol>
<h2 id="target">页内标题</h2><p>第一段</p></article>
<nav class="pagination"><a href="/dynamic">2</a><a hidden href="/fixture">下一章</a>
<button type="button" onclick="document.querySelector('article').innerHTML='<h1>新的一页</h1><p>由网站按钮切换。</p>'">下一页</button></nav>""".encode()

INFINITE = """<!doctype html><meta charset="utf-8"><title>滚动续读</title>
<main><h1>滚动续读</h1></main>
<script>
const root = document.querySelector("main");
for (let i=0; i<80; i++) root.innerHTML += '<p>第' + i + '段正文。</p>';
addEventListener("scroll", function more() {
    if (innerHeight + scrollY < document.scrollingElement.scrollHeight - 10) return;
    removeEventListener("scroll", more);
    root.insertAdjacentHTML("beforeend","<h2>第二章</h2><p>滚动后才出现。</p>");
});
</script>""".encode()


class Fixture(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/fixture":
            body = (ROOT / "Tests/extraction.html").read_bytes()
        elif self.path == "/dynamic":
            body = DYNAMIC
        elif self.path == "/pages":
            body = PAGES
        elif self.path == "/infinite":
            body = INFINITE
        else:
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)


with ThreadingHTTPServer(("127.0.0.1", 0), Fixture) as server:
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        result = subprocess.run([str(APP), str(server.server_port)], cwd=ROOT, timeout=55)
    finally:
        server.shutdown()
    raise SystemExit(result.returncode)
