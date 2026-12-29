'use strict';

const fs = require('node:fs');
const {allowedURL} = require('./controls.cjs');

const limit = 500;

function displayTitle(url, title) {
    const text = typeof title === 'string' && title !== url ?
        title.slice(0, 256).toWellFormed().replace(/\s+/g, ' ').trim() : '';
    return text || new URL(url).hostname;
}

class BrowsingHistory {
    entries = [];
    error = '';
    #timer;

    constructor(file, changed = () => {}) {
        this.file = file;
        this.changed = changed;
        try {
            const saved = JSON.parse(fs.readFileSync(file, 'utf8'));
            if (!Array.isArray(saved)) throw new Error('Invalid history');
            const seen = new Set();
            for (const item of saved) {
                const {url, title, visitedAt} = item || {};
                if (!allowedURL(url, []) || seen.has(url) || !Number.isSafeInteger(visitedAt) ||
                    visitedAt <= 0 || !Number.isFinite(new Date(visitedAt).getTime())) continue;
                seen.add(url);
                this.entries.push({url, title: displayTitle(url, title), visitedAt});
                if (this.entries.length === limit) break;
            }
        } catch (error) {
            if (error.code !== 'ENOENT') this.error = '无法读取本机的历史记录。';
        }
    }

    visit(url, title) {
        if (!allowedURL(url, [])) return;
        this.entries = this.entries.filter(item => item.url !== url);
        this.entries.unshift({url, title: displayTitle(url, title), visitedAt: Date.now()});
        if (this.entries.length > limit) this.entries.pop();
        this.#schedule();
    }

    updateTitle(url, title) {
        const current = this.entries[0];
        if (!current || current.url !== url) return;
        const text = displayTitle(url, title);
        if (current.title === text) return;
        current.title = text;
        this.#schedule();
    }

    // Coalesce title and in-page changes. Explicit deletions commit immediately
    // and only disappear from the list after the on-disk change succeeds.
    #schedule() {
        this.#timer ??= setTimeout(() => this.flush(), 300);
    }

    flush() {
        if (this.#timer) this.#write(this.entries);
    }

    remove(url) {
        const next = this.entries.filter(item => item.url !== url);
        if (next.length !== this.entries.length) this.#write(next);
    }

    clear() { this.#write([]); }

    #write(entries) {
        clearTimeout(this.#timer);
        this.#timer = undefined;
        const temp = this.file + '.tmp';
        try {
            fs.writeFileSync(temp, JSON.stringify(entries), {mode: 0o600});
            fs.renameSync(temp, this.file);
            this.entries = entries;
            this.error = '';
        } catch {
            try { fs.unlinkSync(temp); } catch { /* no temporary file */ }
            this.error = entries === this.entries ? '无法保存历史记录，新的访问仅在本次运行中保留。' :
                '未能删除本机的历史记录，请重试。';
        }
        this.changed();
    }
}

function trackHistory(web, history) {
    // did-navigate is main-frame only. Wait for completion before recording a
    // document, including any same-document URL changes made during startup.
    let url, loaded = false;
    web.on('did-navigate', (_event, destination, status) => {
        url = status >= 200 && status < 400 ? destination : undefined;
        loaded = false;
    });
    for (const event of ['did-fail-load', 'did-fail-provisional-load']) {
        web.on(event, (_event, _code, _message, destination, main) => {
            if (main && !loaded && url === destination) url = undefined;
        });
    }
    web.on('did-finish-load', () => {
        if (loaded || !url || url !== web.getURL()) return;
        loaded = true;
        history.visit(url, web.getTitle());
    });
    web.on('did-navigate-in-page', (_event, destination, main) => {
        if (!main || !url || destination === url) return;
        url = destination;
        if (loaded) history.visit(url, web.getTitle());
    });
    web.on('page-title-updated', (_event, title) => {
        if (loaded && url === web.getURL()) history.updateTitle(url, title);
    });
}

module.exports = {BrowsingHistory, trackHistory};
