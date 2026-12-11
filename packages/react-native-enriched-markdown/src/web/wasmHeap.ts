/* eslint-disable no-bitwise -- heap addresses */
import { getLoadedModule } from './parseMarkdown';
import type { Md4cModule } from './wasm/md4c';

export function loadedModule(): Md4cModule {
  const module = getLoadedModule();
  if (module === null) {
    throw new Error('The markdown core is not loaded');
  }
  return module;
}

export function allocate(module: Md4cModule, bytes: number): number {
  // malloc(0) may return null, which the C++ side reads as an empty buffer.
  const pointer = module._malloc(Math.max(bytes, 8));
  if (pointer === 0) {
    throw new Error('The markdown core is out of memory');
  }
  return pointer;
}

// Re-reads the heap view after the allocation, which may have grown it.
export function writeUnits(module: Md4cModule, text: string): number {
  const pointer = allocate(module, text.length * 2);
  const units = module.HEAPU16;
  const start = pointer >> 1;
  for (let index = 0; index < text.length; index++) {
    units[start + index] = text.charCodeAt(index);
  }
  return pointer;
}
