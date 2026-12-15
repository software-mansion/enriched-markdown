/**
 * @jest-environment jsdom
 */
import {
  caretAt,
  lastState,
  mount,
  pasteText,
  pressTab,
  selectRange,
  selectRangeFocused,
  sendClipboard,
  sendInput,
  typeText,
} from './inputHostKit';

afterEach(() => {
  document.body.replaceChildren();
});

function line(root: HTMLElement, index: number): HTMLElement {
  return root.children[index] as HTMLElement;
}

function placeLine(element: HTMLElement, top: number, height = 24): void {
  element.getBoundingClientRect = () =>
    ({
      left: 0,
      right: 300,
      top,
      bottom: top + height,
      width: 300,
      height,
    }) as DOMRect;
}

function pointerDownAt(
  element: HTMLElement,
  clientX: number,
  clientY: number
): Event {
  const event = new Event('pointerdown', { bubbles: true, cancelable: true });
  Object.defineProperties(event, {
    isPrimary: { value: true },
    button: { value: 0 },
    clientX: { value: clientX },
    clientY: { value: clientY },
  });
  element.dispatchEvent(event);
  return event;
}

function pressAt(
  element: HTMLElement,
  clientX: number,
  clientY: number
): { pointerDown: Event; mouseDown: MouseEvent } {
  const pointerDown = pointerDownAt(element, clientX, clientY);
  const mouseDown = new MouseEvent('mousedown', {
    bubbles: true,
    cancelable: true,
    clientX,
    clientY,
  });
  element.dispatchEvent(mouseDown);
  element.dispatchEvent(
    new MouseEvent('click', { bubbles: true, detail: 1, clientX, clientY })
  );
  return { pointerDown, mouseDown };
}

describe('task lists in the input', () => {
  it('toggles a task list and reports it', () => {
    const { root, host, states } = mount();
    typeText(root, 'a');

    host.toggleTaskList();
    expect(lastState(states).taskList).toEqual({
      isActive: true,
      depth: 0,
      checked: false,
    });
    expect(host.getMarkdown()).toBe('- [ ] a');
    expect(line(root, 0).dataset.block).toBe('task-list-item');

    host.toggleTaskList();
    expect(lastState(states).taskList.isActive).toBe(false);
    expect(host.getMarkdown()).toBe('a');
  });

  it('ticks the item at the caret and reports it', () => {
    const { root, host, states, markdowns } = mount();
    typeText(root, 'a');
    host.toggleTaskList();

    host.toggleTaskListItemChecked();
    expect(lastState(states).taskList.checked).toBe(true);
    expect(markdowns.at(-1)).toBe('- [x] a');
    expect(line(root, 0).hasAttribute('data-checked')).toBe(true);

    host.toggleTaskListItemChecked();
    expect(lastState(states).taskList.checked).toBe(false);
    expect(markdowns.at(-1)).toBe('- [ ] a');
    expect(line(root, 0).hasAttribute('data-checked')).toBe(false);
  });

  it('does nothing off a task item', () => {
    const { root, host, markdowns } = mount();
    typeText(root, 'a');
    host.toggleUnorderedList();
    const emitted = markdowns.length;

    host.toggleTaskListItemChecked();

    expect(markdowns).toHaveLength(emitted);
    expect(host.getMarkdown()).toBe('- a');
    host.undo();
    expect(host.getMarkdown()).toBe('a');
  });

  it('continues the list with an unticked item', () => {
    const { root, host, states } = mount();
    typeText(root, 'a');
    host.toggleTaskList();
    host.toggleTaskListItemChecked();

    sendInput(root, 'insertParagraph');
    typeText(root, 'b');

    expect(host.value).toBe('a\nb');
    expect(lastState(states).taskList).toEqual({
      isActive: true,
      depth: 0,
      checked: false,
    });
    expect(host.getMarkdown()).toBe('- [x] a\n- [ ] b');
  });

  it('keeps the first half of a split item ticked', async () => {
    const { root, host } = mount();
    await host.setValue('- [x] ab');
    caretAt(root, 1);

    sendInput(root, 'insertParagraph');

    expect(host.getMarkdown()).toBe('- [x] a\n- [ ] b');
  });

  it('opens an unticked item above on Enter at the start of a ticked one', async () => {
    const { root, host } = mount();
    await host.setValue('- [x] a');
    caretAt(root, 0);

    sendInput(root, 'insertParagraph');

    expect(host.value).toBe('\na');
    expect(host.getMarkdown()).toBe('- [ ] \n- [x] a');
  });

  it('ends the list on Enter on an empty item', () => {
    const { root, host, states } = mount();
    typeText(root, 'a');
    host.toggleTaskList();
    sendInput(root, 'insertParagraph');

    sendInput(root, 'insertParagraph');

    expect(host.value).toBe('a\n');
    expect(lastState(states).taskList.isActive).toBe(false);
    expect(host.getMarkdown()).toBe('- [ ] a\n');
  });

  it('outdents on Backspace at the start of an item, then leaves the list, keeping the tick', async () => {
    const { root, host, states } = mount();
    await host.setValue('- [ ] a\n  - [x] b');
    caretAt(root, 2);

    sendInput(root, 'deleteContentBackward');
    expect(lastState(states).taskList).toEqual({
      isActive: true,
      depth: 0,
      checked: true,
    });
    expect(host.getMarkdown()).toBe('- [ ] a\n- [x] b');

    caretAt(root, 2);
    sendInput(root, 'deleteContentBackward');
    expect(lastState(states).taskList.isActive).toBe(false);
    expect(host.value).toBe('a\nb');
  });

  it('keeps the tick when the next line is joined into a ticked item', async () => {
    const { root, host } = mount();
    await host.setValue('- [x] a\n- [ ] b');
    caretAt(root, 2);

    sendInput(root, 'deleteContentBackward');
    sendInput(root, 'deleteContentBackward');

    expect(host.value).toBe('ab');
    expect(host.getMarkdown()).toBe('- [x] ab');
  });

  it('keeps the tick when the text of a ticked item is deleted', async () => {
    const { root, host } = mount();
    await host.setValue('- [x] a\n- [ ] b');
    caretAt(root, 1);

    sendInput(root, 'deleteContentBackward');

    expect(host.getMarkdown()).toBe('- [x] \n- [ ] b');
  });

  it('indents on Tab, keeping the tick', async () => {
    const { root, host } = mount();
    await host.setValue('- [ ] a\n- [x] b');
    caretAt(root, 3);

    pressTab(root);

    expect(host.getMarkdown()).toBe('- [ ] a\n  - [x] b');
  });

  it('loads and saves ticked and nested items', async () => {
    const { root, host, states } = mount();
    await host.setValue('- [ ] a\n- [x] b\n  - [ ] c\n\n1. d');

    expect(host.value).toBe('a\nb\nc\n\nd');
    expect(host.getMarkdown()).toBe('- [ ] a\n- [x] b\n  - [ ] c\n\n1. d');
    expect(line(root, 1).hasAttribute('data-checked')).toBe(true);
    expect(line(root, 2).dataset.depth).toBe('1');

    selectRangeFocused(root, 2, 2);
    expect(lastState(states).taskList).toEqual({
      isActive: true,
      depth: 0,
      checked: true,
    });
  });

  it('pastes task items with their checkboxes', async () => {
    const { root, host } = mount();

    await pasteText(root, '- [x] a\n- [ ] b');

    expect(host.value).toBe('a\nb');
    expect(host.getMarkdown()).toBe('- [x] a\n- [ ] b');
  });

  it('copies the items as markdown and the text without checkboxes', async () => {
    const { root, host } = mount();
    await host.setValue('- [x] a\n- [ ] b');
    selectRangeFocused(root, 0, 3);

    const written = sendClipboard(root, 'copy');

    expect(written.get('text/plain')).toBe('a\nb');
    expect(written.get('text/markdown')).toBe('- [x] a\n- [ ] b');
  });

  it('undoes and redoes a tick', () => {
    const { root, host } = mount();
    typeText(root, 'a');
    host.toggleTaskList();
    host.toggleTaskListItemChecked();

    host.undo();
    expect(host.getMarkdown()).toBe('- [ ] a');

    host.redo();
    expect(host.getMarkdown()).toBe('- [x] a');
  });

  describe('the checkbox', () => {
    async function twoItems() {
      const mounted = mount();
      await mounted.host.setValue('- [ ] a\n  - [ ] b');
      placeLine(line(mounted.root, 0), 0);
      placeLine(line(mounted.root, 1), 24);
      selectRangeFocused(mounted.root, 1, 1);
      return mounted;
    }

    it('ticks its item on a click, leaving the caret where it was', async () => {
      const { root, host, selections, markdowns } = await twoItems();
      const selectionsBefore = selections.length;

      const { pointerDown, mouseDown } = pressAt(line(root, 1), 25, 30);

      expect(pointerDown.defaultPrevented).toBe(true);
      expect(mouseDown.defaultPrevented).toBe(true);
      expect(markdowns.at(-1)).toBe('- [ ] a\n  - [x] b');
      expect(selections).toHaveLength(selectionsBefore);

      pressAt(line(root, 1), 25, 30);
      expect(host.getMarkdown()).toBe('- [ ] a\n  - [ ] b');
    });

    it('puts back a selection the browser makes during a press', async () => {
      const { root, host, selections } = await twoItems();
      const selectionsBefore = selections.length;

      pointerDownAt(line(root, 0), 5, 10);
      selectRange(root, 0, 3);
      document.dispatchEvent(new Event('selectionchange'));
      document.dispatchEvent(new Event('pointerup'));

      expect(selections).toHaveLength(selectionsBefore);
      expect(document.getSelection()!.isCollapsed).toBe(true);
      typeText(root, 'X');
      expect(host.value).toBe('aX\nb');
    });

    it('reports the state when the caret is on the clicked item', async () => {
      const { root, states } = await twoItems();

      pressAt(line(root, 0), 5, 10);

      expect(lastState(states).taskList.checked).toBe(true);
    });

    it('takes the marker slot of the item depth only', async () => {
      const { root, host } = await twoItems();

      const outside = pressAt(line(root, 1), 5, 30);
      pressAt(line(root, 1), 40, 30);
      pressAt(line(root, 0), 20, 10);

      expect(outside.pointerDown.defaultPrevented).toBe(false);
      expect(host.getMarkdown()).toBe('- [ ] a\n  - [ ] b');
    });

    it('leaves the item alone when a drag from the text ends on it', async () => {
      const { root, host } = await twoItems();

      pointerDownAt(line(root, 0), 100, 10);
      document.dispatchEvent(new Event('pointerup'));
      line(root, 0).dispatchEvent(
        new MouseEvent('click', {
          bubbles: true,
          detail: 1,
          clientX: 5,
          clientY: 10,
        })
      );

      expect(host.getMarkdown()).toBe('- [ ] a\n  - [ ] b');
    });

    it('forgets a press once the input is detached', async () => {
      const { root, host, selections } = await twoItems();

      pointerDownAt(line(root, 0), 5, 10);
      host.detach();
      host.attach();
      selectRangeFocused(root, 2, 2);

      expect(selections.at(-1)).toEqual({ start: 2, end: 2 });
    });

    it('reaches as far as the text of an item with a large checkbox', async () => {
      const { root, host } = await twoItems();
      line(root, 0).style.paddingInlineStart = '44px';

      pressAt(line(root, 0), 45, 10);
      expect(host.getMarkdown()).toBe('- [ ] a\n  - [ ] b');

      pressAt(line(root, 0), 38, 10);
      expect(host.getMarkdown()).toBe('- [x] a\n  - [ ] b');
    });

    it('takes only the first line when the line height is not a number', async () => {
      const { root, host } = await twoItems();
      placeLine(line(root, 0), 0, 48);
      line(root, 0).style.lineHeight = 'normal';
      const prototype = Range.prototype as Partial<Range>;
      prototype.getClientRects = () =>
        [
          { left: 18, right: 90, top: 2, bottom: 22, width: 72, height: 20 },
        ] as unknown as DOMRectList;

      try {
        pressAt(line(root, 0), 5, 30);
        expect(host.getMarkdown()).toBe('- [ ] a\n  - [ ] b');

        pressAt(line(root, 0), 5, 20);
        expect(host.getMarkdown()).toBe('- [x] a\n  - [ ] b');
      } finally {
        delete prototype.getClientRects;
      }
    });

    it('takes only the first line of a wrapped item', async () => {
      const { root, host } = await twoItems();
      placeLine(line(root, 0), 0, 48);
      line(root, 0).style.lineHeight = '24px';

      pressAt(line(root, 0), 5, 30);
      expect(host.getMarkdown()).toBe('- [ ] a\n  - [ ] b');

      pressAt(line(root, 0), 5, 20);
      expect(host.getMarkdown()).toBe('- [x] a\n  - [ ] b');
    });

    it('sits at the right edge of a right-to-left item', async () => {
      const { root, host } = await twoItems();
      line(root, 0).style.direction = 'rtl';

      pressAt(line(root, 0), 5, 10);
      expect(host.getMarkdown()).toBe('- [ ] a\n  - [ ] b');

      pressAt(line(root, 0), 295, 10);
      expect(host.getMarkdown()).toBe('- [x] a\n  - [ ] b');
    });

    it('does nothing on a bullet or in a read-only input', async () => {
      const { root, host } = await twoItems();

      host.setEditable(false);
      const readOnly = pressAt(line(root, 0), 5, 10);
      expect(readOnly.pointerDown.defaultPrevented).toBe(false);
      expect(host.getMarkdown()).toBe('- [ ] a\n  - [ ] b');

      host.setEditable(true);
      selectRangeFocused(root, 0, 0);
      host.toggleUnorderedList();
      const bullet = pressAt(line(root, 0), 5, 10);
      expect(bullet.pointerDown.defaultPrevented).toBe(false);
      expect(host.getMarkdown()).toBe('- a\n  - [ ] b');
    });

    it('is undone like any other change', async () => {
      const { root, host } = await twoItems();

      pressAt(line(root, 0), 5, 10);
      host.undo();

      expect(host.getMarkdown()).toBe('- [ ] a\n  - [ ] b');
    });
  });
});
