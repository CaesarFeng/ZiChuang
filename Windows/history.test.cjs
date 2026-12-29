'use strict';

const {test} = require('node:test');
const assert = require('node:assert/strict');
const {EventEmitter} = require('node:events');
const fs = require('node:fs');
const {tmpdir} = require('node:os');
const {join} = require('node:path');
const {BrowsingHistory, trackHistory} = require('./history.cjs');

const first = 'https://example.com/1', second = 'http://example.com/2?q=hello#chapter';
function fixture(t) {
    const dir = fs.mkdtempSync(join(tmpdir(), 'zc-history-'));
    t.after(() => fs.rmSync(dir, {recursive: true, force: true}));
    return join(dir, 'history.json');
}

test('visits persist newest first, merge exact revisits and retain only 500 URLs', t => {
    const file = fixture(t);
    let changes = 0;
    const history = new BrowsingHistory(file, () => changes++);
    assert.deepEqual(history.entries, []);
    for (let i = 0; i <= 500; i++) history.visit(first + '?page=' + i, '');
    history.visit(first, '原文');
    history.visit(second, ' ');
    history.visit(first, '最新\n 标题');
    history.flush();
    assert.equal(changes, 1);
    const restored = new BrowsingHistory(file);
    assert.equal(restored.entries.length, 500);
    assert.equal(restored.entries.at(-1).url, first + '?page=3');
    assert.equal(restored.entries[0].title, '最新 标题');
    assert.ok(restored.entries[0].visitedAt > 0);
    assert.equal(restored.entries[1].url, second);
    assert.equal(restored.entries[1].title, 'example.com');
    assert.deepEqual(restored.entries, history.entries);
});

test('unsafe links, corrupt records, duplicate URLs and unexpected fields are discarded', t => {
    const file = fixture(t);
    fs.writeFileSync(file, '{');
    const history = new BrowsingHistory(file);
    assert.ok(history.error);
    const invalid = ['file:///app/Home.html', 'data:text/plain,hi', 'javascript:alert(1)',
        'https://user:pw@example.com/', 'about:blank', first + 'a'.repeat(8192)];
    for (const url of invalid) history.visit(url, 'skip');
    assert.deepEqual(history.entries, []);
    fs.writeFileSync(file, JSON.stringify([
        ...invalid.map(url => ({url, visitedAt: 1})), null, {url: first, visitedAt: 'today'},
        {url: first, title: '第一章', visitedAt: 12, content: 'discard'},
        {url: first, title: '重复', visitedAt: 1}
    ]));
    assert.deepEqual(new BrowsingHistory(file).entries, [{url: first, title: '第一章', visitedAt: 12}]);
});

test('deletion and clear persist immediately, with no stale writes or title resurrection', t => {
    const file = fixture(t), history = new BrowsingHistory(file);
    history.visit(first, '第一章');
    history.visit(second, '第二章');
    history.remove(second);
    history.updateTitle(second, '后续更改');
    assert.deepEqual(new BrowsingHistory(file).entries.map(item => item.url), [first]);
    history.visit(second, '第二章');
    history.clear();
    history.updateTitle(second, '后续更改');
    history.flush();
    assert.deepEqual(history.entries, []);
    assert.deepEqual(new BrowsingHistory(file).entries, []);
});

test('failed deletion leaves the displayed and saved list intact', t => {
    const file = fixture(t), history = new BrowsingHistory(file);
    history.visit(first, '原文');
    history.flush();
    fs.mkdirSync(file + '.tmp');
    history.clear();
    assert.ok(history.error);
    assert.equal(history.entries.length, 1);
    assert.deepEqual(new BrowsingHistory(file).entries, history.entries);
});

test('only successful main documents and their in-page navigation produce visits', t => {
    const history = new BrowsingHistory(fixture(t));
    const web = new EventEmitter();
    web.getURL = () => web.url;
    web.getTitle = () => '原文';
    trackHistory(web, history);
    web.url = first;
    web.emit('did-navigate', {}, first, 404);
    web.emit('did-finish-load');
    web.emit('did-navigate', {}, first, 200);
    web.emit('did-fail-provisional-load', {}, -3, 'aborted', first, true);
    web.emit('did-finish-load');
    assert.deepEqual(history.entries, []);
    web.emit('did-navigate', {}, first, 200);
    web.emit('did-fail-load', {}, -3, 'aborted', first, false);
    web.emit('did-finish-load');
    web.emit('did-navigate-in-page', {}, second, false);
    assert.deepEqual(history.entries.map(item => item.url), [first]);
    web.url = first + '#section';
    web.emit('did-navigate-in-page', {}, web.url, true);
    const time = history.entries[0].visitedAt;
    web.emit('page-title-updated', {}, '新标题');
    assert.deepEqual(history.entries[0], {url: web.url, title: '新标题', visitedAt: time});
    assert.equal(history.entries.length, 2);
    history.flush();
});
