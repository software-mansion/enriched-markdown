import { readFileSync } from 'fs';
import { join } from 'path';
import {
  CODE_BLOCK_ICON_VIEWBOX,
  COPY_ICON_PATH,
  WRAP_ICON_PATH,
} from '../src/web/renderers/codeBlockIcons';

const ANDROID_VIEWS = join(
  __dirname,
  '..',
  'android/src/main/java/com/swmansion/enriched/markdown/views'
);

const ICONS = [
  { name: 'copy', file: 'CopyGlyph.kt', path: COPY_ICON_PATH },
  { name: 'wrap', file: 'WrapGlyph.kt', path: WRAP_ICON_PATH },
];

function capture(source: string, pattern: RegExp, file: string): string {
  const match = source.match(pattern)?.[1];
  if (match === undefined) {
    throw new Error(`${pattern} not found in ${file}`);
  }
  return match;
}

describe.each(ICONS)(
  '$name icon stays in sync between web and Android',
  ({ file, path }) => {
    const android = readFileSync(join(ANDROID_VIEWS, file), 'utf8');

    it('has the same path', () => {
      expect(capture(android, /PATH_DATA\s*=\s*"([^"]+)"/, file)).toBe(path);
    });

    it('has the same viewBox', () => {
      expect(Number(capture(android, /VIEWBOX\s*=\s*([\d.]+)f/, file))).toBe(
        CODE_BLOCK_ICON_VIEWBOX
      );
    });
  }
);
