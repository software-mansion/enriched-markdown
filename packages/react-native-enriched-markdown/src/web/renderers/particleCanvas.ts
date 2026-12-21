import {
  ParticleField,
  SPOILER_REVEAL_MS,
  overlayAlphaAt,
} from '../spoilerParticles';

export interface ParticleOptions {
  density: number;
  speed: number;
}

// Tall boxes are split into bands, so only the bands on screen cost anything.
const BAND_HEIGHT = 256;

export class ParticleCanvas {
  private fields = new Map<string, ParticleField>();
  private revealStart: number | null = null;
  private lastTime: number | null = null;
  private translateX = 0;
  private translateY = 0;
  private height = 0;
  private cssWidth = 0;
  private cssHeight = 0;
  private scaleX = 1;
  private scaleY = 1;

  static create(
    canvas: HTMLCanvasElement,
    host: HTMLElement,
    options: ParticleOptions
  ): ParticleCanvas | null {
    const context = canvas.getContext('2d');
    if (!context) return null;
    canvas.style.transform = '';
    return new ParticleCanvas(canvas, host, context, options);
  }

  private constructor(
    private readonly canvas: HTMLCanvasElement,
    private readonly host: HTMLElement,
    private readonly context: CanvasRenderingContext2D,
    private readonly options: ParticleOptions
  ) {}

  fits(canvas: HTMLCanvasElement, options: ParticleOptions): boolean {
    const { density, speed } = this.options;
    return (
      this.revealStart === null &&
      this.canvas === canvas &&
      density === options.density &&
      speed === options.speed
    );
  }

  reveal(): boolean {
    if (this.fields.size === 0 || !isOnScreen(this.host)) {
      return false;
    }
    if (this.revealStart === null) {
      this.revealStart = performance.now();
      this.fields.forEach((field) => field.burst());
    }
    return true;
  }

  run(onDone: () => void): () => void {
    let unsubscribe: (() => void) | null = null;
    let visibility: IntersectionObserver | null = null;
    const stop = () => {
      visibility?.disconnect();
      unsubscribe?.();
      unsubscribe = null;
    };
    const finish = () => {
      stop();
      onDone();
    };
    const frame = (time: number) => {
      if (!this.render(time)) finish();
    };
    if (typeof IntersectionObserver === 'undefined') {
      unsubscribe = subscribeFrame(frame);
      return stop;
    }
    visibility = new IntersectionObserver((entries) => {
      if (entries[entries.length - 1]?.isIntersecting) {
        unsubscribe ??= subscribeFrame(frame);
      } else if (this.revealStart !== null) {
        finish();
      } else {
        unsubscribe?.();
        unsubscribe = null;
        this.release();
      }
    });
    visibility.observe(this.host);
    return stop;
  }

  render(time: number): boolean {
    let alpha = 1;
    if (this.revealStart !== null) {
      const progress = (time - this.revealStart) / SPOILER_REVEAL_MS;
      if (progress >= 1) return false;
      alpha = overlayAlphaAt(Math.max(progress, 0));
    }
    const seconds = this.lastTime === null ? 0 : (time - this.lastTime) / 1000;
    this.lastTime = time;

    const { canvas, context } = this;
    const view = viewOf(this.host);
    const color = view.getComputedStyle(canvas).color;
    const rects = this.place();
    context.setTransform(1, 0, 0, 1, 0, 0);
    context.clearRect(0, 0, canvas.width, canvas.height);
    const ratio = view.devicePixelRatio || 1;
    context.setTransform(ratio * this.scaleX, 0, 0, ratio * this.scaleY, 0, 0);
    context.fillStyle = color;
    const visible = new Map<string, ParticleField>();
    rects.forEach((rect, index) => {
      for (let bandTop = 0; bandTop < rect.height; bandTop += BAND_HEIGHT) {
        const y = rect.y + bandTop;
        const height = Math.min(BAND_HEIGHT, rect.height - bandTop);
        if (y + height <= 0 || y >= this.height) continue;
        const key = `${index}:${bandTop}`;
        let field = this.fields.get(key);
        if (!field) {
          if (this.revealStart !== null) continue;
          field = new ParticleField(this.options.density, this.options.speed);
        }
        visible.set(key, field);
        field.setSize(rect.width, height);
        field.step(seconds);
        context.save();
        context.beginPath();
        context.rect(rect.x, y, rect.width, height);
        context.clip();
        context.translate(rect.x, y);
        field.draw(context, alpha);
        context.restore();
      }
    });
    this.fields = visible;
    return true;
  }

  private place() {
    const { canvas } = this;
    const boxes = Array.from(this.host.getClientRects()).filter(
      (box) => box.width > 0 && box.height > 0
    );
    if (boxes.length === 0) return [];
    const left = Math.min(...boxes.map((box) => box.left));
    const right = Math.max(...boxes.map((box) => box.right));
    const hostTop = Math.min(...boxes.map((box) => box.top));
    const hostBottom = Math.max(...boxes.map((box) => box.bottom));
    const width = right - left;
    let top = hostTop;
    let height = hostBottom - hostTop;
    const view = viewOf(this.host);
    if (height > view.innerHeight) {
      height = view.innerHeight;
      top = Math.min(Math.max(0, hostTop), hostBottom - height);
    }

    if (this.cssWidth === 0) this.resize(width, height);
    let current = canvas.getBoundingClientRect();
    const scaleX = current.width / this.cssWidth || 1;
    const scaleY = current.height / this.cssHeight || 1;
    this.scaleX = scaleX;
    this.scaleY = scaleY;

    const ratio = view.devicePixelRatio || 1;
    const pixelWidth = Math.ceil(width * ratio);
    const pixelHeight = Math.ceil(height * ratio);
    if (canvas.width !== pixelWidth || canvas.height !== pixelHeight) {
      canvas.width = pixelWidth;
      canvas.height = pixelHeight;
    }
    if (this.resize(width / scaleX, height / scaleY)) {
      current = canvas.getBoundingClientRect();
    }

    const translateX = this.translateX + (left - current.left) / scaleX;
    const translateY = this.translateY + (top - current.top) / scaleY;
    if (
      !nearlyEqual(translateX, this.translateX) ||
      !nearlyEqual(translateY, this.translateY)
    ) {
      this.translateX = translateX;
      this.translateY = translateY;
      canvas.style.transform = `translate(${translateX}px, ${translateY}px)`;
    }
    this.height = this.cssHeight;

    return boxes.map((box) => ({
      x: (box.left - left) / scaleX,
      y: (box.top - top) / scaleY,
      width: box.width / scaleX,
      height: box.height / scaleY,
    }));
  }

  private release() {
    const { canvas } = this;
    canvas.width = 0;
    canvas.height = 0;
    canvas.style.width = '';
    canvas.style.height = '';
    canvas.style.transform = '';
    this.cssWidth = 0;
    this.cssHeight = 0;
    this.translateX = 0;
    this.translateY = 0;
  }

  private resize(width: number, height: number): boolean {
    if (
      nearlyEqual(width, this.cssWidth) &&
      nearlyEqual(height, this.cssHeight)
    ) {
      return false;
    }
    this.cssWidth = width;
    this.cssHeight = height;
    this.canvas.style.width = `${width}px`;
    this.canvas.style.height = `${height}px`;
    return true;
  }
}

// Layout rounds to fractions of a pixel; this avoids a restyle every frame.
function nearlyEqual(a: number, b: number): boolean {
  return Math.abs(a - b) < 0.01;
}

function isOnScreen(element: Element): boolean {
  const box = element.getBoundingClientRect();
  const view = viewOf(element);
  return (
    box.bottom > 0 &&
    box.top < view.innerHeight &&
    box.right > 0 &&
    box.left < view.innerWidth
  );
}

function viewOf(element: Element): Window {
  return element.ownerDocument.defaultView ?? window;
}

// One loop for every spoiler, capped at ~60 fps.
type FrameCallback = (time: number) => void;
const frameCallbacks = new Set<FrameCallback>();
const MIN_FRAME_MS = 1000 / 60 - 2;
let frameHandle = 0;
let lastFrameTime = -Infinity;

function runFrame(time: number) {
  frameHandle = 0;
  if (time - lastFrameTime >= MIN_FRAME_MS) {
    lastFrameTime = time;
    frameCallbacks.forEach((callback) => {
      try {
        callback(time);
      } catch (error) {
        setTimeout(() => {
          throw error;
        });
      }
    });
  }
  if (frameCallbacks.size > 0) frameHandle = requestAnimationFrame(runFrame);
}

function subscribeFrame(callback: FrameCallback): () => void {
  frameCallbacks.add(callback);
  if (!frameHandle) frameHandle = requestAnimationFrame(runFrame);
  return () => {
    frameCallbacks.delete(callback);
    if (frameCallbacks.size > 0) return;
    lastFrameTime = -Infinity;
    if (frameHandle) {
      cancelAnimationFrame(frameHandle);
      frameHandle = 0;
    }
  };
}
