import {defineExtension} from 'lexical';

import type {EditorIntegration} from 'live_lexical/integration';
import {ItemEmbedNode} from '../items/ItemEmbedNode';
import {itemPickerOption} from '../items/picker';
import FloatingLinkEditorPlugin from './FloatingLinkEditorPlugin';
import {
  PageEmbedExtension,
  pageEmbedComponentPickerOptions,
} from './PageEmbedExtension';
import {PageEmbedNode} from './PageEmbedNode';
import {WikiClickableLinkExtension} from './WikiClickableLinkExtension';
import {$isWikiLinkNode, WikiLinkNode} from './WikiLinkNode';

const WikiExtension = defineExtension({
  dependencies: [PageEmbedExtension, WikiClickableLinkExtension],
  name: '@lexical/wiki',
  nodes: [ItemEmbedNode, WikiLinkNode],
});

export const wikiEditorIntegration: EditorIntegration = {
  componentPickerOptions: (editor, showModal) => [
    itemPickerOption(editor),
    ...pageEmbedComponentPickerOptions(editor, showModal),
  ],
  extension: WikiExtension,
  isLinkNode: $isWikiLinkNode,
  LinkEditorPlugin: FloatingLinkEditorPlugin,
  nodes: [ItemEmbedNode, PageEmbedNode, WikiLinkNode],
};
