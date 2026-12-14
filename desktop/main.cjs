const {app, BrowserWindow, clipboard, globalShortcut, ipcMain, net, protocol, shell, systemPreferences} = require('electron');
const path = require('node:path');
const {pathToFileURL} = require('node:url');
const {createFeed} = require('./feed.cjs');
const {createShortcut} = require('./shortcut.cjs');

const origin = 'vanish://studio';
const pageURL = `${origin}/index.html`;
const assets = new Set(['index.html', 'style.css', 'studio.js', 'teleport.js']);
protocol.registerSchemesAsPrivileged([
  {scheme: 'vanish', privileges: {standard: true, secure: true, supportFetchAPI: true}},
]);
const feed = createFeed(app.isPackaged ? 48731 : Number(process.env.VANISH_PORT ?? 48731));
const setup = {url: '', error: '', platform: process.platform,
  demo: process.argv.includes('--demo')};
let window;

function openWindow() {
  window = new BrowserWindow({
    title: 'Vanish Cam', width: 1060, height: 690, minWidth: 580, minHeight: 590,
    backgroundColor: '#100e16', autoHideMenuBar: true,
    webPreferences: {
      preload: path.join(__dirname, 'preload.cjs'),
      sandbox: true,
      contextIsolation: true,
      nodeIntegration: false,
      backgroundThrottling: false,
    },
  });
  const contents = window.webContents;
  contents.setWindowOpenHandler(() => ({action: 'deny'}));
  contents.on('will-navigate', (event) => event.preventDefault());
  contents.on('render-process-gone', () => feed.clear());
  contents.session.setPermissionCheckHandler((source, permission, _origin, details) =>
    source === contents && permission === 'media' && details.isMainFrame &&
    details.mediaType === 'video' && (details.requestingUrl === pageURL || _origin === origin));
  contents.session.setPermissionRequestHandler((source, permission, callback, details) =>
    callback(source === contents && permission === 'media' && details.isMainFrame &&
      details.requestingUrl === pageURL && details.mediaTypes?.length === 1 && details.mediaTypes[0] === 'video'));
  window.on('closed', () => { window = undefined; feed.clear(); });
  window.loadURL(pageURL);
}

function localHandler(channel, action) {
  ipcMain.handle(channel, (event, ...args) => {
    if (event.sender !== window?.webContents || event.senderFrame?.url !== pageURL) return;
    return action(...args);
  });
}

if (!app.requestSingleInstanceLock()) {
  app.quit();
} else {
  app.on('second-instance', () => {
    if (!window) return;
    if (window.isMinimized()) window.restore();
    window.focus();
  });

  app.whenReady().then(async () => {
    try {
      setup.url = await feed.listen();
    } catch (error) {
      setup.error = error.code === 'EADDRINUSE'
        ? 'Feed port in use. Quit the other Vanish Cam instance and reopen this app.'
        : `Could not start the local feed (${error.code ?? 'unknown error'}).`;
    }

    protocol.handle('vanish', (request) => {
      const address = new URL(request.url);
      const asset = address.pathname.slice(1);
      if (address.host !== 'studio' || !assets.has(asset)) return new Response(null, {status: 404});
      return net.fetch(pathToFileURL(path.join(__dirname, asset)).href);
    });
    const shortcut = createShortcut({
      globalShortcut, platform: process.platform, directory: app.getPath('userData'),
      action: () => window?.webContents.send('vanish:toggle'),
    });
    localHandler('vanish:setup', () => ({...setup, shortcut: shortcut.state()}));
    localHandler('vanish:shortcut', (value) => shortcut.save(value));
    localHandler('vanish:camera', () => process.platform !== 'darwin' ||
      systemPreferences.askForMediaAccess('camera'));
    localHandler('vanish:frame', (bytes) => feed.submit(bytes));
    localHandler('vanish:copy', () => clipboard.writeText(setup.url));
    localHandler('vanish:obs', () => shell.openExternal('https://obsproject.com/download'));
    openWindow();
  });

  app.on('activate', () => { if (!window) openWindow(); });
  app.on('window-all-closed', () => app.quit());
  app.on('will-quit', () => { globalShortcut.unregisterAll(); feed.close(); });
}
