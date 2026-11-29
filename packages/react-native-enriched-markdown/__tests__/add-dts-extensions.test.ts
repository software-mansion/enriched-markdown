import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

const SCRIPT = path.join(__dirname, '../../../scripts/add-dts-extensions.mjs');

let root: string;
beforeEach(() => {
  root = fs.mkdtempSync(path.join(os.tmpdir(), 'enriched-dts-'));
});
afterEach(() => {
  fs.rmSync(root, { recursive: true, force: true });
});

function write(file: string, content: string) {
  fs.mkdirSync(path.dirname(path.join(root, file)), { recursive: true });
  fs.writeFileSync(path.join(root, file), content);
}
const read = (file: string) => fs.readFileSync(path.join(root, file), 'utf8');
const run = (...args: string[]) =>
  spawnSync(process.execPath, [SCRIPT, ...args], { encoding: 'utf8' });

it('makes every relative specifier name its file, idempotently', () => {
  for (const name of [
    'a',
    'b',
    'c',
    'd',
    'e',
    'f',
    'g/index',
    'sub/x',
    'index',
  ]) {
    write(`types/${name}.d.ts`, 'export {};\n');
  }
  write(
    'types/sub/entry.d.ts',
    [
      "import type { A } from '../a';",
      "export type B = import('../b').B;",
      "export * from '../c';",
      "import d = require('../d');",
      "declare module '../e' {}",
      "export { F } from '../f.js';",
      "export * from '../g';",
      "export { X } from './x';",
      "export * from '..';",
      '',
    ].join('\n')
  );

  expect(run(path.join(root, 'types')).status).toBe(0);
  expect(read('types/sub/entry.d.ts')).toBe(
    [
      "import type { A } from '../a.js';",
      "export type B = import('../b.js').B;",
      "export * from '../c.js';",
      "import d = require('../d.js');",
      "declare module '../e.js' {}",
      "export { F } from '../f.js';",
      "export * from '../g/index.js';",
      "export { X } from './x.js';",
      "export * from '../index.js';",
      '',
    ].join('\n')
  );

  const second = run(path.join(root, 'types'));
  expect(second.status).toBe(0);
  expect(second.stdout).toMatch(/0 relative import/);
});

it('points `.`, `..` and trailing-slash specifiers at the index', () => {
  // A same-named sibling file must not win over the directory's index.
  write('types/web.d.ts', 'export {};\n');
  write('types/web/index.d.ts', 'export {};\n');
  write('types/web/foo.d.ts', 'export {};\n');
  write('types/web/foo/index.d.ts', 'export {};\n');
  write(
    'types/web/entry.d.ts',
    "export * from '.';\nexport * from './foo/';\n"
  );
  expect(run(path.join(root, 'types')).status).toBe(0);
  expect(read('types/web/entry.d.ts')).toBe(
    "export * from './index.js';\nexport * from './foo/index.js';\n"
  );
});

it('ignores relative-looking strings outside module positions', () => {
  write('types/a.d.ts', 'export {};\n');
  write(
    'types/entry.d.ts',
    "/** See './docs'. */\nexport type Dot = '.' | '..';\nexport * from './a';\n"
  );
  expect(run(path.join(root, 'types')).status).toBe(0);
  expect(read('types/entry.d.ts')).toContain("export type Dot = '.' | '..';");
  expect(read('types/entry.d.ts')).toContain("export * from './a.js';");
});

it('copies a hand-written declaration tsc did not emit', () => {
  write('src/wasm/glue.d.ts', 'export declare const glue: number;\n');
  write('types/parse.d.ts', "export { glue } from './wasm/glue';\n");

  expect(run(path.join(root, 'types'), path.join(root, 'src')).status).toBe(0);
  expect(read('types/parse.d.ts')).toBe(
    "export { glue } from './wasm/glue.js';\n"
  );
  expect(read('types/wasm/glue.d.ts')).toContain('glue: number');
});

it('fails on a specifier it cannot resolve', () => {
  write('types/entry.d.ts', "export * from './missing';\n");
  const result = run(path.join(root, 'types'));
  expect(result.status).toBe(1);
  expect(result.stderr).toMatch(/\.\/missing/);
});
