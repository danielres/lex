import {DecoratorBlockNode} from '@lexical/react/LexicalDecoratorBlockNode';
import {useLexicalEditable} from '@lexical/react/useLexicalEditable';
import {useLexicalNodeSelection} from '@lexical/react/useLexicalNodeSelection';
import {
  type ElementFormatType,
  type NodeKey,
  nodeSchema,
  stringValue,
  withAccessors,
} from 'lexical';
import {useEffect, useRef, useState} from 'react';

const itemSchema = nodeSchema<ItemEmbedNode>()({
  itemId: withAccessors(stringValue(), {getter: {field: '__itemId'}}),
});

function ItemEmbed({itemId, nodeKey}: {itemId: string; nodeKey: NodeKey}) {
  const root = useRef<HTMLDivElement>(null);
  const [html, setHtml] = useState<string | null>();
  useEffect(() => {
    root.current?.dispatchEvent(
      new CustomEvent('lexical:item-preview', {
        bubbles: true,
        detail: {id: itemId, render: setHtml},
      }),
    );
  }, [itemId]);

  const editable = useLexicalEditable();
  const [selected, setSelected, clearSelection] =
    useLexicalNodeSelection(nodeKey);

  const preview = html ? (
    <span
      className="grid grid-cols-[1fr_auto] items-baseline gap-x-4"
      dangerouslySetInnerHTML={{__html: html}}
    />
  ) : (
    <span className="opacity-60">
      {html === null ? 'Item unavailable' : 'Loading item…'}
    </span>
  );

  return (
    <div
      className={`rounded border text-sm ${selected ? 'border-info' : 'border-base-content/20'}`}
      ref={root}
      data-item-id={itemId}
    >
      {editable ? (
        <div
          className="p-2"
          onClick={(event) => {
            event.stopPropagation();
            clearSelection();
            setSelected(true);
          }}
        >
          {preview}
        </div>
      ) : (
        <button
          type="button"
          className={`w-full p-2 text-left ${html ? 'clickable' : ''}`}
          data-open-item={itemId}
          disabled={!html}
          aria-haspopup="dialog"
        >
          {preview}
        </button>
      )}
    </div>
  );
}

export class ItemEmbedNode extends DecoratorBlockNode {
  __itemId: string;

  $config() {
    return this.config('item-embed', {
      extends: DecoratorBlockNode,
      json: itemSchema,
    });
  }

  static clone(node: ItemEmbedNode) {
    return new ItemEmbedNode(node.__itemId, node.__format, node.__key);
  }

  constructor(itemId = '', format?: ElementFormatType, key?: NodeKey) {
    super(format, key);
    this.__itemId = itemId;
  }

  getItemId() {
    return this.getLatest().__itemId;
  }

  setItemId(itemId: string): this {
    const writable = this.getWritable();
    writable.__itemId = itemId;
    return writable;
  }

  updateDOM(): false {
    return false;
  }

  decorate() {
    return (
      <ItemEmbed
        key={this.getItemId()}
        itemId={this.getItemId()}
        nodeKey={this.getKey()}
      />
    );
  }
}
