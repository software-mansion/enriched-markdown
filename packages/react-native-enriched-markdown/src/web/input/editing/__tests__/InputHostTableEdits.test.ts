/**
 * @jest-environment jsdom
 */
import { tableEdits } from '../../formatting/__tests__/inputFixtures';
import { mount, sendInput, typeText } from './inputHostKit';

afterEach(() => {
  document.body.replaceChildren();
});

describe('the shared edits in and around tables', () => {
  it.each(tableEdits().map((edit) => [edit.name, edit] as const))(
    '%s',
    async (_name, edit) => {
      const { host, root, selections } = mount();
      await host.setValue(edit.markdown);
      root.focus();
      expect(host.value).toBe(edit.text);
      host.setSelection(...edit.select);

      if (edit.delete !== undefined) {
        sendInput(
          root,
          edit.delete === 'backward'
            ? 'deleteContentBackward'
            : 'deleteContentForward'
        );
      } else if (edit.type !== undefined) {
        typeText(root, edit.type);
      } else if (edit.paste !== undefined) {
        await host.insertText(edit.paste);
      } else {
        host.insertTable(...edit.insertTable!);
      }

      const { text, caret, markdown } = edit.result;
      expect(host.value).toBe(text);
      expect(selections.at(-1)).toEqual({ start: caret, end: caret });
      expect(host.getMarkdown()).toBe(markdown);

      if (text !== edit.text) {
        host.undo();
        expect(host.value).toBe(edit.text);
        expect(selections.at(-1)).toEqual({
          start: edit.select[0],
          end: edit.select[1],
        });
        host.redo();
        expect(host.value).toBe(text);
        expect(selections.at(-1)).toEqual({ start: caret, end: caret });
        expect(host.getMarkdown()).toBe(markdown);
      }
    }
  );
});
