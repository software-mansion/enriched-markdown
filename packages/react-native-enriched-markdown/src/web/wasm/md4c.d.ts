// Type declarations for the Emscripten-generated md4c WASM module.
// The actual md4c.js file is produced by cpp/wasm/build.sh and committed to git.

export interface Md4cModule {
  _malloc(size: number): number;
  _free(pointer: number): void;
  // Input markdown import and export (cpp/wasm/md4c_wasm.cpp): each returns a
  // pointer to an int32 header describing its result in the heap.
  _parseInput(markdown: number, length: number, images: number): number;
  _serializeInput(
    text: number,
    textLength: number,
    formatting: number,
    formattingCount: number,
    strings: number,
    stringsLength: number,
    blocks: number,
    blockCount: number
  ): number;
  _streamingEffectsCreate(): number;
  _streamingEffectsDestroy(effects: number): void;
  _streamingEffectsConfigure(
    effects: number,
    type: number,
    duration: number,
    length: number,
    hasStartColor: number,
    startRed: number,
    startGreen: number,
    startBlue: number,
    startAlpha: number,
    hasEndColor: number,
    endRed: number,
    endGreen: number,
    endBlue: number,
    endAlpha: number
  ): void;
  _streamingEffectsNoteArrival(
    effects: number,
    start: number,
    end: number,
    timeSeconds: number,
    added: number,
    addedLength: number,
    previous: number
  ): void;
  _streamingEffectsFinish(effects: number, timeSeconds: number): void;
  _streamingEffectsReset(effects: number): void;
  _streamingEffectsChangesOverTime(
    effects: number,
    timeSeconds: number
  ): number;
  _streamingEffectsAnimatedRange(effects: number, timeSeconds: number): number;
  _streamingEffectsLookEnd(effects: number, index: number): number;
  _streamingEffectsLooks(
    effects: number,
    start: number,
    count: number,
    timeSeconds: number
  ): number;
  _streamingPacerCreate(): number;
  _streamingPacerDestroy(pacer: number): void;
  _streamingPacerUpdate(
    pacer: number,
    text: number,
    length: number,
    streaming: number,
    smooth: number,
    timeSeconds: number
  ): number;
  _streamingPacerDrained(pacer: number, timeSeconds: number): number;
  _streamingPacerRevealed(pacer: number, timeSeconds: number): number;
  _streamingPacerWaiting(pacer: number, timeSeconds: number): number;
  // Re-created when the heap grows: read them after every call into the module.
  HEAPU16: Uint16Array;
  HEAP32: Int32Array;
  HEAPF32: Float32Array;
  cwrap(
    name: string,
    returnType: string,
    argTypes: string[]
  ): (...args: unknown[]) => unknown;
  ccall(
    name: string,
    returnType: string,
    argTypes: string[],
    args: unknown[]
  ): unknown;
  UTF8ToString(ptr: number): string;
}

declare function createMd4cModule(options?: object): Promise<Md4cModule>;

export default createMd4cModule;
