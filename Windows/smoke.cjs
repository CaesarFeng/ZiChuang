// This separate test entry is not included in the portable release.
'use strict';
const {app, BrowserWindow, webContents} = require('electron');
const {mkdtempSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join} = require('node:path');
const assert = require('node:assert/strict');
const {setTimeout: wait} = require('node:timers/promises');
app.setPath('userData', mkdtempSync(join(tmpdir(), 'zc-test-')));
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
    await run('document.querySelector("#clearPaper").click(); document.querySelector("#done").click()');
    await until(() => run('getComputedStyle(document.querySelector("#reader")).backgroundColor.includes("0.004")'), 'transparent hit surface');
    ui.focus();
    ui.sendInputEvent({type:'keyDown', keyCode:'Control', modifiers:['control']});
    await until(() => run('document.querySelector("#help").open'), 'hold Ctrl');
    ui.sendInputEvent({type:'keyUp', keyCode:'Control'});
    await until(() => run('!document.querySelector("#help").open'), 'release Ctrl');
    press('Down');
    await until(() => run('document.querySelector("#reader").scrollTop > 0'), 'keyboard scroll');
    press('End');
    await until(() => run('document.querySelectorAll("#pages section").length === 2'), 'continuous chapter');
    await run('document.querySelector("#pages [role=link]").click()');
    await until(() => run('document.querySelectorAll("#pages section").length === 1 && document.querySelector("#pager").innerText.includes("下一章")'), 'follow inline link');
    press('Escape');
    await until(() => run('document.querySelector("#reader").hidden'), 'exit to original site');
    await until(() => page.getURL().endsWith('Home.html'), 'original URL');
    await until(() => win.contentView.children.some(view => view.webContents === page), 'restored page view');
    console.log('PASS Electron smoke test');
}
app.whenReady().then(test).then(() => app.exit(0), error => {console.error(error); app.exit(1);});
