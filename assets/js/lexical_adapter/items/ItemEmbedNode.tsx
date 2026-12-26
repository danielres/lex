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

const itemSchema = nodeSchema<ItemEmbedNode>()({
  itemId: withAccessors(stringValue(), {getter: {field: '__itemId'}}),
});

function ItemEmbed({itemId, nodeKey}: {itemId: string; nodeKey: NodeKey}) {
  const editable = useLexicalEditable();
  const [selected, setSelected, clearSelection] =
    useLexicalNodeSelection(nodeKey);

  return (
    <div
      className={`rounded border p-2 text-sm ${selected ? 'border-info' : 'border-base-content/20'}`}
      data-item-id={itemId}
      onClick={(event) => {
        if (!editable) return;
        event.stopPropagation();
        clearSelection();
        setSelected(true);
      }}
    >
      Item · {itemId}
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
    return <ItemEmbed itemId={this.getItemId()} nodeKey={this.getKey()} />;
  }
}
