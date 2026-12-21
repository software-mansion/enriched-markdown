/**
 * @jest-environment jsdom
 */
import { InputHost } from '../InputHost';
import type { InputState } from '../InputState';
import {
  caretAt,
  compose,
  dispatchTyping,
  lastState,
  mount,
  pressKey,
  pressTab,
  selectRange,
  selectRangeFocused,
  sendClipboard,
  sendInput,
  styledText,
  typeText,
  pasteText,
} from './inputHostKit';

describe('InputHost', () => {
  afterEach(() => {
    document.body.replaceChildren();
  });

  it('inserts typed text at the caret and reports it', () => {
    const { root, host, texts } = mount();
    typeText(root, 'ab');
    caretAt(root, 1);
    typeText(root, 'X');

    expect(host.value).toBe('aXb');
    expect(texts).toEqual(['ab', 'aXb']);
  });

  it('cancels every input type it does not handle', () => {
    const { root, host } = mount();
    typeText(root, 'ab');

    for (const inputType of ['formatBold', 'insertFromDrop']) {
      const event = new InputEvent('beforeinput', {
        inputType,
        bubbles: true,
        cancelable: true,
      });
      root.dispatchEvent(event);
      expect(event.defaultPrevented).toBe(true);
    }
    expect(host.value).toBe('ab');
  });

  // The browser's own stack holds only the fast path's keystrokes, so it is
  // never let run: the model replays its own instead.
  it('cancels the history input types and replays the model history', () => {
    jest.useFakeTimers();
    const { root, host } = mount();
    typeText(root, 'ab');

    for (const inputType of ['historyUndo', 'historyRedo']) {
      const event = new InputEvent('beforeinput', {
        inputType,
        bubbles: true,
        cancelable: true,
      });
      root.dispatchEvent(event);
      expect(event.defaultPrevented).toBe(true);
      expect(host.value).toBe(inputType === 'historyUndo' ? '' : 'ab');
      // One history input per task (see `historyInput`).
      jest.runAllTimers();
    }
    jest.useRealTimers();
  });

  describe('deleting', () => {
    it('removes one grapheme cluster, not one code point', () => {
      const { root, host } = mount();
      typeText(root, 'a\u{1F468}‍\u{1F469}‍\u{1F467}');
      sendInput(root, 'deleteContentBackward');

      // One press, one visible character: no dangling ZWJ left in the buffer.
      expect(host.value).toBe('a');
    });

    it('removes the word before the caret', () => {
      const { root, host } = mount();
      typeText(root, 'hello brave world');
      sendInput(root, 'deleteWordBackward');

      expect(host.value).toBe('hello brave ');
    });

    it('joins the lines when a word delete has nowhere to go', async () => {
      const { root, host } = mount();
      await pasteText(root, 'ab\ncd');
      caretAt(root, 3);
      sendInput(root, 'deleteWordBackward');

      expect(host.value).toBe('abcd');
    });

    it('removes to the line start', () => {
      const { root, host } = mount();
      typeText(root, 'hello world');
      sendInput(root, 'deleteSoftLineBackward');

      expect(host.value).toBe('');
    });

    it('removes the selection rather than one character', () => {
      const { root, host } = mount();
      typeText(root, 'abcdef');
      selectRange(root, 1, 4);
      sendInput(root, 'deleteContentBackward');

      expect(host.value).toBe('aef');
    });
  });

  describe('the clipboard', () => {
    // The UA writes the clipboard itself and then performs the deletion,
    // whose beforeinput the host cancels. Without taking over both halves a
    // cut copies the text and leaves it in place.
    it('cut writes the selection to the clipboard and removes it', () => {
      const { root, host } = mount();
      typeText(root, 'hello');
      selectRange(root, 0, 5);
      const written = sendClipboard(root, 'cut');

      expect(written.get('text/plain')).toBe('hello');
      expect(host.value).toBe('');
    });

    it('cut with no selection leaves the buffer alone', () => {
      const { root, host } = mount();
      typeText(root, 'hello');
      caretAt(root, 2);
      const written = sendClipboard(root, 'cut');

      expect(written.size).toBe(0);
      expect(host.value).toBe('hello');
    });

    it('paste inserts plain text and normalizes its line endings', async () => {
      const { root, host } = mount();
      typeText(root, 'ab');
      caretAt(root, 1);
      await pasteText(root, 'X\r\nY\rZ');

      expect(host.value).toBe('aX\nY\nZb');
    });

    it('paste keeps a code block mid-line on that line', async () => {
      // A code block is flattened to its lines; the newline md4c closes its
      // last line with is no line break of its own.
      const { root, host } = mount();
      typeText(root, 'AB');
      caretAt(root, 1);
      await pasteText(root, '```\nfenced\n```');

      expect(host.value).toBe('AfencedB');
    });

    it('paste replaces the selection', async () => {
      const { root, host } = mount();
      typeText(root, 'abcdef');
      selectRange(root, 1, 5);
      await pasteText(root, 'X');

      expect(host.value).toBe('aXf');
    });
  });

  describe('composition', () => {
    // The browser owns the DOM through a composition, so the composed text
    // lands without the model seeing it. Left unread, the model and the DOM
    // diverge for good: the text stays on screen while `value` omits it.
    it('reads composed text back out of the DOM', () => {
      const { root, host, texts } = mount();
      typeText(root, 'ab');
      compose(root, 'abko');

      expect(host.value).toBe('abko');
      expect(texts.at(-1)).toBe('abko');
      expect(root.textContent).toBe('abko');
    });

    it('reads back a composition that replaced text', () => {
      const { root, host } = mount();
      typeText(root, 'cafe');
      compose(root, 'café');

      expect(host.value).toBe('café');
    });

    it('stands back while a composition is running', () => {
      const { root, host } = mount();
      typeText(root, 'ab');
      root.dispatchEvent(new Event('compositionstart', { bubbles: true }));
      dispatchTyping(root, 'X');

      expect(host.value).toBe('ab');
    });

    // A composition abandoned by a blur does not always fire compositionend,
    // and a latched flag makes the editor read-only for good.
    it('a blur ends a composition rather than wedging the editor', () => {
      const { root, host } = mount();
      typeText(root, 'ab');
      root.dispatchEvent(new Event('compositionstart', { bubbles: true }));
      root.dispatchEvent(new Event('blur', { bubbles: false }));
      caretAt(root, 2);
      typeText(root, 'c');

      expect(host.value).toBe('abc');
    });
  });

  describe('enter', () => {
    it.each(['insertParagraph', 'insertLineBreak'])(
      'inserts a line break for %s',
      (inputType) => {
        const { root, host } = mount();
        typeText(root, 'ab');
        sendInput(root, inputType);
        typeText(root, 'c');

        expect(host.value).toBe('ab\nc');
      }
    );

    it('splits the line at the caret', () => {
      const { root, host } = mount();
      typeText(root, 'abcd');
      caretAt(root, 2);
      sendInput(root, 'insertParagraph');

      expect(host.value).toBe('ab\ncd');
    });

    it('replaces the selection with the line break', () => {
      const { root, host } = mount();
      typeText(root, 'abcdef');
      selectRange(root, 2, 4);
      sendInput(root, 'insertParagraph');

      expect(host.value).toBe('ab\nef');
    });

    it('continues a list item onto the new line', () => {
      const { root, host, states } = mount();
      typeText(root, 'a');
      host.toggleUnorderedList();
      sendInput(root, 'insertParagraph');
      typeText(root, 'b');

      expect(host.value).toBe('a\nb');
      expect(lastState(states).unorderedList).toEqual({
        isActive: true,
        depth: 0,
      });
    });

    it('keeps both halves in the list when an item is split', () => {
      const { root, host, states } = mount();
      typeText(root, 'ab');
      host.toggleUnorderedList();
      caretAt(root, 1);
      sendInput(root, 'insertParagraph');

      expect(host.value).toBe('a\nb');
      // The caret lands on the second half, which stayed an item.
      expect(lastState(states).unorderedList.isActive).toBe(true);
    });

    it('carries the depth onto the continued item', () => {
      const { root, host, states } = mount();
      typeText(root, 'a');
      host.toggleUnorderedList();
      sendInput(root, 'insertParagraph');
      typeText(root, 'b');
      pressTab(root);
      sendInput(root, 'insertParagraph');
      typeText(root, 'c');

      expect(host.value).toBe('a\nb\nc');
      expect(lastState(states).unorderedList).toEqual({
        isActive: true,
        depth: 1,
      });
    });

    // The way out of a list without reaching for the toolbar: Enter on an
    // item with nothing in it un-lists that item rather than adding a line.
    it('exits an empty list item instead of inserting a line', () => {
      const { root, host, states } = mount();
      typeText(root, 'a');
      host.toggleUnorderedList();
      sendInput(root, 'insertParagraph');
      expect(host.value).toBe('a\n');

      sendInput(root, 'insertParagraph');

      expect(host.value).toBe('a\n');
      expect(lastState(states).unorderedList.isActive).toBe(false);
    });

    it('does not continue a heading', () => {
      const { root, host, states } = mount();
      typeText(root, 'a');
      host.toggleHeading(1);
      sendInput(root, 'insertParagraph');
      typeText(root, 'b');

      expect(host.value).toBe('a\nb');
      expect(lastState(states).heading.isActive).toBe(false);
    });
  });

  describe('tab', () => {
    // Decided 2026-10-20 (review §2.1.5): Tab types a tab outside lists and
    // never starts one; Shift+Tab there is the browser's, so focus can always
    // move back out of the editor (WCAG 2.1.2, no keyboard trap).
    it('types a tab on a plain paragraph, without starting a list', () => {
      const { root, host, states } = mount();
      typeText(root, 'a');

      expect(pressTab(root).defaultPrevented).toBe(true);

      expect(host.value).toBe('a\t');
      expect(lastState(states).unorderedList.isActive).toBe(false);
    });

    it('leaves Shift+Tab outside a list to the browser', () => {
      const { root, host } = mount();
      typeText(root, 'a');

      expect(pressTab(root, true).defaultPrevented).toBe(false);
      expect(host.value).toBe('a');
    });

    it('takes Tab and Shift+Tab on a list line', () => {
      const { root, host } = mount();
      typeText(root, 'a');
      host.toggleUnorderedList();

      expect(pressTab(root).defaultPrevented).toBe(true);
      expect(pressTab(root, true).defaultPrevented).toBe(true);
    });

    it('leaves a Tab an ancestor already handled, or a modified one', () => {
      const { root, host } = mount();
      typeText(root, 'a');
      root.parentElement!.addEventListener(
        'keydown',
        (event) => event.preventDefault(),
        { capture: true, once: true }
      );

      pressTab(root);
      expect(pressKey(root, 'Tab', { ctrlKey: true }).defaultPrevented).toBe(
        false
      );

      expect(host.value).toBe('a');
    });

    it('indents and outdents an item', () => {
      const { root, host, states } = mount();
      typeText(root, 'a');
      host.toggleUnorderedList();
      sendInput(root, 'insertParagraph');
      typeText(root, 'b');

      pressTab(root);
      expect(lastState(states).unorderedList.depth).toBe(1);

      pressTab(root, true);
      expect(lastState(states).unorderedList.depth).toBe(0);
    });

    it('outdenting at depth 0 leaves the list', () => {
      const { root, host, states } = mount();
      typeText(root, 'a');
      host.toggleUnorderedList();

      pressTab(root, true);

      expect(lastState(states).unorderedList.isActive).toBe(false);
    });

    it('leaves a heading alone', () => {
      const { root, host, states } = mount();
      typeText(root, 'a');
      host.toggleHeading(2);

      pressTab(root);

      expect(lastState(states).heading).toEqual({ isActive: true, level: 2 });
      expect(lastState(states).unorderedList.isActive).toBe(false);
    });

    // The IME owns Tab while a composition is open; claiming it there would
    // take the key away from the candidate list.
    it('stands back during a composition', () => {
      const { root, host, states } = mount();
      typeText(root, 'a');
      host.toggleUnorderedList();
      root.dispatchEvent(new Event('compositionstart', { bubbles: true }));

      expect(pressTab(root).defaultPrevented).toBe(false);
      expect(lastState(states).unorderedList.depth).toBe(0);
    });

    it('ignores every other key', () => {
      const { root } = mount();
      const event = new KeyboardEvent('keydown', {
        key: 'a',
        bubbles: true,
        cancelable: true,
      });
      root.dispatchEvent(event);

      expect(event.defaultPrevented).toBe(false);
    });
  });

  // Backspace at the start of an item walks it out of the list one step at a
  // time before it is allowed to merge with the line above, so a press never
  // silently destroys the line break.
  describe('backspace at the start of a list item', () => {
    function twoItemsWithCaretOnTheSecond() {
      const mounted = mount();
      const { root, host } = mounted;
      typeText(root, 'a');
      host.toggleUnorderedList();
      sendInput(root, 'insertParagraph');
      typeText(root, 'b');
      pressTab(root);
      caretAt(root, 2);
      return mounted;
    }

    it('outdents first', () => {
      const { root, host, states } = twoItemsWithCaretOnTheSecond();

      sendInput(root, 'deleteContentBackward');

      expect(host.value).toBe('a\nb');
      expect(lastState(states).unorderedList).toEqual({
        isActive: true,
        depth: 0,
      });
    });

    it('un-lists at depth 0', () => {
      const { root, host, states } = twoItemsWithCaretOnTheSecond();

      sendInput(root, 'deleteContentBackward');
      caretAt(root, 2);
      sendInput(root, 'deleteContentBackward');

      expect(host.value).toBe('a\nb');
      expect(lastState(states).unorderedList.isActive).toBe(false);
    });

    it('merges the lines once out of the list', () => {
      const { root, host } = twoItemsWithCaretOnTheSecond();

      sendInput(root, 'deleteContentBackward');
      caretAt(root, 2);
      sendInput(root, 'deleteContentBackward');
      caretAt(root, 2);
      sendInput(root, 'deleteContentBackward');

      expect(host.value).toBe('ab');
    });

    it('deletes a character normally when the caret is not at the start', () => {
      const { root, host, states } = twoItemsWithCaretOnTheSecond();
      caretAt(root, 3);

      sendInput(root, 'deleteContentBackward');

      expect(host.value).toBe('a\n');
      expect(lastState(states).unorderedList.depth).toBe(1);
    });

    it('removes a selection rather than outdenting', () => {
      const { root, host } = twoItemsWithCaretOnTheSecond();
      selectRange(root, 2, 3);

      sendInput(root, 'deleteContentBackward');

      expect(host.value).toBe('a\n');
    });
  });

  describe('quotes', () => {
    it('toggles a quote and reports it', () => {
      const { root, host, states } = mount();
      typeText(root, 'a');

      host.toggleBlockquote();
      expect(lastState(states).blockquote).toEqual({ isActive: true });
      expect(host.getMarkdown()).toBe('> a');

      host.toggleBlockquote();
      expect(lastState(states).blockquote).toEqual({ isActive: false });
      expect(host.getMarkdown()).toBe('a');
    });

    it('continues a quote onto the new line', () => {
      const { root, host, states } = mount();
      typeText(root, 'a');
      host.toggleBlockquote();
      sendInput(root, 'insertParagraph');
      typeText(root, 'b');

      expect(host.value).toBe('a\nb');
      expect(lastState(states).blockquote.isActive).toBe(true);
      expect(host.getMarkdown()).toBe('> a\n> b');
    });

    it('ends the quote on Enter on an empty quote line', () => {
      const { root, host, states } = mount();
      typeText(root, 'a');
      host.toggleBlockquote();
      sendInput(root, 'insertParagraph');

      sendInput(root, 'insertParagraph');

      expect(host.value).toBe('a\n');
      expect(lastState(states).blockquote.isActive).toBe(false);
    });

    it('ends the quote on Backspace at the line start, then merges', () => {
      const { root, host, states } = mount();
      typeText(root, 'a');
      host.toggleBlockquote();
      sendInput(root, 'insertParagraph');
      typeText(root, 'b');
      caretAt(root, 2);

      sendInput(root, 'deleteContentBackward');
      expect(host.value).toBe('a\nb');
      expect(lastState(states).blockquote.isActive).toBe(false);
      expect(host.getMarkdown()).toBe('> a\n\nb');

      caretAt(root, 2);
      sendInput(root, 'deleteContentBackward');
      expect(host.value).toBe('ab');
    });

    it('clears an empty last quote line when everything is selected', () => {
      const { root, host } = mount();
      typeText(root, 'a');
      host.toggleBlockquote();
      sendInput(root, 'insertParagraph');
      expect(host.getMarkdown()).toBe('> a\n>');
      selectRangeFocused(root, 0, 2);

      host.toggleBlockquote();

      expect(host.getMarkdown()).toBe('a\n');
    });

    it('takes the line of a list item', () => {
      const { root, host, states } = mount();
      typeText(root, 'a');
      host.toggleUnorderedList();

      host.toggleBlockquote();

      expect(lastState(states).unorderedList.isActive).toBe(false);
      expect(host.getMarkdown()).toBe('> a');
    });
  });

  describe('admonitions', () => {
    it('toggles an admonition and reports its type', () => {
      const { root, host, states } = mount();
      typeText(root, 'a');

      host.toggleAdmonition('warning');
      expect(lastState(states).admonition).toEqual({
        isActive: true,
        type: 'warning',
      });
      expect(lastState(states).blockquote).toEqual({ isActive: false });
      expect(host.getMarkdown()).toBe('> [!WARNING]\n> a');

      host.toggleAdmonition('warning');
      expect(lastState(states).admonition).toEqual({
        isActive: false,
        type: 'note',
      });
      expect(host.getMarkdown()).toBe('a');
    });

    it('switches the type in one call', () => {
      const { root, host, states } = mount();
      typeText(root, 'a');
      host.toggleAdmonition('note');

      host.toggleAdmonition('tip');

      expect(lastState(states).admonition).toEqual({
        isActive: true,
        type: 'tip',
      });
      expect(host.getMarkdown()).toBe('> [!TIP]\n> a');
    });

    it('turns a quote into an admonition and back', () => {
      const { root, host, states } = mount();
      typeText(root, 'a');
      host.toggleBlockquote();

      host.toggleAdmonition('caution');
      expect(host.getMarkdown()).toBe('> [!CAUTION]\n> a');

      host.toggleBlockquote();
      expect(lastState(states).admonition.isActive).toBe(false);
      expect(host.getMarkdown()).toBe('> a');
    });

    it('continues an admonition onto the new line', () => {
      const { root, host, states } = mount();
      typeText(root, 'a');
      host.toggleAdmonition('important');
      sendInput(root, 'insertParagraph');
      typeText(root, 'b');

      expect(host.value).toBe('a\nb');
      expect(lastState(states).admonition).toEqual({
        isActive: true,
        type: 'important',
      });
      expect(host.getMarkdown()).toBe('> [!IMPORTANT]\n> a\n> b');
    });

    it('ends the admonition on Enter on an empty line', () => {
      const { root, host, states } = mount();
      typeText(root, 'a');
      host.toggleAdmonition('note');
      sendInput(root, 'insertParagraph');

      sendInput(root, 'insertParagraph');

      expect(host.value).toBe('a\n');
      expect(lastState(states).admonition.isActive).toBe(false);
      expect(host.getMarkdown()).toBe('> [!NOTE]\n> a\n');
    });

    it('ends the admonition on Backspace at the line start, then merges', () => {
      const { root, host, states } = mount();
      typeText(root, 'a');
      host.toggleAdmonition('note');
      sendInput(root, 'insertParagraph');
      typeText(root, 'b');
      caretAt(root, 2);

      sendInput(root, 'deleteContentBackward');
      expect(host.value).toBe('a\nb');
      expect(lastState(states).admonition.isActive).toBe(false);
      expect(host.getMarkdown()).toBe('> [!NOTE]\n> a\n\nb');

      caretAt(root, 2);
      sendInput(root, 'deleteContentBackward');
      expect(host.value).toBe('ab');
    });

    it('loads admonitions without their type line and writes them back', async () => {
      const { root, host, states } = mount();

      await host.setValue('> [!NOTE]\n> a\n\n> [!TIP]\n> b\n\n> c');

      expect(host.value).toBe('a\nb\nc');
      expect(
        [...root.children].map((line) => {
          const { block, admonition } = (line as HTMLElement).dataset;
          return `${block}:${admonition ?? '-'}`;
        })
      ).toEqual(['admonition:note', 'admonition:tip', 'blockquote:-']);
      expect(host.getMarkdown()).toBe('> [!NOTE]\n> a\n\n> [!TIP]\n> b\n\n> c');
      selectRangeFocused(root, 2, 2);
      expect(lastState(states).admonition).toEqual({
        isActive: true,
        type: 'tip',
      });
    });

    it('keeps a typed marker as text', () => {
      const { root, host } = mount();
      typeText(root, '[!NOTE]');
      host.toggleBlockquote();

      expect(host.getMarkdown()).toBe('> \\[!NOTE\\]');
    });
  });

  describe('code blocks', () => {
    function codeLines(...lines: string[]) {
      const mounted = mount();
      typeText(mounted.root, lines[0]!);
      mounted.host.toggleCodeBlock();
      for (const line of lines.slice(1)) {
        sendInput(mounted.root, 'insertParagraph');
        typeText(mounted.root, line);
      }
      return mounted;
    }

    it('toggles a code block and reports it', () => {
      const { root, host, states } = mount();
      typeText(root, 'a');

      host.toggleCodeBlock();
      expect(lastState(states).codeBlock).toEqual({
        isActive: true,
        language: '',
      });
      expect(host.getMarkdown()).toBe('```\na\n```');
      expect(root.firstElementChild!.getAttribute('data-block')).toBe(
        'code-block'
      );

      host.toggleCodeBlock();
      expect(lastState(states).codeBlock).toEqual({
        isActive: false,
        language: '',
      });
      expect(host.getMarkdown()).toBe('a');
    });

    it('continues a code block onto the new line', () => {
      const { host, states } = codeLines('a', 'b');

      expect(host.value).toBe('a\nb');
      expect(lastState(states).codeBlock.isActive).toBe(true);
      expect(host.getMarkdown()).toBe('```\na\nb\n```');
    });

    it('ends the block on Enter on its empty last line', () => {
      const { root, host, states } = codeLines('a', '');

      sendInput(root, 'insertParagraph');

      expect(host.value).toBe('a\n');
      expect(lastState(states).codeBlock.isActive).toBe(false);
      expect(host.getMarkdown()).toBe('```\na\n```\n');
    });

    it('keeps an empty line that has code below it', async () => {
      const { root, host, states } = mount();
      await host.setValue('```\na\n\nb\n```');
      selectRangeFocused(root, 2, 2);

      sendInput(root, 'insertParagraph');

      expect(host.value).toBe('a\n\n\nb');
      expect(lastState(states).codeBlock.isActive).toBe(true);
      expect(host.getMarkdown()).toBe('```\na\n\n\nb\n```');
    });

    it('turns the first line into a paragraph on Backspace at its start', () => {
      const { root, host, states } = codeLines('a', 'b');
      caretAt(root, 0);

      sendInput(root, 'deleteContentBackward');

      expect(host.value).toBe('a\nb');
      expect(lastState(states).codeBlock.isActive).toBe(false);
      expect(host.getMarkdown()).toBe('a\n```\nb\n```');
    });

    it('joins any other line with the one above on Backspace', () => {
      const { root, host, states } = codeLines('a', 'b');
      caretAt(root, 2);

      sendInput(root, 'deleteContentBackward');

      expect(host.value).toBe('ab');
      expect(lastState(states).codeBlock.isActive).toBe(true);
    });

    it('takes the line of a list item', () => {
      const { root, host, states } = mount();
      typeText(root, 'a');
      host.toggleUnorderedList();

      host.toggleCodeBlock();

      expect(lastState(states).unorderedList.isActive).toBe(false);
      expect(host.getMarkdown()).toBe('```\na\n```');
    });

    it('drops the styles of the lines it takes', () => {
      const { root, host } = mount();
      typeText(root, 'abcd');
      selectRangeFocused(root, 1, 3);
      host.toggleBold();

      host.toggleCodeBlock();

      expect(styledText(root, 'strong')).toEqual([]);
      host.toggleCodeBlock();
      expect(host.getMarkdown()).toBe('abcd');
    });

    it('takes no inline style', () => {
      const { root, host, states } = codeLines('ab');

      host.toggleBold();
      typeText(root, 'c');
      selectRangeFocused(root, 0, 2);
      host.toggleItalic();

      expect(lastState(states).bold.isActive).toBe(false);
      expect(styledText(root, 'strong')).toEqual([]);
      expect(styledText(root, 'em')).toEqual([]);
    });

    it('styles only the other lines of a selection', () => {
      const { root, host } = codeLines('ab');
      sendInput(root, 'insertParagraph');
      sendInput(root, 'insertParagraph');
      typeText(root, 'cd');
      selectRangeFocused(root, 0, 5);

      host.toggleBold();
      expect(styledText(root, 'strong')).toEqual(['cd']);

      host.toggleBold();
      expect(styledText(root, 'strong')).toEqual([]);
    });

    it('drops the styles of a line joined to a code line', () => {
      const { root, host } = codeLines('a');
      sendInput(root, 'insertParagraph');
      sendInput(root, 'insertParagraph');
      host.toggleBold();
      typeText(root, 'b');
      expect(styledText(root, 'strong')).toEqual(['b']);
      caretAt(root, 2);

      sendInput(root, 'deleteContentBackward');

      expect(host.value).toBe('ab');
      expect(styledText(root, 'strong')).toEqual([]);
    });

    it('keeps the language of a loaded block on new lines', async () => {
      const { root, host } = mount();
      await host.setValue('```swift\nlet a = 1\n```');
      selectRangeFocused(root, host.value.length, host.value.length);

      sendInput(root, 'insertParagraph');
      typeText(root, 'let b = 2');

      expect(host.getMarkdown()).toBe('```swift\nlet a = 1\nlet b = 2\n```');
    });

    it('keeps the language through an undo', async () => {
      const { root, host } = mount();
      await host.setValue('```swift\nlet a = 1\n```');
      selectRangeFocused(root, 0, 0);

      host.toggleCodeBlock();
      expect(host.getMarkdown()).toBe('let a = 1');
      host.undo();

      expect(host.getMarkdown()).toBe('```swift\nlet a = 1\n```');
    });

    it('pastes text as it is', async () => {
      const { root, host } = codeLines('a');

      await pasteText(root, '**b**\n# c\n- d');

      expect(host.value).toBe('a**b**\n# c\n- d');
      expect(host.getMarkdown()).toBe('```\na**b**\n# c\n- d\n```');
    });

    it('keeps the rest of the line in the block after a pasted line break', async () => {
      const { root, host } = mount();
      await host.setValue('```\nab\n```');
      selectRangeFocused(root, 1, 1);

      await pasteText(root, 'x\n');

      expect(host.value).toBe('ax\nb');
      expect(host.getMarkdown()).toBe('```\nax\nb\n```');
    });

    it('drops the styles a paste joins onto a code line', async () => {
      const { root, host } = mount();
      await host.setValue('```\ncode\n```\n**bold**');
      selectRangeFocused(root, 2, 7);

      await pasteText(root, 'x\n');

      expect(host.value).toBe('cox\nld');
      expect(styledText(root, 'strong')).toEqual([]);
      expect(host.getMarkdown()).toBe('```\ncox\nld\n```');
    });

    it('takes a lone line break as text on its empty last line', async () => {
      const pasted = codeLines('a', '');
      await pasteText(pasted.root, '\n');
      expect(pasted.host.value).toBe('a\n\n');
      expect(lastState(pasted.states).codeBlock.isActive).toBe(true);

      const inserted = codeLines('a', '');
      await inserted.host.insertText('\n');
      expect(inserted.host.getMarkdown()).toBe('```\na\n\n\n```');
    });

    it('drops the styles of a line that Enter moves into the block', async () => {
      const { root, host, states } = mount();
      await host.setValue('```\na\n```\n**bc**');
      selectRangeFocused(root, 1, 3);

      sendInput(root, 'insertParagraph');

      expect(host.value).toBe('a\nc');
      expect(styledText(root, 'strong')).toEqual([]);
      expect(lastState(states).bold.isActive).toBe(false);
      host.toggleCodeBlock();
      expect(host.getMarkdown()).toBe('```\na\n```\nc');
    });

    it('drops a style turned on at the caret when an insert lands in a block', async () => {
      const inserted = mount();
      inserted.root.focus();
      inserted.host.toggleBold();
      await inserted.host.insertText('```js\na\n```');
      expect(lastState(inserted.states).bold.isActive).toBe(false);
      expect(lastState(inserted.states).codeBlock.isActive).toBe(true);

      const joined = codeLines('a', '');
      sendInput(joined.root, 'insertParagraph');
      joined.host.toggleBold();
      sendInput(joined.root, 'deleteContentBackward');
      expect(joined.host.value).toBe('a');
      expect(lastState(joined.states).bold.isActive).toBe(false);
    });

    it('pastes the plain text of a copy, not its markdown', async () => {
      const { root, host } = codeLines('a');
      const event = new Event('paste', { bubbles: true, cancelable: true });
      Object.defineProperty(event, 'clipboardData', {
        value: {
          getData: (type: string) => (type === 'text/markdown' ? '**b**' : 'b'),
          setData: () => {},
        },
      });

      root.dispatchEvent(event);

      expect(host.value).toBe('ab');
    });

    it('loads a pasted code block with its language', async () => {
      const { root, host } = mount();

      await pasteText(root, '```js\na\n```');

      expect(host.value).toBe('a');
      expect(host.getMarkdown()).toBe('```js\na\n```');
    });

    it('inserts a tab on Tab', () => {
      const { root, host } = codeLines('a');

      pressTab(root);

      expect(host.value).toBe('a\t');
      expect(host.getMarkdown()).toBe('```\na\t\n```');
    });
  });

  describe('inline style commands', () => {
    it('styles the characters typed after a caret toggle', () => {
      const { root, host } = mount();
      typeText(root, 'ab');
      host.toggleBold();
      typeText(root, 'cd');

      expect(host.value).toBe('abcd');
      expect(styledText(root, 'strong')).toEqual(['cd']);
    });

    it('styles the selection directly', () => {
      const { root, host, states } = mount();
      typeText(root, 'abcd');
      selectRangeFocused(root, 1, 3);
      host.toggleBold();

      expect(styledText(root, 'strong')).toEqual(['bc']);
      expect(lastState(states).bold.isActive).toBe(true);
    });

    it('carries a pending removal into the next keystroke', () => {
      const { root, host } = mount();
      typeText(root, 'ab');
      host.toggleBold();
      typeText(root, 'cd');
      host.toggleBold();
      typeText(root, 'ef');

      expect(styledText(root, 'strong')).toEqual(['cd']);
    });

    it.each([
      ['toggleItalic', 'em'],
      ['toggleUnderline', 'underline'],
      ['toggleStrikethrough', 'strikethrough'],
      ['toggleSpoiler', 'spoiler'],
    ] as const)('%s styles the selection', (method, style) => {
      const { root, host } = mount();
      typeText(root, 'abcd');
      selectRangeFocused(root, 1, 3);
      host[method]();

      expect(styledText(root, style)).toEqual(['bc']);
    });

    // A caret moved by the user abandons the toggle they never used, however
    // soon after the last keystroke it moves. The echo of the host's own
    // caret write maps back to the offsets already held and never reaches the
    // reset, so no time window is needed to tell the two apart.
    describe('a pending toggle across a selection change', () => {
      it('is abandoned by a selection change right after an edit', () => {
        const { root, host } = mount();
        typeText(root, 'abcd');
        host.toggleBold();
        selectRangeFocused(root, 2, 2);
        typeText(root, 'X');

        expect(styledText(root, 'strong')).toEqual([]);
      });

      it('survives the echo of its own caret write', () => {
        const { root, host } = mount();
        root.focus();
        typeText(root, 'abcd');
        host.toggleBold();
        document.dispatchEvent(new Event('selectionchange'));
        typeText(root, 'X');

        expect(styledText(root, 'strong')).toEqual(['X']);
      });

      it('inherits the run the caret lands in', () => {
        const { root, host } = mount();
        typeText(root, 'abcd');
        selectRangeFocused(root, 1, 3);
        host.toggleBold();
        selectRangeFocused(root, 3, 3);
        typeText(root, 'X');

        expect(styledText(root, 'strong')).toEqual(['bcX']);
      });
    });

    it('reports the style in the state it emits', () => {
      const { root, host, states } = mount();
      typeText(root, 'ab');
      host.toggleBold();

      expect(lastState(states).bold.isActive).toBe(true);
    });
  });

  describe('the state event', () => {
    it('reports a block command', () => {
      const { root, host, states } = mount();
      typeText(root, 'a');
      host.toggleHeading(3);

      expect(lastState(states).heading).toEqual({ isActive: true, level: 3 });

      host.toggleHeading(3);
      expect(lastState(states).heading).toEqual({ isActive: false, level: 0 });
    });

    it('reports a list command', () => {
      const { root, host, states } = mount();
      typeText(root, 'a');

      host.toggleOrderedList();
      expect(lastState(states).orderedList.isActive).toBe(true);

      host.toggleUnorderedList();
      expect(lastState(states).orderedList.isActive).toBe(false);
      expect(lastState(states).unorderedList.isActive).toBe(true);
    });

    // Every keystroke builds a state, so without the equality check a
    // consumer would re-render on each character for a state that never
    // changed.
    it('fires only when the state actually changes', () => {
      const { root, states } = mount();
      typeText(root, 'a');
      typeText(root, 'b');
      typeText(root, 'c');

      expect(states).toHaveLength(1);
    });

    it('fires again once the state differs', () => {
      const { root, host, states } = mount();
      typeText(root, 'a');
      const before = states.length;

      host.toggleBold();

      expect(states.length).toBe(before + 1);
    });

    it('stays quiet through an import', async () => {
      const { host, states } = mount();
      await host.importValue('# hello');

      expect(states).toEqual([]);
    });
  });

  describe('the host element', () => {
    it('leaves spellcheck to the browser unless asked', () => {
      const { root } = mount();
      expect(root.hasAttribute('spellcheck')).toBe(false);
    });

    it('turns spellcheck off on request', () => {
      const { root } = mount({ spellCheck: false });
      expect(root.getAttribute('spellcheck')).toBe('false');
    });

    it("keeps a consumer's own role", () => {
      const root = document.createElement('div');
      root.setAttribute('role', 'presentation');
      document.body.appendChild(root);
      const host = new InputHost(root);

      expect(root.getAttribute('role')).toBe('presentation');
      // Not ours to set, so not ours to remove either.
      host.destroy();
      expect(root.getAttribute('role')).toBe('presentation');
    });

    it('defaults role and aria-multiline when the node has none', () => {
      const { root } = mount();
      expect(root.getAttribute('role')).toBe('textbox');
      expect(root.getAttribute('aria-multiline')).toBe('true');
    });

    // A consumer that owns the node and keeps it would otherwise hand the
    // user a contentEditable with no model behind it.
    it('destroy leaves nothing editable behind', () => {
      const { root, host } = mount({ spellCheck: false });
      typeText(root, 'ab');
      host.destroy();

      expect(root.hasAttribute('contenteditable')).toBe(false);
      expect(root.hasAttribute('spellcheck')).toBe(false);
      expect(root.hasAttribute('data-gramm')).toBe(false);
      expect(root.childNodes).toHaveLength(0);
      expect(root.className).toBe('');
    });

    it('destroy stops routing events', () => {
      const { root, host } = mount();
      typeText(root, 'ab');
      host.destroy();
      dispatchTyping(root, 'c');

      expect(host.value).toBe('ab');
    });

    it('destroy twice is a no-op', () => {
      const { root, host } = mount();
      host.destroy();
      expect(() => host.destroy()).not.toThrow();
      expect(root.hasAttribute('contenteditable')).toBe(false);
    });
  });
});

// Review §2.2.8 and §2.1.6.
describe('what the host hands out and leaves behind', () => {
  it('emits copies a consumer can keep or change', async () => {
    const selections: Array<{ start: number; end: number }> = [];
    const states: InputState[] = [];
    const root = document.createElement('div');
    document.body.appendChild(root);
    const host = new InputHost(root, {
      onChangeSelection: (selection) => selections.push(selection),
      onChangeState: (state) => states.push(state),
    });
    await host.insertText('abc');
    host.setSelection(1, 1);

    selections.at(-1)!.start = 0;
    await host.insertText('X');
    states.at(-1)!.bold.isActive = true;

    expect(host.value).toBe('aXbc');
    // Were the emitted state the host's own record, the edit above would
    // make a real "bold on" look already sent, and it would be swallowed.
    const emitted = states.length;
    host.toggleBold();
    expect(states.length).toBe(emitted + 1);
    expect(states.at(-1)!.bold.isActive).toBe(true);
    host.destroy();
  });

  it('takes back role and aria-multiline only when it set them', () => {
    const own = document.createElement('div');
    new InputHost(own).destroy();
    expect(own.hasAttribute('role')).toBe(false);
    expect(own.hasAttribute('aria-multiline')).toBe(false);

    const theirs = document.createElement('div');
    theirs.setAttribute('role', 'combobox');
    new InputHost(theirs).destroy();
    expect(theirs.getAttribute('role')).toBe('combobox');
  });
});
