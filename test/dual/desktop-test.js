// Test-only code appended to a disposable, isolated runner copy.
// The mock gateway is launched by roundtrip.mjs with a loopback-only Worker.
const fs = require('fs');
const delay = ms => new Promise(resolve=>setTimeout(resolve,ms));
app.on('browser-window-created', (_, w) => {
  const wc = w.webContents;
  const seen = new Set();
  wc.session.webRequest.onCompleted(d => {
    if(d.statusCode===200 && d.url.startsWith(start+'api/'))seen.add(d.url.slice(start.length).split('?')[0]);
  });
  const out=process.env.QA_OUT;
  const record=s=>fs.appendFileSync(out+'.txt',s+'\n');
  const capture=async name=>fs.writeFileSync(out+name+'.png',(await wc.capturePage()).toPNG());
  async function click(x,y) {
    for(const type of ['mouseMove','mouseDown','mouseUp']){
      wc.sendInputEvent({type, x,y, button:'left',clickCount:1});
      await delay(80);
    }
    await delay(450);
  }
  async function run(){
    w.setContentSize(1120,800);
    for(let n=0;n<90&&w.getTitle()!==title;n++)await delay(300);
    await delay(1800);
    const [width,height]=await wc.executeJavaScript('[innerWidth,innerHeight]');
    record('Window viewport '+width+'x'+height);
    if(w.getTitle()!==title)throw Error('first frame missing');
    await capture('-login');
    w.focus();wc.focus();
    await click(width/2|0,(height/2-30)|0);await wc.insertText('qa.closed_unit');
    await click(width/2|0,(height/2+47)|0);await wc.insertText('test-only-updated-9876');
    await click(width/2|0,(height/2+120)|0);
    await delay(5500);
    await capture('-view');
    for(const p of ['api/login','api/me','api/profile','api/requests','api/notifications']){
      if(!seen.has(p))throw Error('missing response '+p);
    }
    record('PASS login, dashboard and notifications');
    seen.clear();wc.reload();await delay(5500);
    if(!seen.has('api/requests')||!seen.has('api/me'))throw Error('reload');
    await click(width-24,27);await delay(2000);
    if(!seen.has('api/logout'))throw Error('logout');
    record('PASS reload and logout');
    w.close();
  }
  run().catch(e=>{record('FAIL '+e.message);app.exit(1)});
});
