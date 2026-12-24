/**
 * @jest-environment jsdom
 */
import { ParticleCanvas } from '../renderers/particleCanvas';

const { requestAnimationFrame, cancelAnimationFrame, IntersectionObserver } =
  globalThis;

afterEach(() => {
  Object.assign(globalThis, {
    requestAnimationFrame,
    cancelAnimationFrame,
    IntersectionObserver,
  });
});

/** Frames that run only when flushed. */
function fakeFrames() {
  let queued: FrameRequestCallback[] = [];
  globalThis.requestAnimationFrame = (callback) => queued.push(callback);
  globalThis.cancelAnimationFrame = () => {
    queued = [];
  };
  return {
    pending: () => queued.length,
    flush(time: number) {
      const due = queued;
      queued = [];
      due.forEach((callback) => callback(time));
    },
  };
}

/** An observer whose entries the test reports. */
function fakeObserver() {
  const observer = { disconnected: false, report: (..._: boolean[]) => {} };
  globalThis.IntersectionObserver = class {
    constructor(callback: IntersectionObserverCallback) {
      observer.report = (...visible) =>
        callback(
          visible.map((isIntersecting) => ({
            isIntersecting,
          })) as IntersectionObserverEntry[],
          {} as globalThis.IntersectionObserver
        );
    }
    observe() {}
    disconnect() {
      observer.disconnected = true;
    }
  } as unknown as typeof globalThis.IntersectionObserver;
  return observer;
}

function setup(doc = document) {
  const host = doc.createElement('span');
  const canvas = host.appendChild(doc.createElement('canvas'));
  const line = {
    left: 10,
    top: 20,
    right: 110,
    bottom: 40,
    width: 100,
    height: 20,
  };
  host.getClientRects = () => [line] as unknown as DOMRectList;
  host.getBoundingClientRect = () => line as DOMRect;
  const arc = jest.fn();
  const noop = () => {};
  const drawing = {
    setTransform: noop,
    clearRect: noop,
    save: noop,
    restore: noop,
    beginPath: noop,
    rect: noop,
    clip: noop,
    translate: noop,
    moveTo: noop,
    fill: noop,
    arc,
    fillStyle: '',
  };
  canvas.getContext = (() =>
    drawing) as unknown as HTMLCanvasElement['getContext'];
  canvas.style.color = 'rgb(1, 2, 3)';
  const context = canvas.getContext('2d')!;
  const particles = ParticleCanvas.create(canvas, host, {
    density: 8,
    speed: 20,
  })!;
  return { particles, canvas, arc, context, host };
}

it('covers the line with dots, then fades them out over the reveal', () => {
  const { particles, canvas, arc, context } = setup();
  expect(particles.reveal()).toBe(false);

  expect(particles.render(0)).toBe(true);
  expect(canvas.style.transform).toBe('translate(10px, 20px)');
  expect(canvas.style.width).toBe('100px');
  expect(arc).toHaveBeenCalled();
  expect(context.fillStyle).toBe('rgb(1, 2, 3)');

  expect(particles.reveal()).toBe(true);
  const revealed = performance.now();
  expect(particles.render(revealed + 100)).toBe(true);
  expect(particles.render(revealed + 450)).toBe(false);
});

it('stops its frames and observer once the reveal ends', () => {
  const frames = fakeFrames();
  const observer = fakeObserver();
  const { particles } = setup();
  const onDone = jest.fn();

  particles.run(onDone);
  observer.report(true);
  const start = performance.now();
  frames.flush(start);
  particles.reveal();
  for (let time = start + 20; time < start + 600; time += 20) {
    frames.flush(time);
  }

  expect(onDone).toHaveBeenCalledTimes(1);
  expect(observer.disconnected).toBe(true);
  expect(frames.pending()).toBe(0);
});

it('places itself in its own pixels under a scaled ancestor', () => {
  const { particles, canvas } = setup();
  canvas.getBoundingClientRect = () => {
    const [, x = '0', y = '0'] =
      /translate\((.+)px, (.+)px\)/.exec(canvas.style.transform) ?? [];
    return {
      left: 2 * Number(x),
      top: 2 * Number(y),
      width: 2 * parseFloat(canvas.style.width || '0'),
      height: 2 * parseFloat(canvas.style.height || '0'),
    } as DOMRect;
  };

  for (let frame = 0; frame < 3; frame++) particles.render(frame * 20);

  expect(canvas.style.transform).toBe('translate(5px, 10px)');
  expect([canvas.style.width, canvas.style.height]).toEqual(['50px', '10px']);
});

it('simulates only the part of a tall box on screen', () => {
  const { particles, arc, host } = setup();
  const tall = {
    left: 0,
    top: 0,
    right: 100,
    bottom: 3000,
    width: 100,
    height: 3000,
  };
  host.getClientRects = () => [tall] as unknown as DOMRectList;

  particles.render(0);

  const dots = arc.mock.calls.length;
  expect(dots).toBeGreaterThan(1000);
  expect(dots).toBeLessThan(window.innerHeight * 4);
});

it('follows the newest of several visibility entries', () => {
  const frames = fakeFrames();
  const observer = fakeObserver();
  setup().particles.run(() => {});

  // Scrolled out and back in before the callback ran.
  observer.report(false, true);
  expect(frames.pending()).toBe(1);
  observer.report(true, false);
  expect(frames.pending()).toBe(0);
});

it('gives up its pixels and offset while it is off screen', () => {
  const frames = fakeFrames();
  const observer = fakeObserver();
  const { particles, canvas } = setup();
  particles.run(() => {});

  observer.report(true);
  frames.flush(performance.now());
  expect(canvas.width).toBeGreaterThan(0);

  observer.report(false);
  expect([canvas.width, canvas.height]).toEqual([0, 0]);
  expect(canvas.style.transform).toBe('');
});

it('keeps animating the other spoilers when one of them throws', () => {
  const frames = fakeFrames();
  const reported: Array<() => void> = [];
  const timeout = jest
    .spyOn(globalThis, 'setTimeout')
    .mockImplementation(((callback: () => void) =>
      reported.push(callback)) as unknown as typeof setTimeout);
  const first = setup();
  const second = setup();
  first.particles.render = () => {
    throw new Error('broken');
  };
  first.particles.run(() => {});
  second.particles.run(() => {});

  frames.flush(performance.now());
  timeout.mockRestore();

  expect(second.arc).toHaveBeenCalled();
  expect(frames.pending()).toBe(1);
  expect(reported[0]).toThrow('broken');
});

it('measures the viewport of the iframe it is rendered into', () => {
  const frame = document.body.appendChild(document.createElement('iframe'));
  Object.defineProperty(frame.contentWindow!, 'innerHeight', { value: 3000 });
  const { particles, canvas, host } = setup(frame.contentDocument!);
  const tall = {
    left: 0,
    top: 1000,
    right: 100,
    bottom: 3000,
    width: 100,
    height: 2000,
  };
  host.getClientRects = () => [tall] as unknown as DOMRectList;
  host.getBoundingClientRect = () => tall as DOMRect;

  particles.render(0);

  expect(canvas.style.height).toBe('2000px');
  expect(particles.reveal()).toBe(true);
  frame.remove();
});
