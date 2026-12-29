'use strict';
const {contextBridge, ipcRenderer} = require('electron');

// Loaded only by the local toolbar, never by the website.
const commands = new Set(['go', 'back', 'forward', 'reload', 'home', 'toggle', 'exit',
    'history', 'historyClose', 'historyOpen', 'historyRemove', 'historyClear',
    'minimize', 'maximize', 'close', 'pin', 'overlay', 'follow', 'continue',
    'dragStart', 'dragEnd', 'resizeStart', 'ready']);
contextBridge.exposeInMainWorld('zc', {
    send(type, data) {
        if (commands.has(type)) ipcRenderer.send('command', type, data);
    },
    on(callback) {
        ipcRenderer.on('update', (_event, type, data) => callback(type, data));
    }
});
