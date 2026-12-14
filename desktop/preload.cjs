const {contextBridge, ipcRenderer} = require('electron');

contextBridge.exposeInMainWorld('vanish', {
  setup: () => ipcRenderer.invoke('vanish:setup'),
  allowCamera: () => ipcRenderer.invoke('vanish:camera'),
  saveShortcut: (value) => ipcRenderer.invoke('vanish:shortcut', value),
  sendFrame: (bytes) => ipcRenderer.invoke('vanish:frame', bytes),
  copyFeed: () => ipcRenderer.invoke('vanish:copy'),
  openOBS: () => ipcRenderer.invoke('vanish:obs'),
  onToggle: (callback) => ipcRenderer.on('vanish:toggle', () => callback()),
});
