#!/usr/bin/env node
/*
 * Fails if the built web entry of react-native-enriched-markdown reaches
 * `react-native`, at runtime or in its type declarations.
 *
 * The package's default export condition is the web build, which must work in
 * a plain React project with no react-native installed. A runtime import breaks
 * the bundle; a type import (erased from the JS, so bundlers never see it)
 * leaves web consumers with unresolved types. Walks the relative import graph
 * of lib/module/index.web.js and lib/typescript/src/index.web.d.ts from
 * `yarn prepare` output, and of the `browser` entry files in entry/.
 *
 * Usage:
 *   node scripts/check-web-entry.mjs
 */
import { existsSync, readFileSync, statSync } from 'node:fs';
import { dirname, join, relative, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const PKG = join(
  dirname(fileURLToPath(import.meta.url)),
  '../packages/react-native-enriched-markdown'
);
const ENTRIES = [
  { entry: 'entry/index.js', exts: ['', '.js'] },
  { entry: 'entry/platform.web.js', exts: ['', '.js'] },
  { entry: 'lib/module/index.web.js', exts: ['', '.js', '/index.js'] },
  {
    entry: 'lib/typescript/src/index.web.d.ts',
    exts: ['', '.d.ts', '/index.d.ts'],
    strip: /\.js$/,
  },
];
const SPECIFIER =
  /(?:\bfrom\s*|\bimport\s*\(\s*|\bimport\s+|\brequire\s*\(\s*|\/\/\/\s*<reference\s+(?:types|path)\s*=\s*)['"]([^'"]+)['"]/g;

let failed = false;
for (const { entry, exts, strip } of ENTRIES) {
  const start = join(PKG, entry);
  if (!existsSync(start)) {
    console.error(`missing ${entry}; run \`yarn prepare\` first`);
    process.exit(1);
  }
  const seen = new Set();
  const queue = [start];
  while (queue.length) {
    const file = queue.pop();
    if (seen.has(file)) continue;
    seen.add(file);
    const source = readFileSync(file, 'utf8');
    for (const [, specifier] of source.matchAll(SPECIFIER)) {
      if (
        specifier === 'react-native' ||
        specifier.startsWith('react-native/')
      ) {
        console.error(
          `${relative(PKG, file)} imports "${specifier}" (reached from ${entry})`
        );
        failed = true;
      } else if (specifier.startsWith('.')) {
        const base = resolve(
          dirname(file),
          strip ? specifier.replace(strip, '') : specifier
        );
        const target = exts
          .map((ext) => base + ext)
          .find(
            (candidate) => existsSync(candidate) && statSync(candidate).isFile()
          );
        if (target) queue.push(target);
        else {
          console.error(
            `${relative(PKG, file)}: cannot resolve "${specifier}"`
          );
          failed = true;
        }
      }
    }
  }
  console.log(`${entry}: ${seen.size} files checked`);
}

if (failed) {
  console.error('FAIL: the web entry must not depend on react-native');
  process.exit(1);
}
console.log('PASS');
