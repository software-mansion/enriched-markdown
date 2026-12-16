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

const TURBO_RUN = /\bturbo run\b([^\n|;&)]*)/g;
const readJson = (file) => JSON.parse(readFileSync(join(ROOT, file), 'utf8'));
const wordsOf = (text) => text.split(/[\s'"]+/).filter(Boolean);
const unwrapped = (text) => text.replace(/\\\n/g, ' ');
const turboTasks = new Set(Object.keys(readJson('turbo.json').tasks));
const callsIn = (text) =>
  [...unwrapped(text).matchAll(TURBO_RUN)].map(([, args]) => {
    const words = wordsOf(args);
    const packages = words.flatMap((word, at) => {
      if (word === '--filter' || word === '--filter=' || word === '-F') {
        return [words[at + 1] ?? ''];
      }
      return word.startsWith('--filter=') ? [word.slice(9)] : [];
    });
    return { tasks: words.filter((word) => turboTasks.has(word)), packages };
  });
const rootScripts = new Map(
  Object.entries(readJson('package.json').scripts ?? {})
    .map(([name, command]) => [name, callsIn(command)])
    .filter(([, calls]) => calls.length > 0)
);
const gate = new RegExp(`needs\\.${GATE}\\.outputs\\.(${NAME}) == 'true'`);
const callsOf = new Map();
for (const [job, lines] of jobs) {
  const [, filter] = field(lines, 'if').inline?.match(gate) ?? [];
  if (filter === undefined) continue;
  const text = lines.filter((line) => !line.trim().startsWith('#')).join('\n');
  const outside = wordsOf(unwrapped(text).replace(TURBO_RUN, ' '));
  const calls = [
    ...callsIn(text),
    ...outside.flatMap((word) => rootScripts.get(word) ?? []),
    ...outside
      .filter((word) => turboTasks.has(word) && !rootScripts.has(word))
      .map((task) => ({ tasks: [task], packages: [] })),
  ];
  if (calls.length > 0 && calls.every(({ tasks }) => tasks.length === 0)) {
    errors.push(`${job}: runs turbo, but names no task from turbo.json`);
  }
  for (const { tasks, packages } of calls) {
    for (const task of tasks) {
      if (!callsOf.has(filter)) callsOf.set(filter, new Map());
      const key = [task, ...[...packages].sort()].join(' ');
      if (!callsOf.get(filter).has(key)) {
        callsOf.get(filter).set(key, { job, task, packages });
      }
    }
  }
}
if (callsOf.size === 0) errors.push('no job names a task from turbo.json');
const tasksOf = (filter) => [
  ...new Set([...callsOf.get(filter).values()].map(({ task }) => task)),
];

if (!filters.has(TOOLCHAIN)) {
  errors.push(`${GATE}: no "${TOOLCHAIN}" list`);
}
for (const filter of callsOf.keys()) {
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

  const wanted = [...new Set([...callsOf.keys()].flatMap(tasksOf))];
  const plan = JSON.parse(
    run('yarn', ['turbo', 'run', ...wanted, '--dry=json'])
  );
  const globalInputs = Object.keys(plan.globalCacheInputs.files);
  const dry = plan.tasks.filter((task) => task.command !== '<NONEXISTENT>');
  const byId = new Map(dry.map((task) => [task.taskId, task]));
  const inputsOf = (tasks) => {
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
    for (const task of tasks) visit(task);
    return { hashed, excluded };
  };

  for (const [filter, calls] of callsOf) {
    const listed = matcher(filter, filters.get(filter));
    const hashed = new Set();
    const excluded = [];
    const unlisted = new Map();
    for (const { job, task, packages } of calls.values()) {
      const unknown = packages.filter((name) => !plan.packages.includes(name));
      for (const name of unknown) {
        errors.push(
          `${job}: cannot read the filter "${name}", only the names of workspace packages are supported`
        );
      }
      if (unknown.length > 0) continue;
      const selected = dry.filter(
        (entry) =>
          entry.task === task &&
          (packages.length === 0 || packages.includes(entry.package))
      );
      if (selected.length === 0) {
        const where = packages.length > 0 ? ` in ${packages.join(', ')}` : '';
        errors.push(`${job}: turbo runs no "${task}" task${where}`);
      }
      const inputs = inputsOf(selected);
      if (!unlisted.has(task)) unlisted.set(task, new Set());
      for (const file of inputs.hashed) {
        hashed.add(file);
        if (!listed(file)) unlisted.get(task).add(file);
      }
      excluded.push(...inputs.excluded);
    }
    for (const [task, missing] of unlisted) {
      problems.push({
        title: `${filter}: ${task} hashes files that the path list does not match, so a change to them does not start the job`,
        files: [...missing].sort(),
      });
    }
    const excludedOnPurpose = matcher(`${filter}: turbo.json`, excluded);
    problems.push({
      title: `${filter}: the path list matches files that none of ${tasksOf(filter).join(', ')} hashes or excludes, so the job starts and turbo replays the cached result`,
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

for (const error of new Set(errors)) console.error(`✗ ${error}`);
if (errors.length > 0) process.exit(1);
for (const { title, files } of problems) {
  if (files.length === 0) continue;
  console.error(`✗ ${title}:`);
  for (const file of files.slice(0, LISTED)) console.error(`    ${file}`);
  if (files.length > LISTED) {
    console.error(`    and ${files.length - LISTED} more`);
  }
}
if (problems.some(({ files }) => files.length > 0)) process.exit(1);
for (const filter of callsOf.keys()) {
  console.log(`✓ ${filter}: ${tasksOf(filter).join(', ')}`);
}
