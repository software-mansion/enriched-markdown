/**
 * @jest-environment jsdom
 */
import {
  caretAt,
  lastState,
  mount,
  pasteText,
  selectRangeFocused,
  sendClipboard,
  sendInput,
  typeText,
} from './inputHostKit';
import type { InputHost } from '../InputHost';
import { HORIZONTAL_RULE_PLACEHOLDER as RULE } from '../../model/blocks';

afterEach(() => {
  document.body.replaceChildren();
});

function line(root: HTMLElement, index: number): HTMLElement {
  return root.children[index] as HTMLElement;
}

function ruleLines(root: HTMLElement): number[] {
  return [...root.children].flatMap((element, index) =>
    (element as HTMLElement).dataset.block === 'horizontal-rule' ? [index] : []
  );
}

// What the input saves loads back as the same text and rules.
async function expectRoundTrip(host: InputHost): Promise<void> {
  const { host: reloaded, root } = mount();
  await reloaded.setValue(host.getMarkdown());
  expect(reloaded.value).toBe(host.value);
  expect(reloaded.getMarkdown()).toBe(host.getMarkdown());
  root.remove();
}

describe('horizontal rules in the input', () => {
  describe('loading', () => {
    it('draws a loaded rule as a line holding only its mark', async () => {
      const { host, root } = mount();
      await host.setValue('a\n\n---\n\nb');

      expect(host.value).toBe(`a\n${RULE}\n\nb`);
      expect(ruleLines(root)).toEqual([1]);
      const rule = line(root, 1);
      expect(rule.childNodes).toHaveLength(1);
      const mark = rule.firstChild as HTMLImageElement;
      expect(mark.nodeName).toBe('IMG');
      expect(mark.className).toBe('enrm-rule-mark');
      expect(mark.hasAttribute('src')).toBe(false);
      expect(mark.alt).toBe('');
      expect(host.getMarkdown()).toBe('a\n\n---\n\nb');
    });

    it('loads every rule spelling and saves it as ---', async () => {
      const { host } = mount();
      await host.setValue('***\n\n___\n\n* * *');

      expect(host.getMarkdown()).toBe('---\n\n---\n\n---');
    });
  });

  describe('pasting', () => {
    it('makes a rule of --- pasted as plain text', async () => {
      const { host, root, markdowns } = mount();
      root.focus();

      await pasteText(root, '---');

      expect(host.value).toBe(RULE);
      expect(ruleLines(root)).toEqual([0]);
      expect(markdowns.at(-1)).toBe('---');
    });

    it('keeps a heading on both sides of a rule pasted mid-line', async () => {
      const { host, root, selections } = mount();
      await host.setValue('# abcd');
      root.focus();
      caretAt(root, 2);

      await pasteText(root, '---');

      expect(host.value).toBe(`ab\n${RULE}\ncd`);
      expect(ruleLines(root)).toEqual([1]);
      expect(selections.at(-1)).toEqual({ start: 5, end: 5 });
      expect(host.getMarkdown()).toBe('# ab\n---\n# cd');
      await expectRoundTrip(host);
    });

    it('continues a ticked task unticked after a rule pasted mid-line', async () => {
      const { host, root } = mount();
      await host.setValue('- [x] abcd');
      root.focus();
      caretAt(root, 2);

      await pasteText(root, '---');

      expect(host.getMarkdown()).toBe('- [x] ab\n---\n- [ ] cd');
    });

    it('keeps the line ticked when a rule is pasted at its start', async () => {
      const { host, root } = mount();
      await host.setValue('- [x] ab');
      root.focus();
      caretAt(root, 0);

      await pasteText(root, '---');

      expect(host.value).toBe(`${RULE}\nab`);
      expect(host.getMarkdown()).toBe('---\n- [x] ab');
    });

    it('continues a list item after a rule inserted with insertText', async () => {
      const { host, root } = mount();
      await host.setValue('1. abcd');
      selectRangeFocused(root, 2, 2);

      await host.insertText('x\n\n---');

      expect(host.value).toBe(`abx\n${RULE}\ncd`);
      expect(ruleLines(root)).toEqual([1]);
      expect(host.getMarkdown()).toBe('1. abx\n---\n1. cd');
    });

    it('splits plain text pasted onto a rule line off it', async () => {
      const { host, root, selections } = mount();
      await host.setValue('---');
      root.focus();
      caretAt(root, 1);

      await pasteText(root, '**hi**');

      expect(host.value).toBe(`${RULE}\nhi`);
      expect(selections.at(-1)).toEqual({ start: 4, end: 4 });
      expect(host.getMarkdown()).toBe('---\n**hi**');
    });

    it('pastes the markdown flavor with its rules', async () => {
      const { host, root } = mount();
      root.focus();

      await pasteText(root, 'a\n\n---\n\nb', 'text/markdown');

      expect(ruleLines(root)).toEqual([1]);
      expect(host.getMarkdown()).toBe('a\n\n---\n\nb');
    });
  });

  describe('typing beside a rule', () => {
    it('moves text typed after the rule to a line below', async () => {
      const { host, root, selections } = mount();
      await host.setValue('---');
      root.focus();
      caretAt(root, 1);

      typeText(root, 'x');

      expect(host.value).toBe(`${RULE}\nx`);
      expect(ruleLines(root)).toEqual([0]);
      expect(selections.at(-1)).toEqual({ start: 3, end: 3 });

      typeText(root, 'y');
      expect(host.value).toBe(`${RULE}\nxy`);
      expect(host.getMarkdown()).toBe('---\nxy');
    });

    it('moves text typed before the rule to a line above', async () => {
      const { host, root, selections } = mount();
      await host.setValue('---');
      root.focus();
      caretAt(root, 0);

      typeText(root, 'x');

      expect(host.value).toBe(`x\n${RULE}`);
      expect(ruleLines(root)).toEqual([1]);
      expect(selections.at(-1)).toEqual({ start: 1, end: 1 });
      expect(host.getMarkdown()).toBe('x\n\n---');
    });

    it('opens an empty line below on Return after the rule', async () => {
      const { host, root, selections } = mount();
      await host.setValue('---');
      root.focus();
      caretAt(root, 1);

      sendInput(root, 'insertParagraph');

      expect(host.value).toBe(`${RULE}\n`);
      expect(ruleLines(root)).toEqual([0]);
      expect(selections.at(-1)).toEqual({ start: 2, end: 2 });
    });

    it('opens an empty line above on Return before the rule', async () => {
      const { host, root, selections } = mount();
      await host.setValue('---');
      root.focus();
      caretAt(root, 0);

      sendInput(root, 'insertParagraph');

      expect(host.value).toBe(`\n${RULE}`);
      expect(ruleLines(root)).toEqual([1]);
      expect(selections.at(-1)).toEqual({ start: 1, end: 1 });
    });

    it('undoes the typing and its split in one step', async () => {
      const { host, root } = mount();
      await host.setValue('---');
      root.focus();
      caretAt(root, 1);
      typeText(root, 'x');

      host.undo();
      expect(host.value).toBe(RULE);
      expect(ruleLines(root)).toEqual([0]);

      host.redo();
      expect(host.value).toBe(`${RULE}\nx`);
      expect(ruleLines(root)).toEqual([0]);
    });

    it('splits text composed beside the rule when the composition ends', async () => {
      const { host, root } = mount();
      await host.setValue('---');
      root.focus();
      caretAt(root, 1);

      root.dispatchEvent(new Event('compositionstart', { bubbles: true }));
      const composed = document.createTextNode('か');
      line(root, 0).appendChild(composed);
      document.getSelection()!.collapse(composed, 1);
      root.dispatchEvent(
        new InputEvent('input', { isComposing: true, bubbles: true })
      );
      expect(host.value).toBe(`${RULE}か`);
      root.dispatchEvent(new Event('compositionend', { bubbles: true }));

      expect(host.value).toBe(`${RULE}\nか`);
      expect(ruleLines(root)).toEqual([0]);
      expect(host.getMarkdown()).toBe('---\nか');
    });
  });

  describe('deleting', () => {
    it('removes the rule on Backspace after it', async () => {
      const { host, root } = mount();
      await host.setValue('a\n\n---\n\nb');
      root.focus();
      caretAt(root, 3);

      sendInput(root, 'deleteContentBackward');

      expect(host.value).toBe('a\n\n\nb');
      expect(ruleLines(root)).toEqual([]);
      expect(host.getMarkdown()).not.toContain('---');
    });

    it('removes the rule line on Backspace at the start of the line below', async () => {
      const { host, root, selections } = mount();
      await host.setValue('a\n\n---\n# b');
      root.focus();
      const start = host.value.indexOf('b');
      caretAt(root, start);

      sendInput(root, 'deleteContentBackward');

      expect(host.value).toBe('a\nb');
      expect(ruleLines(root)).toEqual([]);
      expect(selections.at(-1)).toEqual({ start: 2, end: 2 });
      expect(host.getMarkdown()).toBe('a\n# b');
    });

    it('removes the rule line on Delete at the end of the line above', async () => {
      const { host, root, selections } = mount();
      await host.setValue('# a\n\n---\n\nb');
      selectRangeFocused(root, 1, 1);
      sendInput(root, 'deleteContentForward');
      expect(host.value).toBe(`a\n${RULE}\n\nb`);

      sendInput(root, 'deleteContentForward');

      expect(host.value).toBe('a\n\nb');
      expect(ruleLines(root)).toEqual([]);
      expect(selections.at(-1)).toEqual({ start: 1, end: 1 });
      expect(host.getMarkdown()).toBe('# a\n\nb');
    });

    it('removes a last-line rule on Delete at the end of the line above', async () => {
      const { host, root } = mount();
      await host.setValue('a\n\n---');
      root.focus();
      caretAt(root, 1);

      sendInput(root, 'deleteContentForward');

      expect(host.value).toBe('a');
      expect(ruleLines(root)).toEqual([]);
    });

    it('removes the rule with a selection that covers it', async () => {
      const { host, root } = mount();
      await host.setValue('ab\n\n---\ncd');
      expect(host.value).toBe(`ab\n${RULE}\ncd`);
      selectRangeFocused(root, 1, 6);

      sendInput(root, 'deleteContentBackward');

      expect(host.value).toBe('ad');
      expect(ruleLines(root)).toEqual([]);
      expect(host.getMarkdown()).toBe('ad');
    });

    it('only steps up to the line above on Backspace before the rule', async () => {
      const { host, root, selections, markdowns, histories } = mount();
      await host.setValue('# xy\n---');
      expect(host.value).toBe(`xy\n${RULE}`);
      selectRangeFocused(root, 3, 3);
      const emitted = markdowns.length;

      sendInput(root, 'deleteContentBackward');

      expect(host.value).toBe(`xy\n${RULE}`);
      expect(host.getMarkdown()).toBe('# xy\n---');
      expect(markdowns).toHaveLength(emitted);
      expect(histories.at(-1)?.canUndo ?? false).toBe(false);
      expect(selections.at(-1)).toEqual({ start: 2, end: 2 });
    });

    it('does nothing on Backspace before a rule at the start', async () => {
      const { host, root, selections, markdowns } = mount();
      await host.setValue('---\n\nb');
      selectRangeFocused(root, 0, 0);
      const emitted = markdowns.length;
      const moved = selections.length;

      sendInput(root, 'deleteContentBackward');

      expect(host.getMarkdown()).toBe('---\n\nb');
      expect(markdowns).toHaveLength(emitted);
      expect(selections).toHaveLength(moved);
    });

    it('does nothing on Delete after the rule', async () => {
      const { host, root, selections, markdowns } = mount();
      await host.setValue('---\n- [x] b');
      expect(host.value).toBe(`${RULE}\nb`);
      selectRangeFocused(root, 1, 1);
      const emitted = markdowns.length;
      const moved = selections.length;

      sendInput(root, 'deleteContentForward');

      expect(host.getMarkdown()).toBe('---\n- [x] b');
      expect(markdowns).toHaveLength(emitted);
      expect(selections).toHaveLength(moved);
    });

    it('splits two joined rules into two lines', async () => {
      const { host, root } = mount();
      await host.setValue('---\n\n---');
      selectRangeFocused(root, 1, 2);

      sendInput(root, 'deleteContentBackward');
      expect(host.value).toBe(`${RULE}\n${RULE}`);
      expect(ruleLines(root)).toEqual([0, 1]);
    });

    it('leaves a paragraph when the placeholder is typed over', async () => {
      const { host, root } = mount();
      await host.setValue('---');
      selectRangeFocused(root, 0, 1);

      typeText(root, 'x');

      expect(host.value).toBe('x');
      expect(ruleLines(root)).toEqual([]);
      expect(host.getMarkdown()).toBe('x');
    });
  });

  describe('insertHorizontalRule', () => {
    it('turns an empty line into the rule and adds a line after the last', () => {
      const { host, root, texts, selections, markdowns } = mount();
      root.focus();

      host.insertHorizontalRule();

      expect(host.value).toBe(`${RULE}\n`);
      expect(ruleLines(root)).toEqual([0]);
      expect(texts.at(-1)).toBe(`${RULE}\n`);
      expect(selections.at(-1)).toEqual({ start: 2, end: 2 });
      expect(markdowns.at(-1)).toBe('---\n');
    });

    it('turns an empty middle line into the rule', async () => {
      const { host, root } = mount();
      await host.setValue('a\n\n\n\nb');
      expect(host.value).toBe('a\n\n\n\nb');
      selectRangeFocused(root, 3, 3);

      host.insertHorizontalRule();

      expect(host.value).toBe(`a\n\n${RULE}\n\nb`);
      expect(ruleLines(root)).toEqual([2]);
      await expectRoundTrip(host);
    });

    it('puts the rule above a line the caret starts', async () => {
      const { host, root, selections } = mount();
      await host.setValue('- ab');
      selectRangeFocused(root, 0, 0);

      host.insertHorizontalRule();

      expect(host.value).toBe(`${RULE}\nab`);
      expect(selections.at(-1)).toEqual({ start: 2, end: 2 });
      expect(host.getMarkdown()).toBe('---\n- ab');
    });

    it('puts the rule and an empty line below a line the caret ends', async () => {
      const { host, root, selections } = mount();
      await host.setValue('# ab');
      selectRangeFocused(root, 2, 2);

      host.insertHorizontalRule();

      expect(host.value).toBe(`ab\n${RULE}\n`);
      expect(ruleLines(root)).toEqual([1]);
      expect(line(root, 2).dataset.block).toBeUndefined();
      expect(selections.at(-1)).toEqual({ start: 5, end: 5 });
      expect(host.getMarkdown()).toBe('# ab\n---\n');
    });

    it('splits a list item and continues the list after the rule', async () => {
      const { host, root, selections, states } = mount();
      await host.setValue('- [x] abcd');
      selectRangeFocused(root, 2, 2);

      host.insertHorizontalRule();

      expect(host.value).toBe(`ab\n${RULE}\ncd`);
      expect(selections.at(-1)).toEqual({ start: 5, end: 5 });
      expect(lastState(states).taskList).toEqual({
        isActive: true,
        depth: 0,
        checked: false,
      });
      expect(host.getMarkdown()).toBe('- [x] ab\n---\n- [ ] cd');
      await expectRoundTrip(host);
    });

    it('keeps a split heading a heading on both sides', async () => {
      const { host, root } = mount();
      await host.setValue('## abcd');
      selectRangeFocused(root, 2, 2);

      host.insertHorizontalRule();

      expect(host.getMarkdown()).toBe('## ab\n---\n## cd');
      await expectRoundTrip(host);
    });

    it('replaces the selection, as one undo step', async () => {
      const { host, root } = mount();
      await host.setValue('abcd');
      selectRangeFocused(root, 1, 3);

      host.insertHorizontalRule();
      expect(host.value).toBe(`a\n${RULE}\nd`);

      host.undo();
      expect(host.value).toBe('abcd');
      expect(ruleLines(root)).toEqual([]);
    });

    it('does nothing on a code block line', async () => {
      const { host, root, texts } = mount();
      await host.setValue('```\nab\n```');
      selectRangeFocused(root, 1, 1);
      const emitted = texts.length;

      host.insertHorizontalRule();

      expect(host.value).toBe('ab');
      expect(texts).toHaveLength(emitted);
    });

    it('adds a second rule below a rule the caret ends', async () => {
      const { host, root } = mount();
      await host.setValue('---');
      selectRangeFocused(root, 1, 1);

      host.insertHorizontalRule();

      expect(ruleLines(root)).toEqual([0, 1]);
      expect(host.value).toBe(`${RULE}\n${RULE}\n`);
    });
  });

  describe('copying', () => {
    it('copies a rule as --- in both flavors', async () => {
      const { host, root } = mount();
      await host.setValue('a\n\n---\n\nb');
      selectRangeFocused(root, 0, host.value.length);

      const written = sendClipboard(root, 'copy');

      expect(written.get('text/plain')).toBe('a\n---\n\nb');
      expect(written.get('text/markdown')).toBe('a\n\n---\n\nb');
    });

    it('cuts a rule and pastes it back', async () => {
      const { host, root } = mount();
      await host.setValue('a\n\n---\n\nb');
      selectRangeFocused(root, 2, 3);

      const written = sendClipboard(root, 'cut');
      expect(written.get('text/markdown')).toBe('---');
      expect(ruleLines(root)).toEqual([]);

      await pasteText(root, written.get('text/markdown')!, 'text/markdown');
      expect(host.getMarkdown()).toBe('a\n\n---\n\nb');
    });
  });

  describe('other commands', () => {
    it('leaves a rule alone when a block toggle covers it', async () => {
      const { host, root } = mount();
      await host.setValue('a\n\n---\nb');
      selectRangeFocused(root, 0, host.value.length);

      host.toggleUnorderedList();

      expect(host.value).toBe(`a\n${RULE}\nb`);
      expect(ruleLines(root)).toEqual([1]);
      expect(host.getMarkdown()).toBe('- a\n---\n- b');
    });

    it('does nothing when a block toggle selects only a rule', async () => {
      const { host, root, markdowns, histories } = mount();
      await host.setValue('---');
      selectRangeFocused(root, 1, 1);
      const emitted = markdowns.length;

      host.toggleHeading(1);
      host.toggleBlockquote();
      host.toggleOrderedList();
      host.indentList();

      expect(markdowns).toHaveLength(emitted);
      expect(ruleLines(root)).toEqual([0]);
      expect(histories.at(-1)?.canUndo ?? false).toBe(false);
    });

    it('keeps an image inserted after a rule an image, below it', async () => {
      const { host, root } = mount();
      await host.setValue('---');
      selectRangeFocused(root, 1, 1);

      host.insertImage('u', 'cat');

      expect(host.value).toBe(`${RULE}\n${RULE}`);
      expect(ruleLines(root)).toEqual([0]);
      expect(line(root, 1).querySelector('img.enrm-image')).not.toBeNull();
      expect(host.getMarkdown()).toBe('---\n![cat](u)');
    });

    it('does not style the rule with an inline toggle', async () => {
      const { host, root } = mount();
      await host.setValue('a\n\n---\n\nb');
      selectRangeFocused(root, 0, host.value.length);

      host.toggleBold();

      expect(host.getMarkdown()).toBe('**a**\n\n---\n\n**b**');
      expect(line(root, 1).querySelector('.enrm-strong')).toBeNull();
    });
  });
});
