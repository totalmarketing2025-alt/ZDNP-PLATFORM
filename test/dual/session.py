"""Transport regression test. Run a temporary copy against a loopback-only synthetic service."""
import subprocess,tempfile,pathlib,threading,http.server,urllib.request,urllib.error,json,os,shutil
here=pathlib.Path(__file__).resolve().parents[2]
old=threading.Event()
release=threading.Event()
class Mock(http.server.BaseHTTPRequestHandler):
 def log_message(self,*args):pass
 def do_GET(self):
  if self.path=='/api/slow':
   old.set()
   release.wait(10)
   self.send_response(401)
  elif self.path=='/api/me':
   self.send_response(200 if self.headers.get('Cookie')=='sid='+'b'*64 else 401)
  else:self.send_response(404)
  self.end_headers()
  self.wfile.write(b'{}')
 def do_POST(self):
  self.send_response(200)
  self.send_header('Set-Cookie','sid='+'b'*64+'; HttpOnly; Secure; SameSite=Strict; Path=/')
  self.end_headers()
  self.wfile.write(b'{}')
server=http.server.ThreadingHTTPServer(('127.0.0.1',0),Mock)
threading.Thread(target=server.serve_forever,daemon=True).start()
with tempfile.TemporaryDirectory() as tmp:
 d=pathlib.Path(tmp)
 (d/'web').mkdir();(d/'web/index.html').write_text('test')
 s=(here/'compat/dual/main.go').read_text()
 assert 'https://zdnp-e-podnesoci-app-api.totalmarketing2025.workers.dev' in s
 (d/'main.go').write_text(s.replace('https://zdnp-e-podnesoci-app-api.totalmarketing2025.workers.dev','http://127.0.0.1:'+str(server.server_port)))
 (d/'stub.go').write_text('package main; import "fmt";func openBrowser(s string){fmt.Println(s)}')
 subprocess.run(['go','build','-o','proxy','main.go','stub.go'],cwd=d,check=True)
 child=subprocess.Popen([str(d/'proxy')],stdout=subprocess.PIPE,text=True)
 try:
  base=child.stdout.readline().strip()
  assert base.startswith('http://127.0.0.1:')
  def call(s,post=False):
   req=urllib.request.Request(base+s,b'{}' if post else None,headers={'Origin':base.split('/',3)[0]+'//'+base.split('/')[2]})
   try:
    with urllib.request.build_opener(urllib.request.ProxyHandler({})).open(req,timeout=10) as r:
     assert 'Set-Cookie' not in r.headers
     return r.status,json.load(r)
   except urllib.error.HTTPError as e:return e.code,{}
  stale=threading.Thread(target=lambda:call('api/slow'))
  stale.start();assert old.wait(8)
  assert call('api/login',True)[0]==200
  assert call('state')[1]['active']
  release.set();stale.join()
  assert call('api/me')[0]==200,'late 401 cleared the new session'
  assert call('api/logout',True)[0]==200
  assert not call('state')[1]['active']
  print('PASS session isolation and logout')
 finally:
  child.terminate();child.wait();server.shutdown()
