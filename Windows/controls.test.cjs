'use strict';
const {test} = require('node:test');
const assert = require('node:assert/strict');
const {address, allowedURL, boundsAt, shortcut} = require('./controls.cjs');

test('bare, local, and search destinations', () => {
    assert.equal(address('example.com'), 'https://example.com/');
    assert.equal(address('//example.com/path'), 'https://example.com/path');
    assert.equal(address('localhost:8030'), 'http://localhost:8030/');
    assert.equal(address('[::1]:8080/demo'), 'http://[::1]:8080/demo');
    assert.equal(new URL(address('网页 + 正文')).searchParams.get('q'), '网页 + 正文');
});
test('only web pages and the two known samples are readable', () => {
    const samples = ['file:///demo/Home.html','file:///demo/Chapter.html'];
    assert.ok(allowedURL(samples[0] + '#title', samples));
    for (const value of ['javascript:alert(1)', 'data:text/html,hello', 'file:///anything',
                         'https://name:pw@example.com', 'https://[', 'mailto:me@example.com',
                         'C:\\local\\notes.txt', '/Users/sample', '']) {
        assert.equal(allowedURL(value, samples), false);
        assert.equal(address(value), undefined);
    }
});
test('pure-text scrolling never steals keystrokes from websites, settings or IME', () => {
    const key = {type:'keyDown', key:' ', code:'Space', shift:true};
    assert.deepEqual(shortcut(key, true, false), ['scroll', 'PageUp']);
    assert.equal(shortcut(key, false, false), undefined);
    assert.equal(shortcut(key, true, true), undefined);
    assert.equal(shortcut({...key, isComposing:true}, true, false), undefined);
    assert.equal(shortcut({...key, type:'keyUp'}, true, false), undefined);
});
test('Windows shortcuts', () => {
    const k = {type:'keyDown', control:true};
    assert.deepEqual(shortcut({...k, code:'KeyR', shift:true}), ['toggle']);
    assert.deepEqual(shortcut({...k, code:'KeyR'}), ['reload']);
    assert.deepEqual(shortcut({...k, code:'KeyL'}), ['focusAddress']);
    assert.deepEqual(shortcut({...k, code:'KeyP', alt:true}), ['pinToggle']);
    assert.deepEqual(shortcut({...k, code:'Comma'}), ['settings']);
    assert.deepEqual(shortcut({...k, code:'KeyC', shift:true}, true), ['copyAll']);
    assert.equal(shortcut({...k, code:'KeyC'}, true), undefined);
});
test('history shortcut works in both views and keeps the homepage shortcut separate', () => {
    const k = {type:'keyDown', control:true, code:'KeyH'};
    assert.deepEqual(shortcut(k, false), ['history']);
    assert.deepEqual(shortcut(k, true), ['history']);
    assert.deepEqual(shortcut({...k, shift:true}, true), ['home']);
    assert.equal(shortcut({...k, isComposing:true}, false), undefined);
    assert.equal(shortcut({...k, code:'KeyR'}, true, true, true), undefined);
    assert.equal(shortcut({type:'keyDown', key:'ArrowLeft', alt:true}, true, true, true), undefined);
    assert.deepEqual(shortcut({...k, code:'KeyL'}, false, true, true), ['focusAddress']);
});
test('drag and resize use original bounds, preserving the opposite corner', () => {
    const origin = {x:50, y:50, width:600, height:400};
    assert.deepEqual(boundsAt(origin, 1, -5, '', 340, 245), {...origin, x:51, y:45});
    assert.deepEqual(boundsAt(origin, 550, 300, 'nw', 340, 245), {x:310, y:205, width:340, height:245});
    assert.deepEqual(boundsAt(origin, 90, -15, 'se', 340, 245), {...origin, width:690, height:385});
});
