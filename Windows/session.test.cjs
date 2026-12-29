'use strict';

const { test } = require('node:test');
const assert = require('node:assert/strict');
const { ReadingSession } = require('./session.cjs');

const first = 'https://example.com/1';
const second = 'https://example.com/2';
const away = 'https://elsewhere.example/3';
const next = href => ({ direction: 'next', text: '下一章', href });
function page(text, ...pager) {
    return { blocks: [text].flat().map(text => ({ kind: 'paragraph', text })), pager };
}

function setup(article, url = first) {
    const events = [], loads = [], scripts = [];
    const web = {
        url, article,
        getURL() { return this.url; },
        isLoadingMainFrame() { return false; },
        isDestroyed() { return false; },
        async loadURL(dest) {
            loads.push(dest);
            this.url = dest;
            this.article = page('第二章', next(first + '#top'));
        },
        async executeJavaScriptInIsolatedWorld(id, [{ code }]) {
            assert.equal(id, 1001);
            scripts.push(code);
            if (code.startsWith('globalThis.__zcIgnoreSelection')) {
                assert.match(code, /__zcPageTokens/);
                return this.extract ? this.extract() : this.article;
            }
            if (code.includes('__zcTurn?.')) return this.click();
            if (code.includes('area.scrollTo')) return this.scroll?.() || false;
            assert.fail('Unexpected page script');
        }
    };
    const session = new ReadingSession({
        web,
        send: (type, value) => events.push([type, value]),
        allowed: url => /^https?:\/\//.test(url) || /^file:\/\/\/app\/(Home|Chapter)\.html$/.test(url)
    });
    return { web, session, events, loads, scripts, last: () => events.at(-1)[1] };
}

test('explicit next appends once, rejects loops, allows earlier inline links', async () => {
    const article = page('第一章', next(second));
    article.blocks[0].links = [{ href: away, start: 0, length: 1 }];
    const { session, loads, events, last, scripts, web } = setup(article);
    await session.toggle();
    assert.equal(session.reading, true);
    assert.deepEqual(events[0], ['reading', true]);
    assert.equal(last().append, false);
    const moving = session.continueDown();
    assert.equal(session.busy, true);
    assert.equal(session.canNavigate(away), false);
    assert.equal(session.canNavigate('http://example.com/2'), false);
    await session.continueDown();
    await moving;
    assert.equal(session.busy, false);
    assert.equal(last().append, true);
    assert.equal(last().replaceLast, false);
    assert.match(scripts.at(-1), /^globalThis.__zcIgnoreSelection = true/);
    await session.continueDown();
    assert.deepEqual(loads, [second]);
    web.loadURL = async url => { web.url = url; web.article = page('其他页面'); };
    await session.follow({ href: away });
    assert.equal(last().append, false);
    assert.equal(web.url, away);
    session.exit();
    assert.deepEqual(events.at(-1), ['reading', false]);
});

test('the local two-chapter example also works', async () => {
    const local = 'file:///app/Chapter.html';
    const { session, loads, last } = setup(page('示例', next(local)), 'file:///app/Home.html');
    await session.toggle();
    await session.continueDown();
    assert.deepEqual(loads, [local]);
    assert.equal(last().append, true);
});

test('no cross-origin auto-reading, forged links, or active schemes', async () => {
    const { session, loads } = setup(page('第一章', next(away), { href: 'javascript:void(0)' }));
    await session.toggle();
    await session.continueDown();
    await session.follow({ href: second });
    await session.follow({ href: 'javascript:void(0)' });
    assert.deepEqual(loads, []);
    await session.follow({ href: away });
    assert.deepEqual(loads, [away]);
});

test('no auto-reading the result of a cross-origin redirect', async () => {
    const { session, web, events } = setup(page('第一章', next(second)));
    await session.toggle();
    web.loadURL = async () => { web.url = away; web.article = page('其他来源'); };
    await session.continueDown();
    assert.equal(events.length, 2);
    assert.equal(session.reading, true);
});

test('dynamic page stabilizes, then native infinite scroll replaces the grown document', async () => {
    const { session, web, last, events } = setup(page('正文'));
    let attempts = 0;
    web.extract = () => ++attempts === 1 ? page('加载中') : web.article;
    await session.toggle();
    assert.equal(last().article.blocks[0].text, '正文');
    web.scroll = () => { web.article = page(['正文', '续页']); return true; };
    await session.continueDown();
    assert.equal(last().article.blocks.length, 2);
    assert.equal(last().append, true);
    assert.equal(last().replaceLast, true);
    web.scroll = () => false;
    await session.continueDown();
    assert.equal(events.length, 3);
});

test('manual buttons use only an existing isolated token; anchors jump in place', async () => {
    const href = first + '#%E7%AB%A0';
    const { session, web, events, loads, scripts, last } = setup(page('文章',
        { direction: 'next', action: 'ok42' }, { href }));
    web.click = () => { web.article = page('按钮翻页'); return true; };
    await session.toggle();
    await session.follow({ href });
    assert.deepEqual(events.at(-1), ['fragment', '章']);
    await session.follow({ action: 'fake' });
    await session.follow({ action: 'ok42");window.close();//' });
    await session.continueDown();
    assert.deepEqual(loads, []);
    assert.equal(scripts.some(script => script.startsWith('globalThis.__zcTurn?.')), false);
    await session.follow({ action: 'ok42' });
    assert.equal(last().article.blocks[0].text, '按钮翻页');
    assert.equal(last().append, false);
});

test('manual link and history take precedence over a pending scroll probe', async () => {
    const {session, web, last} = setup(page('正文', {href: away}));
    web.scroll = () => new Promise(() => {});
    web.navigationHistory = {
        canGoBack: () => true,
        goBack() { web.url = first; web.article = page('原文'); }
    };
    await session.toggle();
    const firstProbe = session.continueDown();
    await session.follow({href: away});
    assert.equal(last().article.blocks[0].text, '第二章');
    await firstProbe;
    web.article.pager = [];
    const secondProbe = session.continueDown();
    assert.ok(session.busy);
    await session.history(true);
    assert.equal(last().article.blocks[0].text, '原文');
    await secondProbe;
    assert.equal(session.busy, false);
});

test('selection and truncated content do not auto-navigate', async () => {
    for (const flag of ['selection', 'truncated']) {
        const { session, loads } = setup({ ...page('部分', next(second)), [flag]: true });
        await session.toggle();
        await session.continueDown();
        assert.deepEqual(loads, []);
    }
});

test('exit cancels delayed extraction and does not disturb the next session', async () => {
    const { session, web, events, last } = setup(page('新页面'));
    let finish;
    web.extract = () => new Promise(resolve => { finish = resolve; });
    const opening = session.toggle();
    assert.equal(session.busy, true);
    session.exit();
    delete web.extract;
    const reopening = session.toggle();
    finish(page('旧页面'));
    await opening;
    assert.equal(session.busy, true);
    await reopening;
    assert.equal(events.length, 2);
    assert.equal(last().article.blocks[0].text, '新页面');
});

test('failed load preserves text, supports retry and browser history', async () => {
    const { session, web, events, last } = setup(page('原文', next(second)));
    await session.toggle();
    const load = web.loadURL;
    web.loadURL = async () => { throw new Error('offline'); };
    await session.follow({ href: second });
    assert.equal(events.at(-1)[0], 'notice');
    assert.equal(session.reading, true);
    assert.equal(session.busy, false);
    web.loadURL = load;
    await session.follow({ href: second });
    assert.equal(last().article.blocks[0].text, '第二章');
    web.navigationHistory = {
        canGoBack: () => true,
        goBack() { web.url = first; web.article = page('原文'); }
    };
    await session.history(true);
    assert.equal(last().article.blocks[0].text, '原文');
    assert.equal(last().append, false);
});

test('long sessions shed old text rather than accumulating without limit', async () => {
    const { session, web, last } = setup(page('a'.repeat(500000), next(second)));
    web.loadURL = async url => { web.url = url; web.article = page('b'.repeat(300000)); };
    await session.toggle();
    await session.continueDown();
    assert.equal(last().append, false);
});
