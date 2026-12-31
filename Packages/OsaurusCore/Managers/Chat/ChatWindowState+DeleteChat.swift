//
//  ChatWindowState+DeleteChat.swift
//  osaurus
//
//  ⇧⌘⌫ (Chat ▸ Delete Chat): the chat on screen, or the chat highlighted
//  in the ⌘K palette. Same confirmation and teardown as Delete in a tab
//  or sidebar row.
//

import Foundation
import SwiftUI

extension ChatWindowState {

    /// The saved chat ⇧⌘⌫ would delete. In the palette, a highlighted
    /// chat wins; a highlighted command falls back to the conversation
    /// on screen. A blank tab or a page that is not showing a chat has
    /// none.
    func chatDeleteTarget() -> (id: UUID, title: String)? {
        if isCommandPalettePresented,
            let controller = commandPalette,
            let highlighted = controller.highlightedId,
            let item = controller.items.first(where: { $0.id == highlighted }),
            case .chat(let chat) = item,
            let saved = ChatSessionsManager.shared.session(for: chat.id)
        {
            return (saved.id, saved.title)
        }
        guard showsConversation, let id = session.sessionId,
            let saved = ChatSessionsManager.shared.session(for: id)
        else { return nil }
        return (id, saved.title)
    }

    /// Ask before deleting, unless Confirm Before Deleting Chats is off.
    /// Does nothing when there is no saved chat to delete, or a dialog is
    /// already up.
    func requestDeleteChatFromShortcut() {
        guard ThemedAlertCenter.shared.active(for: .chat(windowId)) == nil else { return }
        guard let target = chatDeleteTarget() else { return }
        let keepingPalette = isCommandPalettePresented
        if DeleteConfirmationPreference.shared.skip {
            performChatDeletion(id: target.id, keepingPalette: keepingPalette)
            return
        }
        let scope = ThemedAlertScope.chat(windowId)
        let requestId = UUID()
        ThemedAlertCenter.shared.present(
            ThemedAlertRequest(
                id: requestId,
                title: "Delete Conversation?",
                message: L("\"\(target.title)\" will be removed permanently. This can't be undone."),
                accessory: AnyView(DontAskAgainToggle()),
                buttons: [
                    .cancel(L("Cancel")),
                    .destructive(L("Delete")) { [weak self] in
                        self?.performChatDeletion(id: target.id, keepingPalette: keepingPalette)
                    },
                ],
                onDismiss: {
                    ThemedAlertCenter.shared.dismiss(scope: scope, id: requestId)
                }
            ),
            scope: scope
        )
    }

    /// `ChatWindowManager.deleteSession` is the shared teardown. Deleting
    /// the chat on screen leaves a blank tab; if another tab is open, that
    /// blank tab closes and the neighbor takes over. The last chat leaves
    /// the blank tab, the same empty state as closing the last conversation.
    func performChatDeletion(id: UUID, keepingPalette: Bool) {
        let deletedActive = session.sessionId == id
        if keepingPalette { commandPalette?.beginSettlingAfterDelete() }
        // This window may not be registered with ChatWindowManager (tests
        // construct ChatWindowState directly). The manager still prepares
        // every registered window before it deletes the row.
        prepareForSessionDeletion(id: id)
        ChatWindowManager.shared.deleteSession(id: id)
        if deletedActive { landAfterDeletingActiveChat() }
        refreshSessions()
        if keepingPalette {
            commandPalette?.finishSettlingAfterDelete()
        }
    }

    /// After the open chat is deleted, move to a remaining strip tab when
    /// one exists. A lone blank tab is the empty state.
    private func landAfterDeletingActiveChat() {
        guard let active = tabs.first(where: { $0.id == activeTabId }),
            active.session.sessionId == nil,
            isBlank(active.session),
            stripTabs.count > 1
        else { return }
        closeStripTab(id: active.id)
    }
}
