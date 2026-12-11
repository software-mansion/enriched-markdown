import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

export const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
export const WORKFLOW = join(ROOT, '.github/workflows/ci.yml');
export const GATE = 'changes';
export const NAME = '[\\w-]+';

const COMMENT = '(\\s+#.*)?\\s*$';

export const readJobs = (workflow) => {
  const errors = [];
  const jobs = new Map();
  let body = null;
  let inJobs = false;
  for (const line of readFileSync(workflow, 'utf8').split('\n')) {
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
  return { jobs, errors };
};

export const field = (lines, key) => {
  const at = lines.findIndex((line) => line.startsWith(`    ${key}:`));
  if (at === -1) return { inline: null, block: [] };
  const block = [];
  for (const line of lines.slice(at + 1)) {
    if (!/^ {6}\S/.test(line)) break;
    if (!line.trim().startsWith('#')) block.push(line.trim());
  }
  return { inline: lines[at].slice(key.length + 5).trim(), block };
};

export const readFilters = (gate) => {
  const errors = [];
  const filters = new Map();
  const header = new RegExp(`^\\s+filters: \\|${COMMENT}`);
  const at = gate.findIndex((line) => header.test(line));
  if (at === -1) {
    return { filters, errors: [`${GATE}: no "filters: |" block`] };
  }
  const indent = gate[at].search(/\S/) + 2;
  const key = new RegExp(`^ {${indent}}(${NAME}):(?: &(${NAME}))?${COMMENT}`);
  const item = new RegExp(
    `^ {${indent + 2}}- (?:'([^']+)'|\\*(${NAME}))${COMMENT}`
  );
  const anchors = new Map();
  let list = null;
  for (const line of gate.slice(at + 1)) {
    if (line.trim() === '' || line.trim().startsWith('#')) continue;
    if (line.search(/\S/) < indent) break;
    const [, name, anchor] = line.match(key) ?? [];
    const [, pattern, alias] = line.match(item) ?? [];
    if (name) {
      list = [];
      filters.set(name, list);
      if (anchor) anchors.set(anchor, list);
    } else if (list && pattern) {
      list.push(pattern);
    } else if (list && anchors.has(alias)) {
      list.push(...anchors.get(alias));
    } else {
      errors.push(`${GATE}: cannot read the filter line "${line.trim()}"`);
    }
  }
  return { filters, errors };
};
