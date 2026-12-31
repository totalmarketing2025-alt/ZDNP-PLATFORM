// Appended only to an installed CI copy, after the unmodified shortcut tests.
const fs = require('fs');
app.on('browser-window-created', (_, w) => {
  const wc = w.webContents;
  const timer = setInterval(async () => {
    if (w.isDestroyed() || w.getTitle() !== title) return;
    clearInterval(timer);
    await new Promise(r => setTimeout(r, 2200));
    const ok = await wc.executeJavaScript("window.zdnpReady === true && typeof require === 'undefined' && typeof process === 'undefined' && !!document.querySelector('flt-glass-pane')");
    if (ok) fs.writeFileSync(process.env.QA_PNG, (await wc.capturePage()).toPNG());
    w.close();
  }, 300);
});
