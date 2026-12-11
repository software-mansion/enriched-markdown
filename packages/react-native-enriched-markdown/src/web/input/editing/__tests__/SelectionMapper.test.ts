/**
 * @jest-environment jsdom
 */
import { DomRenderer } from '../../render/DomRenderer';
import { projectParagraphs } from '../../render/InputProjection';
import { createBlockRange as block } from '../../model/blocks';
import {
  createFormattingRange as range,
  createImageRange as image,
} from '../../model/inlineStyles';
import type { BlockRange } from '../../model/blocks';
import type { FormattingRange } from '../../model/inlineStyles';
import { SelectionMapper, textLengthBefore } from '../SelectionMapper';

function mount(
  text: string,
  formatting: FormattingRange[] = [],
  blocks: BlockRange[] = []
) {
  const root = document.createElement('div');
  document.body.appendChild(root);
  const renderer = new DomRenderer(root);
  renderer.render(projectParagraphs(text, formatting, blocks));
  return { root, mapper: new SelectionMapper(root, renderer) };
}

// Every offset has to survive the trip out to the DOM and back, since that is
// the loop every keystroke runs: the host writes the caret, the browser
// reports it back, and a lossy step there edits the wrong place.
function expectRoundTrip(
  text: string,
  formatting?: FormattingRange[],
  blocks?: BlockRange[]
) {
  const { mapper } = mount(text, formatting, blocks);
  for (let offset = 0; offset <= text.length; offset++) {
    const position = mapper.domPositionFromModelOffset(offset);
    expect(position).not.toBeNull();
    expect(mapper.modelOffsetFromDom(position!.node, position!.offset)).toBe(
      offset
    );
  }
}

describe('SelectionMapper', () => {
  it('round-trips every offset of a plain document', () => {
    expectRoundTrip('hello\nworld');
  });

  it('round-trips every offset across an empty line', () => {
    expectRoundTrip('a\n\nc');
  });

  it('round-trips every offset across run boundaries', () => {
    expectRoundTrip('abcdef', [range('strong', 2, 4), range('em', 3, 5)]);
  });

  it('round-trips every offset across block anchors', () => {
    expectRoundTrip('head\nitem\n', undefined, [
      { ...block('h1', 0, 4), level: 1 },
      block('unordered-list-item', 5, 9),
      { ...block('h2', 10, 10), level: 2 },
    ]);
  });

  it('round-trips every offset of table rows, empty cells included', () => {
    expectRoundTrip('ab\t\tc\n\t\n\nx', undefined, [
      block('table-row', 0, 5),
      block('table-row', 6, 7),
      block('table-row', 8, 8),
    ]);
  });

  it('round-trips every offset of styled table cells', () => {
    expectRoundTrip(
      'ab\tcd',
      [range('strong', 1, 4)],
      [block('table-row', 0, 5)]
    );
  });

  it('resolves the two sides of a cell break to the two cells', () => {
    const { root, mapper } = mount('a\tb', undefined, [
      block('table-row', 0, 3),
    ]);
    const [first, separator, second] = root.firstElementChild!.children;

    expect(mapper.domPositionFromModelOffset(1)).toEqual({
      node: first!.firstChild!.firstChild,
      offset: 1,
    });
    expect(mapper.domPositionFromModelOffset(2)).toEqual({
      node: second!.firstChild!.firstChild,
      offset: 0,
    });
    expect(mapper.modelOffsetFromDom(separator!.firstChild!, 0)).toBe(1);
    expect(mapper.modelOffsetFromDom(separator!.firstChild!, 1)).toBe(2);
  });

  it('maps a point in a filler cell to the end of the row', () => {
    const { root, mapper } = mount('a\tb\nc', undefined, [
      block('table-row', 0, 3),
      block('table-row', 4, 5),
    ]);
    const filler = root.children[1]!.lastElementChild!;

    expect(filler.className).toBe('enrm-cell-filler');
    expect(mapper.modelOffsetFromDom(filler, 0)).toBe(5);
  });

  it('round-trips every offset of a link run carrying a url', () => {
    expectRoundTrip('see here', [range('link', 4, 8, 'https://x.test')]);
  });

  it('maps a position at the document root to a line start', () => {
    const { root, mapper } = mount('ab\ncd');
    expect(mapper.modelOffsetFromDom(root, 0)).toBe(0);
    expect(mapper.modelOffsetFromDom(root, 1)).toBe(3);
    // One past the last line is the legitimate end-of-document position.
    expect(mapper.modelOffsetFromDom(root, 2)).toBe(5);
  });

  it('returns null for a node outside the editor', () => {
    const { mapper } = mount('ab');
    const outside = document.createElement('div');
    outside.textContent = 'elsewhere';
    document.body.appendChild(outside);
    expect(mapper.modelOffsetFromDom(outside.firstChild!, 1)).toBeNull();
  });

  describe('a DOM the projection does not describe', () => {
    let errors: jest.SpyInstance;

    beforeEach(() => {
      errors = jest.spyOn(console, 'error').mockImplementation(() => {});
    });

    afterEach(() => {
      errors.mockRestore();
    });

    // The one way a foreign node gets under the root is an IME writing
    // straight into the DOM. Counting child nodes rather than elements used
    // to shift every line after it, so a caret this file had just written
    // read back as a different line and the next keystroke edited there.
    it('a stray node under the root does not shift the lines', () => {
      const { root, mapper } = mount('hello\nworld');
      root.insertBefore(document.createTextNode('zz'), root.firstChild);

      for (const offset of [0, 3, 5, 6, 9, 11]) {
        const position = mapper.domPositionFromModelOffset(offset);
        expect(
          mapper.modelOffsetFromDom(position!.node, position!.offset)
        ).toBe(offset);
      }
    });

    it('a position inside a stray node maps to null, not to line zero', () => {
      const { root, mapper } = mount('ab\ncd');
      const stray = document.createTextNode('zz');
      root.appendChild(stray);

      expect(mapper.modelOffsetFromDom(stray, 2)).toBeNull();
      expect(errors).toHaveBeenCalled();
    });

    it('a stray node inside a line does not shift the offsets', () => {
      const { root, mapper } = mount('abcd');
      const line = root.firstElementChild!;
      line.insertBefore(document.createTextNode('ZZ'), line.firstChild);

      const position = mapper.domPositionFromModelOffset(2);
      expect(mapper.modelOffsetFromDom(position!.node, position!.offset)).toBe(
        2
      );
    });

    // A browser can leave a <br> behind in a line that has text. Treating it
    // as a run meant the real last span was not last, so the line-end caret
    // fell through to the line start and visibly jumped there on every render.
    it('a trailing <br> does not send the line-end caret to the line start', () => {
      const { root, mapper } = mount('ab\ncd');
      const line = root.firstElementChild!;
      line.appendChild(document.createElement('br'));

      const position = mapper.domPositionFromModelOffset(2);
      expect(position).not.toBeNull();
      expect(mapper.modelOffsetFromDom(position!.node, position!.offset)).toBe(
        2
      );
    });

    it('clamps a text offset past the end of its node', () => {
      const { root, mapper } = mount('ab\ncd');
      const textNode = root.firstElementChild!.firstElementChild!.firstChild!;

      expect(mapper.modelOffsetFromDom(textNode, 99)).toBe(2);
      expect(errors).not.toHaveBeenCalled();
    });

    it('reports a line shorter than the projection claims instead of guessing', () => {
      const { root, mapper } = mount('abcdef');
      root.firstElementChild!.replaceChildren();

      expect(mapper.domPositionFromModelOffset(4)).toBeNull();
      expect(errors).toHaveBeenCalled();
    });
  });
});

describe('textLengthBefore', () => {
  // Every boundary point of a DOM with nested runs, split text nodes, an
  // empty text node, a comment and a `<br>`.
  function boundaryPoints(container: Node): Array<[Node, number]> {
    const points: Array<[Node, number]> = [];
    const visit = (node: Node) => {
      const length =
        node.nodeType === Node.ELEMENT_NODE
          ? node.childNodes.length
          : (node as CharacterData).length;
      for (let offset = 0; offset <= length; offset++) {
        points.push([node, offset]);
      }
      node.childNodes.forEach(visit);
    };
    visit(container);
    return points;
  }

  it('counts what a Range over the same span would', () => {
    const line = document.createElement('div');
    line.innerHTML =
      '<span>ab<b>c<i>de</i></b></span><!--x--><span>f</span><br><span></span>';
    line.querySelector('span')!.appendChild(document.createTextNode(''));
    line.lastElementChild!.append('g', 'hi');
    document.body.appendChild(line);

    for (const [node, offset] of boundaryPoints(line)) {
      const reference = document.createRange();
      reference.setStart(line, 0);
      reference.setEnd(node, offset);
      expect([
        node.nodeName,
        offset,
        textLengthBefore(line, node, offset),
      ]).toEqual([node.nodeName, offset, reference.toString().length]);
    }
  });

  it('counts a point in a text node that is the container itself', () => {
    const text = document.createTextNode('abc');

    expect(textLengthBefore(text, text, 2)).toBe(2);
    expect(textLengthBefore(text, text, 9)).toBe(3);
  });

  it('maps a whole session without creating a Range', () => {
    const { root, mapper } = mount(
      'one two three\n\nfour',
      [range('strong', 4, 7)],
      [block('unordered-list-item', 15, 19)]
    );
    const createRange = jest.spyOn(document, 'createRange');
    try {
      for (let offset = 0; offset <= 19; offset++) {
        const position = mapper.domPositionFromModelOffset(offset)!;
        mapper.modelOffsetFromDom(position.node, position.offset);
        mapper.modelOffsetFromDom(root.firstElementChild!, 1);
      }

      expect(createRange).not.toHaveBeenCalled();
    } finally {
      createRange.mockRestore();
    }
  });
});

describe('SelectionMapper with images', () => {
  it.each([
    ['between text', 'ab\uFFFCcd', [2]],
    ['at the line start', '\uFFFCcd', [0]],
    ['at the line end', 'ab\uFFFC', [2]],
    ['alone on a line', 'a\n\uFFFC\nb', [2]],
    ['next to each other', 'ab\uFFFC\uFFFCcd', [2, 3]],
  ] as const)('round-trips every offset with an image %s', (_, text, at) => {
    expectRoundTrip(
      text,
      at.map((position) => image(position, 'u', 'a'))
    );
  });

  it('puts a caret beside an image in the line, never inside the image', () => {
    const { root, mapper } = mount('ab\uFFFC', [image(2, 'u', 'a')]);
    const line = root.firstElementChild!;

    expect(mapper.domPositionFromModelOffset(3)).toEqual({
      node: line,
      offset: 2,
    });
  });

  it('puts a caret before an image at the end of the text before it', () => {
    const { root, mapper } = mount('ab\uFFFC', [image(2, 'u', 'a')]);

    expect(mapper.domPositionFromModelOffset(2)).toEqual({
      node: root.querySelector('span')!.firstChild,
      offset: 2,
    });
  });

  it('reads a point on the image itself as before or after it', () => {
    const { root, mapper } = mount('ab\uFFFCcd', [image(2, 'u', 'a')]);
    const drawn = root.querySelector('img')!;

    expect(mapper.modelOffsetFromDom(drawn, 0)).toBe(2);
    expect(mapper.modelOffsetFromDom(drawn, 1)).toBe(3);
  });

  it('counts an image inside a foreign wrapper', () => {
    const { root, mapper } = mount('\uFFFCcd', [image(0, 'u', 'a')]);
    const line = root.firstElementChild!;
    const wrapper = document.createElement('b');
    wrapper.appendChild(line.firstChild!);
    line.insertBefore(wrapper, line.firstChild);

    expect(mapper.modelOffsetFromDom(line, 1)).toBe(1);
    expect(mapper.modelOffsetFromDom(wrapper, 1)).toBe(1);
  });
});
