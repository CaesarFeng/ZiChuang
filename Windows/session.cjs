'use strict';

const { readFileSync } = require('node:fs');
const path = require('node:path');
const { setTimeout: delay } = require('node:timers/promises');

const extract = readFileSync(path.join(__dirname, '..', 'Resources', 'Extract.js'), 'utf8');
const scrollSource = `(() => {
    const root = document.scrollingElement;
    let area = document.querySelector('article, main, [role=main], #showReading');
    if (!root || !area) return false;
    while (area !== root && area.parentElement &&
           !(area.scrollHeight > area.clientHeight + 4 &&
             /auto|scroll/.test(getComputedStyle(area).overflowY))) area = area.parentElement;
    if (area.scrollHeight <= area.clientHeight + 4) return false;
    area.scrollTo({ top: area.scrollHeight, behavior: 'instant' });
    return true;
})()`;

function base(url) {
    return url.split('#')[0];
}

function fragment(url) {
    try { return decodeURIComponent(new URL(url).hash.slice(1)); }
    catch { return ''; }
}

function sameSite(a, b) {
    const from = new URL(a), to = new URL(b);
    return from.protocol === to.protocol && from.origin === to.origin;
}

function sameText(a, b) {
    return a && b && a.blocks.length === b.blocks.length &&
        a.blocks.every((block, i) => block.text === b.blocks[i].text);
}

function lengthOf(article) {
    return article.blocks.reduce((length, block) => length + block.text.length, 0);
}

// A renderer can disappear during navigation. Late responses from the previous
// document must never reopen the reader or replace a later reading session.
async function bounded(promise, signal, ms) {
    let aborted, timer;
    const cancelled = new Promise((_, reject) => {
        aborted = () => reject(signal.reason);
        timer = setTimeout(() => reject(new Error('Timed out')), ms);
        signal.addEventListener('abort', aborted, { once: true });
    });
    try {
        return await Promise.race([promise, cancelled]);
    } finally {
        clearTimeout(timer);
        signal.removeEventListener('abort', aborted);
    }
}

class ReadingSession {
    reading = false;
    #pending = null;
    #probe = null;
    #automaticFrom = null;
    #article = null;
    #url = '';
    #seen = new Set();
    #links = [];
    #paused = false;
    #nextProbe = 0;
    #chars = 0;
    #blocks = 0;

    constructor({ web, send, allowed }) {
        this.web = web;
        this.send = send;
        this.allowed = allowed;
    }

    get busy() { return this.#pending !== null; }

    // Also used by the host to stop cross-origin redirects during auto-reading.
    canNavigate(url) {
        try {
            return typeof url === 'string' && this.allowed(url) &&
                (!this.#automaticFrom || sameSite(this.#automaticFrom, url));
        } catch { return false; }
    }

    exit() {
        this.#pending?.abort();
        this.#pending = null;
        this.#probe = null;
        this.#automaticFrom = null;
        this.#article = null;
        this.#seen.clear();
        this.#links = [];
        this.#url = '';
        if (this.reading) {
            this.reading = false;
            this.send('reading', false);
        }
    }

    toggle() {
        if (this.reading || this.busy) return this.exit();
        return this.#run('open', async signal => {
            const initial = this.web.getURL();
            const ready = await this.#stable(signal, 'open');
            if (signal.aborted || this.web.getURL() !== initial) return;
            if (!ready) throw new Error('No text');
            this.reading = true;
            this.send('reading', true);
            this.#show(ready, false);
            if (ready.truncated) this.send('notice', '页面过长，只显示部分文字。可返回网页选中一段文字再试。');
        });
    }

    // A passive scroll probe can be slow on sites that have no more content.
    // Let a deliberate link or history command take priority without stopping
    // normal navigations or losing the current document.
    #cancelProbe() {
        if (!this.#probe || this.#pending !== this.#probe) return;
        this.#probe.abort();
        this.#probe = this.#pending = this.#automaticFrom = null;
    }

    follow(link) {
        this.#cancelProbe();
        if (!this.reading || this.busy || !link) return;
        const { href, action } = link;
        if (typeof href === 'string' && this.#links.some(links => links.has(href)) && this.canNavigate(href)) {
            if (base(href) === base(this.#url) && href.includes('#')) {
                this.send('fragment', fragment(href));
                return;
            }
            return this.#move('follow', signal => this.#load(href, signal));
        }
        if (typeof action === 'string' && /^[a-z0-9]{1,32}$/.test(action) &&
            this.#article.pager?.some(page => page.action === action) && this.web.getURL() === this.#url) {
            return this.#move('button', async signal => {
                const clicked = await this.#evaluate(
                    `globalThis.__zcTurn?.(${JSON.stringify(action)}) === true`, signal);
                if (!clicked) throw new Error('Control no longer present');
            });
        }
    }

    history(back) {
        this.#cancelProbe();
        if (!this.reading || this.busy) return;
        const history = this.web.navigationHistory;
        if (back ? history.canGoBack() : history.canGoForward()) {
            return this.#move('history', () => back ? history.goBack() : history.goForward());
        }
    }

    continueDown() {
        if (!this.reading || this.busy || this.#paused || this.#article.selection ||
            this.#article.truncated || this.web.getURL() !== this.#url) return;
        const next = this.#article.pager?.find(page => page.direction === 'next');
        if (next?.href) {
            const url = next.href;
            if (!this.canNavigate(url) || !sameSite(this.#url, url) || this.#seen.has(base(url))) return;
            return this.#move('next', signal => this.#load(url, signal));
        }
        // Never activate an arbitrary control automatically. Let the original
        // site's own scroll handler load more text when no next URL exists.
        if (!this.#url.startsWith('file:') && Date.now() >= this.#nextProbe) {
            this.#nextProbe = Date.now() + 5000;
            return this.#move('scroll', signal => this.#evaluate(scrollSource, signal));
        }
    }

    async #run(mode, work) {
        const task = new AbortController();
        this.#pending = task;
        this.#probe = mode === 'scroll' ? task : null;
        const automatic = mode === 'next' || mode === 'scroll';
        this.#automaticFrom = automatic ? this.#url : null;
        try {
            await work(task.signal);
        } catch {
            if (task.signal.aborted) return;
            this.#paused = true;
            if (!automatic) this.send('notice', mode === 'open' ?
                '暂时没有可阅读的文字。请等正文加载完成，或选中一段文字再试。' :
                '未能打开新正文，已保留当前文字。可按 Esc 查看原网页。');
        } finally {
            if (this.#pending === task) {
                this.#pending = null;
                this.#probe = null;
                this.#automaticFrom = null;
            }
        }
    }

    async #load(href, signal) {
        try {
            await bounded(this.web.loadURL(href), signal, 15000);
        } catch (error) {
            if (!signal.aborted && this.web.isLoadingMainFrame()) this.web.stop();
            throw error;
        }
    }

    #move(mode, start) {
        return this.#run(mode, async signal => {
            const moved = await start(signal);
            if (signal.aborted || (mode === 'scroll' && !moved)) return;
            const article = await this.#stable(signal, mode);
            if (signal.aborted || (!article && mode === 'scroll')) return;
            if (!article) throw new Error('New text unavailable');
            this.#show(article, mode === 'next' || mode === 'scroll');
        });
    }

    #evaluate(code, signal) {
        signal.throwIfAborted();
        return bounded(this.web.executeJavaScriptInIsolatedWorld(1001, [{ code }]), signal, 4000);
    }

    async #stable(signal, mode) {
        let previous, previousURL;
        const initial = mode === 'open', scroll = mode === 'scroll';
        const code = `globalThis.__zcIgnoreSelection = ${!initial};\n${extract}`;
        const deadline = Date.now() + (scroll || initial ? 3800 : 12500);
        for (let i = 0; Date.now() < deadline; i++) {
            if (i) await delay(i < 6 ? 160 : 350, undefined, { signal });
            signal.throwIfAborted();
            const url = this.web.getURL();
            if (!this.canNavigate(url)) throw new Error('Invalid destination');
            if (mode === 'next' && this.#seen.has(base(url))) throw new Error('Repeated destination');
            if (this.web.isLoadingMainFrame() && i < 10) continue;
            let article;
            try { article = await this.#evaluate(code, signal); }
            catch (error) {
                if (signal.aborted || this.web.isDestroyed()) throw error;
                continue;
            }
            if (signal.aborted || url !== this.web.getURL() || !article?.blocks?.length) continue;
            if (initial && article.selection) return article;
            if (!initial && sameText(article, this.#article) &&
                !(mode === 'history' && url !== this.#url)) continue;
            if (scroll && url === this.#url && article.blocks.length <= this.#article.blocks.length &&
                lengthOf(article) <= lengthOf(this.#article)) continue;
            if (previousURL === url && sameText(article, previous)) return article;
            previous = article;
            previousURL = url;
        }
    }

    #show(article, append) {
        const url = this.web.getURL();
        if (!this.canNavigate(url)) throw new Error('Blocked destination');
        // A site can append a chapter to its existing DOM. Replace just that
        // page instead of duplicating its previously rendered paragraphs.
        let replaceLast = append && this.#article.blocks.every((block, i, old) =>
            article.blocks[i]?.text === block.text ||
            (i === old.length - 1 && article.blocks[i]?.text.startsWith(block.text)));
        const chars = lengthOf(article);
        if (replaceLast) {
            this.#links.pop();
            this.#chars -= lengthOf(this.#article);
            this.#blocks -= this.#article.blocks.length;
        }
        if (!append || this.#chars + chars > 750000 || this.#blocks + article.blocks.length > 12000) {
            append = replaceLast = false;
            this.#chars = this.#blocks = 0;
            this.#seen.clear();
            this.#links = [];
        }
        this.#chars += chars;
        this.#blocks += article.blocks.length;
        this.#seen.add(base(url));
        this.#article = article;
        this.#url = url;
        this.#paused = false;
        this.#nextProbe = 0;
        const links = new Set();
        for (const page of article.pager || []) if (page.href) links.add(page.href);
        for (const block of article.blocks) {
            for (const link of block.links || []) links.add(link.href);
        }
        this.#links.push(links);
        this.send('article', { article, append, replaceLast, fragment: append ? '' : fragment(url) });
    }
}

module.exports = { ReadingSession };
