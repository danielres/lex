/**
 * The editor is derived from Meta's Lexical playground, licensed under MIT.
 */

import './fonts.css';

import {createRoot} from 'react-dom/client';
import type {ReactNode} from 'react';

import PlaygroundApp from './App';
import type {Collaborator, EditorCollaboration} from './collaboration';
import {
  type DocumentSnapshot,
  DocumentSnapshotRegistry,
} from './documentSnapshots';
import type {EditorIntegration} from './integration';
import './setupEnv';

export type {DocumentSnapshot} from './documentSnapshots';

export interface MountedEditor {
  captureDocumentSnapshots(): Promise<DocumentSnapshot[]>;
  restoreRevision(
    lexicalState: DocumentSnapshot['lexicalState'],
  ): Promise<DocumentSnapshot[]>;
  setEditable(editable: boolean): void;
  refresh(): void;
  unmount(): void;
}

export function mountEditor(
  element: HTMLElement,
  {
    collaborator,
    collaboration,
    initialEditable,
    integration,
    renderEnvironment,
    toolbarTarget,
  }: {
    collaborator: Collaborator;
    collaboration: EditorCollaboration;
    initialEditable: boolean;
    integration: EditorIntegration;
    toolbarTarget?: HTMLElement | null;
    renderEnvironment: (children: ReactNode) => ReactNode;
  },
): MountedEditor {
  const snapshotRegistry = new DocumentSnapshotRegistry(initialEditable);
  const root = createRoot(element);
  let editable = initialEditable;

  const render = () => {
    const editor = (
      <PlaygroundApp
        collaborator={collaborator}
        editable={editable}
        integration={integration}
        providerFactory={collaboration.providerFactory}
        snapshotRegistry={snapshotRegistry}
        toolbarTarget={toolbarTarget}
      />
    );

    root.render(renderEnvironment(editor));
  };

  render();

  return {
    async captureDocumentSnapshots() {
      const snapshots = snapshotRegistry.capture();
      await collaboration.confirmUpdatesApplied();
      return snapshots;
    },
    async restoreRevision(lexicalState) {
      await snapshotRegistry.restoreMain(lexicalState);
      await collaboration.confirmUpdatesApplied();
      return snapshotRegistry.capture();
    },
    setEditable(nextEditable) {
      if (editable !== nextEditable) {
        editable = nextEditable;
        snapshotRegistry.setEditable(editable);
        render();
      }
    },
    refresh() {
      render();
    },
    unmount() {
      root.unmount();
      collaboration.destroy();
    },
  };
}
