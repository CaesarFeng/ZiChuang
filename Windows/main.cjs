'use strict';

const {app, BrowserWindow, WebContentsView, Menu, ipcMain, screen, globalShortcut} = require('electron');
const path = require('node:path');
const {pathToFileURL} = require('node:url');
const {ReadingSession} = require('./session.cjs');
const {BrowsingHistory, trackHistory} = require('./history.cjs');
const {showWindow, registerVisibilityShortcut} = require('./visibility.cjs');
const {allowedURL, address, shortcut, boundsAt} = require('./controls.cjs');

const resource = name => path.join(__dirname, '..', 'Resources', name);
const localURL = name => pathToFileURL(resource(name)).href;
const samples = ['Home.html', 'Chapter.html'].map(localURL);
const sampleFiles = new Set([...samples, localURL('Reading.css'), localURL('Lake.svg')]);
const shellURL = pathToFileURL(path.join(__dirname, 'index.html')).href;
const safe = {contextIsolation: true, nodeIntegration: false, sandbox: true, webSecurity: true,
    webviewTag: false, devTools: false, navigateOnDragDrop: false};
const bar = 54, minWidth = 340, minHeight = 245;
const windows = process.platform === 'win32';
const allowed = url => allowedURL(url, samples);

function createBrowser() {
    Menu.setApplicationMenu(null);
    const win = new BrowserWindow({
        width: 900, height: 740, minWidth, minHeight,
        title: '字窗阅读', icon: resource('AppIcon.ico'),
        show: false, frame: false, transparent: true, backgroundColor: '#00000000',
        webPreferences: {...safe, preload: path.join(__dirname, 'preload.cjs')}
    });
    const ui = win.webContents;
    const view = new WebContentsView({
        webPreferences: {...safe, partition: 'persist:sites', backgroundThrottling: false}
    });
    const web = view.webContents;
    const reader = new ReadingSession({web, send, allowed});
    const history = web.navigationHistory;
    let historyVisible = false;
    const visits = new BrowsingHistory(path.join(app.getPath('userData'), 'history.json'), () => {
        if (historyVisible) sendHistory('historyUpdate');
    });
    trackHistory(web, visits);
    let attached = false, overlay = false, pin = false, ready = false;
    let dragTimer, helpTimer, helpVisible = false, restorePage = false;

    function layout() {
        const [width, height] = win.getContentSize();
        view.setBounds({x: 0, y: bar, width, height: Math.max(height - bar, 1)});
    }
    function showPage() {
        const visible = !reader.reading && !overlay;
        if (visible !== attached) {
            if (visible) {
                win.contentView.addChildView(view);
                layout();
            } else {
                win.contentView.removeChildView(view);
                ui.focus();
            }
            attached = visible;
        }
    }
    function send(type, data) {
        if (win.isDestroyed() || ui.isDestroyed() || !ready) return;
        if (type === 'reading') {
            showPage();
            win.setAlwaysOnTop(pin && data);
            if (!data && attached) web.focus();
        }
        ui.send('update', type, data);
    }
    function navigation() {
        if (web.isDestroyed()) return;
        const url = web.getURL();
        send('nav', {url: url.startsWith('file:') ? '' : url,
            back: history.canGoBack(), forward: history.canGoForward(), loading: web.isLoading()});
    }
    function sendHistory(type) {
        send(type, visits.entries);
        if (visits.error) send('historyError', visits.error);
    }
    function load(url) {
        if (!allowed(url)) return send('notice', '请输入有效的 HTTP 或 HTTPS 网址');
        reader.exit();
        web.loadURL(url).catch(error => {
            if (error.code !== 'ERR_ABORTED') send('notice', '无法载入网页，请检查网址和网络');
        });
        if (attached) web.focus();
    }
    function endDrag() {
        clearInterval(dragTimer);
        dragTimer = undefined;
    }
    function endInteraction() {
        endDrag();
        cancelHelp();
    }
    function startDrag(edge = '') {
        if (!reader.reading || overlay || win.isMaximized() || dragTimer) return;
        if (!['', 'n','ne','e','se','s','sw','w','nw'].includes(edge)) return;
        const from = screen.getCursorScreenPoint(), origin = win.getBounds();
        let last = from;
        dragTimer = setInterval(() => {
            const p = screen.getCursorScreenPoint();
            if (last.x === p.x && last.y === p.y) return;
            last = p;
            win.setBounds(boundsAt(origin, p.x - from.x, p.y - from.y, edge, minWidth, minHeight));
        }, 16);
    }
    function command(type, data) {
        switch (type) {
        case 'ready':
            if (ready) return;
            ready = true;
            showPage();
            win.show();
            send('visibilityShortcut', windows && !app.commandLine.hasSwitch('zc-no-global-shortcut') &&
                registerVisibilityShortcut(app, globalShortcut, win, endInteraction));
            load(samples[0]);
            break;
        case 'overlay':
            if (typeof data !== 'boolean') return;
            if (data && !overlay) restorePage = web.isFocused();
            overlay = data;
            showPage();
            if (!data && attached && restorePage) web.focus();
            break;
        case 'pin':
            pin = data === true;
            win.setAlwaysOnTop(reader.reading && pin);
            break;
        case 'dragEnd': endDrag(); break;
        case 'dragStart': startDrag(); break;
        case 'resizeStart': startDrag(data); break;
        case 'go': load(address(data)); break;
        case 'history':
            if (!historyVisible) visits.flush();
            historyVisible = true;
            sendHistory('history');
            break;
        case 'historyClose': historyVisible = false; break;
        case 'historyRemove': visits.remove(data); break;
        case 'historyClear': visits.clear(); break;
        case 'historyOpen':
            if (visits.entries.some(item => item.url === data)) load(data);
            break;
        case 'back':
        case 'forward':
            if (reader.reading) reader.history(type === 'back');
            else if (type === 'back' && history.canGoBack()) history.goBack();
            else if (type === 'forward' && history.canGoForward()) history.goForward();
            break;
        case 'home': load(samples[0]); break;
        case 'reload':
            reader.exit();
            if (web.isLoading()) web.stop();
            else web.reload();
            break;
        case 'toggle': reader.toggle(); break;
        case 'follow': reader.follow(data); break;
        case 'continue': reader.continueDown(); break;
        case 'exit': reader.exit(); break;
        case 'focusAddress':
            reader.exit();
            restorePage = false;
            ui.focus();
            send(type);
            break;
        case 'escape':
            if (!overlay && reader.busy && !reader.reading) reader.exit();
            send(type);
            break;
        case 'minimize': win.minimize(); break;
        case 'maximize': win.isMaximized() ? win.unmaximize() : win.maximize(); break;
        case 'close': win.close(); break;
        default: send(type, data);
        }
    }
    function ipc(event, type, data) {
        if (event.sender !== ui || event.senderFrame !== ui.mainFrame || event.senderFrame.url !== shellURL) return;
        command(type, data);
    }
    function cancelHelp() {
        clearTimeout(helpTimer);
        helpTimer = undefined;
        if (helpVisible) send('help', false);
        helpVisible = false;
    }
    function keyInput(event, input) {
        if (input.key === 'Control') {
            if (input.type === 'keyUp') cancelHelp();
            else if (!input.isAutoRepeat && !input.shift && !input.alt && !input.meta && !helpTimer) {
                helpTimer = setTimeout(() => {
                    helpVisible = true;
                    send('help', true);
                }, 300);
            }
            return;
        }
        if (input.type === 'keyDown') cancelHelp();
        const action = shortcut(input, reader.reading, overlay, historyVisible);
        if (!action) return;
        event.preventDefault();
        if (input.isAutoRepeat && !['scroll', 'font'].includes(action[0])) return;
        command(...action);
    }

    // Websites have no preload, no IPC, no native permissions and no access
    // to arbitrary files. Only the two bundled examples can be local pages.
    web.session.setPermissionRequestHandler((_contents, _permission, respond) => respond(false));
    web.session.setPermissionCheckHandler(() => false);
    web.session.on('will-download', event => event.preventDefault());
    web.session.webRequest.onBeforeRequest((request, respond) => {
        const {url, resourceType} = request;
        if (resourceType === 'mainFrame') return respond({cancel: !reader.canNavigate(url)});
        if (url.startsWith('file:')) return respond({cancel: !sampleFiles.has(url)});
        respond({cancel: false});
    });
    for (const event of ['will-redirect', 'will-navigate']) {
        web.on(event, (e, url) => {
            if (e.isMainFrame === false) return;
            if (!reader.canNavigate(e.url || url)) e.preventDefault();
        });
        ui.on(event, e => e.preventDefault());
    }
    ui.setWindowOpenHandler(() => ({action: 'deny'}));
    web.setWindowOpenHandler(({url, disposition}) => {
        if (!reader.reading && !overlay && ['foreground-tab', 'new-window'].includes(disposition) &&
            allowedURL(url, [])) setImmediate(() => { if (!win.isDestroyed()) load(url); });
        return {action: 'deny'};
    });
    for (const contents of [web, ui]) contents.on('before-input-event', keyInput);
    for (const event of ['did-start-loading','did-stop-loading','did-navigate','did-navigate-in-page'])
        web.on(event, navigation);
    web.on('render-process-gone', () => send('notice', '网页进程已关闭，请刷新页面'));
    win.on('resize', layout);
    win.on('blur', endInteraction);
    app.on('second-instance', () => { if (ready) showWindow(win); });
    win.on('closed', () => {
        ready = false;
        visits.flush();
        clearTimeout(helpTimer);
        endDrag();
        ipcMain.removeListener('command', ipc);
        reader.exit();
        if (!web.isDestroyed()) web.close();
    });
    ipcMain.on('command', ipc);
    ui.loadURL(shellURL).catch(() => app.exit(1));
    return {win, web, reader};
}

if (windows) app.setAppUserModelId('ZiChuang.Reader');
if (windows && !app.requestSingleInstanceLock()) {
    app.quit();
} else {
    app.on('window-all-closed', () => app.quit());
    app.whenReady().then(createBrowser);
}
