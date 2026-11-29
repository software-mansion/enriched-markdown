import { spawnSync } from 'node:child_process';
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
  ['browser bundlers, Expo web', ['browser'], 'lib/module/index.web.js'],
  ['Metro on iOS/Android/macOS', ['react-native'], 'lib/module/index.js'],
  [
    'Metro for web with both conditions',
    ['react-native', 'browser'],
    'lib/module/index.web.js',
  ],
  ['monorepo apps on native', ['source', 'react-native'], 'src/index.tsx'],
  ['monorepo apps on web', ['source'], 'src/index.web.tsx'],
])('%s', (_, conditions, expected) => {
  expect(resolveWith(conditions, ROOT)).toBe(expected);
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
