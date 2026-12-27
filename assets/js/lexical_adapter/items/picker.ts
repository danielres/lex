import {$insertNodeToNearestRoot} from '@lexical/utils';
import {
  $getNodeByKey,
  $getSelection,
  $isRangeSelection,
  $setSelection,
  type LexicalEditor,
} from 'lexical';

import {ItemEmbedNode} from './ItemEmbedNode';

export function itemPickerOption(editor: LexicalEditor) {
  return {
    keywords: ['item', 'insert', 'embed'],
    onSelect: () => $openPicker(editor),
    title: 'Item',
  };
}

function $openPicker(editor: LexicalEditor) {
  const root = editor.getRootElement();
  const selection = $getSelection();
  if (!root || !$isRangeSelection(selection)) return;

  const insertionPoint = selection.clone();
  const finish = (id: string | null) => {
    if (!root.isConnected || !editor.isEditable()) return;

    editor.update(() => {
      if (!$getNodeByKey(insertionPoint.anchor.key)) return;

      $setSelection(insertionPoint);
      if (id) $insertNodeToNearestRoot(new ItemEmbedNode(id));
    });
    editor.focus();
  };

  root.dispatchEvent(
    new CustomEvent('lexical:pick-item', {bubbles: true, detail: finish}),
  );
}
