import { spawnSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

// Pins which file each kind of consumer gets from the `exports` map, using
// Node's resolver (Metro, webpack, Vite and TypeScript follow the same
// condition rules). The package resolves itself by name from its own folder.
const PKG = path.join(__dirname, '..');

function resolveWith(conditions: string[], specifier: string): string {
  const result = spawnSync(
    process.execPath,
    [
      ...conditions.map((condition) => `--conditions=${condition}`),
      '--input-type=module',
      '-e',
      `console.log(import.meta.resolve(${JSON.stringify(specifier)}))`,
    ],
    { cwd: PKG, encoding: 'utf8' }
  );
  if (result.status !== 0) return `error: ${result.stderr}`;
  // fileURLToPath decodes %20 and the like, and handles Windows drive letters.
  return path
    .relative(PKG, fileURLToPath(result.stdout.trim()))
    .split(path.sep)
    .join('/');
}

const ROOT = 'react-native-enriched-markdown';

it.each([
  ['web bundlers and Node (no conditions)', [], 'lib/module/index.web.js'],
  ['Node with the browser condition', ['browser'], 'lib/module/index.web.js'],
  ['Metro on iOS/Android/macOS', ['react-native'], 'lib/module/index.js'],
  [
    'Node with both conditions',
    ['react-native', 'browser'],
    'lib/module/index.web.js',
  ],
  ['monorepo apps on native', ['source', 'react-native'], 'src/index.tsx'],
  ['monorepo apps on web', ['source'], 'src/index.web.tsx'],
])('%s', (_, conditions, expected) => {
  expect(resolveWith(conditions, ROOT)).toBe(expected);
});

// Node always sets the `node` condition, so its resolver can't reach this one.
it('sends bundlers with the browser condition to the platform entry', () => {
  const { exports } = JSON.parse(
    readFileSync(path.join(PKG, 'package.json'), 'utf8')
  );
  expect(Object.keys(exports['.'])[0]).toBe('browser');
  expect(exports['.'].browser.default).toBe('./entry/index.js');
});

// `./platform` has no extension so Metro can pick the platform file, and
// platform.web.js must exist because Metro for web also tries `.native.js`.
it.each([
  ['index.js', './platform'],
  ['platform.js', '../lib/module/index.web.js'],
  ['platform.web.js', '../lib/module/index.web.js'],
  ['platform.native.js', '../lib/module/index.js'],
])('entry/%s re-exports everything, the default included', (file, target) => {
  const source = readFileSync(path.join(PKG, 'entry', file), 'utf8');
  const code = source.replace(/^\/\/.*\n/gm, '');
  expect(code).toBe(
    `export * from '${target}';\nexport { default } from '${target}';\n`
  );
});

it('exports the jest mock and package.json subpaths', () => {
  expect(resolveWith([], `${ROOT}/jest`)).toBe('jest.js');
  expect(resolveWith([], `${ROOT}/package.json`)).toBe('package.json');
});

it('blocks deep imports', () => {
  expect(resolveWith([], `${ROOT}/lib/module/index.js`)).toMatch(
    /ERR_PACKAGE_PATH_NOT_EXPORTED/
  );
});
