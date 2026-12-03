/**
 * @jest-environment jsdom
 */
import {
  caretAt,
  mount,
  pasteText,
  selectRangeFocused,
  sendInput,
  typeText,
} from './inputHostKit';

const IMAGE = '\uFFFC';

afterEach(() => {
  document.body.replaceChildren();
});

function copy(root: HTMLElement): Map<string, string> {
  const event = new Event('copy', { bubbles: true, cancelable: true });
  const written = new Map<string, string>();
  Object.defineProperty(event, 'clipboardData', {
    value: {
      getData: () => '',
      setData: (mime: string, value: string) => written.set(mime, value),
    },
  });
  root.dispatchEvent(event);
  return written;
}

function clickAt(image: Element, clientX: number): void {
  image.dispatchEvent(
    new MouseEvent('click', { bubbles: true, detail: 1, clientX })
  );
}

describe('images in the input', () => {
  it('loads an image as one character drawn as an img', async () => {
    const { host, root } = mount();
    await host.setValue('a ![cat](https://x.dev/c.png) b');

    expect(host.value).toBe(`a ${IMAGE} b`);
    const image = root.querySelector('img')!;
    expect(image.getAttribute('src')).toBe('https://x.dev/c.png');
    expect(image.getAttribute('alt')).toBe('cat');
    expect(host.getMarkdown()).toBe('a ![cat](https://x.dev/c.png) b');
  });

  it('insertImage puts the image at the caret and the caret after it', () => {
    const { host, root, texts, selections } = mount();
    typeText(root, 'ab');
    selectRangeFocused(root, 1, 1);

    host.insertImage('https://x.dev/c.png', 'cat');

    expect(host.value).toBe(`a${IMAGE}b`);
    expect(texts.at(-1)).toBe(`a${IMAGE}b`);
    expect(selections.at(-1)).toEqual({ start: 2, end: 2 });
    expect(host.getMarkdown()).toBe('a![cat](https://x.dev/c.png)b');
    expect(root.querySelectorAll('img')).toHaveLength(1);
  });

  it('insertImage replaces the selection', () => {
    const { host, root } = mount();
    typeText(root, 'abcd');
    selectRangeFocused(root, 1, 3);

    host.insertImage('u', '');

    expect(host.getMarkdown()).toBe('a![](u)d');
  });

  it('keeps two inserted images with one url as two images', () => {
    const { host, root } = mount();
    root.focus();

    host.insertImage('u', 'a');
    host.insertImage('u', 'a');

    expect(host.value).toBe(IMAGE + IMAGE);
    expect(host.getMarkdown()).toBe('![a](u)![a](u)');
    expect(root.querySelectorAll('img')).toHaveLength(2);
  });

  it('removes an image on Backspace after it', async () => {
    const { host, root } = mount();
    await host.setValue('a![cat](u)b');
    root.focus();
    caretAt(root, 2);

    sendInput(root, 'deleteContentBackward');

    expect(host.value).toBe('ab');
    expect(host.getMarkdown()).toBe('ab');
    expect(root.querySelector('img')).toBeNull();
  });

  it('removes an image on Delete before it', async () => {
    const { host, root } = mount();
    await host.setValue('a![cat](u)');
    root.focus();
    caretAt(root, 1);

    sendInput(root, 'deleteContentForward');

    expect(host.getMarkdown()).toBe('a');
  });

  it('keeps the image when text is typed on both sides of it', async () => {
    const { host, root } = mount();
    await host.setValue('![cat](u)');
    root.focus();
    caretAt(root, 0);
    typeText(root, 'x');
    caretAt(root, 2);
    typeText(root, 'y');

    expect(host.value).toBe(`x${IMAGE}y`);
    expect(host.getMarkdown()).toBe('x![cat](u)y');
    expect(root.querySelectorAll('img')).toHaveLength(1);
  });

  it('brings a deleted image back on undo with its url and alt', async () => {
    const { host, root } = mount();
    await host.setValue('a![cat](u)b');
    root.focus();
    caretAt(root, 2);
    sendInput(root, 'deleteContentBackward');

    host.undo();

    expect(host.getMarkdown()).toBe('a![cat](u)b');
    expect(root.querySelector('img')!.getAttribute('alt')).toBe('cat');
  });

  it('takes an inserted image away on undo and puts it back on redo', () => {
    const { host, root } = mount();
    typeText(root, 'ab');
    selectRangeFocused(root, 1, 1);
    host.insertImage('u', 'cat');

    host.undo();
    expect(host.getMarkdown()).toBe('ab');

    host.redo();
    expect(host.getMarkdown()).toBe('a![cat](u)b');
  });

  it('copies an image as its alt text and as markdown', async () => {
    const { host, root } = mount();
    await host.setValue('a ![cat](u) b');
    selectRangeFocused(root, 0, 5);

    const written = copy(root);

    expect(written.get('text/plain')).toBe('a cat b');
    expect(written.get('text/markdown')).toBe('a ![cat](u) b');
  });

  it('pastes an image from the markdown flavor', async () => {
    const { host, root } = mount();
    typeText(root, 'ab');
    selectRangeFocused(root, 1, 1);

    await pasteText(root, '![cat](u)', 'text/markdown');

    expect(host.value).toBe(`a${IMAGE}b`);
    expect(host.getMarkdown()).toBe('a![cat](u)b');
  });

  it('puts the caret before or after an image by the half that was clicked', async () => {
    const { host, root, selections } = mount();
    await host.setValue('a![cat](u)b');
    const image = root.querySelector('img')!;
    image.getBoundingClientRect = () =>
      ({ left: 10, width: 20, top: 0, height: 20 }) as DOMRect;

    clickAt(image, 25);
    expect(selections.at(-1)).toEqual({ start: 2, end: 2 });

    clickAt(image, 15);
    expect(selections.at(-1)).toEqual({ start: 1, end: 1 });
  });

  it('measures a caret after an image at the image edge', async () => {
    const { host, root } = mount();
    await host.setValue('a![cat](u)');
    root.getBoundingClientRect = () =>
      ({ left: 100, top: 100, width: 300, height: 40 }) as DOMRect;
    root.querySelector('img')!.getBoundingClientRect = () =>
      ({ left: 110, right: 130, top: 104, width: 20, height: 20 }) as DOMRect;
    root.focus();
    host.setSelection(2, 2);

    expect(host.caretRect()).toMatchObject({ x: 30, y: 4, height: 20 });
  });

  it('keeps an image when a composition changes the text beside it', async () => {
    const { host, root } = mount();
    await host.setValue('![cat](u)x');
    root.focus();
    caretAt(root, 2);

    root.dispatchEvent(new Event('compositionstart', { bubbles: true }));
    (root.querySelector('span')!.firstChild as Text).data = 'xy';
    root.dispatchEvent(new Event('compositionend', { bubbles: true }));

    expect(host.value).toBe(`${IMAGE}xy`);
    expect(host.getMarkdown()).toBe('![cat](u)xy');
  });
});
