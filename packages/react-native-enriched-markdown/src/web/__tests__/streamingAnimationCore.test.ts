import { getLoadedModule, loadParser } from '../parseMarkdown';
import {
  LOOK,
  LOOK_FLOATS,
  StreamingEffectsCore,
  StreamingPacerCore,
  type EffectColor,
} from '../streamingAnimationCore';

function look(looks: Float32Array, index: number) {
  const at = index * LOOK_FLOATS;
  return {
    tint: [
      looks[at + LOOK.red]!,
      looks[at + LOOK.green]!,
      looks[at + LOOK.blue]!,
      looks[at + LOOK.alpha]!,
    ],
    tintAmount: looks[at + LOOK.tintAmount]!,
    opacity: looks[at + LOOK.opacity]!,
  };
}

function fade(): StreamingEffectsCore {
  const effects = new StreamingEffectsCore();
  effects.configure({ type: 'fade', durationSeconds: 0.2, length: 20 });
  return effects;
}

describe('StreamingEffectsCore', () => {
  beforeAll(() => loadParser());

  it('fades each word in over its duration', () => {
    const effects = fade();
    effects.noteArrival('one two ', 0, 8, 1);

    const looks = effects.looks(0, 8, 1.1);

    expect(looks).toHaveLength(8 * LOOK_FLOATS);
    for (let index = 0; index < 8; index++) {
      expect(look(looks, index).opacity).toBeCloseTo(0.75);
      expect(look(looks, index).tintAmount).toBe(0);
    }
    expect(effects.animatedRange(1.1)).toEqual({ start: 0, length: 8 });
    expect(effects.changesOverTime(1.1)).toBe(true);
    expect(effects.changesOverTime(1.25)).toBe(false);
    expect(effects.animatedRange(1.25)).toBeNull();
    effects.dispose();
  });

  it('takes the character before an arrival from the text', () => {
    const effects = fade();
    effects.noteArrival('hel', 0, 3, 1);
    effects.noteArrival('hello world', 3, 11, 1.1);

    const looks = effects.looks(0, 11, 1.1);

    expect(look(looks, 3).opacity).toBeCloseTo(look(looks, 0).opacity);
    expect(look(looks, 6).opacity).toBe(0);
    expect(effects.lookEnd(0)).toBe(6);
    expect(effects.lookEnd(6)).toBe(11);
    effects.dispose();
  });

  it('stops an arrival at the end of the text, which may have shrunk', () => {
    const effects = fade();
    effects.noteArrival('hello', 0, 10, 0);
    expect(effects.animatedRange(0.1)).toEqual({ start: 0, length: 5 });

    effects.noteArrival('hel', 5, 3, 0.05);
    expect(effects.animatedRange(0.1)).toEqual({ start: 0, length: 3 });
    effects.dispose();
  });

  it('passes a gradient its colors, and a null color as none', () => {
    const effects = new StreamingEffectsCore();
    effects.configure({
      type: 'gradient',
      durationSeconds: 0.2,
      length: 4,
      startColor: { r: 1, g: 0, b: 0, a: 1 },
      endColor: { r: 0, g: 0, b: 1, a: 1 },
    });
    effects.noteArrival('abcdef', 0, 6, 0);

    expect(effects.animatedRange(1)).toEqual({ start: 2, length: 4 });
    const looks = effects.looks(2, 4, 1);
    const oldest = look(looks, 0);
    const newest = look(looks, 3);
    expect(oldest.tintAmount).toBe(1);
    expect(oldest.tint[0]).toBeCloseTo(0.75);
    expect(oldest.tint[2]).toBeCloseTo(0.25);
    expect(newest.tint).toEqual([0, 0, 1, 1]);
    expect(newest.opacity).toBe(1);

    effects.configure({
      type: 'gradient',
      durationSeconds: 0.2,
      length: 4,
      startColor: null as unknown as EffectColor,
    });
    effects.noteArrival('abcdef', 0, 6, 0);

    expect(look(effects.looks(2, 1, 1), 0).tintAmount).toBe(0);
    effects.dispose();
  });

  it('passes the end of the stream to a gradient', () => {
    const effects = new StreamingEffectsCore();
    effects.configure({ type: 'gradient', durationSeconds: 0.2, length: 4 });
    effects.noteArrival('abcdef', 0, 6, 0);
    expect(effects.animatedRange(1.3)).not.toBeNull();

    effects.finish(1);
    expect(effects.animatedRange(1.3)).toBeNull();
    effects.dispose();
  });

  it('animates nothing without an effect, or after a reset', () => {
    const none = new StreamingEffectsCore();
    none.configure({ type: 'none', durationSeconds: 0.2, length: 20 });
    none.noteArrival('one two', 0, 7, 0);
    expect(none.animatedRange(0)).toBeNull();
    none.dispose();

    const effects = fade();
    effects.noteArrival('one two', 0, 7, 0);
    effects.reset();
    expect(effects.animatedRange(0.1)).toBeNull();
    effects.dispose();
  });

  it('reads its results after the heap grows', () => {
    const effects = fade();
    effects.noteArrival('one two ', 0, 8, 1);
    const module = getLoadedModule()!;
    const heap = module.HEAPF32.buffer;
    const block = module._malloc(heap.byteLength);

    try {
      expect(block).not.toBe(0);
      expect(module.HEAPF32.buffer).not.toBe(heap);
      expect(effects.animatedRange(1.1)).toEqual({ start: 0, length: 8 });
      expect(look(effects.looks(0, 8, 1.1), 7).opacity).toBeCloseTo(0.75);
    } finally {
      module._free(block);
      effects.dispose();
    }
  });

  it('returns no looks for more characters than the text has', () => {
    const effects = fade();
    effects.noteArrival('one', 0, 3, 0);
    expect(effects.looks(0, 4, 0.1)).toHaveLength(0);
  });

  it('does nothing once disposed', () => {
    const effects = fade();
    effects.noteArrival('one two', 0, 7, 0);
    effects.dispose();
    effects.dispose();

    effects.noteArrival('one two three', 7, 13, 0.1);
    expect(effects.changesOverTime(0.1)).toBe(false);
    expect(effects.animatedRange(0.1)).toBeNull();
    expect(effects.looks(0, 7, 0.1)).toHaveLength(0);
    expect(effects.lookEnd(3)).toBe(4);
  });
});

describe('StreamingPacerCore', () => {
  beforeAll(() => loadParser());

  it('reveals a chunk word by word and drains it when the stream ends', () => {
    const pacer = new StreamingPacerCore();

    expect(pacer.update('Hello', true, true, 0)).toBe(false);
    expect(pacer.revealed(0)).toBe(5);
    pacer.update('Hello there my friend, ', true, true, 0.1);
    expect(pacer.waiting(0.1)).toBe(true);
    expect(pacer.revealed(0.1)).toBe(12);
    expect(pacer.revealed(0.16)).toBe(23);

    const text = 'Hello there my friend, how are you doing today';
    expect(pacer.update(text, false, true, 0.22)).toBe(false);
    expect(pacer.revealed(0.3)).toBe(text.length);
    expect(pacer.drained(0.3)).toBe(true);
    expect(pacer.drained(0.4)).toBe(false);
    pacer.dispose();
  });

  it('starts over on reset', () => {
    const pacer = new StreamingPacerCore();
    pacer.update('one two ', true, true, 0);
    pacer.update('one two three four ', true, true, 0.1);
    pacer.reset();

    pacer.update('one two three four five ', true, true, 0.11);
    expect(pacer.revealed(0.11)).toBe(24);
    expect(pacer.waiting(0.11)).toBe(false);
    pacer.dispose();
  });

  it('does nothing once disposed', () => {
    const pacer = new StreamingPacerCore();
    pacer.dispose();
    pacer.dispose();

    expect(pacer.update('text', true, true, 0)).toBe(false);
    expect(pacer.revealed(0)).toBe(0);
    expect(pacer.waiting(0)).toBe(false);
    expect(pacer.drained(0)).toBe(false);
  });
});

describe('without the markdown core', () => {
  it('cannot create the effects or the pacer', () => {
    jest.isolateModules(() => {
      const core: typeof import('../streamingAnimationCore') = require('../streamingAnimationCore');
      expect(() => new core.StreamingEffectsCore()).toThrow(
        'The markdown core is not loaded'
      );
      expect(() => new core.StreamingPacerCore()).toThrow(
        'The markdown core is not loaded'
      );
    });
  });
});
