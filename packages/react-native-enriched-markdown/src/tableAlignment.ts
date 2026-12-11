import type { TableColumnAlignment } from './types/MarkdownTextInputInstance';

export const MAX_TABLE_SIZE = 64;
export const DEFAULT_TABLE_ROWS = 2;
export const DEFAULT_TABLE_COLUMNS = 2;

const ALIGNMENTS = new Set<string>(['left', 'center', 'right', 'none']);

export function toTableColumnAlignment(value: string): TableColumnAlignment {
  return (ALIGNMENTS.has(value) ? value : 'none') as TableColumnAlignment;
}

export function toTableSize(
  value: number | undefined,
  fallback: number
): number {
  if (value === undefined || !Number.isFinite(value)) return fallback;
  return Math.min(Math.max(Math.trunc(value), 1), MAX_TABLE_SIZE);
}
