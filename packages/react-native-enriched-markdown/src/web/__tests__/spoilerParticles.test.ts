import { ParticleField } from '../spoilerParticles';

function seeded(): () => number {
  let seed = 1;
  return () => (seed = (seed * 16807) % 2147483647) / 2147483647;
}

it('fills a line as densely as the native emitter, then clears it on reveal', () => {
  const field = new ParticleField(8, 20, seeded());
  field.setSize(100, 20);
  const dense = new ParticleField(16, 20, seeded());
  dense.setSize(100, 20);

  expect(field.count).toBeGreaterThan(45);
  expect(field.count).toBeLessThan(70);
  expect(dense.count / field.count).toBeCloseTo(2, 0);

  field.burst();
  for (let frame = 0; frame < 60; frame++) field.step(1 / 60);
  expect(field.count).toBe(0);
});
