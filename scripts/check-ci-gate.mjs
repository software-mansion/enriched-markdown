#!/usr/bin/env node
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const WORKFLOW =
  process.argv[2] ??
  join(dirname(fileURLToPath(import.meta.url)), '../.github/workflows/ci.yml');
const GATE = 'changes';
const AGGREGATOR = 'ci-success';
const NAME = '[\\w-]+';

const gateOutput = (filter) =>
  `\${{ !contains(fromJSON('["pull_request", "push"]'), github.event_name) || steps.filter.outputs.${filter} == 'true' }}`;
const gated = (filter) =>
  `\${{ !cancelled() && (needs.${GATE}.result == 'failure' || needs.${GATE}.outputs.${filter} == 'true') }}`;
const gatedAndCached = (filter, cacheJob, job) =>
  gated(filter).replace(
    / \}\}$/,
    ` && needs.${cacheJob}.outputs.${job} != 'HIT' }}`
  );

const COMMENT = '(\\s+#.*)?\\s*$';

const errors = [];
const jobs = new Map();
let body = null;
let inJobs = false;
for (const line of readFileSync(WORKFLOW, 'utf8').split('\n')) {
  if (/^\S/.test(line) && !line.startsWith('#')) {
    inJobs = new RegExp(`^jobs:${COMMENT}`).test(line);
    continue;
  }
  if (!inJobs) continue;
  if (/^ {2}[^\s#]/.test(line)) {
    const header = line.match(new RegExp(`^ {2}(${NAME}):${COMMENT}`));
    if (header) {
      body = [];
      jobs.set(header[1], body);
    } else {
      body = null;
      errors.push(`cannot read the job header "${line.trim()}"`);
    }
  } else if (body) {
    body.push(line);
  }
}

const field = (lines, key) => {
  const at = lines.findIndex((line) => line.startsWith(`    ${key}:`));
  if (at === -1) return { inline: null, block: [] };
  const block = [];
  for (const line of lines.slice(at + 1)) {
    if (!/^ {6}\S/.test(line)) break;
    if (!line.trim().startsWith('#')) block.push(line.trim());
  }
  return { inline: lines[at].slice(key.length + 5).trim(), block };
};
const needsOf = (lines) => {
  const { inline, block } = field(lines, 'needs');
  if (inline === null) return [];
  if (inline === '') return block.map((line) => line.replace(/^-\s*/, ''));
  return inline
    .replace(/^\[|\]$/g, '')
    .split(',')
    .map((name) => name.trim());
};
const outputsOf = (lines) =>
  new Map(
    field(lines, 'outputs').block.map((line) => {
      const colon = line.indexOf(':');
      return [line.slice(0, colon), line.slice(colon + 1).trim()];
    })
  );

const missing = [GATE, AGGREGATOR].filter((name) => !jobs.has(name));
for (const name of missing) errors.push(`job "${name}" is missing`);
if (missing.length === 0) {
  const gate = jobs.get(GATE);
  const filtersAt = gate.findIndex((line) => /^\s+filters: \|\s*$/.test(line));
  const filters = [];
  if (filtersAt === -1) {
    errors.push(`${GATE}: no "filters: |" block`);
  } else {
    const indent = gate[filtersAt].search(/\S/) + 2;
    for (const line of gate.slice(filtersAt + 1)) {
      if (line.trim() !== '' && line.search(/\S/) < indent) break;
      const key = line.match(new RegExp(`^ {${indent}}(${NAME}):`));
      if (key && !key[1].startsWith('shared-')) filters.push(key[1]);
    }
  }

  const outputs = outputsOf(gate);
  for (const filter of filters) {
    if (!outputs.has(filter)) {
      errors.push(`${GATE}: filter "${filter}" has no output`);
    }
  }
  for (const [name, expression] of outputs) {
    if (!filters.includes(name)) {
      errors.push(`${GATE}: output "${name}" has no filter`);
    } else if (expression !== gateOutput(name)) {
      errors.push(`${GATE}: output "${name}" must be ${gateOutput(name)}`);
    }
  }

  const used = new Set();
  for (const [name, lines] of jobs) {
    if (name === GATE || name === AGGREGATOR) continue;
    const needs = needsOf(lines);
    if (!needs.includes(GATE)) {
      errors.push(`${name}: "needs" must include ${GATE}`);
    }
    const condition = field(lines, 'if').inline;
    const cacheJobs = needs.filter(
      (job) => job !== GATE && outputsOf(jobs.get(job) ?? []).has(name)
    );
    const filter = [...outputs.keys()].find(
      (output) =>
        condition === gated(output) ||
        cacheJobs.some(
          (cacheJob) => condition === gatedAndCached(output, cacheJob, name)
        )
    );
    if (filter === undefined) {
      errors.push(
        `${name}: "if" must be ${gated('<filter>')}, with <filter> an output of ${GATE}, optionally extended with && needs.<job>.outputs.${name} != 'HIT' for a job it needs`
      );
    } else {
      used.add(filter);
    }
  }
  for (const name of outputs.keys()) {
    if (!used.has(name)) errors.push(`${GATE}: output "${name}" gates no job`);
  }

  const aggregator = jobs.get(AGGREGATOR);
  const aggregated = needsOf(aggregator);
  for (const name of jobs.keys()) {
    if (name !== AGGREGATOR && !aggregated.includes(name)) {
      errors.push(`${AGGREGATOR}: "needs" must include ${name}`);
    }
  }
  if (field(aggregator, 'if').inline !== 'always()') {
    errors.push(`${AGGREGATOR}: "if" must be always()`);
  }
}

if (errors.length > 0) {
  for (const error of errors) console.error(`✗ ${error}`);
  process.exit(1);
}
console.log(`✓ ${jobs.size} jobs are wired to the ${GATE} gate`);
