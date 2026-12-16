#!/usr/bin/env node
import {
  GATE,
  WORKFLOW,
  field,
  readFilters,
  readJobs,
} from './ci-workflow.mjs';

const AGGREGATOR = 'ci-success';
const gateOutput = (filter) =>
  `\${{ !contains(fromJSON('["pull_request", "push"]'), github.event_name) || steps.filter.outputs.${filter} == 'true' }}`;
const gated = (filter) =>
  `\${{ !cancelled() && (needs.${GATE}.result == 'failure' || needs.${GATE}.outputs.${filter} == 'true') }}`;
const gatedAndCached = (filter, cacheJob, job) =>
  gated(filter).replace(
    / \}\}$/,
    ` && needs.${cacheJob}.outputs.${job} != 'HIT' }}`
  );

const { jobs, errors } = readJobs(process.argv[2] ?? WORKFLOW);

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
  const lists = readFilters(gate);
  errors.push(...lists.errors);
  const filters = [...lists.filters.keys()].filter(
    (name) => !name.startsWith('shared-')
  );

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
