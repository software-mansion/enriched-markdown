export const SPOILER_REVEAL_MS = 450;

const DEFAULT_DENSITY = 8;
const DEFAULT_SPEED = 20;
const DOT_RADIUS = 3;
const REVEAL_VELOCITY_MULTIPLIER = 10;
const REVEAL_ALPHA_SPEED_MULTIPLIER = 6;
const SEED_SECONDS = 1.6;
const MAX_STEP_SECONDS = 0.064;
const MAX_DOTS = 50_000;

const LIFETIME_RANGE = 0.3;
const VELOCITY_RANGE = 0.5;
const SCALE_RANGE = 0.3;
const ALPHA_RANGE = 0.2;

const ALPHA_STEPS = 16;

interface DotType {
  minBirthRate: number;
  birthRatePerArea: number;
  lifetime: number;
  velocity: number;
  scale: number;
  alphaSpeed: number;
}

const DOT_TYPES: readonly DotType[] = [
  {
    minBirthRate: 3,
    birthRatePerArea: 0.013,
    lifetime: 1.6,
    velocity: 8,
    scale: 0.25,
    alphaSpeed: -0.25,
  },
  {
    minBirthRate: 1.5,
    birthRatePerArea: 0.007,
    lifetime: 1.2,
    velocity: 12,
    scale: 0.18,
    alphaSpeed: -0.3,
  },
];

interface Dot {
  x: number;
  y: number;
  vx: number;
  vy: number;
  alpha: number;
  alphaSpeed: number;
  radius: number;
  lifetime: number;
  age: number;
}

export function overlayAlphaAt(progress: number): number {
  return (1 - progress) * (1 - progress);
}

export class ParticleField {
  private dots: Dot[] = [];
  private width = 0;
  private height = 0;
  private births = DOT_TYPES.map((type) => ({ type, pending: 0 }));
  private bursting = false;
  private readonly densityFactor: number;
  private readonly speedFactor: number;

  constructor(
    density: number,
    speed: number,
    private readonly random: () => number = Math.random
  ) {
    this.densityFactor = density / DEFAULT_DENSITY;
    this.speedFactor = speed / DEFAULT_SPEED;
  }

  get count(): number {
    return this.dots.length;
  }

  setSize(width: number, height: number): void {
    const wasEmpty = this.width <= 0 || this.height <= 0;
    this.width = width;
    this.height = height;
    if (wasEmpty && width > 0 && height > 0 && !this.bursting) this.fill();
  }

  burst(): void {
    if (this.bursting) return;
    this.bursting = true;
    for (const dot of this.dots) {
      dot.vx *= REVEAL_VELOCITY_MULTIPLIER;
      dot.vy *= REVEAL_VELOCITY_MULTIPLIER;
      dot.alphaSpeed *= REVEAL_ALPHA_SPEED_MULTIPLIER;
    }
  }

  step(seconds: number): void {
    const dt = Math.min(Math.max(seconds, 0), MAX_STEP_SECONDS);
    if (!this.bursting && this.width > 0 && this.height > 0) {
      const area = this.width * this.height * this.densityFactor;
      for (const birth of this.births) {
        const { minBirthRate, birthRatePerArea } = birth.type;
        birth.pending = Math.min(
          birth.pending + Math.max(minBirthRate, area * birthRatePerArea) * dt,
          MAX_DOTS - this.dots.length
        );
        for (; birth.pending >= 1; birth.pending--) this.emit(birth.type);
      }
    }
    this.dots = this.dots.filter((dot) => advance(dot, dt));
  }

  draw(context: CanvasRenderingContext2D, alpha: number): void {
    if (alpha <= 0) return;
    for (const dot of this.dots) {
      const step = Math.round(dot.alpha * alpha * ALPHA_STEPS);
      if (step > 0) opacityGroups[Math.min(step, ALPHA_STEPS)]!.push(dot);
    }
    try {
      for (let step = 1; step <= ALPHA_STEPS; step++) {
        const group = opacityGroups[step]!;
        if (group.length === 0) continue;
        context.globalAlpha = step / ALPHA_STEPS;
        context.beginPath();
        for (const { x, y, radius } of group) {
          context.moveTo(x + radius, y);
          context.arc(x, y, radius, 0, Math.PI * 2);
        }
        context.fill();
      }
    } finally {
      for (const group of opacityGroups) group.length = 0;
      context.globalAlpha = 1;
    }
  }

  private fill(): void {
    const area = this.width * this.height * this.densityFactor;
    for (const birth of this.births) {
      const { minBirthRate, birthRatePerArea } = birth.type;
      birth.pending = Math.min(
        birth.pending +
          Math.max(minBirthRate, area * birthRatePerArea) * SEED_SECONDS,
        MAX_DOTS - this.dots.length
      );
      for (; birth.pending >= 1; birth.pending--) {
        this.emit(birth.type, this.random() * SEED_SECONDS);
      }
    }
  }

  private emit(type: DotType, age = 0): void {
    const angle = this.random() * Math.PI * 2;
    const velocity =
      type.velocity * this.speedFactor * this.spread(VELOCITY_RANGE);
    const dot: Dot = {
      x: this.random() * this.width,
      y: this.random() * this.height,
      vx: Math.cos(angle) * velocity,
      vy: Math.sin(angle) * velocity,
      alpha: clamp01(1 - ALPHA_RANGE + this.random() * ALPHA_RANGE * 2),
      alphaSpeed: type.alphaSpeed,
      radius: DOT_RADIUS * type.scale * this.spread(SCALE_RANGE),
      lifetime: type.lifetime * this.spread(LIFETIME_RANGE),
      age: 0,
    };
    if (advance(dot, age)) this.dots.push(dot);
  }

  private spread(range: number): number {
    return 1 + (this.random() - 0.5) * range * 2;
  }
}

const opacityGroups: Dot[][] = Array.from(
  { length: ALPHA_STEPS + 1 },
  () => []
);

function advance(dot: Dot, seconds: number): boolean {
  dot.age += seconds;
  dot.alpha = clamp01(dot.alpha + dot.alphaSpeed * seconds);
  if (dot.age >= dot.lifetime || dot.alpha <= 0) return false;
  dot.x += dot.vx * seconds;
  dot.y += dot.vy * seconds;
  return true;
}

function clamp01(value: number): number {
  return Math.min(Math.max(value, 0), 1);
}
