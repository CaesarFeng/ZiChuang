"use strict";

const $ = id => document.getElementById(id);
const { send, on } = window.zc;
const reader = $("reader"), pages = $("pages"), pager = $("pager");
const settings = $("settings"), help = $("help"), address = $("address");
const historyPanel = $("history"), historyConfirm = $("historyConfirm");
const historySearch = $("historySearch"), historyList = $("historyList");
const dialogs = [settings, historyPanel, historyConfirm, help];
let reading = false, locationText = "", noticeTimer, overlay = false;

function notify(message) {
    clearTimeout(noticeTimer);
    $("notice").textContent = message;
    $("notice").hidden = false;
    noticeTimer = setTimeout(() => { $("notice").hidden = true; }, 2600);
}

function panel(dialog, visible) {
    if (dialog.open === visible) return;
    if (visible) {
        if (!overlay) send("overlay", true);
        dialog.showModal();
        dialog.scrollTop = 0;
        if (dialog === settings) panel(historyPanel, false);
        if (dialog === historyPanel) panel(settings, false);
    } else {
        if (dialog === historyPanel) {
            panel(historyConfirm, false);
            send("historyClose");
            historyList.replaceChildren();
            historySearch.value = "";
        }
        dialog.close();
    }
    const active = dialogs.some(item => item.open);
    if (!active && overlay) {
        send("overlay", false);
        if (reading) reader.focus({preventScroll: true});
    }
    overlay = active;
}

for (const dialog of dialogs) {
    dialog.addEventListener("cancel", event => {
        event.preventDefault();
        panel(dialog, false);
    });
    dialog.addEventListener("click", event => {
        if (event.target === dialog) panel(dialog, false);
    });
}
$("appearance").onclick = () => panel(settings, true);
$("done").onclick = () => panel(settings, false);
reader.oncontextmenu = event => {
    event.preventDefault();
    panel(settings, true);
};

for (const button of document.querySelectorAll("[data-command]")) {
    button.onclick = () => send(button.dataset.command);
}
address.addEventListener("focus", () => address.select());
address.addEventListener("blur", () => { address.value = locationText; });
address.addEventListener("keydown", event => {
    if (event.key === "Enter" && !event.isComposing && address.value.trim()) {
        send("go", address.value.trim());
        address.blur();
    }
});

// The local shell only receives visits on demand. Keep titles and URLs inert
// and ask the main process to open a URL still present in the saved list.
function filterHistory() {
    const query = historySearch.value.trim().toLowerCase();
    let count = 0;
    for (const row of historyList.children) {
        row.hidden = !row.dataset.search.includes(query);
        if (!row.hidden) count++;
    }
    $("historyCount").textContent = count + " 条";
    $("historyEmpty").textContent = historyList.childElementCount ? "没有匹配的历史记录" : "暂无历史记录";
    $("historyEmpty").hidden = count > 0;
    historyList.hidden = count === 0;
}

function renderHistory(visits) {
    const focused = document.activeElement;
    const selected = focused.closest("li");
    const index = [...historyList.querySelectorAll("li:not([hidden])")].indexOf(selected);
    const selectedURL = selected?.querySelector(".historyURL")?.textContent;
    let sameVisit;
    const today = new Date(), yesterday = new Date();
    yesterday.setDate(today.getDate() - 1);
    const time = new Intl.DateTimeFormat("zh-CN", {hour: "2-digit", minute: "2-digit", hour12: false});
    const calendar = new Intl.DateTimeFormat("zh-CN");
    const rows = document.createDocumentFragment();
    for (const {url, title, visitedAt} of visits) {
        const row = $("historyRow").content.firstElementChild.cloneNode(true);
        const open = row.querySelector(".historyOpen"), remove = row.querySelector(".historyRemove");
        const date = new Date(visitedAt), stamp = row.querySelector("time");
        const day = date.toDateString() === today.toDateString() ? "今天" :
            date.toDateString() === yesterday.toDateString() ? "昨天" : calendar.format(date);
        stamp.dateTime = date.toISOString();
        stamp.textContent = day + "\n" + time.format(date);
        row.querySelector(".historyTitle").textContent = title;
        row.querySelector(".historyURL").textContent = url;
        let decoded = "";
        try { decoded = decodeURI(url); } catch { /* keep searching the original URL */ }
        row.dataset.search = [title, url, decoded].join("\n").toLowerCase();
        open.title = title + "\n" + url;
        open.onclick = () => {
            panel(historyPanel, false);
            send("historyOpen", url);
        };
        remove.setAttribute("aria-label", "删除记录 " + title);
        remove.onclick = () => send("historyRemove", url);
        if (url === selectedURL) sameVisit = row;
        rows.append(row);
    }
    historyList.replaceChildren(rows);
    $("historyClear").disabled = visits.length === 0;
    $("historyError").hidden = true;
    filterHistory();
    if (index >= 0) {
        const visible = historyList.querySelectorAll("li:not([hidden])");
        const row = sameVisit && !sameVisit.hidden ? sameVisit : visible[Math.min(index, visible.length - 1)];
        (row?.querySelector(focused.matches(".historyRemove") ? ".historyRemove" : ".historyOpen") || historySearch).focus();
    }
}

historySearch.oninput = () => { filterHistory(); historyList.scrollTop = 0; };
historyPanel.onkeydown = event => {
    if (event.isComposing || event.ctrlKey || event.altKey || event.shiftKey) return;
    const search = event.target === historySearch;
    if (search && event.key === "Enter") {
        historyList.querySelector("li:not([hidden]) .historyOpen")?.click();
    } else if ((search || historyList.contains(event.target)) && ["ArrowUp", "ArrowDown"].includes(event.key)) {
        event.preventDefault();
        const rows = [...historyList.querySelectorAll("li:not([hidden])")];
        const next = rows.indexOf(event.target.closest("li")) + (event.key === "ArrowDown" ? 1 : -1);
        if (next < 0) historySearch.focus();
        else rows[next]?.querySelector(event.target.matches(".historyRemove") ? ".historyRemove" : ".historyOpen").focus();
    }
};
$("historyClose").onclick = () => panel(historyPanel, false);
$("historyClear").onclick = () => panel(historyConfirm, true);
$("historyCancel").onclick = () => panel(historyConfirm, false);
$("historyConfirmClear").onclick = () => {
    panel(historyConfirm, false);
    historySearch.focus();
    send("historyClear");
};

// Only store visual preferences. Page addresses, histories and extracted text stay out of localStorage.
const defaults = { ink: "#242d2a", paper: "#faf8f1", serif: false, size: 20, transparency: 0, pin: false };
const prefs = { ...defaults };
const themes = [
    ["明亮", "#202529", "#ffffff"], ["暖纸", defaults.ink, defaults.paper],
    ["青瓷", "#173e36", "#dcede6"], ["夜读", "#e6eceb", "#1b252c"]
];
const themeButtons = themes.map(([name, ink, paper]) => {
    const button = document.createElement("button");
    button.textContent = name;
    button.style.color = ink;
    button.style.backgroundColor = paper;
    button.onclick = () => apply({ink, paper});
    document.querySelector(".themes").append(button);
    return button;
});

function apply(change) {
    Object.assign(prefs, change);
    const {ink, paper, size, transparency, serif, pin} = prefs;
    const style = document.documentElement.style;
    style.setProperty("--ink", ink);
    // Never give Windows an alpha-zero pixel between glyphs, even on fully transparent paper.
    const alpha = Math.max(1, Math.round(255 * (100 - transparency) / 100));
    style.setProperty("--paper", paper + alpha.toString(16).padStart(2, "0"));
    style.setProperty("--size", size + "px");
    style.setProperty("--family", serif ? '"SimSun", serif' : '"Segoe UI", "Microsoft YaHei", sans-serif');
    for (const key of ["ink", "paper", "size", "transparency"]) $(key).value = prefs[key];
    $("points").textContent = size;
    $("percent").textContent = transparency + "%";
    $("clearPaper").textContent = transparency === 100 ? "不透明" : "全透明";
    $("pin").checked = pin;
    $("sans").setAttribute("aria-pressed", String(!serif));
    $("serif").setAttribute("aria-pressed", String(serif));
    themeButtons.forEach((button, i) => {
        const selected = themes[i][1] === ink && themes[i][2] === paper;
        button.setAttribute("aria-pressed", String(selected));
    });
    if ("pin" in change) send("pin", pin);
    try { localStorage.setItem("appearance", JSON.stringify(prefs)); } catch { /* session only */ }
}

function restore() {
    try {
        const saved = JSON.parse(localStorage.getItem("appearance"));
        for (const key of ["paper", "ink"]) {
            if (/^#[\da-f]{6}$/i.test(saved?.[key])) prefs[key] = saved[key];
        }
        for (const key of ["serif", "pin"]) {
            if (typeof saved?.[key] === "boolean") prefs[key] = saved[key];
        }
        for (const key of ["size", "transparency"]) {
            const control = $(key);
            if (Number.isInteger(saved?.[key]) && saved[key] >= +control.min && saved[key] <= +control.max)
                prefs[key] = saved[key];
        }
    } catch { /* malformed or inaccessible preferences */ }
    apply({pin: prefs.pin});
}

for (const key of ["ink", "paper", "size", "transparency"]) {
    const input = $(key);
    input.oninput = () => apply({[key]: input.type === "color" ? input.value : input.valueAsNumber});
}
$("clearPaper").onclick = () => apply({transparency: prefs.transparency === 100 ? 0 : 100});
$("pin").onchange = () => apply({pin: $("pin").checked});
$("serif").onclick = () => apply({serif: true});
$("sans").onclick = () => apply({serif: false});
$("reset").onclick = () => apply(defaults);

// Never attach arbitrary web URLs to an anchor in the local shell. The main process
// validates each navigation against the current reading session.
function link(label, target) {
    const node = document.createElement("span");
    node.textContent = label;
    node.setAttribute("role", "link");
    node.tabIndex = 0;
    const activate = () => send("follow", target.href ? {href: target.href} : {action: target.action});
    node.onclick = () => { if (window.getSelection().isCollapsed) activate(); };
    node.onkeydown = event => { if (event.key === "Enter") activate(); };
    return node;
}

function paragraph(block) {
    const line = document.createElement("p");
    line.className = block.kind;
    const run = document.createElement("span");
    if (block.kind === "list") run.append("•  ");
    let offset = 0;
    for (const item of block.links || []) {
        const {start, length} = item;
        if (!Number.isInteger(start) || !Number.isInteger(length) ||
            start < offset || length < 1 || start + length > block.text.length || !item.href) continue;
        run.append(block.text.slice(offset, start), link(block.text.slice(start, start + length), item));
        offset = start + length;
    }
    run.append(block.text.slice(offset));
    line.append(run);
    return line;
}

// Anchors are scoped to the newest chapter and never become element IDs or selectors.
const anchors = new Map();
let previous = [];
function jump(fragment) {
    anchors.get(fragment)?.scrollIntoView({block: "start"});
}

function article({article: page, append, replaceLast, fragment}) {
    if (!page) { jump(fragment); return; }
    const offset = append ? reader.scrollTop : 0;
    if (!append) pages.replaceChildren();
    const replace = append && replaceLast && pages.lastElementChild;
    const section = replace || document.createElement("section");
    const content = document.createDocumentFragment();
    // Preserve the existing paragraphs and selection when infinite scroll extends a page.
    let keep = 0;
    if (replace) {
        while (keep < previous.length && keep < page.blocks.length &&
               JSON.stringify(previous[keep]) === JSON.stringify(page.blocks[keep])) keep++;
        while (section.childElementCount > keep) section.lastChild.remove();
    }
    for (let i = keep; i < page.blocks.length; i++) content.append(paragraph(page.blocks[i]));
    section.append(content);
    if (!replace) pages.append(section);
    previous = page.blocks;
    anchors.clear();
    page.blocks.forEach((block, i) => {
        for (const anchor of block.anchors || []) anchors.set(anchor, section.children[i]);
    });
    pager.replaceChildren();
    for (const item of page.pager || []) {
        if (item.text && (item.href || item.action)) pager.append(link(item.text, item));
    }
    reader.scrollTop = offset;
    if (!append && fragment) jump(fragment);
    if (page.truncated) notify("正文较长，按 Esc 可返回网页查看完整内容");
}

// Only request another chapter in response to downward input. Reflowing a short
// article or applying a theme must never trigger background navigation.
let nextCheck = 0;
function approachEnd() {
    if (overlay || !reading || performance.now() < nextCheck) return;
    const remaining = reader.scrollHeight - reader.clientHeight - reader.scrollTop;
    if (remaining < Math.min(420, Math.max(120, reader.clientHeight * 0.55))) {
        nextCheck = performance.now() + 300;
        send("continue");
    }
}

function scrollReader(key) {
    if (!reading || overlay) return;
    const line = prefs.size * 1.75;
    const page = Math.max(line, reader.clientHeight - line * 1.5);
    const amount = {ArrowUp: -line, ArrowDown: line, PageUp: -page, PageDown: page,
                    Home: -reader.scrollHeight, End: reader.scrollHeight}[key];
    if (amount) reader.scrollTop += amount;
    if (amount > 0) approachEnd();
}
reader.addEventListener("wheel", event => {
    if (event.deltaY > 0 && !event.ctrlKey) requestAnimationFrame(approachEnd);
}, {passive: true});
let touchY;
reader.addEventListener("touchstart", event => { touchY = event.touches[0].clientY; }, {passive: true});
reader.addEventListener("touchmove", event => {
    const y = event.touches[0].clientY;
    if (y < touchY) requestAnimationFrame(approachEnd);
    touchY = y;
}, {passive: true});

for (const direction of ["n", "ne", "e", "se", "s", "sw", "w", "nw"]) {
    const edge = document.createElement("div");
    edge.dataset.edge = direction;
    $("edges").append(edge);
}

let dragging;
function endDrag() {
    if (dragging === undefined) return;
    const pointer = dragging;
    dragging = undefined;
    if (document.body.hasPointerCapture(pointer)) document.body.releasePointerCapture(pointer);
    send("dragEnd");
}
document.addEventListener("pointerdown", event => {
    if (!reading || overlay || event.button !== 0 || !event.isPrimary) return;
    const edge = event.target.dataset.edge;
    if (!edge && (event.pointerType === "touch" || (!event.altKey && event.target.closest("span")))) return;
    event.preventDefault();
    document.body.setPointerCapture(event.pointerId);
    dragging = event.pointerId;
    if (edge) send("resizeStart", edge);
    else send("dragStart");
});
for (const name of ["pointerup", "pointercancel", "lostpointercapture"]) {
    document.addEventListener(name, event => { if (event.pointerId === dragging) endDrag(); });
}
window.addEventListener("blur", endDrag);

function showReader(enabled) {
    endDrag();
    reading = enabled;
    $("toolbar").hidden = reading;
    reader.hidden = $("edges").hidden = !reading;
    document.body.classList.toggle("reading", reading);
    if (reading) {
        if (!overlay) reader.focus({preventScroll: true});
        nextCheck = 0;
    } else {
        pages.replaceChildren();
        pager.replaceChildren();
        previous = [];
        anchors.clear();
    }
}

async function copyAll() {
    if (!reading || overlay) return;
    try {
        await navigator.clipboard.writeText(pages.innerText);
        notify("已复制全部正文");
    } catch {
        notify("无法访问剪贴板，请选中文字后按 Ctrl + C");
    }
}

on((type, data) => {
    switch (type) {
    case "nav":
        $("back").disabled = !data.back;
        $("forward").disabled = !data.forward;
        $("reload").classList.toggle("busy", data.loading);
        locationText = data.url || "";
        if (document.activeElement !== address) address.value = locationText;
        break;
    case "reading": showReader(data); break;
    case "article": article(data); break;
    case "fragment": jump(data); break;
    case "visibilityShortcut":
        $("visibilityShortcut").classList.toggle("unavailable", !data);
        $("visibilityHint").textContent = data ? "切换到其他应用后也能用。再按一次即可恢复。" :
            "快捷键暂不可用。若已被其他应用占用，请解除占用后重启字窗。";
        break;
    case "help": panel(help, data); break;
    case "settings": panel(settings, !settings.open); break;
    case "history":
        panel(historyConfirm, false);
        panel(historyPanel, true);
        renderHistory(data);
        historySearch.focus();
        historySearch.select();
        break;
    case "historyUpdate": if (historyPanel.open) renderHistory(data); break;
    case "historyError":
        if (!historyPanel.open) { notify(data); break; }
        $("historyError").textContent = data;
        $("historyError").hidden = false;
        break;
    case "focusAddress":
        panel(help, false);
        panel(historyPanel, false);
        panel(settings, false);
        address.focus();
        address.select();
        break;
    case "notice": notify(data); break;
    case "pinToggle":
        apply({pin: !prefs.pin});
        notify(prefs.pin ? "纯文字窗口已置顶" : "已取消置顶");
        break;
    case "font":
        apply({size: data ? Math.min(48, Math.max(12, prefs.size + data)) : defaults.size});
        break;
    case "copyAll": copyAll(); break;
    case "scroll": scrollReader(data); break;
    case "escape":
        if (help.open) panel(help, false);
        else if (historyConfirm.open) panel(historyConfirm, false);
        else if (historyPanel.open) panel(historyPanel, false);
        else if (settings.open) panel(settings, false);
        else if (reading) send("exit");
        else address.blur();
        break;
    }
});
restore();
send("ready");
