// CI only. Execute in an installed test instance with no account or user data.
const fs = require('fs');
app.on('browser-window-created', (_, w) => {
  const wc = w.webContents;
  const timer = setInterval(async () => {
    if (w.isDestroyed() || w.getTitle() !== title) return;
    clearInterval(timer);
    try {
      await new Promise(r => setTimeout(r, 2000));
      const result = await wc.executeJavaScript(`(async()=>{
        if (!window.zdnpReady || !document.querySelector('flt-glass-pane') ||
            typeof require !== 'undefined' || typeof process !== 'undefined')return 'bad-render';
        const h=await fetch('./api/health',{signal:AbortSignal.timeout(18000)});
        const obj=await h.json().catch(()=>({}));
        const me=await fetch('./api/me',{signal:AbortSignal.timeout(18000)});
        return [h.status,obj.ok,obj.service,me.status].join(' ');
      })()`);
      fs.writeFileSync(process.env.QA_PNG,(await wc.capturePage()).toPNG());
      fs.writeFileSync(process.env.QA_PNG+'.txt', result);
    }finally{w.close()}
  },300);
});
