#!/usr/bin/env node
/*
 * Type-checks the built native entry the way a React Native project on Node's
 * own ESM resolution sees it: moduleResolution node16 with the `react-native`
 * condition, skipLibCheck off. Only errors in this package's declarations (or
 * the probe below) count; react-native's own typings have unrelated errors in
 * this standalone setup.
 *
 * Needs `yarn prepare` first. Usage: node scripts/check-native-types.mjs
 */
import { spawnSync } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { join, relative, sep } from 'node:path';
import { fileURLToPath } from 'node:url';

const PKG = fileURLToPath(
  new URL('../packages/react-native-enriched-markdown/', import.meta.url)
);
// Inside the package, so the package resolves itself by name through its
// `exports` map and react-native comes from its devDependencies.
const dir = mkdtempSync(join(PKG, '.native-types-'));
const probe = join(dir, 'probe.mts');
writeFileSync(
  probe,
  `import {
  EnrichedMarkdownText,
  EnrichedMarkdownTextInput,
  registerKaTeX,
  type EnrichedMarkdownTextProps,
  type StreamingConfig,
} from 'react-native-enriched-markdown';

const streaming: StreamingConfig = { animation: 'fade' };
export const props: EnrichedMarkdownTextProps = {
  markdown: '# Hello',
  flavor: 'github',
  streamingConfig: streaming,
};
export { EnrichedMarkdownText, EnrichedMarkdownTextInput, registerKaTeX };
`
);

const result = spawnSync(
  process.execPath,
  [
    join(PKG, 'node_modules/typescript/bin/tsc'),
    '--ignoreConfig',
    '--noEmit',
    '--strict',
    '--jsx',
    'react-jsx',
    '--module',
    'node16',
    '--moduleResolution',
    'node16',
    '--customConditions',
    'react-native',
    '--skipLibCheck',
    'false',
    probe,
  ],
  { cwd: PKG, encoding: 'utf8' }
);
rmSync(dir, { recursive: true, force: true });

const ours = (result.stdout + result.stderr)
  .split('\n')
  .filter((line) => /error TS/.test(line))
  .filter((line) => {
    const file = line.replace(/\(\d+,\d+\).*$/, '');
    const rel = relative(PKG, file.startsWith(sep) ? file : join(PKG, file));
    return rel.startsWith(`lib${sep}typescript`) || rel.includes('probe.mts');
  });

if (ours.length) {
  console.error(ours.join('\n'));
  console.error('FAIL: the native entry does not type-check under node16');
  process.exit(1);
}
console.log(
  'PASS: native entry types check under node16 + react-native condition'
);
