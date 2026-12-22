import SwiftUI

struct RootSplitView: View {
    @Environment(MacronXStore.self) private var store

    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var preferredCompactColumn: NavigationSplitViewColumn = .content

    var body: some View {
        @Bindable var bindableStore = store

        NavigationSplitView(
            columnVisibility: $columnVisibility,
            preferredCompactColumn: $preferredCompactColumn
        ) {
            SidebarView(preferredCompactColumn: $preferredCompactColumn)
                .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 320)
        } content: {
            InboxListView()
                .navigationSplitViewColumnWidth(min: 260, ideal: 340, max: 440)
        } detail: {
            InboxDetailView()
        }
        .navigationSplitViewStyle(.balanced)
        .sheet(item: $bindableStore.presentedSheet) { sheet in
            switch sheet {
            case .settings:
                SettingsSheet()
            case .attachments(let inbox):
                AttachmentInspectorSheet(inbox: inbox)
            }
        }
        .overlay(alignment: .bottom) {
            if let toast = store.toast {
                ToastBanner(message: toast) {
                    store.dismissToast()
                }
                .padding(.bottom, 16)
            }
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.85), value: store.toast)
    }
}
