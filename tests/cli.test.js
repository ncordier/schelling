'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const test = require('node:test');

const executable = process.platform === 'win32' ? 'schelling.exe' : 'schelling';
const binary = process.env.SCHELLING_BIN
  ? path.resolve(process.env.SCHELLING_BIN)
  : path.join(__dirname, '..', executable);

function cliTest(name, handler) {
  test(name, {
    skip: fs.existsSync(binary) ? false : `compile the OCaml program with ocamlopt schelling.ml -o ${executable}`,
  }, handler);
}

function run(args) {
  return spawnSync(binary, args, {
    encoding: 'utf8',
    timeout: 15000,
  });
}

function succeed(args) {
  const result = run(args);
  assert.ifError(result.error);
  assert.equal(result.status, 0, `command failed: ${binary} ${args.join(' ')}\n${result.stderr}`);
  return result.stdout;
}

function stats(output) {
  return Array.from(output.matchAll(
    /^gen\s+(\d+)\s+demenagements=\s*(\d+)\s+segregation=([0-9.]+)\s+occupes=(\d+)\/(\d+)$/gm,
  ), match => ({
    generation: Number(match[1]),
    moves: Number(match[2]),
    segregation: Number(match[3]),
    occupied: Number(match[4]),
    capacity: Number(match[5]),
  }));
}

function finalGrid(output) {
  return output.split('\n')
    .filter(line => line.startsWith('| '))
    .map(line => line.slice(2, -2).split(' ').map(value => value === '.' ? 0 : Number(value)));
}

cliTest('boundary neighbors produce the expected initial segregation index', () => {
  const output = succeed([
    '--size', '3', '--init', 'checker', '--empty-pct', '0',
    '--arrivals', '0', '--gens', '0', '--seuil', '0.5', '--seed', '42',
  ]);
  const rows = stats(output);
  assert.equal(rows.length, 1);
  assert.deepEqual(rows[0], {
    generation: 0,
    moves: 0,
    segregation: 0.533,
    occupied: 5,
    capacity: 9,
  });
});

cliTest('an empty grid has a zero segregation index', () => {
  const output = succeed([
    '--size', '2', '--init', 'checker', '--empty-pct', '0',
    '--arrivals', '0', '--gens', '0', '--seed', '42',
  ]);
  assert.deepEqual(stats(output)[0], {
    generation: 0,
    moves: 0,
    segregation: 0,
    occupied: 0,
    capacity: 4,
  });
});

cliTest('a move conserves population and vacates the source cell', () => {
  const output = succeed([
    '--size', '3', '--init', 'checker', '--empty-pct', '0',
    '--arrivals', '0', '--gens', '1', '--seuil', '0.5', '--seed', '42',
  ]);
  const rows = stats(output);
  assert.equal(rows.length, 2);
  assert.equal(rows[1].generation, 1);
  assert.equal(rows[1].moves, 1);
  assert.ok(rows.every(row => row.occupied === 5 && row.capacity === 9));

  const grid = finalGrid(output);
  assert.equal(grid.length, 3);
  assert.equal(grid[1][1], 0);
  const occupiedCorners = [grid[0][0], grid[0][2], grid[2][0], grid[2][2]]
    .filter(value => value !== 0);
  assert.equal(occupiedCorners.length, 1);
  assert.equal(grid.flat().filter(value => value !== 0).length, 5);
});

cliTest('arrivals are clamped to vacancies and a full grid stops the run', () => {
  const output = succeed([
    '--size', '2', '--init', 'checker', '--empty-pct', '0',
    '--arrivals', '10', '--gens', '5', '--seuil', '0', '--seed', '42',
  ]);
  const rows = stats(output);
  assert.equal(rows.length, 2);
  assert.equal(rows[1].generation, 1);
  assert.equal(rows[1].occupied, 4);
  assert.equal(rows[1].capacity, 4);
  assert.match(output, /grille pleine/);
  assert.doesNotMatch(output, /gen\s+2\s/);
});

cliTest('a satisfied fixed population reaches equilibrium without losing households', () => {
  const output = succeed([
    '--size', '10', '--init', 'random', '--empty-pct', '20',
    '--arrivals', '0', '--gens', '100', '--seuil', '0', '--seed', '42',
  ]);
  const rows = stats(output);
  assert.equal(rows.length, 2);
  assert.equal(rows[1].moves, 0);
  assert.equal(rows[1].occupied, rows[0].occupied);
  assert.match(output, /équilibre atteint/);
});

cliTest('all five documented reference scenarios match their published results', () => {
  const scenarios = [
    { seuil: '0.3', arrivals: '0', generation: 17, segregation: 0.523, occupied: 1437, stop: /équilibre atteint/ },
    { seuil: '0.5', arrivals: '0', generation: 19, segregation: 0.883, occupied: 1437, stop: /équilibre atteint/ },
    { seuil: '0.3', arrivals: '5', generation: 33, segregation: 0.608, occupied: 1600, stop: /grille pleine/ },
    { seuil: '0.5', arrivals: '5', generation: 33, segregation: 0.866, occupied: 1600, stop: /grille pleine/ },
    { seuil: '0.8', arrivals: '5', generation: 33, segregation: 0.501, occupied: 1600, stop: /grille pleine/ },
  ];
  for (const scenario of scenarios) {
    const output = succeed([
      '--size', '40', '--init', 'checker', '--empty-pct', '10',
      '--seuil', scenario.seuil, '--arrivals', scenario.arrivals,
      '--gens', '100', '--seed', '42',
    ]);
    const rows = stats(output);
    const initial = rows[0];
    const final = rows[rows.length - 1];
    const label = `seuil=${scenario.seuil}, arrivals=${scenario.arrivals}`;
    assert.equal(initial.segregation, 0.492, label);
    assert.equal(final.generation, scenario.generation, label);
    assert.equal(final.segregation, scenario.segregation, label);
    assert.equal(final.occupied, scenario.occupied, label);
    assert.equal(final.capacity, 1600, label);
    assert.match(output, scenario.stop, label);
  }
});

cliTest('identical seeds produce byte-identical output', () => {
  const args = [
    '--size', '8', '--init', 'random', '--empty-pct', '25',
    '--arrivals', '2', '--gens', '10', '--seuil', '0.5', '--seed', '123',
  ];
  assert.equal(succeed(args), succeed(args));
});

cliTest('invalid command-line values are rejected', () => {
  const cases = [
    ['--size', '1'],
    ['--seuil', 'nan'],
    ['--empty-pct', 'nan'],
    ['--arrivals', '-1'],
    ['--gens', '-1'],
    ['--print-every', '-1'],
    ['--init', 'unknown'],
  ];
  for (const args of cases) {
    const result = run(args);
    assert.ifError(result.error);
    assert.notEqual(result.status, 0, `arguments should fail: ${args.join(' ')}`);
  }
});

cliTest('SVG output supports nested paths containing spaces and quotes', t => {
  const temporary = fs.mkdtempSync(path.join(os.tmpdir(), 'schelling-svg-'));
  t.after(() => fs.rmSync(temporary, { recursive: true, force: true }));
  const directory = path.join(temporary, 'nested', "output with ' quote");
  succeed([
    '--size', '3', '--gens', '0', '--arrivals', '0',
    '--seed', '42', '--svg', directory,
  ]);
  const svg = path.join(directory, 'gen_0000.svg');
  assert.equal(fs.existsSync(svg), true);
  assert.match(fs.readFileSync(svg, 'utf8'), /^<svg /);
});

cliTest('an existing non-directory SVG path fails clearly', t => {
  const temporary = fs.mkdtempSync(path.join(os.tmpdir(), 'schelling-error-'));
  t.after(() => fs.rmSync(temporary, { recursive: true, force: true }));
  const file = path.join(temporary, 'not-a-directory');
  fs.writeFileSync(file, 'content');
  const result = run(['--gens', '0', '--svg', file]);
  assert.ifError(result.error);
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /chemin de sortie non dossier/);
});

cliTest('HTML export contains the initial state and one generation', t => {
  const temporary = fs.mkdtempSync(path.join(os.tmpdir(), 'schelling-html-'));
  t.after(() => fs.rmSync(temporary, { recursive: true, force: true }));
  const output = path.join(temporary, 'animation.html');
  succeed([
    '--size', '3', '--gens', '1', '--arrivals', '0', '--seuil', '0',
    '--seed', '42', '--html', output,
  ]);
  const html = fs.readFileSync(output, 'utf8');
  assert.match(html, /var cur=0,n=2/);
  assert.equal((html.match(/class='frame'/g) || []).length, 2);
});
