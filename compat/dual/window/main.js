'use strict';
const {app, BrowserWindow, Menu, dialog, session} = require('electron');
const path = require('path');
const start = process.env.ZDNP_START;
delete process.env.ZDNP_START;
const title = 'ЗДНП е-Поднесоци';
let win, timeout, closing = false;
function fail(reason) {
  if (closing) return;
  closing = true;
  clearTimeout(timeout);
  dialog.showErrorBox(title, reason);
  app.exit(0);
}
app.disableHardwareAcceleration();
app.enableSandbox();
app.setAppUserModelId('org.zdnp.epodnesoci.win7');
function focus() {
  if (!win || win.isDestroyed()) return;
  if (win.isMinimized()) win.restore();
  win.show();
  win.focus();
}
if (!/^http:\/\/127\.0\.0\.1:\d{1,5}\/[0-9a-f]{64}\/$/.test(start || '')) {
  fail('Отворете ја апликацијата преку кратенката ЗДНП на работната површина.');
} else if (!app.requestSingleInstanceLock()) {
  app.quit();
} else {
  app.on('second-instance', focus);
  app.on('window-all-closed', () => app.quit());
  app.whenReady().then(open).catch(() => fail('Не може да се отвори прозорецот. Проверете ја инсталацијата.'));
}

async function open() {
  Menu.setApplicationMenu(null);
  const origin = new URL(start).origin;
  const socket = start.replace('http:', 'ws:');
  const isolated = session.fromPartition('zdnp', {cache:false});
  const allowed = url => url.startsWith(start) || url.startsWith(socket) ||
    url.startsWith('blob:' + origin + '/') || url.startsWith('data:') || url === 'about:blank';
  isolated.webRequest.onBeforeRequest((details, cb) => cb({cancel:!allowed(details.url)}));
  isolated.setPermissionRequestHandler((wc, permission, cb) =>
    cb(!!wc && wc.getURL().startsWith(start) && permission === 'notifications'));
  isolated.setPermissionCheckHandler((wc, permission, source) =>
    permission === 'notifications' && source === origin);
  isolated.on('will-download', (event, item) => {
    if (!item.getURL().startsWith('blob:' + origin + '/')) event.preventDefault();
  });
  win = new BrowserWindow({
    width:1140, height:810, minWidth:640, minHeight:460, show:true,
    title:'ЗДНП • Стартување…', icon:path.join(process.resourcesPath, '..', '..', 'zdnp.ico'),
    backgroundColor:'#eef4f7', autoHideMenuBar:true,
    webPreferences:{session:isolated, nodeIntegration:false, contextIsolation:true,
      sandbox:true, webSecurity:true, devTools:false, plugins:true, spellcheck:false}
  });
  const wc = win.webContents;
  wc.setWindowOpenHandler(() => ({action:'deny'}));
  wc.on('will-navigate', (e, url) => { if (url.split('#')[0] !== start) e.preventDefault(); });
  wc.on('will-attach-webview', e => e.preventDefault());
  wc.on('page-title-updated', e => e.preventDefault());
  win.on('close', () => { closing = true; clearTimeout(timeout); });
  wc.on('render-process-gone', () => fail('Прекинат е приказот. Стартувајте ја апликацијата повторно.'));
  timeout = setTimeout(() => fail('Апликацијата не се вчита за 60 секунди. Проверете ја инсталацијата.'), 60000);
  await win.loadURL(start);
  while (!closing) {
    if (await wc.executeJavaScript('window.zdnpReady === true')) {
      clearTimeout(timeout);
      win.setTitle(title);
      focus();
      return;
    }
    await new Promise(resolve => setTimeout(resolve, 250));
  }
}
