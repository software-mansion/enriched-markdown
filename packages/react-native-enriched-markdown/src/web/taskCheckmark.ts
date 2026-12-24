export const CHECKBOX_BORDER_RATIO = 0.09;

export const checkboxBorderWidth = (size: number): number =>
  Math.max(1, size * CHECKBOX_BORDER_RATIO);

type Point = readonly [x: number, y: number];

const checkmarkPolygons = new Map<number, string>();

export function checkmarkPolygon(size: number): string {
  const cached = checkmarkPolygons.get(size);
  if (cached !== undefined) return cached;

  const border = checkboxBorderWidth(size);
  const inner = size - border * 2;
  const half = Math.max(1.5, size * 0.12) / 2;
  const start: Point = [size * 0.22, size * 0.5];
  const corner: Point = [size * 0.45, size * 0.78];
  const end: Point = [size * 0.78, size * 0.22];
  const down = Math.atan2(corner[1] - start[1], corner[0] - start[0]);
  const up = Math.atan2(end[1] - corner[1], end[0] - corner[0]);
  const points: Point[] = [];
  const arc = ([x, y]: Point, from: number, sweep: number) => {
    const steps = Math.ceil(Math.abs(sweep) / (Math.PI / 8));
    for (let i = 0; i <= steps; i++) {
      const angle = from + (sweep * i) / steps;
      points.push([x + half * Math.cos(angle), y + half * Math.sin(angle)]);
    }
  };
  arc(start, down - Math.PI / 2, -Math.PI);
  arc(corner, down + Math.PI / 2, up - down);
  arc(end, up + Math.PI / 2, -Math.PI);
  const miter = half / (1 + Math.cos(up - down));
  points.push([
    corner[0] + miter * (Math.sin(down) + Math.sin(up)),
    corner[1] - miter * (Math.cos(down) + Math.cos(up)),
  ]);
  const percent = (value: number) =>
    `${+(((value - border) / inner) * 100).toFixed(2)}%`;
  const polygon = `polygon(${points.map(([x, y]) => `${percent(x)} ${percent(y)}`).join(', ')})`;
  checkmarkPolygons.set(size, polygon);
  return polygon;
}
