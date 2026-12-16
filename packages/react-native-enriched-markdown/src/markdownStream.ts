import { useMemo, useSyncExternalStore } from 'react';
import { isDev } from './utils/isDev';

/**
 * Markdown arriving in pieces (an LLM answer), shown by passing it to
 * `EnrichedMarkdownText` as `stream`. Appending re-renders nothing: only the
 * views showing the stream update, about every other frame. Create it outside React
 * (for example next to the message in your store), so it outlives the views.
 */
export interface MarkdownStream {
  /** Adds `chunk` to the end of the text. Ignored after `end()` or `dispose()`, with a warning in development. */
  append(chunk: string): void;
  /** The text appended so far; empty after `dispose()`, even while a view still shows it. */
  getText(): string;
  /** Marks the text complete: views showing it stop streaming and render it in full. */
  end(): void;
  /** Replaces the text (empty by default) and streams again, also after `dispose()`. */
  reset(text?: string): void;
  /**
   * Ends the stream, if `end()` wasn't called, and frees the text once no view
   * shows it. A view that mounts once it is freed shows nothing. A stream JS
   * no longer references is freed too, where the engine supports
   * FinalizationRegistry.
   */
  dispose(): void;
}

/** The stream as of the last frame. */
export interface MarkdownStreamSnapshot {
  /** The native stream holding the text; 0 without the native module. */
  readonly streamId: number;
  /** The native stream's length in bytes. */
  readonly length: number;
  /** The text itself, without the native module (web, Jest). */
  readonly text: string;
  readonly ended: boolean;
}

// The stream half of the parser module's `Spec`, declared here rather than picked from it: this
// file ships in the web build, whose types must not reach `react-native` (`Spec` extends
// `TurboModule`). The native module satisfies it structurally.
interface NativeStreams {
  createStream(text: string): number;
  appendToStream(streamId: number, chunk: string): number;
  readStream(streamId: number): string;
  disposeStream(streamId: number): void;
}

// Set by the native package entry (index.tsx): importing the module here would pull react-native
// into the web build, which imports this file too.
let nativeStreams: NativeStreams | null = null;

export function setNativeMarkdownStreams(
  module: NativeStreams | null | undefined
): void {
  nativeStreams = module ?? null;
}

// About every other 60 Hz frame (under two, so a late frame callback still lets the next pass):
// each publish is a React render and a commit. A long text, whose updates cost the most, slows to
// about 16 a second.
const PUBLISH_INTERVAL_MS = 25;
const LONG_PUBLISH_INTERVAL_MS = 60;
const SHORT_TEXT_BYTES = 4 * 1024;
const LONG_TEXT_BYTES = 16 * 1024;

export const publishInterval = (length: number) =>
  PUBLISH_INTERVAL_MS +
  (LONG_PUBLISH_INTERVAL_MS - PUBLISH_INTERVAL_MS) *
    Math.min(
      Math.max(
        (length - SHORT_TEXT_BYTES) / (LONG_TEXT_BYTES - SHORT_TEXT_BYTES),
        0
      ),
      1
    );

const now: () => number =
  typeof performance === 'object' && typeof performance.now === 'function'
    ? () => performance.now()
    : () => Date.now();

const PAUSED_FRAME_MS = 100;

const scheduleFrame: (callback: () => void) => void =
  typeof requestAnimationFrame !== 'function'
    ? (callback) => setTimeout(callback, 16)
    : typeof document === 'undefined'
      ? (callback) => requestAnimationFrame(callback)
      : scheduleBrowserFrame;

function scheduleBrowserFrame(callback: () => void): void {
  let frame = 0;
  const timer = setTimeout(() => {
    cancelAnimationFrame(frame);
    callback();
  }, PAUSED_FRAME_MS);
  frame = requestAnimationFrame(() => {
    clearTimeout(timer);
    callback();
  });
}

type NativeStream = { id: number; module: NativeStreams | null };

// Frees a stream's native text once JS drops the stream without dispose().
const finalizer =
  typeof FinalizationRegistry === 'function'
    ? new FinalizationRegistry<NativeStream>((native) => {
        if (native.id !== 0) {
          native.module?.disposeStream(native.id);
        }
      })
    : null;

class Stream implements MarkdownStream {
  // Apart from the stream so the finalizer can hold it.
  private readonly native: NativeStream = { id: 0, module: null };
  private length = 0;
  private text = '';
  // A chunk ending halfway through a surrogate pair: UTF-8 has no half characters.
  private highSurrogate = '';
  private ended = false;
  private disposed = false;
  private framePending = false;
  private publishedAt = -Infinity;
  private resetPending = false;
  // Native streams a reset replaced, freed once the new one is published.
  private retired: NativeStream[] = [];
  private snapshot: MarkdownStreamSnapshot;
  private readonly listeners = new Set<() => void>();

  constructor(text: string) {
    this.start(text);
    this.snapshot = this.takeSnapshot();
    finalizer?.register(this, this.native);
  }

  append(chunk: string): void {
    if (this.ended || this.disposed) {
      if (isDev) {
        console.warn(
          `[react-native-enriched-markdown] MarkdownStream.append() after ${this.disposed ? 'dispose()' : 'end()'} is ignored.`
        );
      }
      return;
    }
    this.write(this.holdBack(chunk));
  }

  getText(): string {
    if (this.disposed) return '';
    const { id, module } = this.native;
    const text = id !== 0 && module != null ? module.readStream(id) : this.text;
    return text + this.highSurrogate;
  }

  end(): void {
    if (this.ended || this.disposed) return;
    this.write(this.highSurrogate);
    this.highSurrogate = '';
    this.ended = true;
    this.publishOnNextFrame();
  }

  reset(text = ''): void {
    // A stream only grows, so a reset starts a new one.
    if (this.native.id !== 0) this.retired.push({ ...this.native });
    this.native.id = 0;
    this.highSurrogate = '';
    this.disposed = false;
    this.ended = false;
    this.start(text);
    this.resetPending = true;
    this.publishOnNextFrame();
  }

  dispose(): void {
    // A disposed stream has ended: a view still showing it renders it in full.
    this.end();
    this.disposed = true;
    // Views showing the stream keep its text until they unmount.
    if (this.listeners.size === 0) this.release();
  }

  subscribe(listener: () => void): () => void {
    this.listeners.add(listener);
    return () => {
      this.listeners.delete(listener);
      if (!this.disposed) return;
      // After the commit's other effects: a view taking over the stream in it subscribes first.
      queueMicrotask(() => {
        if (this.disposed && this.listeners.size === 0) this.release();
      });
    };
  }

  getSnapshot(): MarkdownStreamSnapshot {
    return this.snapshot;
  }

  private write(text: string) {
    if (text === '') return;
    const { id, module } = this.native;
    if (id !== 0 && module != null) {
      this.length = module.appendToStream(id, text);
    } else {
      this.text += text;
    }
    this.publishOnNextFrame();
  }

  // Writes the text as a chunk: append also gives its length in bytes.
  private start(text: string) {
    const module = nativeStreams;
    const complete = this.holdBack(text);
    this.native.module = module;
    if (module != null) {
      this.native.id = module.createStream('');
      this.length =
        complete === '' ? 0 : module.appendToStream(this.native.id, complete);
    } else {
      this.text = complete;
    }
  }

  // Keeps a trailing half surrogate pair for the next chunk.
  private holdBack(chunk: string): string {
    const text = this.highSurrogate + chunk;
    const last = text.charCodeAt(text.length - 1);
    this.highSurrogate = last >= 0xd800 && last <= 0xdbff ? text.slice(-1) : '';
    return this.highSurrogate === '' ? text : text.slice(0, -1);
  }

  // Only once no view shows the stream, so the snapshot can change at once.
  private release() {
    if (this.native.id !== 0) {
      this.native.module?.disposeStream(this.native.id);
      this.native.id = 0;
    }
    this.length = 0;
    this.text = '';
    this.snapshot = this.takeSnapshot();
  }

  private takeSnapshot(): MarkdownStreamSnapshot {
    return {
      streamId: this.native.id,
      length: this.length,
      text: this.text,
      ended: this.ended,
    };
  }

  private publishOnNextFrame() {
    if (this.framePending) return;
    this.framePending = true;
    scheduleFrame(() => this.publish());
  }

  private publish() {
    // The end and a reset show at once.
    if (
      !this.ended &&
      !this.resetPending &&
      now() - this.publishedAt <
        publishInterval(this.length || this.text.length)
    ) {
      scheduleFrame(() => this.publish());
      return;
    }
    this.publishedAt = now();
    this.resetPending = false;
    this.framePending = false;
    this.snapshot = this.takeSnapshot();
    this.retired.forEach((stream) => stream.module?.disposeStream(stream.id));
    this.retired = [];
    this.listeners.forEach((listener) => listener());
  }
}

export function createMarkdownStream(text = ''): MarkdownStream {
  return new Stream(text);
}

const NO_SUBSCRIPTION = () => () => {};
const NO_SNAPSHOT = () => null;

/** Whether `stream` has ended (null without one): re-renders when that changes, not on each frame. */
export function useMarkdownStreamEnded(
  stream: MarkdownStream | undefined
): boolean | null {
  const store = useMemo(() => {
    if (!(stream instanceof Stream)) {
      return { subscribe: NO_SUBSCRIPTION, getSnapshot: NO_SNAPSHOT };
    }
    return {
      subscribe: (listener: () => void) => stream.subscribe(listener),
      getSnapshot: () => stream.getSnapshot().ended,
    };
  }, [stream]);
  return useSyncExternalStore(
    store.subscribe,
    store.getSnapshot,
    store.getSnapshot
  );
}

/**
 * The stream as of the last frame, re-rendering on each new frame; null without a stream.
 * Every view reads it here, so this warns of an invalid one.
 */
export function useMarkdownStreamSnapshot(
  stream: MarkdownStream | undefined
): MarkdownStreamSnapshot | null {
  const store = useMemo(() => {
    if (!(stream instanceof Stream)) {
      if (isDev && stream != null) {
        console.warn(
          '[react-native-enriched-markdown] `stream` takes a stream from createMarkdownStream(); this one is ignored.'
        );
      }
      return { subscribe: NO_SUBSCRIPTION, getSnapshot: NO_SNAPSHOT };
    }
    return {
      subscribe: (listener: () => void) => stream.subscribe(listener),
      getSnapshot: () => stream.getSnapshot(),
    };
  }, [stream]);
  return useSyncExternalStore(
    store.subscribe,
    store.getSnapshot,
    store.getSnapshot
  );
}
