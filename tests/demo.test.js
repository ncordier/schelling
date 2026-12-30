'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');

const html = fs.readFileSync(path.join(__dirname, '..', 'index.html'), 'utf8');
const script = html.match(/<script>([\s\S]*?)<\/script>/);
assert.ok(script, 'inline demo script not found');

const defaults = {
  'size-range': '40',
  'seuil-range': '50',
  'empty-range': '10',
  'arr-range': '5',
  'seed-input': '42',
  'speed-range': '10',
  'init-sel': 'checker',
};

function createHarness() {
  const elements = new Map();
  const frameCallbacks = [];
  const drawingContext = {
    clearRect() {},
    fillRect() {},
    strokeRect() {},
    beginPath() {},
    moveTo() {},
    lineTo() {},
    stroke() {},
  };

  function element(id) {
    if (!elements.has(id)) {
      elements.set(id, {
        id,
        value: defaults[id] || '',
        textContent: '',
        disabled: false,
        style: {},
        width: 480,
        height: 480,
        listeners: {},
        addEventListener(type, handler) {
          (this.listeners[type] ||= []).push(handler);
        },
        dispatch(type) {
          for (const handler of this.listeners[type] || []) {
            handler.call(this, { target: this });
          }
        },
        getContext() {
          return drawingContext;
        },
      });
    }
    return elements.get(id);
  }

  const window = {};
  const document = {
    getElementById: element,
  };
  const context = vm.createContext({
    window,
    document,
    requestAnimationFrame(callback) {
      frameCallbacks.push(callback);
      return frameCallbacks.length;
    },
  });
  vm.runInContext(script[1], context, { filename: 'index.html<script>' });

  return {
    demo: window.__demo,
    element,
    frameCallbacks,
    state() {
      return JSON.parse(JSON.stringify(window.__demo.state()));
    },
    nextFrame(timestamp) {
      const callback = frameCallbacks.shift();
      assert.ok(callback, 'no animation frame scheduled');
      callback(timestamp);
    },
  };
}

function occupied(state) {
  return state.grid.filter(value => value !== 0).length;
}

test('seeded resets reproduce the initial grid and subsequent generations', () => {
  const harness = createHarness();
  const initial = harness.state();
  assert.equal(initial.seed, 42);
  assert.equal(initial.gen, 0);

  harness.demo.generation();
  const firstGeneration = harness.state();
  harness.demo.reset();
  assert.deepEqual(harness.state().grid, initial.grid);
  harness.demo.generation();
  const repeatedGeneration = harness.state();
  assert.deepEqual(repeatedGeneration.grid, firstGeneration.grid);
  assert.equal(repeatedGeneration.seg, firstGeneration.seg);
  assert.equal(repeatedGeneration.lastMoves, firstGeneration.lastMoves);
});

test('changing the seed resets the demo with a different deterministic grid', () => {
  const harness = createHarness();
  const original = harness.state().grid;
  harness.element('seed-input').value = '43';
  harness.element('seed-input').dispatch('change');
  const changed = harness.state();
  assert.equal(changed.seed, 43);
  assert.equal(changed.gen, 0);
  assert.notDeepEqual(changed.grid, original);

  harness.demo.generation();
  const firstGeneration = harness.state().grid;
  harness.demo.reset();
  harness.demo.generation();
  assert.deepEqual(harness.state().grid, firstGeneration);

  harness.element('seed-input').value = '-1';
  harness.element('seed-input').dispatch('change');
  assert.equal(harness.state().seed, 43);
  assert.equal(harness.element('seed-input').value, '43');
});

test('generations conserve population and maintain valid cells without arrivals', () => {
  const harness = createHarness();
  harness.element('arr-range').value = '0';
  harness.element('arr-range').dispatch('input');
  const initialOccupied = occupied(harness.state());

  for (let i = 0; i < 25; i++) {
    harness.demo.generation();
    const state = harness.state();
    assert.equal(occupied(state), initialOccupied);
    assert.equal(state.lastEmpty + occupied(state), state.size * state.size);
    assert.ok(state.lastMoves <= state.lastUnhappy);
    assert.ok(state.grid.every(value => value === 0 || value === 1 || value === 2));
  }
});

test('arrivals are clamped and a full grid terminates the demo', () => {
  const harness = createHarness();
  harness.element('size-range').value = '10';
  harness.element('size-range').dispatch('input');
  harness.element('empty-range').value = '0';
  harness.element('empty-range').dispatch('input');
  harness.element('arr-range').value = '10';
  harness.element('arr-range').dispatch('input');
  harness.element('seuil-range').value = '0';
  harness.element('seuil-range').dispatch('input');

  harness.demo.advance();
  const state = harness.state();
  assert.equal(state.gen, 1);
  assert.equal(occupied(state), 100);
  assert.equal(state.lastEmpty, 0);
  assert.equal(state.finished, true);
  assert.equal(state.running, false);
  assert.equal(harness.element('btn-run').disabled, true);

  harness.demo.reset();
  assert.equal(harness.state().finished, false);
  assert.equal(harness.element('btn-run').disabled, false);
});

test('a satisfied fixed population reaches equilibrium', () => {
  const harness = createHarness();
  harness.element('arr-range').value = '0';
  harness.element('arr-range').dispatch('input');
  harness.element('seuil-range').value = '0';
  harness.element('seuil-range').dispatch('input');

  harness.demo.advance();
  const state = harness.state();
  assert.equal(state.gen, 1);
  assert.equal(state.lastMoves, 0);
  assert.equal(state.lastUnhappy, 0);
  assert.equal(state.finished, true);
});

test('Step pauses automatic playback and advances exactly once', () => {
  const harness = createHarness();
  assert.equal(harness.state().running, true);
  harness.element('btn-step').dispatch('click');
  assert.equal(harness.state().running, false);
  assert.equal(harness.state().gen, 1);
  assert.equal(harness.element('btn-run').textContent, 'Run');

  harness.nextFrame(10000);
  assert.equal(harness.state().gen, 1);
});

test('animation frames respect the configured generation rate', () => {
  const harness = createHarness();
  harness.nextFrame(0);
  harness.nextFrame(99);
  assert.equal(harness.state().gen, 0);
  harness.nextFrame(100);
  assert.equal(harness.state().gen, 1);
  harness.nextFrame(150);
  assert.equal(harness.state().gen, 1);
  harness.nextFrame(200);
  assert.equal(harness.state().gen, 2);

  harness.element('speed-range').value = '20';
  harness.element('speed-range').dispatch('input');
  assert.equal(harness.state().speed, 20);
  harness.nextFrame(249);
  assert.equal(harness.state().gen, 2);
  harness.nextFrame(250);
  assert.equal(harness.state().gen, 3);
});
