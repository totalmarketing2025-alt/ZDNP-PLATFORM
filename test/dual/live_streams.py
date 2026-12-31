"""Local-only regression for both live routes through the desktop gateway."""
import pathlib,subprocess,tempfile,threading,json
from websockets.sync.server import serve
from websockets.sync.client import connect
root=pathlib.Path(__file__).resolve().parents[2]
def respond(ws):
 route=ws.request.path
 assert route in ('/api/chat/live','/api/visits/live')
 ws.send(json.dumps({'route':route,'refresh':True}))
 assert ws.recv(timeout=6)=='ack'
with serve(respond,'127.0.0.1',0) as service,tempfile.TemporaryDirectory() as tmp:
 threading.Thread(target=service.serve_forever,daemon=True).start()
 folder=pathlib.Path(tmp)
 (folder/'web').mkdir()
 (folder/'web/index.html').write_text('local')
 src=(root/'compat/dual/main.go').read_text()
 local='http://127.0.0.1:'+str(service.socket.getsockname()[1])
 src=src.replace('https://zdnp-e-podnesoci-app-api.totalmarketing2025.workers.dev',local)
 assert local in src and 'workers.dev' not in src
 (folder/'main.go').write_text(src)
 (folder/'stub.go').write_text('package main; import "fmt"; func openBrowser(url string){fmt.Println(url)}')
 subprocess.run(['go','build','-o','proxy','main.go','stub.go'],cwd=tmp,check=True)
 p=subprocess.Popen([str(folder/'proxy')],stdout=subprocess.PIPE,text=True)
 try:
  base=p.stdout.readline().strip()
  assert base.startswith('http://127.0.0.1:')
  origin=base.rsplit('/',2)[0]
  for route in ['api/chat/live','api/visits/live']:
   for i in range(3):
    with connect(base.replace('http:','ws:')+route,origin=origin,proxy=None,open_timeout=8,close_timeout=3) as client:
     assert json.loads(client.recv(timeout=8))=={'route':'/'+route,'refresh':True}
     client.send('ack')
   print('PASS',route,'open, receive, send, reconnect twice')
 finally:
  p.terminate();p.wait();service.shutdown()
