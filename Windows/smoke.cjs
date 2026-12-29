// This separate test entry is not included in the portable release.
'use strict';
const {app, BrowserWindow, webContents} = require('electron');
const {mkdtempSync} = require('node:fs');
const {createServer} = require('node:http');
const {once} = require('node:events');
const {tmpdir} = require('node:os');
const {join} = require('node:path');
const assert = require('node:assert/strict');
const {setTimeout: wait} = require('node:timers/promises');
app.setPath('userData', mkdtempSync(join(tmpdir(), 'zc-test-')));
app.commandLine.appendSwitch('zc-no-global-shortcut');
const {toggleWindow} = require('./visibility.cjs');
require('./main.cjs');
async function until(predicate, label) {
    for (let i = 0; i < 100; ++i) {
        if (await predicate()) {
            console.log('PASS', label);
            return;
        }
        await wait(75);
    }
    throw new Error('Timeout: ' + label);
}
async function testVisibility(win, run) {
    // Exercise the same action without registering or sending a system key.
    const taskbar = [], setSkip = win.setSkipTaskbar;
    if (process.platform === 'win32') {
        win.setSkipTaskbar = skip => { taskbar.push(skip); setSkip.call(win, skip); };
    }
    try {
        toggleWindow(win);
        await until(() => !win.isVisible() && !win.isMinimized(), 'hide window');
        toggleWindow(win);
        await until(() => win.isVisible() && win.isAlwaysOnTop(), 'restore pinned window');
        if (process.platform === 'win32') assert.deepEqual(taskbar, [true, false]);
        assert.equal(await run('document.querySelector("#history").open && !document.querySelector("#reader").hidden'), true);
    } finally {
        if (process.platform === 'win32') win.setSkipTaskbar = setSkip;
    }
}
async function testHistory(page, run) {
    const server = createServer((request, response) => {
        response.setHeader('Content-Type', 'text/html; charset=utf-8');
        if (request.url === '/one') response.end('<title>湖边散步</title><iframe src="/frame"></iframe>');
        else if (request.url === '/two') response.end('<title>山中小记</title>');
        else if (request.url === '/frame') response.end('<title>嵌入页</title>');
        else { response.statusCode = 404; response.end('<title>未找到</title>'); }
    });
    server.listen(0, '127.0.0.1');
    await once(server, 'listening');
    const base = 'http://127.0.0.1:' + server.address().port;
    const click = selector => run(`document.querySelector("${selector}").click()`);
    const rows = 'document.querySelectorAll("#historyList li:not([hidden])")';
    const checkList = (count, newest, label) => until(() => run(`
        document.querySelector("#history").open && ${rows}.length === ${count} &&
        ${rows}[0].textContent.includes(${JSON.stringify(newest)})`), label);
    try {
        await page.loadURL(base + '/one');
        await page.loadURL(base + '/missing');
        await page.loadURL(base + '/two');
        await click('#historyButton');
        await checkList(2, '山中小记', 'newest first, no subframes or error pages');
        await run(`{ const field = document.querySelector("#historySearch");
            field.value = "湖边"; field.dispatchEvent(new Event("input")); }`);
        await checkList(1, '湖边散步', 'history search');
        await click('#historyList li:not([hidden]) .historyOpen');
        await until(() => page.getURL() === base + '/one' && !page.isLoading(), 'open history entry');
        await click('#historyButton');
        await checkList(2, '湖边散步', 'revisit moves entry to top without duplication');
        await click('.historyRemove');
        await checkList(1, '山中小记', 'remove one visit');
        await page.executeJavaScript('document.title = "标题更新"');
        await page.executeJavaScript('history.pushState({}, "", "/next"); document.title = "新章节"');
        await checkList(2, '新章节', 'same-document navigation, deleted page stays removed');
        await click('#historyClear');
        assert.equal(await run('document.querySelector("#historyConfirm").open'), true);
        await click('#historyCancel');
        await checkList(2, '新章节', 'cancel clearing history');
        await click('#historyClear');
        await click('#historyConfirmClear');
        await until(() => run(`${rows}.length === 0 && !document.querySelector("#historyEmpty").hidden`),
            'clear history only after confirmation');
    } finally {
        server.close();
    }
}
async function test() {
    const win = BrowserWindow.getAllWindows()[0];
    const ui = win.webContents;
    const page = webContents.getAllWebContents().find(w => w !== ui && w.getType() !== 'backgroundPage');
    ui.on('console-message', event => {
        if (event.level === 'error') console.error(event.message);
    });
    const run = code => ui.executeJavaScript(code);
    const press = (key, modifiers=[]) => {
        ui.sendInputEvent({type: 'keyDown', keyCode: key, modifiers});
        ui.sendInputEvent({type: 'keyUp', keyCode: key, modifiers});
    };
    await until(() => win.isVisible() && page.getURL().endsWith('/Home.html') && !page.isLoading(),
        'local web view');
    assert.equal(await page.executeJavaScript('typeof window.zc + " " + typeof require'), 'undefined undefined');
    win.setContentSize(590, 410);
    await run('document.getElementById("toggle").click()');
    await until(() => run('!document.querySelector("#reader").hidden && document.querySelector("#pages").innerText.includes("雾散以前")'), 'reader');
    assert.equal(win.contentView.children.some(view => view.webContents === page), false);
    await run('document.querySelector("#reader").dispatchEvent(new MouseEvent("contextmenu"))');
    await until(() => run('document.querySelector("#settings").open'), 'reader settings');
    await run(`document.querySelector("#clearPaper").click();
        document.querySelector("#pin").click();
        document.querySelector("#done").click();`);
    await until(() => win.isAlwaysOnTop(), 'pinned reader');
    await until(() => run('getComputedStyle(document.querySelector("#reader")).backgroundColor.includes("0.004")'), 'transparent hit surface');
    ui.focus();
    ui.sendInputEvent({type:'keyDown', keyCode:'Control', modifiers:['control']});
    await until(() => run('document.querySelector("#help").open'), 'hold Ctrl');
    ui.sendInputEvent({type:'keyUp', keyCode:'Control'});
    await until(() => run('!document.querySelector("#help").open'), 'release Ctrl');
    press('Down');
    await until(() => run('document.querySelector("#reader").scrollTop > 0'), 'keyboard scroll');
    const position = await run('document.querySelector("#reader").scrollTop');
    press('H', ['control']);
    await until(() => run('document.querySelector("#history").open && !document.querySelector("#historyEmpty").hidden'),
        'Ctrl+H in reader excludes bundled samples');
    await testVisibility(win, run);
    press('Escape');
    await until(() => run('!document.querySelector("#history").open && !document.querySelector("#reader").hidden'),
        'dismiss history without exiting reader');
    assert.equal(await run('document.querySelector("#reader").scrollTop'), position);
    press('End');
    await until(() => run('document.querySelectorAll("#pages section").length === 2'), 'continuous chapter');
    await run('document.querySelector("#pages [role=link]").click()');
    await until(() => run('document.querySelectorAll("#pages section").length === 1 && document.querySelector("#pager").innerText.includes("下一章")'), 'follow inline link');
    press('Escape');
    await until(() => run('document.querySelector("#reader").hidden'), 'exit to original site');
    await until(() => page.getURL().endsWith('Home.html'), 'original URL');
    await until(() => win.contentView.children.some(view => view.webContents === page), 'restored page view');
    await testHistory(page, run);
    console.log('PASS Electron smoke test');
}
app.whenReady().then(test).then(() => app.exit(0), error => {console.error(error); app.exit(1);});
