#!/usr/bin/env node
import { execFileSync } from 'node:child_process';
import { existsSync, readFileSync } from 'node:fs';
import { join, posix } from 'node:path';
import {
  GATE,
  NAME,
  ROOT,
  WORKFLOW,
  field,
  readFilters,
  readJobs,
} from './ci-workflow.mjs';

const TOOLCHAIN = 'shared-toolchain';
const LISTED = 15;

const run = (command, args) => {
  try {
    return execFileSync(command, args, {
      cwd: ROOT,
      encoding: 'utf8',
      maxBuffer: 2 ** 28,
      stdio: ['ignore', 'pipe', 'pipe'],
    });
  } catch (error) {
    console.error(`✗ ${error.message.trim()}`);
    process.exit(1);
  }
};

const { jobs, errors } = readJobs(WORKFLOW);
const { filters, errors: filterErrors } = readFilters(jobs.get(GATE) ?? []);
errors.push(...filterErrors);

const expand = (pattern) => {
  const [, before, options, after] =
    pattern.match(/^(.*?)\{([^{}]*)\}(.*)$/) ?? [];
  return options === undefined
    ? [pattern]
    : options.split(',').flatMap((option) => expand(before + option + after));
};
const toRegExp = (glob) => {
  const parts = glob.split('/');
  const source = parts.map((part, at) => {
    const last = at === parts.length - 1;
    if (part === '**') {
      if (!last) return '(?:.*/)?';
      return at === 0 ? '.*' : '(?:/.*)?';
    }
    const segment = part.replace(/\./g, '\\.').replace(/\*/g, '[^/]*');
    return last || parts.slice(at + 1).join('/') === '**'
      ? segment
      : `${segment}/`;
  });
  return new RegExp(`^${source.join('')}$`);
};
const matcher = (owner, patterns) => {
  const tests = [];
  for (const pattern of patterns) {
    if (
      /^[\w./*{},-]+$/.test(pattern) &&
      !/\*\*[^/]|[^/]\*\*|\*\*\/\*\*/.test(pattern)
    ) {
      tests.push(...expand(pattern).map(toRegExp));
    } else {
      errors.push(`${owner}: cannot evaluate the pattern '${pattern}'`);
    }
  }
  return (file) => tests.some((test) => test.test(file));
};

const RUNS_TURBO = /\bturbo run\b/;
const readJson = (file) => JSON.parse(readFileSync(join(ROOT, file), 'utf8'));
const wordsOf = (text) => text.split(/[\s'"]+/);
const turboTasks = new Set(Object.keys(readJson('turbo.json').tasks));
const rootScripts = new Map(
  Object.entries(readJson('package.json').scripts ?? {})
    .filter(([, command]) => RUNS_TURBO.test(command))
    .map(([name, command]) => [
      name,
      wordsOf(command).filter((word) => turboTasks.has(word)),
    ])
);
const gate = new RegExp(`needs\\.${GATE}\\.outputs\\.(${NAME}) == 'true'`);
const tasksOf = new Map();
for (const [job, lines] of jobs) {
  const [, filter] = field(lines, 'if').inline?.match(gate) ?? [];
  if (filter === undefined) continue;
  const text = lines.filter((line) => !line.trim().startsWith('#')).join('\n');
  const words = wordsOf(text);
  const tasks = words.flatMap(
    (word) => rootScripts.get(word) ?? (turboTasks.has(word) ? [word] : [])
  );
  const runsTurbo =
    RUNS_TURBO.test(text) || words.some((word) => rootScripts.has(word));
  if (runsTurbo && tasks.length === 0) {
    errors.push(`${job}: runs turbo, but names no task from turbo.json`);
  }
  for (const task of tasks) {
    if (!tasksOf.has(filter)) tasksOf.set(filter, new Set());
    tasksOf.get(filter).add(task);
  }
}
if (tasksOf.size === 0) errors.push('no job names a task from turbo.json');

if (!filters.has(TOOLCHAIN)) {
  errors.push(`${GATE}: no "${TOOLCHAIN}" list`);
}
for (const filter of tasksOf.keys()) {
  if (!filters.has(filter)) errors.push(`${GATE}: no "${filter}" list`);
}

const problems = [];
if (errors.length === 0) {
  const git = (...args) =>
    run('git', ['ls-files', '-z', ...args])
      .split('\0')
      .filter(Boolean);
  const files = git('--cached', '--others', '--exclude-standard').filter(
    (file) => existsSync(join(ROOT, file))
  );
  const links = new Set(
    git('--stage')
      .filter((entry) => entry.startsWith('120000 '))
      .map((entry) => entry.slice(entry.indexOf('\t') + 1))
  );
  const toolchain = matcher(TOOLCHAIN, filters.get(TOOLCHAIN));
  const unhashedByDesign = (file) =>
    file.startsWith('.github/') || toolchain(file) || links.has(file);

  const wanted = [...new Set([...tasksOf.values()].flatMap((set) => [...set]))];
  const plan = JSON.parse(
    run('yarn', ['turbo', 'run', ...wanted, '--dry=json'])
  );
  const globalInputs = Object.keys(plan.globalCacheInputs.files);
  const dry = plan.tasks.filter((task) => task.command !== '<NONEXISTENT>');
  const byId = new Map(dry.map((task) => [task.taskId, task]));
  const inputsOf = (name) => {
    const hashed = new Set(globalInputs);
    const excluded = [];
    const seen = new Set();
    const rooted = (task, path) =>
      posix.normalize(posix.join(task.directory, path));
    const visit = (task) => {
      if (task === undefined || seen.has(task.taskId)) return;
      seen.add(task.taskId);
      for (const file of Object.keys(task.inputs)) {
        hashed.add(rooted(task, file));
      }
      for (const input of task.resolvedTaskDefinition.inputs ?? []) {
        if (input.startsWith('!')) excluded.push(rooted(task, input.slice(1)));
      }
      for (const id of task.dependencies) visit(byId.get(id));
    };
    for (const task of dry) if (task.task === name) visit(task);
    return { hashed, excluded, found: seen.size > 0 };
  };

  for (const [filter, tasks] of tasksOf) {
    const listed = matcher(filter, filters.get(filter));
    const hashed = new Set();
    const excluded = [];
    for (const task of tasks) {
      const inputs = inputsOf(task);
      if (!inputs.found) {
        errors.push(`${filter}: turbo runs no "${task}" task`);
      }
      for (const file of inputs.hashed) hashed.add(file);
      excluded.push(...inputs.excluded);
      problems.push({
        title: `${filter}: ${task} hashes files that the path list does not match, so a change to them does not start the job`,
        files: [...inputs.hashed].filter((file) => !listed(file)).sort(),
      });
    }
    const excludedOnPurpose = matcher(`${filter}: turbo.json`, excluded);
    problems.push({
      title: `${filter}: the path list matches files that none of ${[...tasks].join(', ')} hashes or excludes, so the job starts and turbo replays the cached result`,
      files: files.filter(
        (file) =>
          listed(file) &&
          !hashed.has(file) &&
          !unhashedByDesign(file) &&
          !excludedOnPurpose(file)
      ),
    });
  }
}

for (const error of errors) console.error(`✗ ${error}`);
for (const { title, files } of problems) {
  if (files.length === 0) continue;
  console.error(`✗ ${title}:`);
  for (const file of files.slice(0, LISTED)) console.error(`    ${file}`);
  if (files.length > LISTED) {
    console.error(`    and ${files.length - LISTED} more`);
  }
}
if (errors.length > 0 || problems.some(({ files }) => files.length > 0)) {
  process.exit(1);
}
for (const [filter, tasks] of tasksOf) {
  console.log(`✓ ${filter}: ${[...tasks].join(', ')}`);
}
