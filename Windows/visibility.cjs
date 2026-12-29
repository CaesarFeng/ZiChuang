'use strict';

const accelerator = 'Control+Alt+H';

// Keep both renderers alive so a reading session or an open panel stays intact.
function showWindow(win) {
    if (win.isDestroyed()) return;
    win.setSkipTaskbar?.(false);
    if (win.isMinimized()) win.restore();
    win.show();
    win.focus();
}

function toggleWindow(win, beforeHide) {
    if (win.isDestroyed()) return;
    if (!win.isVisible() || win.isMinimized()) return showWindow(win);
    beforeHide?.();
    win.setSkipTaskbar?.(true);
    win.hide();
}

function registerVisibilityShortcut(app, globalShortcut, win, beforeHide) {
    let active = false, previous = -Infinity;
    try {
        active = globalShortcut.register(accelerator, () => {
            // Electron delivers presses without key-up events. Filter rapid
            // repeats while still allowing a quick second press to restore.
            const now = performance.now(), gap = now - previous;
            previous = now;
            if (active && gap > 120) toggleWindow(win, beforeHide);
        });
    } catch { return false; }
    if (!active) return false;

    function release() {
        if (!active) return;
        active = false;
        globalShortcut.unregister(accelerator);
    }
    win.once('closed', release);
    app.once('will-quit', release);
    return true;
}

module.exports = {showWindow, toggleWindow, registerVisibilityShortcut};
