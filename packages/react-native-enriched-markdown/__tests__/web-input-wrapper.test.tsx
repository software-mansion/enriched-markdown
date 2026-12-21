/**
 * @jest-environment jsdom
 */
// The React shell around `InputHost`: what it hands the host at mount, what it
// forwards to the DOM node the host owns, and when the imperative handle is
// usable. Most of what lives here is lifecycle ordering, which only a real
// renderer reproduces, so this suite drives `react-dom` rather than the host
// directly.
import { Activity, act, StrictMode, useLayoutEffect, useRef } from 'react';
import { createRoot, type Root } from 'react-dom/client';
import {
  EnrichedMarkdownTextInput,
  type EnrichedMarkdownTextInputInstance,
  type EnrichedMarkdownTextInputProps,
} from '../src/EnrichedMarkdownTextInput.web';
import { parseToPlainTextAndRanges } from '../src/web/input/formatting/InputParser';
import { serializeOrPlainText } from '../src/web/input/formatting/MarkdownSerializer';
import { loadParser } from '../src/web/parseMarkdown';

jest.mock('../src/web/input/formatting/InputParser', () => ({
  parseToPlainTextAndRanges: jest.fn(),
}));

jest.mock('../src/web/input/formatting/MarkdownSerializer', () => {
  const actual = jest.requireActual(
    '../src/web/input/formatting/MarkdownSerializer'
  );
  return { serializeOrPlainText: jest.fn(actual.serializeOrPlainText) };
});

const parse = parseToPlainTextAndRanges as jest.MockedFunction<
  typeof parseToPlainTextAndRanges
>;
const serializeCalls = serializeOrPlainText as jest.MockedFunction<
  typeof serializeOrPlainText
>;

// The real serializer is the C++ core in the WASM module, which loads
// asynchronously: ready before the first test, as it is at runtime by the time
// the app reads a value.
beforeAll(() => loadParser());

(
  globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }
).IS_REACT_ACT_ENVIRONMENT = true;

// Stands in for the wasm parser: enough of one to carry a bold run through an
// import and back out of the real serializer.
function fakeParse(markdown: string) {
  const bold = /^\*\*(.*)\*\*$/.exec(markdown);
  if (bold !== null) {
    const plainText = bold[1]!;
    return {
      plainText,
      formattingRanges: [
        { type: 'strong' as const, start: 0, end: plainText.length },
      ],
      blockRanges: [],
    };
  }
  return { plainText: markdown, formattingRanges: [], blockRanges: [] };
}

interface Mounted {
  editor: HTMLElement;
  ref: { current: EnrichedMarkdownTextInputInstance | null };
  render: (props: EnrichedMarkdownTextInputProps) => void;
  unmount: () => void;
}

const roots: Root[] = [];

function mount(props: EnrichedMarkdownTextInputProps = {}): Mounted {
  const container = document.createElement('div');
  document.body.appendChild(container);
  const root = createRoot(container);
  roots.push(root);
  const ref: { current: EnrichedMarkdownTextInputInstance | null } = {
    current: null,
  };
  const render = (next: EnrichedMarkdownTextInputProps) => {
    act(() => {
      root.render(<EnrichedMarkdownTextInput ref={ref} {...next} />);
    });
  };
  render(props);
  return {
    editor: container.firstElementChild as HTMLElement,
    ref,
    render,
    unmount: () => act(() => root.unmount()),
  };
}

beforeEach(() => {
  parse.mockImplementation(async (markdown: string) => fakeParse(markdown));
  // jsdom has no `Range.getBoundingClientRect`, and the caret rect commands
  // reach for it.
  Range.prototype.getBoundingClientRect = () => ({ ...ZERO_RECT }) as DOMRect;
});

const ZERO_RECT = {
  left: 0,
  top: 0,
  width: 0,
  height: 0,
  x: 0,
  y: 0,
  right: 0,
  bottom: 0,
};

afterEach(() => {
  for (const root of roots.splice(0)) {
    act(() => root.unmount());
  }
  delete (Range.prototype as Partial<Range>).getBoundingClientRect;
  jest.restoreAllMocks();
  document.body.replaceChildren();
});

describe('defaultValue', () => {
  // The app supplied this markdown, so reporting it back would have
  // `onChangeMarkdown` hand the app the serializer's re-normalization of its
  // own source string. Neither native emits for a `defaultValue`, which is
  // what `InputHost.importValue` exists for.
  it('loads without reporting anything back', async () => {
    const callbacks = {
      onChangeText: jest.fn(),
      onChangeSelection: jest.fn(),
      onChangeState: jest.fn(),
      onChangeMarkdown: jest.fn(),
    };
    const { editor } = mount({ defaultValue: '**bold**', ...callbacks });

    await act(async () => undefined);

    expect(editor.textContent).toBe('bold');
    expect(callbacks.onChangeText).not.toHaveBeenCalled();
    expect(callbacks.onChangeSelection).not.toHaveBeenCalled();
    expect(callbacks.onChangeState).not.toHaveBeenCalled();
    expect(callbacks.onChangeMarkdown).not.toHaveBeenCalled();
  });

  // The command path is the other half of the same split: it reports, the way
  // iOS's `setValue:` re-emits once its import returns.
  it('is the one import that stays quiet - setValue reports', async () => {
    const onChangeText = jest.fn();
    const onChangeMarkdown = jest.fn();
    const { ref } = mount({ onChangeText, onChangeMarkdown });

    await act(async () => {
      ref.current!.setValue('**bold**');
    });

    expect(onChangeText).toHaveBeenCalledWith('bold');
    expect(onChangeMarkdown).toHaveBeenCalledWith('**bold**');
  });

  it('is read once, so a later change does not reimport', async () => {
    const { editor, render } = mount({ defaultValue: 'first' });
    await act(async () => undefined);
    expect(editor.textContent).toBe('first');

    render({ defaultValue: 'second' });
    await act(async () => undefined);

    expect(editor.textContent).toBe('first');
  });
});

describe('the editor node', () => {
  // Every rule in `INPUT_CSS` is scoped under this class, and the host adding
  // it imperatively is not enough: React remembers only the caller's value
  // and rewrites the attribute wholesale the first time `className` changes.
  it('keeps its own class alongside a forwarded className', () => {
    const { editor, render } = mount({ className: 'ring' });
    expect([...editor.classList]).toEqual(['enrm-input', 'ring']);

    render({ className: 'other' });

    expect([...editor.classList]).toEqual(['enrm-input', 'other']);
  });

  it('carries its own class with no className supplied', () => {
    const { editor } = mount();

    expect([...editor.classList]).toEqual(['enrm-input']);
  });

  it('forwards the dom props it does not own', () => {
    const { editor } = mount({ 'id': 'editor', 'aria-label': 'Notes' });

    expect(editor.id).toBe('editor');
    expect(editor.getAttribute('aria-label')).toBe('Notes');
  });

  it('passes spellCheck on to the host', () => {
    const { editor } = mount({ spellCheck: false });

    expect(editor.getAttribute('spellcheck')).toBe('false');
  });

  it('leaves spellcheck to the browser when the prop is absent', () => {
    const { editor } = mount();

    expect(editor.hasAttribute('spellcheck')).toBe(false);
  });

  it('puts the placeholder and its color on the node', () => {
    const { editor } = mount({
      placeholder: 'Write something',
      placeholderTextColor: 'rebeccapurple',
    });

    expect(editor.getAttribute('data-placeholder')).toBe('Write something');
    expect(editor.style.getPropertyValue('--enrm-placeholder-color')).toBe(
      'rebeccapurple'
    );
  });

  // The props the host owns outright. React re-applies a prop on every render
  // and gives no diagnostic when it undoes something set imperatively, so
  // these are kept off the public surface rather than merged.
  it('does not accept the props the host owns', () => {
    const ownedByHost: EnrichedMarkdownTextInputProps[] = [
      {
        // @ts-expect-error - the renderer rewrites this subtree by index
        children: 'fallback',
      },
      {
        // @ts-expect-error - same subtree, written straight past the renderer
        dangerouslySetInnerHTML: { __html: '<b>x</b>' },
      },
      {
        // @ts-expect-error - React would re-apply this over `editable`
        contentEditable: false,
      },
    ];

    expect(ownedByHost).toHaveLength(3);
  });
});

describe('editable', () => {
  it('reaches both the host and the accessibility tree', () => {
    const { editor, render } = mount({ editable: false });
    expect(editor.getAttribute('contenteditable')).toBe('false');
    expect(editor.getAttribute('aria-disabled')).toBe('true');

    render({ editable: true });

    expect(editor.getAttribute('contenteditable')).toBe('true');
    expect(editor.getAttribute('aria-disabled')).toBe('false');
  });

  it('is applied before an autoFocus can land on the node', () => {
    const { editor } = mount({ editable: false, autoFocus: true });

    expect(editor.getAttribute('contenteditable')).toBe('false');
  });
});

describe('autoFocus', () => {
  // `focus()` dispatches its event synchronously, so the listener has to be
  // registered before the focus, not in a later effect.
  it('delivers onFocus for the focus it causes', () => {
    const onFocus = jest.fn();
    const { editor } = mount({ autoFocus: true, onFocus });

    expect(document.activeElement).toBe(editor);
    expect(onFocus).toHaveBeenCalledTimes(1);
  });

  it('leaves the node unfocused when not asked for', () => {
    const onFocus = jest.fn();
    const { editor } = mount({ onFocus });

    expect(document.activeElement).not.toBe(editor);
    expect(onFocus).not.toHaveBeenCalled();
  });

  it('reports a blur too', () => {
    const onBlur = jest.fn();
    const { editor } = mount({ autoFocus: true, onBlur });

    editor.blur();

    expect(onBlur).toHaveBeenCalledTimes(1);
  });
});

describe('the imperative handle', () => {
  // The handle is installed in the layout phase, so the host has to exist by
  // then: a parent driving the input from its own layout effect or from a ref
  // callback runs after this component's, and a command issued there would
  // otherwise be dropped with no diagnostic at all.
  it('works from a parent layout effect, before the first paint', async () => {
    const onChangeText = jest.fn();

    function Harness() {
      const ref = useRef<EnrichedMarkdownTextInputInstance>(null);
      useLayoutEffect(() => {
        ref.current!.insertText('typed before paint');
      }, []);
      return (
        <EnrichedMarkdownTextInput ref={ref} onChangeText={onChangeText} />
      );
    }

    const container = document.createElement('div');
    document.body.appendChild(container);
    const root = createRoot(container);
    roots.push(root);
    await act(async () => root.render(<Harness />));

    expect(onChangeText).toHaveBeenCalledWith('typed before paint');
  });

  it('holds a command behind an import and runs it on the new document', async () => {
    const { ref } = mount();

    await act(async () => {
      ref.current!.setValue('**bold**');
      ref.current!.insertText('!');
    });

    // Parsed markdown takes no style pending at the caret, as native paste.
    await expect(ref.current!.getMarkdown()).resolves.toBe('**bold**!');
  });

  it('answers getMarkdown after the import it was issued behind', async () => {
    const { ref } = mount();

    const markdown = act(async () => {
      ref.current!.setValue('**bold**');
      return ref.current!.getMarkdown();
    });

    await expect(markdown).resolves.toBe('**bold**');
  });

  it('answers a caret rect relative to the editor', async () => {
    const { ref } = mount();

    await expect(ref.current!.getCaretRect()).resolves.toEqual({
      x: 0,
      y: 0,
      width: 0,
      height: 0,
    });
  });

  it('warns once for a command web does not implement yet', () => {
    const warned = jest.spyOn(console, 'warn').mockImplementation(() => {});
    const { ref } = mount();

    ref.current!.setLink('https://x.test');
    ref.current!.setLink('https://y.test');

    expect(warned).toHaveBeenCalledTimes(1);
    expect(warned.mock.calls[0]![0]).toContain('setLink');
  });

  it('warns for each command web does not implement yet', () => {
    const warned = jest.spyOn(console, 'warn').mockImplementation(() => {});
    const { ref } = mount();
    const handle = ref.current!;

    handle.setLink('https://x.test');
    handle.insertLink('text', 'https://x.test');
    handle.removeLink();
    handle.insertMention('name', 'https://x.test');
    handle.startMention('@');
    handle.copyToClipboard();

    expect(warned.mock.calls.map(([message]) => message)).toEqual([
      expect.stringContaining('setLink'),
      expect.stringContaining('insertLink'),
      expect.stringContaining('removeLink'),
      expect.stringContaining('insertMention'),
      expect.stringContaining('startMention'),
      expect.stringContaining('copyToClipboard'),
    ]);
  });

  // Every inline toggle and list command reaches the host. Asserted through
  // the markdown rather than one mock per command, so the wiring is checked
  // against what the document actually becomes.
  it('forwards every formatting command to the host', async () => {
    const { ref } = mount();
    const handle = ref.current!;

    await act(async () => {
      handle.insertText('text');
      handle.setSelection(0, 4);
      handle.toggleBold();
      handle.toggleItalic();
      handle.toggleUnderline();
      handle.toggleStrikethrough();
      handle.toggleSpoiler();
    });

    await expect(handle.getMarkdown()).resolves.toBe('||***_~~text~~_***||');
  });

  it('forwards the list commands to the host', async () => {
    const { ref } = mount();
    const handle = ref.current!;

    await act(async () => {
      handle.insertText('item');
      handle.toggleUnorderedList();
      handle.indentList();
    });
    await expect(handle.getMarkdown()).resolves.toContain('item');

    act(() => {
      handle.outdentList();
      handle.toggleOrderedList();
    });

    await expect(handle.getMarkdown()).resolves.toBe('1. item');
  });

  it('forwards the quote command to the host', async () => {
    const { ref } = mount();
    const handle = ref.current!;

    await act(async () => {
      handle.insertText('quote');
      handle.toggleBlockquote();
    });

    await expect(handle.getMarkdown()).resolves.toBe('> quote');
  });

  it('forwards the admonition command to the host', async () => {
    const { ref } = mount();
    const handle = ref.current!;

    await act(async () => {
      handle.insertText('careful');
      handle.toggleAdmonition('warning');
    });

    await expect(handle.getMarkdown()).resolves.toBe('> [!WARNING]\n> careful');
  });

  it('forwards the code block command to the host', async () => {
    const { ref } = mount();
    const handle = ref.current!;

    await act(async () => {
      handle.insertText('code');
      handle.toggleCodeBlock();
    });

    await expect(handle.getMarkdown()).resolves.toBe('```\ncode\n```');
  });

  it('keeps only the first word of a code block language', async () => {
    const { ref } = mount();
    const handle = ref.current!;

    await act(async () => {
      handle.insertText('code');
      handle.toggleCodeBlock();
      handle.setCodeBlockLanguage(' `ts` title="a"');
    });

    await expect(handle.getMarkdown()).resolves.toBe('```ts\ncode\n```');
  });

  it('forwards the task list commands to the host', async () => {
    const { ref } = mount();
    const handle = ref.current!;

    await act(async () => {
      handle.insertText('task');
      handle.toggleTaskList();
      handle.toggleTaskListItemChecked();
    });

    await expect(handle.getMarkdown()).resolves.toBe('- [x] task');
  });

  it('forwards the table commands to the host', async () => {
    const { ref } = mount();
    const handle = ref.current!;

    await act(async () => {
      handle.insertTable();
      handle.insertText('a');
      handle.insertTableColumn();
      handle.setTableColumnAlignment('right');
      handle.insertTableRow();
    });

    await expect(handle.getMarkdown()).resolves.toBe(
      '| a |  |  |\n| --- | --: | --- |\n|  |  |  |\n|  |  |  |'
    );

    await act(async () => {
      handle.removeTableRow();
      handle.removeTableColumn();
    });

    await expect(handle.getMarkdown()).resolves.toBe(
      '|  |  |\n| --: | --- |\n|  |  |'
    );
  });

  it('inserts a table of the size asked for', async () => {
    const { ref } = mount();
    const handle = ref.current!;

    await act(async () => {
      handle.insertTable(1, 3);
    });

    await expect(handle.getMarkdown()).resolves.toBe(
      '|  |  |  |\n| --- | --- | --- |'
    );
  });

  it('forwards insertImage to the host, with an empty alt by default', async () => {
    const { editor, ref } = mount();
    const handle = ref.current!;

    await act(async () => {
      handle.insertImage('https://x.dev/a.png', 'cat');
      handle.insertImage('https://x.dev/b.png');
    });

    await expect(handle.getMarkdown()).resolves.toBe(
      '![cat](https://x.dev/a.png)![](https://x.dev/b.png)'
    );
    expect(editor.querySelectorAll('img')).toHaveLength(2);
  });

  it('passes the inline image size to the stylesheet', () => {
    const { editor } = mount({ markdownStyle: { inlineImage: { size: 32 } } });

    expect(editor.style.getPropertyValue('--enrm-inline-image-size')).toBe(
      '32px'
    );
  });

  it('passes the admonition titles and colors to the stylesheet', () => {
    const { editor } = mount({
      admonitionTitles: { note: 'Uwaga "A"', tip: '' },
      markdownStyle: {
        blockquote: {
          admonitions: {
            note: { color: 'rgb(1, 2, 3)', backgroundColor: 'rgb(4, 5, 6)' },
          },
        },
      },
    });

    const read = (name: string) => editor.style.getPropertyValue(name);
    expect(read('--enrm-admonition-note-title')).toBe('"Uwaga \\"A\\""');
    expect(read('--enrm-admonition-tip-title')).toBe('""');
    expect(read('--enrm-admonition-warning-title')).toBe('"Warning"');
    expect(read('--enrm-admonition-note-color')).toBe('rgb(1, 2, 3)');
    expect(read('--enrm-admonition-note-bg')).toBe('rgb(4, 5, 6)');
    expect(read('--enrm-admonition-tip-color')).toBe('');
  });

  it('forwards focus and blur to the host', () => {
    const { editor, ref } = mount();

    act(() => ref.current!.focus());
    expect(document.activeElement).toBe(editor);

    act(() => ref.current!.blur());
    expect(document.activeElement).not.toBe(editor);
  });

  it('measures the editor node', () => {
    jest.useFakeTimers();
    const { editor, ref } = mount();
    editor.getBoundingClientRect = () =>
      ({ left: 12, top: 34, width: 56, height: 78 }) as DOMRect;
    const onMeasure = jest.fn();
    const onLayout = jest.fn();

    ref.current!.measureInWindow(onMeasure);
    ref.current!.measureLayout(editor.parentElement!, onLayout);
    jest.runAllTimers();
    jest.useRealTimers();

    expect(onMeasure).toHaveBeenCalledWith(12, 34, 56, 78);
    expect(onLayout).toHaveBeenCalledWith(0, 0, 0, 0);
  });
});

describe('onChangeState', () => {
  // The web model uses 0 for "no heading", and `StyleState.heading.level` is
  // typed 1..6 - so a consumer indexing a table by it, or switching
  // exhaustively, has no branch for 0. Native normalizes the same field.
  it('normalizes the no-heading sentinel the way native does', async () => {
    const onChangeState = jest.fn();
    const { ref } = mount({ onChangeState });

    await act(async () => {
      ref.current!.insertText('plain');
    });

    expect(onChangeState).toHaveBeenCalledWith(
      expect.objectContaining({ heading: { isActive: false, level: 1 } })
    );
  });

  it('reports a real heading level unchanged', async () => {
    const onChangeState = jest.fn();
    const { ref } = mount({ onChangeState });

    await act(async () => {
      ref.current!.insertText('head');
      ref.current!.toggleHeading(3);
    });

    expect(onChangeState).toHaveBeenLastCalledWith(
      expect.objectContaining({ heading: { isActive: true, level: 3 } })
    );
  });

  it('reports the table cell at the caret', async () => {
    const onChangeState = jest.fn();
    const { ref } = mount({ onChangeState });

    await act(async () => {
      ref.current!.insertTable(2, 2);
      ref.current!.insertTableColumn();
      ref.current!.setTableColumnAlignment('center');
    });

    expect(onChangeState).toHaveBeenLastCalledWith(
      expect.objectContaining({
        table: { isActive: true, row: 0, column: 1, alignment: 'center' },
      })
    );
  });

  it('reports the task item at the caret with its checkbox', async () => {
    const onChangeState = jest.fn();
    const { ref } = mount({ onChangeState });

    await act(async () => {
      ref.current!.insertText('task');
      ref.current!.toggleTaskList();
      ref.current!.toggleTaskListItemChecked();
    });

    expect(onChangeState).toHaveBeenLastCalledWith(
      expect.objectContaining({
        taskList: { isActive: true, depth: 0, checked: true },
      })
    );
  });
});

describe('onChangeMarkdown', () => {
  // The host short-circuits when nothing is listening, but it cannot tell
  // from the callback alone: the wrapper's forwarding closure is there either
  // way. Without the switch, every consumer pays a full-document serialize per
  // keystroke to feed a callback nobody passed.
  it('does not serialize the document while nobody is listening', async () => {
    const { ref } = mount();
    serializeCalls.mockClear();

    await act(async () => {
      ref.current!.insertText('hi');
    });

    expect(serializeCalls).not.toHaveBeenCalled();
  });

  it('serializes once a listener arrives, and stops when it leaves', async () => {
    const onChangeMarkdown = jest.fn();
    const { ref, render } = mount();

    render({ onChangeMarkdown });
    await act(async () => {
      ref.current!.insertText('hi');
    });
    expect(onChangeMarkdown).toHaveBeenCalledWith('hi');

    render({});
    serializeCalls.mockClear();
    await act(async () => {
      ref.current!.insertText('!');
    });

    expect(serializeCalls).not.toHaveBeenCalled();
  });

  it('calls the latest callback the props carried', async () => {
    const first = jest.fn();
    const second = jest.fn();
    const { ref, render } = mount({ onChangeMarkdown: first });

    render({ onChangeMarkdown: second });
    await act(async () => {
      ref.current!.insertText('hi');
    });

    expect(first).not.toHaveBeenCalled();
    expect(second).toHaveBeenCalledWith('hi');
  });
});

describe('unmount', () => {
  it('stops routing the events it registered', () => {
    const onFocus = jest.fn();
    const onBlur = jest.fn();
    const { editor, unmount } = mount({ onFocus, onBlur });

    unmount();
    editor.dispatchEvent(new Event('focus'));
    editor.dispatchEvent(new Event('blur'));

    expect(onFocus).not.toHaveBeenCalled();
    expect(onBlur).not.toHaveBeenCalled();
  });

  it('leaves no editable node behind', () => {
    const { editor, unmount } = mount();

    unmount();

    expect(editor.hasAttribute('contenteditable')).toBe(false);
    expect(editor.hasAttribute('data-empty')).toBe(false);
  });
});

// React tears the layout effect down and runs it again over the same node
// without unmounting: an `<Activity>` hidden and shown, a Suspense boundary
// suspending again, StrictMode's double run. The host is detached and
// reattached there, never rebuilt, so nothing the user did is lost.
describe('layout effect re-runs', () => {
  function mountInActivity(props: EnrichedMarkdownTextInputProps = {}) {
    const container = document.createElement('div');
    document.body.appendChild(container);
    const root = createRoot(container);
    roots.push(root);
    const ref: { current: EnrichedMarkdownTextInputInstance | null } = {
      current: null,
    };
    const render = (mode: 'visible' | 'hidden') =>
      act(() => {
        root.render(
          <Activity mode={mode}>
            <EnrichedMarkdownTextInput ref={ref} {...props} />
          </Activity>
        );
      });
    render('visible');
    return {
      editor: container.querySelector('.enrm-input') as HTMLElement,
      ref,
      hide: () => render('hidden'),
      show: () => render('visible'),
    };
  }

  it('keeps what was typed across an Activity hide and show', async () => {
    parse.mockClear();
    const onChangeText = jest.fn();
    const { editor, ref, hide, show } = mountInActivity({
      defaultValue: '**bold**',
      onChangeText,
    });
    await act(async () => undefined);
    await act(async () => {
      ref.current!.setSelection(4, 4);
      ref.current!.insertText(' and more');
    });

    hide();
    show();
    await act(async () => undefined);

    expect(editor.textContent).toBe('bold and more');
    await expect(ref.current!.getMarkdown()).resolves.toBe('**bold** and more');
    // The mount-time `defaultValue` was not imported a second time.
    expect(
      parse.mock.calls.filter(([source]) => source === '**bold**')
    ).toHaveLength(1);
    expect(editor.getAttribute('contenteditable')).toBe('true');
  });

  it('keeps the undo history across a hide and show', async () => {
    const { ref, hide, show } = mountInActivity();
    await act(async () => ref.current!.insertText('one'));
    await act(async () => ref.current!.insertText(' two'));

    hide();
    show();
    act(() => ref.current!.undo());

    await expect(ref.current!.getMarkdown()).resolves.toBe('one');
  });

  it('is not editable while hidden, and listens to nothing', () => {
    const onChangeText = jest.fn();
    const { editor, hide } = mountInActivity({ onChangeText });

    hide();
    editor.dispatchEvent(
      new InputEvent('beforeinput', {
        inputType: 'insertText',
        data: 'x',
        bubbles: true,
        cancelable: true,
      })
    );

    expect(editor.hasAttribute('contenteditable')).toBe(false);
    expect(onChangeText).not.toHaveBeenCalled();
  });

  it('takes autoFocus once, not on every reveal', () => {
    const outside = document.createElement('button');
    document.body.appendChild(outside);
    const { editor, hide, show } = mountInActivity({ autoFocus: true });
    expect(document.activeElement).toBe(editor);

    outside.focus();
    hide();
    show();

    expect(document.activeElement).toBe(outside);
  });

  it('imports defaultValue once under StrictMode', async () => {
    parse.mockClear();
    const container = document.createElement('div');
    document.body.appendChild(container);
    const root = createRoot(container);
    roots.push(root);
    const ref: { current: EnrichedMarkdownTextInputInstance | null } = {
      current: null,
    };
    act(() => {
      root.render(
        <StrictMode>
          <EnrichedMarkdownTextInput ref={ref} defaultValue="**bold**" />
        </StrictMode>
      );
    });
    await act(async () => undefined);

    expect(parse).toHaveBeenCalledTimes(1);
    expect(container.textContent).toBe('bold');
    await expect(ref.current!.getMarkdown()).resolves.toBe('**bold**');
  });
});

// A handle the app kept past the unmount. Native rejects requests pending at
// unmount; web still holds the document, so `getMarkdown` answers with it - a
// "save the draft on unmount" flow saves what was typed - while anything that
// needs the mounted node rejects, and writes do nothing.
describe('a handle used after unmount', () => {
  it('reads the document the input held', async () => {
    const { ref, unmount } = mount();
    await act(async () => ref.current!.insertText('draft'));
    const handle = ref.current!;

    unmount();

    await expect(handle.getMarkdown()).resolves.toBe('draft');
  });

  it('answers a getMarkdown that was waiting on an import', async () => {
    const { ref, unmount } = mount({ defaultValue: '**bold**' });
    const handle = ref.current!;

    const pending = handle.getMarkdown();
    unmount();

    await expect(pending).resolves.toBe('**bold**');
  });

  it('rejects a caret rect', async () => {
    const { ref, unmount } = mount();
    const handle = ref.current!;

    unmount();

    await expect(handle.getCaretRect()).rejects.toThrow('Component unmounted');
  });

  it('writes nothing and reports nothing', async () => {
    const onChangeText = jest.fn();
    const onChangeMarkdown = jest.fn();
    const { ref, unmount } = mount({ onChangeText, onChangeMarkdown });
    const handle = ref.current!;

    unmount();
    handle.insertText('late');
    handle.toggleBold();
    handle.setValue('**late**');
    await act(async () => undefined);

    expect(onChangeText).not.toHaveBeenCalled();
    expect(onChangeMarkdown).not.toHaveBeenCalled();
    await expect(handle.getMarkdown()).resolves.toBe('');
  });
});

// Review §2.8.2: cross-platform code passes native props; on web they used to
// be spread onto the editor's div, with a React warning for each.
describe('native-only props', () => {
  it('keeps them off the DOM, without React warnings', () => {
    const errors = jest.spyOn(console, 'error').mockImplementation(() => {});
    const nativeOnly = {
      markdownShortcuts: true,
      multiline: true,
      scrollEnabled: false,
      mentionIndicators: ['@'],
      linkRegex: /x/,
      contextMenuItems: [],
      hitSlop: 4,
      onPress: () => {},
      onPressIn: () => {},
      onCaretRectChange: () => {},
      onLinkDetected: () => {},
      onStartMention: () => {},
    } as unknown as EnrichedMarkdownTextInputProps;

    const { editor } = mount(nativeOnly);

    expect(errors).not.toHaveBeenCalled();
    const attributes = [...editor.attributes].map((a) => a.name);
    for (const name of ['multiline', 'hitslop', 'linkregex']) {
      expect(attributes).not.toContain(name);
    }
  });

  it('maps testID, selectionColor and cursorColor', () => {
    const { editor } = mount({
      testID: 'composer',
      selectionColor: 'rgb(255, 0, 0)',
      cursorColor: 'rgb(0, 0, 255)',
    });

    expect(editor.getAttribute('data-testid')).toBe('composer');
    expect(editor.hasAttribute('data-selection-color')).toBe(true);
    expect(editor.style.getPropertyValue('--enrm-input-selection-bg')).toBe(
      'rgb(255, 0, 0)'
    );
    expect(editor.style.caretColor).toBe('rgb(0, 0, 255)');
  });

  it('leaves the browser selection highlight alone without selectionColor', () => {
    const { editor } = mount();

    expect(editor.hasAttribute('data-selection-color')).toBe(false);
  });
});

describe('markdownStyle', () => {
  it('themes the formatting through custom properties on the editor', () => {
    const { editor } = mount({
      markdownStyle: {
        strong: { color: 'rgb(1, 1, 1)' },
        link: { color: 'rgb(2, 2, 2)', underline: false },
        spoiler: { backgroundColor: 'rgb(3, 3, 3)' },
        h1: { fontSize: 60, color: 'rgb(4, 4, 4)' },
        list: { itemSpacing: 6 },
        blockquote: {
          borderColor: 'rgb(5, 5, 5)',
          borderWidth: 4,
          gapWidth: 10,
          color: 'rgb(6, 6, 6)',
        },
        codeBlock: {
          color: 'rgb(7, 7, 7)',
          backgroundColor: 'rgb(8, 8, 8)',
          borderColor: 'rgb(9, 9, 9)',
          borderWidth: 2,
          borderRadius: 3,
          padding: 5,
          fontFamily: 'Courier',
          fontSize: 12,
          syntaxColors: {
            keyword: 'rgb(17, 17, 17)',
            operator: 'rgb(18, 18, 18)',
          },
        },
        taskList: {
          checkedColor: 'rgb(10, 10, 10)',
          borderColor: 'rgb(11, 11, 11)',
          checkmarkColor: 'rgb(12, 12, 12)',
          checkboxSize: 18,
          checkboxBorderRadius: 4,
          checkedTextColor: 'rgb(13, 13, 13)',
          checkedStrikethrough: true,
        },
        table: {
          borderColor: 'rgb(14, 14, 14)',
          borderWidth: 2,
          headerBackgroundColor: 'rgb(15, 15, 15)',
          headerTextColor: 'rgb(16, 16, 16)',
          cellPaddingHorizontal: 6,
          cellPaddingVertical: 4,
        },
      },
    });

    const read = (name: string) => editor.style.getPropertyValue(name);
    expect(read('--enrm-strong-color')).toBe('rgb(1, 1, 1)');
    expect(read('--enrm-link-color')).toBe('rgb(2, 2, 2)');
    expect(read('--enrm-link-decoration')).toBe('none');
    expect(read('--enrm-link-struck-decoration')).toBe('line-through');
    expect(read('--enrm-spoiler-bg')).toBe('rgb(3, 3, 3)');
    expect(read('--enrm-h1-font-size')).toBe('60px');
    expect(read('--enrm-h1-line-height')).toBe('76px');
    expect(read('--enrm-h1-color')).toBe('rgb(4, 4, 4)');
    expect(read('--enrm-list-item-spacing')).toBe('6px');
    expect(read('--enrm-blockquote-border-color')).toBe('rgb(5, 5, 5)');
    expect(read('--enrm-blockquote-border-width')).toBe('4px');
    expect(read('--enrm-blockquote-gap-width')).toBe('10px');
    expect(read('--enrm-blockquote-color')).toBe('rgb(6, 6, 6)');
    expect(read('--enrm-code-block-color')).toBe('rgb(7, 7, 7)');
    expect(read('--enrm-code-block-bg')).toBe('rgb(8, 8, 8)');
    expect(read('--enrm-code-block-border-color')).toBe('rgb(9, 9, 9)');
    expect(read('--enrm-code-block-border-width')).toBe('2px');
    expect(read('--enrm-code-block-border-radius')).toBe('3px');
    expect(read('--enrm-code-block-padding')).toBe('5px');
    expect(read('--enrm-code-block-font-family')).toBe('Courier');
    expect(read('--enrm-code-block-font-size')).toBe('12px');
    expect(read('--enrm-code-block-syntax-keyword')).toBe('rgb(17, 17, 17)');
    expect(read('--enrm-code-block-syntax-operator')).toBe('rgb(18, 18, 18)');
    expect(read('--enrm-code-block-syntax-string')).toBe('');
    expect(read('--enrm-task-checked-color')).toBe('rgb(10, 10, 10)');
    expect(read('--enrm-task-border-color')).toBe('rgb(11, 11, 11)');
    expect(read('--enrm-task-checkmark-color')).toBe('rgb(12, 12, 12)');
    expect(read('--enrm-task-checkbox-size')).toBe('18px');
    expect(read('--enrm-task-checkbox-border-radius')).toBe('4px');
    expect(read('--enrm-table-border-color')).toBe('rgb(14, 14, 14)');
    expect(read('--enrm-table-border-width')).toBe('2px');
    expect(read('--enrm-table-header-bg')).toBe('rgb(15, 15, 15)');
    expect(read('--enrm-table-header-color')).toBe('rgb(16, 16, 16)');
    expect(read('--enrm-table-cell-padding-x')).toBe('6px');
    expect(read('--enrm-table-cell-padding-y')).toBe('4px');
    expect(read('--enrm-task-checked-text-color')).toBe('rgb(13, 13, 13)');
    expect(read('--enrm-task-checked-decoration')).toBe('line-through');
    expect(editor.hasAttribute('markdownstyle')).toBe(false);
  });

  it('sets nothing for the keys it is not given', () => {
    const { editor } = mount({ markdownStyle: { em: { color: 'red' } } });

    expect(editor.style.getPropertyValue('--enrm-em-color')).toBe('red');
    expect(editor.style.getPropertyValue('--enrm-link-color')).toBe('');
    expect(editor.style.getPropertyValue('--enrm-h2-color')).toBe('');
  });

  it('follows a new markdownStyle on rerender', () => {
    const { editor, render } = mount({
      markdownStyle: { link: { color: 'red' } },
    });

    render({ markdownStyle: { link: { color: 'blue' } } });

    expect(editor.style.getPropertyValue('--enrm-link-color')).toBe('blue');
  });
});
