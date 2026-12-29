// Evaluated in WKContentWorld.defaultClient. Return only text and navigation metadata.
(() => {
    "use strict";
    const result = { title: document.title.trim().slice(0, 512).replace(/[\uD800-\uDBFF]$/, ""), blocks: [], truncated: false };
    const blocks = result.blocks;
    const maxChars = 750000, maxBlocks = 10000;
    let remaining = maxChars, nodes = 0;

    function take(text) {
        if (text.length > remaining) {
            result.truncated = true;
            text = text.slice(0, remaining).replace(/[\uD800-\uDBFF]$/, "");
        }
        remaining -= text.length;
        return text;
    }

    // A deliberate selection is useful on feeds and pages with several stories.
    const selection = window.getSelection();
    if (!globalThis.__zcIgnoreSelection && selection && !selection.isCollapsed &&
        !document.activeElement?.matches("input,textarea")) {
        const selected = take(selection.toString().trim());
        for (const line of selected.split(/\n+/)) {
            if (blocks.length >= maxBlocks) { result.truncated = true; break; }
            const text = line.trim();
            if (text) blocks.push({ kind: "paragraph", text });
        }
        if (blocks.length) {
            globalThis.__zcTurn = () => false;
            return { ...result, selection: true };
        }
    }
    if (!document.body) return result;

    function destination(node) {
        const value = node.getAttribute("href")?.trim();
        if (!value || value === "#" || node.hasAttribute("download")) return;
        try {
            const url = new URL(value, document.baseURI);
            if (url.username || url.password || url.href.length > 8192) return;
            if (url.protocol === "https:" || url.protocol === "http:") return url.href;
            if (location.protocol === "file:" && url.protocol === "file:" &&
                ["Home.html", "Chapter.html"].some(name => new URL(name, location.href).href === url.href.split("#")[0]))
                return url.href;
        } catch { /* Invalid links remain ordinary text. */ }
    }

    const pagerRegion = [
        ".pagination,.pager,.pagelist,.page-list,.page-links,.pages,.pagebar,.chapter-nav,.chapter_nav",
        "[class*=pagination i],[class*=paginator i],[aria-label*=分页],[aria-label*=页码],[aria-label*=pagination i]"
    ].join(",");
    const unavailable = [
        "[disabled],:disabled,.disabled,[aria-disabled=true],[aria-current=page],[download],[inert],[hidden]",
        "[aria-hidden=true],.sr-only,.visually-hidden,.ads,.advertisement,[role=advertisement],dialog"
    ].join(",");

    function visibleControl(node) {
        if (!node.isConnected || node.ownerDocument !== document || node.closest(unavailable)) return false;
        for (let n = node; n; n = n.parentElement) {
            const s = getComputedStyle(n);
            if (s.display === "none" || s.visibility !== "visible" || s.opacity === "0" ||
                s.contentVisibility === "hidden") return false;
        }
        return true;
    }

    function pageControl(node) {
        const rel = node.getAttribute("rel")?.toLowerCase().split(/\s+/) || [];
        let direction = rel.includes("next") ? "next" : rel.includes("prev") ? "prev" : undefined;
        const labels = [node.getAttribute("aria-label"), node.getAttribute("title"),
                        node.localName === "input" ? node.value : node.textContent];
        let text;
        for (const raw of labels) {
            if (!raw || raw.length > 160) continue;
            const label = raw.replace(/\s+/g, " ").trim()
                .replace(/^[\s«»‹›<>〈〉《》【】❮❯←→◀▶⟵⟶]+|[\s«»‹›<>〈〉《》【】❮❯←→◀▶⟵⟶]+$/g, "");
            const cn = label.replace(/\s/g, "").match(/^([上下前后後])(?:一|个|個)?(?:章节?|章節|節|节|篇|頁|页|回|卷|话|話|集)(?=$|[：:])/);
            const en = label.match(/^(next|previous|prev)(?:\s+(?:page|chapter|part|article|post|section|episode))?(?=$|:)/i);
            if (cn || en) {
                direction ??= cn ? (/[上前]/.test(cn[1]) ? "prev" : "next") :
                    (/^next/i.test(en[1]) ? "next" : "prev");
                text = cn ? cn[0] : en[0];
                break;
            }
            if (/^(?:第\s*\d{1,6}\s*[页頁]|page\s+\d{1,6})$/i.test(label) ||
                (/^\d{1,6}$/.test(label) && node.closest(pagerRegion + ",nav,[role=navigation]")))
                text = label;
        }
        if (direction) return { direction, text: text || (direction === "next" ? "下一页" : "上一页") };
        if (text) return { text };
    }

    // JS-only chapter controls stay in the isolated world. Never evaluate an href,
    // accept a selector from native code, or proxy form submissions.
    const controls = new Map(), pageNodes = new Set(), pager = [];
    const tokens = (globalThis.__zcPageTokens ??= new WeakMap());
    function isPageButton(node) {
        return node instanceof HTMLElement &&
            node.matches("button,input[type=button],[role=button],[role=link],a") &&
            !node.closest("form,[form],[formaction],[download],[contenteditable]") && !node.form &&
            ["", "#"].includes(node.getAttribute("href")?.trim() || "");
    }
    globalThis.__zcTurn = token => {
        const control = controls.get(token);
        if (!control) return false;
        const { node, text, direction } = control;
        if (!isPageButton(node) || !visibleControl(node)) return false;
        const current = pageControl(node);
        if (current?.text !== text || current.direction !== direction) return false;
        HTMLElement.prototype.click.call(node);
        return true;
    };

    const pageKeys = new Map();
    function collectControl(node, metadata = false) {
        const page = pageControl(node);
        if (!page) return;
        const href = destination(node);
        const key = page.direction || page.text;
        if (metadata) {
            if (!href || !page.direction || pageKeys.has(key) || new URL(href).origin !== location.origin) return;
        } else {
            if (!visibleControl(node) || (!href && !isPageButton(node))) return;
            pageNodes.add(node);
        }
        if (pageKeys.has(key)) {
            // Prefer an ordinary URL over a duplicate JS control.
            if (!href || pageKeys.get(key).href) return;
            const previous = pageKeys.get(key);
            controls.delete(previous.action);
            previous.href = href;
            delete previous.action;
            return;
        }
        if (pager.length >= 60 && !page.direction) return;
        if (href) page.href = href;
        else {
            if (!tokens.has(node)) tokens.set(node, Math.random().toString(36).slice(2));
            page.action = tokens.get(node);
            controls.set(page.action, { node, ...page });
        }
        pageKeys.set(key, page);
        pager.push(page);
    }
    const chapterPath = /^\/book\/(\d+)\/(\d+)\.html$/;
    const washai = location.hostname === "book.washai.net" && location.pathname.match(chapterPath);
    if (!washai) {
        let examined = 0;
        for (const node of document.querySelectorAll("a,button,input[type=button],[role=button],[role=link]")) {
            if (++examined > 20000) break;
            collectControl(node);
        }
        for (const node of document.querySelectorAll("head link[rel~=prev i],head link[rel~=next i]"))
            collectControl(node, true);
    }

    const skip = [
        "script,style,noscript,template,link,meta,svg,canvas,picture,img,audio,video,iframe,object,embed",
        "nav,aside,footer,dialog,button,input,textarea,select,option,[hidden],[inert],[aria-hidden=true]",
        "[role=navigation],[role=button],[role=dialog],[role=menu],[role=toolbar],[role=search]",
        "[role=complementary],[role=contentinfo],[role=banner],[role=advertisement]",
        ".sr-only,.visually-hidden,.screen-reader-text,.ads,.advertisement,.sidebar,.breadcrumbs",
        ".share-buttons,.social-share,.cookie-banner,.related-posts,.related-articles,.recommended-posts"
    ].join(",");
    const content = "[itemprop~=articleBody],#js_content,#article_content,.article-content,.post-content,.entry-content";
    const scopes = [];
    let buffer = "", kind = "paragraph", weight = 0;
    let links = [], lastLink, anchors = [];

    // JS string lengths and NSTextStorage both count UTF-16 code units. Normalize
    // first, then record ranges, without searching for potentially repeated words.
    function append(raw, link) {
        let text = raw;
        if (kind !== "code") {
            text = text.replace(/[ \t\f\r\u00a0]+/g, " ").replace(/ *\n */g, "\n");
            if (!buffer) text = text.trimStart();
            else if (text.startsWith("\n") && buffer.endsWith(" ")) buffer = buffer.slice(0, -1);
            else if (text.startsWith(" ") && (buffer.endsWith(" ") || buffer.endsWith("\n"))) text = text.slice(1);
        }
        if (link && text.trim()) {
            const start = buffer.length + text.length - text.trimStart().length;
            const end = buffer.length + text.trimEnd().length;
            if (lastLink === link) links[links.length - 1].length = end - links[links.length - 1].start;
            else links.push({ start, length: end - start, href: link.href });
        }
        lastLink = link && (text.trim() || lastLink === link) ? link : undefined;
        buffer += text;
    }

    function flush() {
        if (!buffer) return;
        const text = kind === "code" ? buffer : buffer.trimEnd();
        buffer = "";
        lastLink = undefined;
        if (!text.trim()) return;
        if (blocks.length >= maxBlocks) { result.truncated = true; return; }
        const block = { kind, text };
        if (links.length) block.links = links;
        if (anchors.length) block.anchors = anchors;
        blocks.push(block);
        anchors = [];
        links = [];
        weight += text.length;
    }

    // Record contiguous ranges in a single pass. Reading each ancestor's innerText
    // separately would count nested content multiple times and repeatedly force layout.
    function visit(node, depth, insideContent, preserveLines, link) {
        if (++nodes > 80000 || depth > 256) { result.truncated = true; return; }
        if (node.nodeType === Node.TEXT_NODE) {
            const raw = take(node.data);
            append(preserveLines ? raw : raw.replace(/[\t\r\n\f ]+/g, " "), link);
            return;
        }
        if (node.nodeType !== Node.ELEMENT_NODE || node.matches(skip) || pageNodes.has(node)) return;
        const tag = node.localName;
        if (tag === "header" && !insideContent && !node.querySelector("h1")) return;
        const style = getComputedStyle(node);
        if (style.display === "none" || style.visibility !== "visible" ||
            style.contentVisibility === "hidden" || style.opacity === "0") return;
        if (tag === "br") { append("\n", link); return; }
        if (tag === "td" || tag === "th") append(" ");
        if (tag === "a") {
            const href = destination(node);
            link = href && !node.closest(unavailable) ? { href } : undefined;
        }

        const level = node.matches(content) ? 3 :
            node.matches("article,[role=article]") ? 2 : node.matches("main,[role=main]") ? 1 : 0;
        const boundary = kind !== "code" && (level > 0 || node.matches("h1,h2,h3,h4,h5,h6,[role=heading],pre,blockquote,li") ||
            /^(block|flex|grid|list-item|flow-root|table|table-row|table-caption)$/.test(style.display));
        if (boundary) flush();
        if (node.id) anchors.push(node.id);
        if (tag === "a" && node.name) anchors.push(node.name);
        const previous = kind;
        if (kind !== "code") {
            if (tag === "pre") kind = "code";
            else if (tag === "h1") kind = "title";
            else if (/^h[2-6]$/.test(tag) || node.getAttribute("role") === "heading") kind = "heading";
            else if (tag === "blockquote") kind = "quote";
            else if (tag === "li") kind = "list";
        }
        const start = blocks.length, before = weight;
        const lines = kind === "code" || /^(pre|pre-wrap|pre-line|break-spaces)$/.test(style.whiteSpace);
        const children = node.shadowRoot?.childNodes ??
            (tag === "slot" ? node.assignedNodes({ flatten: true }) : node.childNodes);
        for (const child of children) {
            if (result.truncated) break;
            if (tag === "details" && !node.open && child.localName !== "summary") continue;
            visit(child, depth + 1, insideContent || level > 0, lines, link);
        }
        if (boundary || previous !== kind) flush();
        kind = previous;
        if (level && weight > before) {
            scopes.push({ level, start, end: blocks.length, weight: weight - before });
        }
    }

    if (washai) {
        // The surrounding menus and chapter title appear before the site renders
        // its chapter. Only accept visible prose from the populated reading pane.
        const wrap = document.querySelector(".readWrap > #readcontent");
        const pane = wrap?.querySelector("#readPanel > #showReading");
        const vip = wrap?.querySelector("#vipPanel");
        if (!pane || !visibleControl(pane) || (vip && visibleControl(vip))) return result;
        const heading = wrap.querySelector("#indexName")?.closest("h1");
        if (heading && visibleControl(heading)) visit(heading, 0, true, false);
        flush();
        const first = blocks.length;
        visit(pane, 0, true, false);
        flush();
        const opening = blocks[first]?.text.replace(/\s/g, "");
        if (!opening || /^(?:(?:正在)?(?:加载|载入)(?:章节|正文|文章|中)*[.…。]*$|此章为VIP章节|章节加载失败|请先订阅)/i.test(opening))
            return { ...result, blocks: [] };

        // Auto-reading can hide these navigation anchors. Only their explicit
        // same-book destinations are metadata, never any hidden body text.
        for (const [selector, direction, text] of [
            ["a#preBottomLink.prev", "prev", "上一章"], ["a#nextBottomLink.next", "next", "下一章"]
        ]) {
            const node = wrap.parentElement.querySelector(".nextPageBox " + selector);
            if (!node || node.matches("[disabled],.disabled,[aria-disabled=true]")) continue;
            const href = destination(node);
            if (!href) continue;
            const url = new URL(href), match = url.pathname.match(chapterPath);
            if (url.origin === location.origin && !url.search && !url.hash &&
                match && match[1] === washai[1] && match[2] !== washai[2])
                pager.push({ href, direction, text });
        }
    } else {
        visit(document.body, 0, false, false);
        flush();
    }
    if (pager.length) {
        const directed = new Set(pager.filter(p => p.direction && p.href).map(p => p.href));
        result.pager = pager.filter(p => p.direction || !directed.has(p.href));
    }

    // Prefer a single main article, but keep the whole feed if several articles
    // contribute substantial text. Many publishers put their h1 just above the body.
    let root = { start: 0, end: blocks.length, weight };
    for (const level of [1, 2, 3]) {
        const candidates = scopes.filter(s => s.level === level && s.start >= root.start && s.end <= root.end);
        if (!candidates.length) continue;
        const best = candidates.reduce((a, b) => a.weight >= b.weight ? a : b);
        // Multiple sibling chapters may be appended to the same document. Do
        // not narrow a later pass to the only chapter with an articleBody.
        if (level >= 2 && candidates.some(s => s.weight >= best.weight / 3 &&
            (s.start >= best.end || s.end <= best.start))) break;
        if (best.weight >= root.weight * 0.65 || (!root.level && candidates.length === 1)) root = best;
    }
    const chosen = blocks.slice(root.start, root.end);
    if (!chosen.some(b => b.kind === "title")) {
        const prior = blocks.slice(0, root.start).filter(b => b.kind === "title").pop();
        if (prior && (root.level === 3 || result.title.includes(prior.text))) chosen.unshift(prior);
    }
    result.blocks = [];
    let hasTitle = false;
    for (const block of chosen) {
        const last = result.blocks[result.blocks.length - 1];
        if (last?.text === block.text && (last.kind === "title" || last.kind === "heading" ||
            (block.kind === "paragraph" && block.text.length >= 20))) continue;
        if (block.kind === "title") {
            if (hasTitle) block.kind = "heading";
            hasTitle = true;
        }
        result.blocks.push(block);
    }
    // Keep only fragment destinations referenced by this page or its incoming URL.
    const targets = new Set();
    function target(href) {
        const [url, ...fragment] = href.split("#");
        if (url !== location.href.split("#")[0] || !fragment.length) return;
        try { targets.add(decodeURIComponent(fragment.join("#"))); } catch { /* malformed escape */ }
    }
    target(location.href);
    for (const page of pager) if (page.href) target(page.href);
    for (const block of result.blocks) for (const link of block.links || []) target(link.href);
    for (const block of result.blocks) {
        if (!block.anchors) continue;
        block.anchors = block.anchors.filter(id => targets.has(id));
        if (!block.anchors.length) delete block.anchors;
    }
    return result;
})()
