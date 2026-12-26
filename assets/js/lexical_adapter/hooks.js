import {mountLexicalEditor} from './mount'
import {mountRevisionPreview} from './revisionPreviewMount'
import {
  createWikiPageRepository,
  documentSnapshotsToParams,
} from './wiki/repository'

const collaboratorFromElement = (element) => {
  const displayName = element.dataset.collaboratorDisplayName
  const hue = Number(element.dataset.collaboratorHue)

  if (!displayName || !Number.isInteger(hue) || hue < 0 || hue > 359) {
    throw new Error('Invalid collaborator data')
  }

  return {displayName, hue}
}

export const createLexicalHooks = (csrfToken) => ({
  EditorItems: {
    mounted() {
      // Revision diffs copy the preview HTML without its React event handlers.
      this.el.addEventListener('click', (event) => {
        const button = event.target.closest('button[data-open-item]')
        if (button) this.pushEvent(this.el.dataset.itemShowEvent, {id: button.dataset.openItem})
      })
      this.el.addEventListener('lexical:item-preview', ({detail: {id, render}}) => {
        this.pushEvent(this.el.dataset.itemPreviewEvent, {id}, ({html}) => render(html))
      })
    },
  },

  LexicalEditor: {
    mounted() {
      const requestPage = (event, payload) =>
        new Promise((resolve) => this.pushEvent(event, payload, resolve))
      const ensurePageEvent = this.el.dataset.ensurePageEvent
      const resolvePageEvent = this.el.dataset.resolvePageEvent
      const loadPageContentEvent = this.el.dataset.loadPageContentEvent
      const savePageEvent = this.el.dataset.savePageEvent
      const saveEvent = this.el.dataset.saveEvent
      const saveRestoredEvent = this.el.dataset.saveRestoredEvent
      const restorePreserveEvent = this.el.dataset.restorePreserveEvent
      const restoreStartedEvent = this.el.dataset.restoreStartedEvent
      const saveRequestEvent = this.el.dataset.saveRequestEvent

      const wikiPageRepository = createWikiPageRepository({
        saveEvent: savePageEvent,
        csrfToken,
        ensureEvent: ensurePageEvent,
        loadContentEvent: loadPageContentEvent,
        request: requestPage,
        resolveEvent: resolvePageEvent,
        spaceId: this.el.dataset.spaceId,
      })

      const toolbarTargetId = this.el.dataset.toolbarTargetId
      const toolbarTarget = toolbarTargetId
        ? this.el.ownerDocument.getElementById(toolbarTargetId)
        : null

      this.pageReferences = this.el.dataset.pages || '[]'
      this.lexicalEditor = mountLexicalEditor(this.el, {
        collaborator: collaboratorFromElement(this.el),
        csrfToken,
        documentId: this.el.dataset.documentId,
        initialEditable: this.el.dataset.editable === 'true',
        initialPages: JSON.parse(this.pageReferences),
        spaceId: this.el.dataset.spaceId,
        toolbarTarget,
        wikiPageRepository,
      })

      this.openItemPicker = (event) => {
        this.finishItemPicker = event.detail
        this.pushEvent(this.el.dataset.itemPickerEvent, {})
      }
      this.el.addEventListener('lexical:pick-item', this.openItemPicker)
      this.itemPickerRef = this.handleEvent('item_picker_closed', ({id}) => {
        this.finishItemPicker?.(id)
        this.finishItemPicker = null
      })

      this.saveRequestRef = this.handleEvent(
        saveRequestEvent,
        async ({request_id}) => {
          try {
            if (!this.lexicalEditor) {
              throw new Error('Lexical editor is not mounted')
            }

            this.lexicalEditor.setEditable(false)
            const snapshots =
              await this.lexicalEditor.captureDocumentSnapshots()
            const documents = documentSnapshotsToParams(snapshots)

            this.pushEvent(saveEvent, {documents, request_id})
          } catch (error) {
            const reason =
              error instanceof Error ? error.message : String(error)
            this.pushEvent(saveEvent, {error: reason, request_id})
          }
        },
      )

      this.pageContentUpdatedRef = this.handleEvent(
        'page_content_updated',
        ({content_hash, lexical_state, page_id}) => {
          this.lexicalEditor?.setPageContent(page_id, {
            contentHash: content_hash,
            lexicalState: lexical_state,
          })
        },
      )

      this.restoreStartedRef = this.handleEvent(
        restoreStartedEvent,
        async ({lexical_state, revision_id}) => {
          try {
            if (!this.lexicalEditor)
              throw new Error('Lexical editor is not mounted')

            const currentSnapshots =
              await this.lexicalEditor.captureDocumentSnapshots()
            const preserveReply = await requestPage(restorePreserveEvent, {
              documents: documentSnapshotsToParams(currentSnapshots),
            })

            if (!preserveReply.ok) return

            const snapshots =
              await this.lexicalEditor.restoreRevision(lexical_state)

            this.pushEvent(saveRestoredEvent, {
              documents: documentSnapshotsToParams(snapshots),
              revision_id,
            })
          } catch (_error) {
            this.pushEvent(saveRestoredEvent, {
              error: 'restore_failed',
              revision_id,
            })
          }
        },
      )
    },

    updated() {
      this.lexicalEditor?.setEditable(this.el.dataset.editable === 'true')
      const pages = this.el.dataset.pages || '[]'
      if (pages !== this.pageReferences) {
        this.pageReferences = pages
        this.lexicalEditor?.setPages(JSON.parse(pages))
      }
    },

    destroyed() {
      this.el.removeEventListener('lexical:pick-item', this.openItemPicker)
      this.removeHandleEvent(this.itemPickerRef)
      this.removeHandleEvent(this.saveRequestRef)
      this.removeHandleEvent(this.pageContentUpdatedRef)
      this.removeHandleEvent(this.restoreStartedRef)
      this.lexicalEditor?.unmount()
    },
  },

  LexicalRevisionPreview: {
    mounted() {
      const requestPage = (event, payload) =>
        new Promise((resolve) => this.pushEvent(event, payload, resolve))
      const wikiPageRepository = createWikiPageRepository({
        saveEvent: this.el.dataset.savePageEvent,
        csrfToken,
        ensureEvent: this.el.dataset.ensurePageEvent,
        loadContentEvent: this.el.dataset.loadPageContentEvent,
        request: requestPage,
        resolveEvent: this.el.dataset.resolvePageEvent,
        spaceId: this.el.dataset.spaceId,
      })

      this.pageReferences = this.el.dataset.pages || '[]'
      this.revisionPreview = mountRevisionPreview(
        this.el,
        collaboratorFromElement(this.el),
        this.el.dataset.pageId,
        JSON.parse(this.el.dataset.lexicalState),
        JSON.parse(this.el.dataset.previousLexicalState),
        JSON.parse(this.pageReferences),
        wikiPageRepository,
      )

      this.pageContentUpdatedRef = this.handleEvent(
        'page_content_updated',
        ({content_hash, lexical_state, page_id}) => {
          this.revisionPreview?.setPageContent(page_id, {
            contentHash: content_hash,
            lexicalState: lexical_state,
          })
        },
      )
    },

    updated() {
      const pages = this.el.dataset.pages || '[]'
      if (pages !== this.pageReferences) {
        this.pageReferences = pages
        this.revisionPreview?.setPages(JSON.parse(pages))
      }
    },

    destroyed() {
      this.removeHandleEvent(this.pageContentUpdatedRef)
      this.revisionPreview?.unmount()
    },
  },
})
