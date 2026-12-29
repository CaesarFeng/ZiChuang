'use strict';

function allowedURL(value, samples) {
    if (typeof value !== 'string' || value.length > 8192) return false;
    try {
        const url = new URL(value);
        if (url.username || url.password) return false;
        if (url.protocol === 'http:' || url.protocol === 'https:') return true;
        url.hash = '';
        return samples.includes(url.href);
    } catch { return false; }
}

function address(raw) {
    if (typeof raw !== 'string' || raw.length > 8192) return;
    const text = raw.toWellFormed().trim();
    if (!text) return;
    const explicit = /^https?:\/\//i.test(text);
    const local = /^(?:localhost|127\.0\.0\.1|\[::1\])(?::\d+)?(?:[/?#]|$)/i.test(text);
    const host = /^(?:localhost|\[[0-9a-f:]+\]|[^\s/:]+\.[^\s/:]+)(?::\d+)?(?:[/?#]|$)/i.test(text);
    if (explicit || host || text.startsWith('//')) {
        try {
            const prefix = text.startsWith('//') ? 'https:' : local ? 'http://' : 'https://';
            const url = new URL(explicit ? text : prefix + text);
            if (allowedURL(url.href, [])) return url.href;
        } catch { /* show an invalid address warning */ }
        return;
    }
    if (/^[a-z][a-z0-9+.-]*:|^[/\\]/i.test(text)) return;
    return 'https://www.bing.com/search?q=' + encodeURIComponent(text);
}

function shortcut(input, reading, modal, inHistory) {
    if (input.type !== 'keyDown' || input.isComposing || input.meta) return;
    const {key, code, control, shift, alt} = input;
    if (key === 'Escape') return ['escape'];
    if (inHistory && !(control && !alt && !shift && ['KeyH', 'KeyL', 'KeyW', 'Comma'].includes(code))) return;
    if (control) {
        if (alt) return !shift && code === 'KeyP' ? ['pinToggle'] : undefined;
        if (code === 'Equal' || code === 'NumpadAdd') return ['font', 1];
        if (code === 'Minus' || code === 'NumpadSubtract') return ['font', -1];
        if (shift) {
            if (code === 'KeyR') return ['toggle'];
            if (code === 'KeyH') return ['home'];
            if (code === 'KeyC' && reading) return ['copyAll'];
            return;
        }
        if (code === 'Digit0' || code === 'Numpad0') return ['font', 0];
        if (code === 'KeyL') return ['focusAddress'];
        if (code === 'KeyH') return ['history'];
        if (code === 'Comma') return ['settings'];
        if (code === 'KeyR') return ['reload'];
        if (code === 'KeyW') return ['close'];
        return;
    }
    if (alt && !shift && key === 'ArrowLeft') return ['back'];
    if (alt && !shift && key === 'ArrowRight') return ['forward'];
    if (!reading || modal || alt) return;
    if (code === 'Space') return ['scroll', shift ? 'PageUp' : 'PageDown'];
    if (!shift && ['Home', 'End', 'PageUp', 'PageDown', 'ArrowUp', 'ArrowDown'].includes(key))
        return ['scroll', key];
}

function boundsAt(origin, dx, dy, edge, minWidth, minHeight) {
    let {x, y, width, height} = origin;
    if (!edge) return {x: x + dx, y: y + dy, width, height};
    if (edge.includes('w')) {
        width = Math.max(minWidth, width - dx);
        x += origin.width - width;
    }
    if (edge.includes('n')) {
        height = Math.max(minHeight, height - dy);
        y += origin.height - height;
    }
    if (edge.includes('s')) height = Math.max(minHeight, height + dy);
    if (edge.includes('e')) width = Math.max(minWidth, width + dx);
    return {x, y, width, height};
}

module.exports = {allowedURL, address, shortcut, boundsAt};
