/* eslint-disable no-bitwise -- heap addresses */
import type { StreamingEffectType } from '../streamingEffectOptions';
import type { Md4cModule } from './wasm/md4c';
import { loadedModule, writeUnits } from './wasmHeap';

export interface EffectColor {
  r: number;
  g: number;
  b: number;
  a: number;
}

export interface StreamingEffectsConfig {
  type: StreamingEffectType;
  durationSeconds: number;
  length: number;
  startColor?: EffectColor;
  endColor?: EffectColor;
}

export interface CharacterRange {
  start: number;
  length: number;
}

export const LOOK_FLOATS = 6;
export const LOOK = {
  red: 0,
  green: 1,
  blue: 2,
  alpha: 3,
  tintAmount: 4,
  opacity: 5,
} as const;

const EFFECT_TYPES: Record<StreamingEffectType, number> = {
  none: 0,
  fade: 1,
  gradient: 2,
};
const SPACE = 0x20;
const NO_COLOR: EffectColor = { r: 0, g: 0, b: 0, a: 0 };

function flag(value: boolean): number {
  return value ? 1 : 0;
}

export class StreamingEffectsCore {
  private readonly module: Md4cModule;
  private handle: number;

  constructor() {
    this.module = loadedModule();
    this.handle = this.module._streamingEffectsCreate();
  }

  configure(config: StreamingEffectsConfig): void {
    if (this.handle === 0) return;
    const start = config.startColor ?? NO_COLOR;
    const end = config.endColor ?? NO_COLOR;
    this.module._streamingEffectsConfigure(
      this.handle,
      EFFECT_TYPES[config.type],
      config.durationSeconds,
      config.length,
      flag(start !== NO_COLOR),
      start.r,
      start.g,
      start.b,
      start.a,
      flag(end !== NO_COLOR),
      end.r,
      end.g,
      end.b,
      end.a
    );
  }

  noteArrival(
    text: string,
    start: number,
    end: number,
    timeSeconds: number
  ): void {
    if (this.handle === 0) return;
    const last = Math.min(end, text.length);
    const added = start < last ? text.slice(start, last) : '';
    const previous =
      start > 0 && start <= text.length ? text.charCodeAt(start - 1) : SPACE;
    const pointer = writeUnits(this.module, added);
    try {
      this.module._streamingEffectsNoteArrival(
        this.handle,
        start,
        last,
        timeSeconds,
        pointer,
        added.length,
        previous
      );
    } finally {
      this.module._free(pointer);
    }
  }

  finish(timeSeconds: number): void {
    if (this.handle === 0) return;
    this.module._streamingEffectsFinish(this.handle, timeSeconds);
  }

  reset(): void {
    if (this.handle === 0) return;
    this.module._streamingEffectsReset(this.handle);
  }

  changesOverTime(timeSeconds: number): boolean {
    return (
      this.handle !== 0 &&
      this.module._streamingEffectsChangesOverTime(this.handle, timeSeconds) !==
        0
    );
  }

  animatedRange(timeSeconds: number): CharacterRange | null {
    if (this.handle === 0) return null;
    const pointer =
      this.module._streamingEffectsAnimatedRange(this.handle, timeSeconds) >> 2;
    const ints = this.module.HEAP32;
    const length = ints[pointer + 1]!;
    return length > 0 ? { start: ints[pointer]!, length } : null;
  }

  lookEnd(index: number): number {
    if (this.handle === 0) return index + 1;
    return this.module._streamingEffectsLookEnd(this.handle, index);
  }

  looks(start: number, count: number, timeSeconds: number): Float32Array {
    if (this.handle === 0 || count <= 0) return new Float32Array(0);
    const pointer =
      this.module._streamingEffectsLooks(
        this.handle,
        start,
        count,
        timeSeconds
      ) >> 2;
    if (pointer === 0) return new Float32Array(0);
    return this.module.HEAPF32.slice(pointer, pointer + count * LOOK_FLOATS);
  }

  dispose(): void {
    if (this.handle === 0) return;
    this.module._streamingEffectsDestroy(this.handle);
    this.handle = 0;
  }
}

export class StreamingPacerCore {
  private readonly module: Md4cModule;
  private handle: number;

  constructor() {
    this.module = loadedModule();
    this.handle = this.module._streamingPacerCreate();
  }

  update(
    text: string,
    streaming: boolean,
    smooth: boolean,
    timeSeconds: number
  ): boolean {
    if (this.handle === 0) return false;
    const pointer = writeUnits(this.module, text);
    try {
      return (
        this.module._streamingPacerUpdate(
          this.handle,
          pointer,
          text.length,
          flag(streaming),
          flag(smooth),
          timeSeconds
        ) !== 0
      );
    } finally {
      this.module._free(pointer);
    }
  }

  drained(timeSeconds: number): boolean {
    return (
      this.handle !== 0 &&
      this.module._streamingPacerDrained(this.handle, timeSeconds) !== 0
    );
  }

  revealed(timeSeconds: number): number {
    if (this.handle === 0) return 0;
    return this.module._streamingPacerRevealed(this.handle, timeSeconds);
  }

  waiting(timeSeconds: number): boolean {
    return (
      this.handle !== 0 &&
      this.module._streamingPacerWaiting(this.handle, timeSeconds) !== 0
    );
  }

  reset(): void {
    if (this.handle === 0) return;
    this.module._streamingPacerDestroy(this.handle);
    this.handle = this.module._streamingPacerCreate();
  }

  dispose(): void {
    if (this.handle === 0) return;
    this.module._streamingPacerDestroy(this.handle);
    this.handle = 0;
  }
}
