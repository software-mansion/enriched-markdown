#!/usr/bin/env node
// Runs the package's opt-in PerformanceBenchmarks on this checkout and, with
// --base <ref>, on that ref in a temporary worktree, then prints both with the
// head/base ratio. A test the base can't run (it uses API the base lacks) is
// compared with its `<name>Reference` partner from the same run instead, and
// the table marks those rows "ref". Absolute numbers depend on the machine; the ratio between
// two runs on the same machine, back to back, is what to read. Each number is
// the median of XCTest's iterations, so one stalled iteration on a busy
// machine does not move it.
//
//   node scripts/benchmark.mjs                       # this checkout only
//   node scripts/benchmark.mjs --base main           # this checkout vs main
//   node scripts/benchmark.mjs --base HEAD~1 --fail-above 2   # exit 1 when 2x slower
//
// Options:
//   --base <ref>         git ref to compare against (built in a worktree under the temp dir)
//   --udid <simulator>   simulator UDID (default: $IOS_SIMULATOR_UDID, else "booted")
//   --only <test>        one PerformanceBenchmarks test method, e.g. testRenderLongList,
//                        plus its <test>Reference partner when it has one; with --base,
//                        a test the base can't build skips the base run
//   --fail-above <ratio> exit 1 when any head/base (or head/reference) ratio exceeds it
//                        (default: report only)
//   --markdown <file>    also append the report to <file> as Markdown (e.g. $GITHUB_STEP_SUMMARY)

import { execFileSync, spawnSync } from 'node:child_process';
import {
  appendFileSync,
  copyFileSync,
  existsSync,
  mkdirSync,
  readFileSync,
  rmSync,
  symlinkSync,
  writeFileSync,
} from 'node:fs';
import { homedir, tmpdir } from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const packageDir = path.resolve(
  path.dirname(fileURLToPath(import.meta.url)),
  '..'
);
const repoDir = path.resolve(packageDir, '..', '..');
const packageRelative = path.relative(repoDir, packageDir);
const benchmarkFile = 'Tests/EnrichedMarkdownTests/PerformanceBenchmarks.swift';
const workDir = path.join(tmpdir(), 'enriched-markdown-ios-benchmark');
// Build products live outside the temp dir, which macOS prunes piecemeal.
const cacheDir = path.join(
  homedir(),
  'Library',
  'Caches',
  'enriched-markdown-ios-benchmark'
);

// A test the base can't run (it needs API the base lacks) is compared with
// its `<name>Reference` partner from the same run instead: a test of that
// name, or a `Reference <metric>` measurement the test reports itself.
const referenceSuffix = 'Reference';
const referenceMetricPrefix = 'Reference ';

// Ratios inside this band are machine noise, not a change.
const noiseBand = { faster: 0.8, slower: 1.25 };

if (
  process.argv[1] &&
  path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)
) {
  main(parseArgs(process.argv.slice(2)));
}

function main(options) {
  const udid = options.udid ?? process.env.IOS_SIMULATOR_UDID ?? 'booted';
  mkdirSync(workDir, { recursive: true });
  mkdirSync(cacheDir, { recursive: true });

  // Named before the long measurements, so a broken checkout fails fast.
  const headName = describeHead();
  const head = runBenchmarks(packageDir, 'head', options, udid);
  const base = options.base
    ? runBenchmarksAt(options.base, options, udid)
    : null;
  const { text, markdown, worst } = report(head, base, {
    ...options,
    headName,
  });
  console.log(`\n${text}`);
  if (options.markdown) {
    appendFileSync(options.markdown, `${markdown}\n\n`);
  }
  if (options.only && options.failAbove && !worst) {
    console.warn(
      `\n${options.only} has neither a base row nor a ${referenceSuffix} partner: nothing to gate`
    );
  }
  if (worst?.verdict === 'fail') {
    console.error(
      `\nhighest ratio ${formatRatio(worst.ratio)}, against ${worst.against}, exceeds ${options.failAbove}×`
    );
    process.exit(1);
  }
}

function runBenchmarksAt(ref, options, udid) {
  const commit = git(['rev-parse', '--verify', `${ref}^{commit}`]).trim();
  // A test that needs API the base lacks lives outside
  // PerformanceBenchmarks.swift, so the base can't run it; the head compares
  // it with its reference instead, and the base needs no build at all.
  let tests = selectedTests(options);
  if (tests) {
    tests = tests.filter((test) => baseDefinesTest(commit, test));
    if (tests.length === 0) {
      console.log(
        `\n▷ base ${commit.slice(0, 12)}: skipped, it can't build ${options.only}`
      );
      return new Map();
    }
  }
  const worktree = path.join(workDir, `worktree-${commit.slice(0, 12)}`);
  // An interrupted run leaves the worktree registered; prune it, or the
  // directory removal alone makes the next add fail.
  rmSync(worktree, { recursive: true, force: true });
  git(['worktree', 'prune']);
  git(['worktree', 'add', '--detach', worktree, commit]);
  try {
    // The grammars copy out of the RN workspace's node_modules.
    const rnModules = path.join(
      'packages',
      'react-native-enriched-markdown',
      'node_modules'
    );
    if (existsSync(path.join(repoDir, rnModules))) {
      symlinkSync(
        path.join(repoDir, rnModules),
        path.join(worktree, rnModules)
      );
    }
    for (const script of ['vendor-ratex.mjs', 'vendor-grammars.mjs']) {
      const vendorScript = path.join(worktree, 'vendor', script);
      if (existsSync(vendorScript)) {
        execFileSync(process.execPath, [vendorScript], {
          cwd: worktree,
          stdio: 'inherit',
        });
      }
    }
    copyFileSync(
      path.join(packageDir, benchmarkFile),
      path.join(worktree, packageRelative, benchmarkFile)
    );
    return runBenchmarks(
      path.join(worktree, packageRelative),
      `base-${commit.slice(0, 12)}`,
      options,
      udid,
      tests
    );
  } finally {
    git(['worktree', 'remove', '--force', worktree]);
  }
}

// The test methods to run: all, or `--only <test>` with its reference
// partner, if it has one, so its ratio is never silently missing
// (xcodebuild skips a filter that matches nothing).
function selectedTests(options) {
  if (!options.only) return null;
  return options.only.endsWith(referenceSuffix)
    ? [options.only]
    : [options.only, `${options.only}${referenceSuffix}`];
}

function runBenchmarks(
  dir,
  label,
  options,
  udid,
  tests = selectedTests(options)
) {
  const isBase = label.startsWith('base');
  const suites = tests
    ? tests.map((test) => `EnrichedMarkdownTests/PerformanceBenchmarks/${test}`)
    : ['EnrichedMarkdownTests/PerformanceBenchmarks'];
  const derivedData = path.join(
    cacheDir,
    `derived-${isBase ? 'base' : 'head'}`
  );
  const logFile = path.join(workDir, `${label}.log`);
  console.log(`\n▶ ${label}: ${dir}`);
  console.log(`  log: ${logFile}`);

  // A stale derived-data folder can break the build; one clean retry covers it.
  for (let attempt = 0; attempt < 2; attempt += 1) {
    const result = spawnSync(
      'xcodebuild',
      [
        'test',
        '-scheme',
        'EnrichedMarkdown-Package',
        '-destination',
        `platform=iOS Simulator,id=${udid}`,
        ...suites.map((suite) => `-only-testing:${suite}`),
        '-derivedDataPath',
        derivedData,
      ],
      {
        cwd: dir,
        env: { ...process.env, TEST_RUNNER_ENRICHED_MARKDOWN_BENCHMARKS: '1' },
        encoding: 'utf8',
        maxBuffer: 256 * 1024 * 1024,
      }
    );
    const output = `${result.stdout ?? ''}\n${result.stderr ?? ''}`;
    writeFileSync(logFile, output);

    const measurements = parseMeasurements(output);
    // The test --only names must measure itself: its reference partner's
    // measurement alone would leave nothing to compare.
    const missing = missingTests(
      measurements,
      (tests ?? []).filter((test) => test === options.only)
    );
    if (result.status === 0 && measurements.size > 0 && missing.length === 0) {
      console.log(`  ${measurements.size} measurements`);
      return measurements;
    }
    if (missing.length > 0) {
      console.error(`  no measurement for ${missing.join(', ')}`);
    }
    const tail = output
      .split('\n')
      .filter((line) => /error:|failed|\*\* TEST/.test(line))
      .slice(-15);
    console.error(
      `  xcodebuild exited with ${result.status} and reported ${measurements.size} measurements`
    );
    console.error(tail.map((line) => `  ${line}`).join('\n'));
    if (attempt === 0) {
      console.error(`  retrying with a clean ${derivedData}`);
      rmSync(derivedData, { recursive: true, force: true });
    }
  }
  process.exit(2);
}

// The tests in `required` that `measurements` has no row for.
export function missingTests(measurements, required) {
  const measured = new Set(
    [...measurements.values()].map((measurement) => measurement.test)
  );
  return required.filter((test) => !measured.has(test));
}

// Whether the base run can build `test`: the base gets the head's
// PerformanceBenchmarks.swift, so a test there counts, as does one declared
// anywhere in the base commit's test target.
function baseDefinesTest(commit, test) {
  const declaration = new RegExp(`\\bfunc\\s+${test}\\s*\\(`);
  if (
    declaration.test(readFileSync(path.join(packageDir, benchmarkFile), 'utf8'))
  ) {
    return true;
  }
  const found = spawnSync(
    'git',
    [
      'grep',
      '--quiet',
      '-E',
      `func[[:space:]]+${test}[[:space:]]*\\(`,
      commit,
      '--',
      path.join(packageRelative, 'Tests', 'EnrichedMarkdownTests'),
    ],
    { cwd: repoDir }
  );
  return found.status === 0;
}

// "Test Case '-[...PerformanceBenchmarks testX]' measured [Clock Monotonic Time, s]
//  average: 0.024, relative standard deviation: 9.184%, values: [0.021, 0.022, ...], ..."
export function parseMeasurements(output) {
  const pattern =
    /PerformanceBenchmarks (\w+)\]' measured \[([^,\]]+), ([^\]]+)\] average: ([\d.]+), relative standard deviation: ([\d.]+)%(?:, values: \[([^\]]*)\])?/g;
  const measurements = new Map();
  for (const match of output.matchAll(pattern)) {
    const [, name, metric, , average, deviation, values] = match;
    // A test that times its reference itself, interleaved with its own work
    // so neither side always runs first, reports it as `Reference <metric>`:
    // that is the test's `<test>Reference` row.
    const isReference = metric.startsWith(referenceMetricPrefix);
    const test = isReference ? `${name}${referenceSuffix}` : name;
    const kind = metricKind(
      isReference ? metric.slice(referenceMetricPrefix.length) : metric
    );
    if (!kind) {
      console.warn(`  ${test}: ignoring the ${metric} measurement`);
      continue;
    }
    const samples = (values ?? '')
      .split(',')
      .map((value) => Number(value))
      .filter((value) => Number.isFinite(value));
    measurements.set(`${test}|${kind}`, {
      test,
      kind,
      value: samples.length > 0 ? median(samples) : Number(average),
      deviation: Number(deviation),
    });
  }
  return measurements;
}

function metricKind(metric) {
  if (metric === 'Time' || metric === 'Clock Monotonic Time') return 'time';
  if (metric === 'Heap Growth') return 'heap';
  if (metric === 'Footprint Growth') return 'footprint';
  return null;
}

function median(samples) {
  const sorted = [...samples].sort((left, right) => left - right);
  const middle = sorted.length >> 1;
  return sorted.length % 2 === 1
    ? sorted[middle]
    : (sorted[middle - 1] + sorted[middle]) / 2;
}

// The plain-text and Markdown reports; `worst` is the row with the highest
// ratio, when there is a base to compare against.
export function report(head, base, options) {
  const rows = [];
  let worst = null;
  for (const [key, measurement] of head) {
    const reference = base?.get(key)
      ? null
      : head.get(`${measurement.test}${referenceSuffix}|${measurement.kind}`);
    const other = base?.get(key) ?? reference;
    const ratio = other ? measurement.value / other.value : null;
    const verdict = ratio ? verdictFor(ratio, options) : null;
    const name = `${measurement.test} (${measurement.kind})`;
    const against = reference ? 'its reference' : 'the base';
    if (ratio && (!worst || ratio > worst.ratio)) {
      worst = { name, ratio, verdict, against };
    }
    rows.push({
      name,
      base: other ? `${reference ? 'ref ' : ''}${format(other)}` : '',
      head: format(measurement),
      ratio,
      verdict,
      reference: Boolean(reference),
    });
  }

  const hasReference = rows.some((row) => row.reference);
  const compared = base || rows.some((row) => row.ratio);
  const header = compared
    ? [
        'benchmark',
        base ? (hasReference ? 'base or ref' : 'base') : 'reference',
        'head',
        hasReference ? (base ? 'head/base or /ref' : 'head/ref') : 'head/base',
      ]
    : ['benchmark', 'head'];
  const cells = (row, ratioCell) =>
    compared
      ? [row.name, row.base, row.head, ratioCell(row)]
      : [row.name, row.head];

  const text = [
    compared
      ? paint(summarize(worst, options, hasReference), worst?.verdict)
      : null,
    table([
      header,
      ...rows.map((row) =>
        cells(row, (each) =>
          each.ratio ? paint(formatRatio(each.ratio), each.verdict) : ''
        )
      ),
    ]),
  ]
    .filter(Boolean)
    .join('\n\n');

  const baseName = /^[0-9a-f]{12,}$/.test(options.base ?? '')
    ? options.base.slice(0, 12)
    : options.base;
  const legend = [
    `${marker('faster')} under ${noiseBand.faster}×`,
    `${marker('same')} within noise`,
    `${marker('slower')} over ${noiseBand.slower}×`,
    options.failAbove
      ? `${marker('fail')} over the ${options.failAbove}× failure threshold`
      : null,
  ]
    .filter(Boolean)
    .join(' · ');
  const headName = options.headName ? `head ${options.headName}` : 'head';
  const markdown = [
    base
      ? `### iOS benchmarks: ${headName} vs base ${baseName}`
      : `### iOS benchmarks: ${headName}`,
    compared
      ? `${marker(worst?.verdict)} ${summarize(worst, options, hasReference)}`
      : null,
    [
      header,
      header.map(() => '---'),
      ...rows.map((row) => cells(row, markRatio)),
    ]
      .map((row) => `| ${row.join(' | ')} |`)
      .join('\n'),
    compared ? legend : null,
  ]
    .filter(Boolean)
    .join('\n\n');

  return { text, markdown, worst };
}

function verdictFor(ratio, options) {
  if (options.failAbove && ratio > options.failAbove) return 'fail';
  if (ratio >= noiseBand.slower) return 'slower';
  if (ratio <= noiseBand.faster) return 'faster';
  return 'same';
}

function summarize(worst, options, hasReference) {
  if (!worst) return 'No measurements to compare.';
  const ratio = formatRatio(worst.ratio);
  switch (worst.verdict) {
    case 'fail':
      return `${worst.name} is ${ratio} ${worst.against}, over the ${options.failAbove}× failure threshold.`;
    case 'slower':
      return `${worst.name} is ${ratio} ${worst.against}.`;
    default:
      return `No benchmark over ${hasReference ? 'its base or reference' : 'the base'} beyond noise (highest ratio ${ratio}).`;
  }
}

function marker(verdict) {
  return { fail: '🔴', slower: '🟠', faster: '🟢', same: '⚪' }[verdict] ?? '';
}

function markRatio(row) {
  return row.ratio ? `${marker(row.verdict)} ${formatRatio(row.ratio)}` : '';
}

function formatRatio(ratio) {
  return `${ratio.toFixed(2)}×`;
}

// ANSI color on a TTY (NO_COLOR respected), plain text elsewhere.
function paint(text, verdict) {
  const code = { fail: 31, slower: 33, faster: 32 }[verdict];
  if (!code || !process.stdout.isTTY || process.env.NO_COLOR) return text;
  return `\u001b[${code}m${text}\u001b[0m`;
}

function format({ kind, value, deviation }) {
  const formatted =
    kind === 'time'
      ? `${(value * 1000).toFixed(1)} ms`
      : `${(value / 1000).toFixed(1)} MB`;
  return `${formatted} ±${deviation.toFixed(0)}%`;
}

function table(rows) {
  const width = (cell) => cell.replace(/\u001b\[\d+m/g, '').length;
  const widths = rows[0].map((_, column) =>
    Math.max(...rows.map((row) => width(row[column])))
  );
  return rows
    .map((row) =>
      row
        .map((cell, column) => cell + ' '.repeat(widths[column] - width(cell)))
        .join('  ')
        .trimEnd()
    )
    .join('\n');
}

function parseArgs(argv) {
  const parsed = {};
  for (let index = 0; index < argv.length; index += 1) {
    const flag = argv[index];
    const value = argv[index + 1];
    switch (flag) {
      case '--base':
        parsed.base = value;
        index += 1;
        break;
      case '--udid':
        parsed.udid = value;
        index += 1;
        break;
      case '--only':
        parsed.only = value;
        index += 1;
        break;
      case '--fail-above':
        parsed.failAbove = Number(value);
        if (!Number.isFinite(parsed.failAbove) || parsed.failAbove <= 0) {
          console.error(
            `--fail-above needs a positive number, got ${value ?? 'nothing'}`
          );
          process.exit(2);
        }
        index += 1;
        break;
      case '--markdown':
        parsed.markdown = value;
        index += 1;
        break;
      default:
        console.error(`unknown option ${flag}`);
        process.exit(2);
    }
  }
  return parsed;
}

function git(args) {
  return execFileSync('git', args, { cwd: repoDir, encoding: 'utf8' });
}

// The commit the head measurements describe, with "-dirty" when the working
// tree has uncommitted changes, so a report says what it measured.
function describeHead() {
  return git([
    'describe',
    '--always',
    '--dirty',
    '--abbrev=12',
    '--exclude=*',
  ]).trim();
}
