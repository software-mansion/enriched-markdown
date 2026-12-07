#!/usr/bin/env node
// Captures every QA fixture of the iOS example app on a simulator and
// compares two captures pixel by pixel. See ../QA.md for the workflow.
//
//   node scripts/qa-screens.mjs capture --out <dir> [--udid <udid>] [--build] [--overwrite]
//        [--launch-args "-QARenderer uikit"]
//        [--fixtures prose,table] [--variants default,dark] [--settle 3000]
//   node scripts/qa-screens.mjs compare <baseDir> <headDir> [--out <diffDir>] [--include-home-indicator]
//   node scripts/qa-screens.mjs consistency <dir>
//
// macOS only: it drives `xcrun simctl` and decodes PNGs with `sips`.

import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const appDir = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const bundleId = 'swmansion.enriched.markdown.ios.example';
const fixtureSource = path.join(
  appDir,
  'EnrichedMarkdownExample/EnrichedMarkdownExample/Views/QA/QAFixture.swift'
);

// Each variant is a set of launch arguments, plus an optional change made
// after launch. A `live` variant must end up pixel-identical to the variant
// named in `matches`, which launched with the same setting from the start.
const variants = {
  'default': { args: [] },
  'dark': { args: ['-QAAppearance', 'dark'] },
  'dark-live': { args: [], live: ['appearance', 'dark'], matches: 'dark' },
  'xxl': {
    args: [
      '-UIPreferredContentSizeCategoryName',
      'UICTContentSizeCategoryAccessibilityL',
    ],
  },
  'xxl-live': {
    args: [],
    live: ['content_size', 'accessibility-large'],
    matches: 'xxl',
  },
  'rtl': {
    args: [
      '-AppleTextDirection',
      'YES',
      '-NSForceRightToLeftWritingDirection',
      'YES',
    ],
  },
  'plugins-off': { args: ['-QAPlugins', 'off'] },
};

function parseArgs(argv) {
  const positional = [];
  const flags = {};
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg.startsWith('--')) {
      const key = arg.slice(2);
      const next = argv[i + 1];
      if (next === undefined || next.startsWith('--')) {
        flags[key] = true;
      } else {
        flags[key] = next;
        i++;
      }
    } else {
      positional.push(arg);
    }
  }
  return { positional, flags };
}

function list(value, all) {
  if (!value || value === true) return all;
  const names = value.split(',').map((name) => name.trim());
  for (const name of names) {
    if (!all.includes(name))
      throw new Error(
        `unknown name "${name}", expected one of: ${all.join(', ')}`
      );
  }
  return names;
}

/** Fixture names, read from the `case` lines of `QAFixture` so the list stays in sync. */
function fixtureNames() {
  const source = fs.readFileSync(fixtureSource, 'utf8');
  const body = source.slice(
    source.indexOf('enum QAFixture'),
    source.indexOf('var id:')
  );
  return [...body.matchAll(/^\s*case (\w+)\s*$/gm)].map((match) => match[1]);
}

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
const simctl = (...args) =>
  execFileSync('xcrun', ['simctl', ...args], {
    encoding: 'utf8',
    stdio: ['ignore', 'pipe', 'pipe'],
  }).trim();

function build(udid) {
  const derived = path.join(appDir, 'build');
  execFileSync(
    'xcodebuild',
    [
      '-project',
      'EnrichedMarkdownExample/EnrichedMarkdownExample.xcodeproj',
      '-scheme',
      'EnrichedMarkdownExample',
      '-destination',
      `platform=iOS Simulator,id=${udid}`,
      '-derivedDataPath',
      derived,
      '-quiet',
      'build',
    ],
    { cwd: appDir, stdio: 'inherit' }
  );
  simctl(
    'install',
    udid,
    path.join(
      derived,
      'Build/Products/Debug-iphonesimulator/EnrichedMarkdownExample.app'
    )
  );
}

async function capture(flags) {
  if (!flags.out || flags.out === true)
    throw new Error('capture needs --out <dir>');
  const udid = flags.udid && flags.udid !== true ? flags.udid : 'booted';
  const settle = Number(flags.settle ?? 3000);
  // Extra launch arguments for every screenshot, e.g. `-QARenderer uikit`
  // or `-QAPlugins off`. Split on whitespace; values never contain spaces.
  if (flags['launch-args'] === true) {
    throw new Error(
      '--launch-args needs a value, e.g. --launch-args "-QARenderer uikit"'
    );
  }
  const extraArgs = flags['launch-args']
    ? flags['launch-args'].split(/\s+/).filter(Boolean)
    : [];
  if (flags['launch-args'] !== undefined && extraArgs.length === 0) {
    throw new Error('--launch-args is empty');
  }
  const fixtures = list(flags.fixtures, fixtureNames());
  const chosen = list(flags.variants, Object.keys(variants));
  const out = path.resolve(flags.out);
  fs.mkdirSync(out, { recursive: true });
  // A capture must not mix with an earlier one: a fixture or variant this
  // run skips would otherwise still be compared from the old files.
  const existing = pngs(out);
  if (existing.length > 0) {
    if (!flags.overwrite) {
      throw new Error(
        `${out} already holds ${existing.length} screenshots. Pass --overwrite to delete them, or choose another --out.`
      );
    }
    for (const name of existing) fs.rmSync(path.join(out, name));
    fs.rmSync(path.join(out, 'consistency'), { recursive: true, force: true });
  }

  if (flags.build) build(udid);

  // Every run starts from the same system settings and restores them after.
  const appearance = simctl('ui', udid, 'appearance');
  const contentSize = simctl('ui', udid, 'content_size');
  const reset = () => {
    simctl('ui', udid, 'appearance', 'light');
    simctl('ui', udid, 'content_size', 'large');
  };

  try {
    for (const variantName of chosen) {
      const variant = variants[variantName];
      for (const fixture of fixtures) {
        reset();
        simctl(
          'launch',
          '--terminate-running-process',
          udid,
          bundleId,
          '-QAFixture',
          fixture,
          ...variant.args,
          ...extraArgs
        );
        await sleep(settle);
        if (variant.live) {
          simctl('ui', udid, ...variant.live);
          await sleep(settle);
        }
        const file = path.join(out, `${fixture}--${variantName}.png`);
        simctl('io', udid, 'screenshot', file);
        process.stdout.write(`captured ${path.basename(file)}\n`);
      }
    }
  } finally {
    simctl(
      'ui',
      udid,
      'appearance',
      appearance === 'unsupported' ? 'light' : appearance
    );
    simctl('ui', udid, 'content_size', contentSize);
    simctl('terminate', udid, bundleId);
  }
}

/** Decodes a PNG to raw BGRA rows through `sips`, which writes a 32-bit BMP. */
function readPixels(file, scratch) {
  const bmp = path.join(
    scratch,
    `${path.basename(file, '.png')}-${Math.random().toString(36).slice(2)}.bmp`
  );
  execFileSync('sips', ['-s', 'format', 'bmp', file, '--out', bmp], {
    stdio: 'ignore',
  });
  const data = fs.readFileSync(bmp);
  return {
    data,
    bmp,
    offset: data.readUInt32LE(10),
    width: data.readInt32LE(18),
    height: Math.abs(data.readInt32LE(22)),
    // A positive height means the rows are stored bottom to top.
    bottomUp: data.readInt32LE(22) > 0,
    bytesPerPixel: data.readUInt16LE(28) / 8,
  };
}

/**
 * The home indicator: a system bar at the bottom centre that iOS shows and
 * hides on its own timer, so it differs between two captures of the same
 * pixels. Measured on iPhone screens at 3x as the bottom 39 px of the
 * middle 36% of the width; the box below adds a margin. The standalone
 * fixtures clip their content 20 pt (60 px) above the bottom edge, so no
 * content is ever drawn there. Pass `--include-home-indicator` to compare
 * it too.
 */
function inHomeIndicator(x, topY, width, height) {
  return topY >= height - 48 && x >= width * 0.3 && x < width * 0.7;
}

/**
 * Counts differing pixels. With `diffFile`, also writes the head image with
 * every changed pixel painted red.
 */
function diffImages(baseFile, headFile, diffFile, scratch, options = {}) {
  const base = readPixels(baseFile, scratch);
  const head = readPixels(headFile, scratch);
  if (base.width !== head.width || base.height !== head.height) {
    return {
      changed: Infinity,
      total: 0,
      reason: `size ${base.width}x${base.height} vs ${head.width}x${head.height}`,
    };
  }
  const bpp = head.bytesPerPixel;
  const rowBytes = Math.ceil((head.width * bpp) / 4) * 4;
  let changed = 0;
  for (let y = 0; y < head.height; y++) {
    const topY = head.bottomUp ? head.height - 1 - y : y;
    for (let x = 0; x < head.width; x++) {
      if (
        !options.includeHomeIndicator &&
        inHomeIndicator(x, topY, head.width, head.height)
      ) {
        continue;
      }
      const at = y * rowBytes + x * bpp;
      const a = base.offset + at;
      const b = head.offset + at;
      if (
        base.data[a] !== head.data[b] ||
        base.data[a + 1] !== head.data[b + 1] ||
        base.data[a + 2] !== head.data[b + 2]
      ) {
        changed++;
        if (diffFile) {
          head.data[b] = 0;
          head.data[b + 1] = 0;
          head.data[b + 2] = 255;
        }
      }
    }
  }
  if (diffFile && changed > 0) {
    fs.writeFileSync(head.bmp, head.data);
    execFileSync('sips', ['-s', 'format', 'png', head.bmp, '--out', diffFile], {
      stdio: 'ignore',
    });
  }
  return { changed, total: head.width * head.height };
}

function pngs(dir) {
  return fs
    .readdirSync(dir)
    .filter((name) => name.endsWith('.png'))
    .sort();
}

function report(rows, title) {
  const lines = [
    `# ${title}`,
    '',
    '| Screenshot | Changed pixels |',
    '|---|---|',
  ];
  for (const row of rows) {
    const value =
      row.missing ??
      (row.changed === 0
        ? 'identical'
        : (row.reason ??
          `${row.changed} (${((row.changed / row.total) * 100).toFixed(3)}%)`));
    lines.push(`| ${row.name} | ${value} |`);
  }
  return lines.join('\n') + '\n';
}

function compare(positional, flags) {
  const [baseDir, headDir] = positional;
  if (!baseDir || !headDir)
    throw new Error('compare needs <baseDir> <headDir>');
  const out = path.resolve(
    flags.out && flags.out !== true ? flags.out : path.join(headDir, 'diff')
  );
  const names = [...new Set([...pngs(baseDir), ...pngs(headDir)])];
  if (names.length === 0) {
    throw new Error(`no screenshots in ${baseDir} or ${headDir}`);
  }
  fs.mkdirSync(out, { recursive: true });
  // The output folder is cleared below, so it must not be an input folder.
  // Device and inode identify a folder whatever its spelling, including on
  // case-insensitive volumes and through symlinks.
  const identity = (dir) => {
    const { dev, ino } = fs.statSync(dir);
    return `${dev}:${ino}`;
  };
  if ([baseDir, headDir].some((dir) => identity(dir) === identity(out))) {
    throw new Error(`--out must not be ${baseDir} or ${headDir}`);
  }
  for (const name of pngs(out)) fs.rmSync(path.join(out, name));
  const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'qa-screens-'));
  const rows = names.map((name) => {
    const base = path.join(baseDir, name);
    const head = path.join(headDir, name);
    if (!fs.existsSync(base)) return { name, missing: 'only in head' };
    if (!fs.existsSync(head)) return { name, missing: 'only in base' };
    return {
      name,
      ...diffImages(base, head, path.join(out, name), scratch, {
        includeHomeIndicator: Boolean(flags['include-home-indicator']),
      }),
    };
  });
  fs.rmSync(scratch, { recursive: true, force: true });
  const text = report(
    rows,
    `${path.basename(baseDir)} vs ${path.basename(headDir)}`
  );
  fs.writeFileSync(path.join(out, 'report.md'), text);
  process.stdout.write(text);
  const failed = rows.filter((row) => row.missing || row.changed !== 0);
  process.stdout.write(
    `\n${failed.length} of ${rows.length} differ. Diff images and report: ${out}\n`
  );
  return failed.length === 0;
}

/** Checks that each live variant matches the variant that launched with the same setting. */
function consistency(positional, flags) {
  const [dir] = positional;
  if (!dir) throw new Error('consistency needs <dir>');
  const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'qa-screens-'));
  fs.rmSync(path.join(dir, 'consistency'), { recursive: true, force: true });
  const rows = [];
  for (const [name, variant] of Object.entries(variants)) {
    if (!variant.matches) continue;
    for (const file of pngs(dir).filter((f) => f.endsWith(`--${name}.png`))) {
      const fixture = file.slice(0, -`--${name}.png`.length);
      const expected = path.join(dir, `${fixture}--${variant.matches}.png`);
      if (!fs.existsSync(expected)) {
        rows.push({
          name: `${fixture}: ${name} vs ${variant.matches}`,
          missing: `${path.basename(expected)} is missing`,
        });
        continue;
      }
      const diffFile = path.join(dir, 'consistency', file);
      fs.mkdirSync(path.dirname(diffFile), { recursive: true });
      rows.push({
        name: `${fixture}: ${name} vs ${variant.matches}`,
        ...diffImages(expected, path.join(dir, file), diffFile, scratch, {
          includeHomeIndicator: Boolean(flags['include-home-indicator']),
        }),
      });
    }
  }
  fs.rmSync(scratch, { recursive: true, force: true });
  if (rows.length === 0) {
    throw new Error(
      `no live variants in ${dir}; capture dark-live or xxl-live with their launch-time variants`
    );
  }
  process.stdout.write(
    report(rows, 'Settings changed while running vs set at launch')
  );
  return rows.every((row) => !row.missing && row.changed === 0);
}

const [command, ...rest] = process.argv.slice(2);
const { positional, flags } = parseArgs(rest);
try {
  let ok = true;
  if (command === 'capture') await capture(flags);
  else if (command === 'compare') ok = compare(positional, flags);
  else if (command === 'consistency') ok = consistency(positional, flags);
  else
    throw new Error(
      'usage: qa-screens.mjs capture|compare|consistency (see the header of this file)'
    );
  process.exitCode = ok ? 0 : 1;
} catch (error) {
  process.stderr.write(`${error.message}\n`);
  process.exitCode = 2;
}
