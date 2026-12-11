/* eslint-disable no-bitwise -- heap addresses and int32 offsets */
import { getLoadedModule } from '../../parseMarkdown';
import type { Md4cModule } from '../../wasm/md4c';
import {
  BLOCK_TYPES,
  blockWord,
  createBlockRange,
  type BlockRange,
} from '../model/blocks';
import {
  createFormattingRange,
  INPUT_STYLE_TYPES,
  type FormattingRange,
} from '../model/inlineStyles';
import type { ParseResult } from './InputParser';

// The input's markdown import and export live in C++ (cpp/input) and reach the
// web through the md4c WASM module. Data crosses as plain heap memory: text,
// URLs, image alt texts and block words (a code block's language, a table
// row's alignments) as UTF-16 code units, ranges as
// int32 records, no JSON. The record layouts are documented where the module
// is written, cpp/wasm/md4c_wasm.cpp.

const FORMATTING_INTS = 7;
const BLOCK_INTS = 8;
// Code units per String.fromCharCode call: spreading a whole document into the
// arguments would overflow the stack.
const DECODE_CHUNK = 8192;

function loadedModule(): Md4cModule {
  const module = getLoadedModule();
  if (module === null) {
    throw new Error('The markdown core is not loaded');
  }
  return module;
}

function decode(module: Md4cModule, pointer: number, length: number): string {
  const units = module.HEAPU16;
  const start = pointer >> 1;
  let text = '';
  for (let offset = 0; offset < length; offset += DECODE_CHUNK) {
    const chunk = units.subarray(
      start + offset,
      start + Math.min(length, offset + DECODE_CHUNK)
    );
    text += String.fromCharCode.apply(null, chunk as unknown as number[]);
  }
  return text;
}

function allocate(module: Md4cModule, bytes: number): number {
  // malloc(0) may return null, which the C++ side reads as an empty buffer.
  const pointer = module._malloc(Math.max(bytes, 8));
  if (pointer === 0) {
    throw new Error('The markdown core is out of memory');
  }
  return pointer;
}

// Re-reads the heap view after the allocation, which may have grown it.
function writeUnits(module: Md4cModule, text: string): number {
  const pointer = allocate(module, text.length * 2);
  const units = module.HEAPU16;
  const start = pointer >> 1;
  for (let index = 0; index < text.length; index++) {
    units[start + index] = text.charCodeAt(index);
  }
  return pointer;
}

export function isInputCoreLoaded(): boolean {
  return getLoadedModule() !== null;
}

/** Markdown to plain text and ranges. Throws if the module is not loaded. */
export function parseWithCore(markdown: string): ParseResult {
  const module = loadedModule();
  const input = writeUnits(module, markdown);
  try {
    const header = module._parseInput(input, markdown.length, 1) >> 2;
    const ints = module.HEAP32;
    const plainText = decode(module, ints[header]!, ints[header + 1]!);

    const formattingBase = ints[header + 2]! >> 2;
    const formattingCount = ints[header + 3]!;
    const pool = ints[header + 6]!;
    const pooled = (record: number) =>
      decode(module, pool + ints[record]! * 2, ints[record + 1]!);
    const formattingRanges: FormattingRange[] = [];
    for (let index = 0; index < formattingCount; index++) {
      const record = formattingBase + index * FORMATTING_INTS;
      const type = INPUT_STYLE_TYPES[ints[record]!]!;
      const start = ints[record + 1]!;
      const end = ints[record + 2]!;
      if (type === 'image') {
        formattingRanges.push(
          createFormattingRange(
            type,
            start,
            end,
            pooled(record + 3),
            pooled(record + 5)
          )
        );
        continue;
      }
      // The core cannot tell an empty destination from none, and the parser
      // reports a link without a destination as having no url.
      const url = type === 'link' ? pooled(record + 3) || undefined : undefined;
      formattingRanges.push(createFormattingRange(type, start, end, url));
    }

    const blockBase = ints[header + 4]! >> 2;
    const blockCount = ints[header + 5]!;
    const blockRanges: BlockRange[] = [];
    for (let index = 0; index < blockCount; index++) {
      const record = blockBase + index * BLOCK_INTS;
      const block = createBlockRange(
        BLOCK_TYPES[ints[record]!]!,
        ints[record + 1]!,
        ints[record + 2]!,
        ints[record + 3]!,
        pooled(record + 5),
        ints[record + 7] === 1
      );
      block.ordinal = ints[record + 4]!;
      blockRanges.push(block);
    }
    return { plainText, formattingRanges, blockRanges };
  } finally {
    module._free(input);
  }
}

/** Plain text and ranges to markdown. Throws if the module is not loaded. */
export function serializeWithCore(
  text: string,
  formattingRanges: readonly FormattingRange[],
  blockRanges: readonly BlockRange[]
): string {
  const module = loadedModule();
  const allocations: number[] = [];
  const track = (pointer: number) => {
    allocations.push(pointer);
    return pointer;
  };
  try {
    let strings = '';
    const urlOffsets: number[] = [];
    const altOffsets: number[] = [];
    for (const range of formattingRanges) {
      urlOffsets.push(strings.length);
      strings += range.url ?? '';
      altOffsets.push(strings.length);
      strings += range.alt ?? '';
    }
    const words = blockRanges.map((block) => blockWord(block) ?? '');
    const wordOffsets = words.map((word) => {
      const offset = strings.length;
      strings += word;
      return offset;
    });
    const textPointer = track(writeUnits(module, text));
    const stringsPointer = track(writeUnits(module, strings));
    const formattingPointer = track(
      allocate(module, formattingRanges.length * FORMATTING_INTS * 4)
    );
    const blockPointer = track(
      allocate(module, blockRanges.length * BLOCK_INTS * 4)
    );

    // Views are taken last: every allocation above may have grown the heap.
    const ints = module.HEAP32;
    formattingRanges.forEach((range, index) => {
      const record = (formattingPointer >> 2) + index * FORMATTING_INTS;
      ints[record] = INPUT_STYLE_TYPES.indexOf(range.type);
      ints[record + 1] = range.start;
      ints[record + 2] = range.end;
      ints[record + 3] = urlOffsets[index]!;
      ints[record + 4] = range.url?.length ?? 0;
      ints[record + 5] = altOffsets[index]!;
      ints[record + 6] = range.alt?.length ?? 0;
    });
    blockRanges.forEach((block, index) => {
      const record = (blockPointer >> 2) + index * BLOCK_INTS;
      ints[record] = BLOCK_TYPES.indexOf(block.type);
      ints[record + 1] = block.start;
      ints[record + 2] = block.end;
      ints[record + 3] = block.level;
      ints[record + 4] = block.ordinal;
      ints[record + 5] = wordOffsets[index]!;
      ints[record + 6] = words[index]!.length;
      ints[record + 7] = block.checked === true ? 1 : 0;
    });

    const header =
      module._serializeInput(
        textPointer,
        text.length,
        formattingPointer,
        formattingRanges.length,
        stringsPointer,
        strings.length,
        blockPointer,
        blockRanges.length
      ) >> 2;
    const result = module.HEAP32;
    return decode(module, result[header]!, result[header + 1]!);
  } finally {
    for (const pointer of allocations) {
      module._free(pointer);
    }
  }
}
