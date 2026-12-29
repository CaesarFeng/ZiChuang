'use strict';

const {test} = require('node:test');
const assert = require('node:assert/strict');
const {EventEmitter} = require('node:events');
const {showWindow, toggleWindow, registerVisibilityShortcut} = require('./visibility.cjs');

function fakeWindow() {
    return Object.assign(new EventEmitter(), {
        visible: true, minimized: false, destroyed: false, calls: [],
        isDestroyed() { return this.destroyed; },
        isVisible() { return this.visible; },
        isMinimized() { return this.minimized; },
        setSkipTaskbar(skip) { this.calls.push(['skip', skip]); },
        restore() { this.calls.push('restore'); this.minimized = false; },
        hide() { this.calls.push('hide'); this.visible = false; },
        show() { this.calls.push('show'); this.visible = true; },
        focus() { this.calls.push('focus'); }
    });
}

test('hide ends interaction, restore brings the same window and taskbar entry back', () => {
    const win = fakeWindow();
    toggleWindow(win, () => win.calls.push('stop'));
    assert.deepEqual(win.calls, ['stop', ['skip', true], 'hide']);
    win.calls.length = 0;
    toggleWindow(win);
    assert.deepEqual(win.calls, [['skip', false], 'show', 'focus']);
    win.calls.length = 0;
    win.minimized = true;
    toggleWindow(win);
    assert.deepEqual(win.calls, [['skip', false], 'restore', 'show', 'focus']);
});

test('second launch always shows the window and ignores an already closed window', () => {
    const win = fakeWindow();
    win.visible = false;
    showWindow(win);
    showWindow(win);
    assert.equal(win.visible, true);
    win.destroyed = true;
    win.calls.length = 0;
    showWindow(win);
    toggleWindow(win);
    assert.deepEqual(win.calls, []);
});

test('global shortcut handles presses, filters rapid repeats and releases exactly once', t => {
    let now = 100;
    t.mock.method(performance, 'now', () => now);
    for (const quitFirst of [false, true]) {
        const app = new EventEmitter(), win = fakeWindow(), released = [];
        let press;
        const shortcuts = {
            register(key, callback) {
                assert.equal(key, 'Control+Alt+H');
                press = callback;
                return true;
            },
            unregister(key) { released.push(key); }
        };
        assert.ok(registerVisibilityShortcut(app, shortcuts, win));
        press();
        now += 40;
        press();
        assert.equal(win.visible, false);
        now += 460;
        press();
        assert.equal(win.visible, true);
        if (quitFirst) app.emit('will-quit');
        win.emit('closed');
        app.emit('will-quit');
        assert.deepEqual(released, ['Control+Alt+H']);
    }
});

test('an unavailable shortcut leaves the window accessible', () => {
    for (const register of [() => false, () => { throw new Error('unavailable'); }]) {
        const app = new EventEmitter(), win = fakeWindow();
        assert.equal(registerVisibilityShortcut(app, {register}, win), false);
        app.emit('will-quit');
        assert.deepEqual(win.calls, []);
    }
});
