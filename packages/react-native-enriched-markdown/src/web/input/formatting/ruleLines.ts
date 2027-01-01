import { HORIZONTAL_RULE_PLACEHOLDER, type BlockRange } from '../model/blocks';
import type { RangeBounds } from '../model/rangeBounds';

// How to put a rule line holding more than its placeholder back in shape:
// line breaks around each placeholder, so the text before it and after it
// gets a line of its own.
export interface RuleLineRepair {
  // Positions in the current text, ascending; a break goes before the
  // character there.
  breaks: number[];
  // The breaks that end a rule's line, after which the caret moves down with
  // the text.
  afterRule: ReadonlySet<number>;
  // The repaired lines, in the current text.
  lines: RangeBounds[];
}

// A rule block on a line that is anything but its placeholder, as typing,
// pasting or a line join beside a rule leaves it. Every placeholder on such a
// line that is not an image becomes a rule of its own; a line with none is
// listed with no breaks and loses its rule. `isImageAt` tells an image's
// placeholder from a rule's.
export function planRuleLineRepair(
  text: string,
  blocks: readonly BlockRange[],
  isImageAt: (position: number) => boolean
): RuleLineRepair | null {
  const breaks: number[] = [];
  const afterRule = new Set<number>();
  const lines: RangeBounds[] = [];
  for (const block of blocks) {
    if (block.type !== 'horizontal-rule') {
      continue;
    }
    const { start, end } = block;
    if (
      end - start === 1 &&
      text[start] === HORIZONTAL_RULE_PLACEHOLDER &&
      !isImageAt(start)
    ) {
      continue;
    }
    lines.push({ start, end });
    for (let position = start; position < end; position++) {
      if (
        text[position] !== HORIZONTAL_RULE_PLACEHOLDER ||
        isImageAt(position)
      ) {
        continue;
      }
      if (position > start && breaks[breaks.length - 1] !== position) {
        breaks.push(position);
      }
      if (position + 1 < end) {
        breaks.push(position + 1);
        afterRule.add(position + 1);
      }
    }
  }
  return lines.length === 0 ? null : { breaks, afterRule, lines };
}

// Where `position` lands once `repair`'s breaks are in. A caret at a break
// that ends a rule's line moves down with the text after it.
export function positionAfterRepair(
  repair: RuleLineRepair,
  position: number
): number {
  let shifted = position;
  for (const at of repair.breaks) {
    if (at < position || (at === position && repair.afterRule.has(at))) {
      shifted++;
    }
  }
  return shifted;
}

// `line` (in the text before the breaks) in the text after them.
export function lineAfterRepair(
  repair: RuleLineRepair,
  line: RangeBounds
): RangeBounds {
  const shift = (position: number) =>
    position + repair.breaks.filter((at) => at < position).length;
  return { start: shift(line.start), end: shift(line.end) };
}
