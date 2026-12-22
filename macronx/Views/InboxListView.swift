import SwiftUI

struct InboxListView: View {
    @Environment(MacronXStore.self) private var store

    var body: some View {
        let searchBinding = Binding(
            get: { store.searchQuery },
            set: { store.setSearchQuery($0) }
        )

        Group {
            if !store.hasToken {
                ContentUnavailableView {
                    Label("API Token Required", systemImage: "key.horizontal")
                } description: {
                    Text("Configure your MacronX endpoint and Bearer API token to load your inbox.")
                } actions: {
                    Button {
                        store.presentedSheet = .settings
                    } label: {
                        Text("Configure Server")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                    .frame(width: 240)
                }
            } else if store.connectionState == .unauthorized {
                ContentUnavailableView {
                    Label("Unauthorized", systemImage: "lock.slash")
                } description: {
                    Text("Your API token was rejected by \(EndpointConfig.displayHost(for: store.baseURL)).")
                } actions: {
                    Button {
                        store.presentedSheet = .settings
                    } label: {
                        Text("Update Token")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                    .frame(width: 240)
                }
            } else if store.isLoadingList && store.inboxes.isEmpty {
                ProgressView("Loading inbox…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if store.filteredInboxes.isEmpty {
                ContentUnavailableView {
                    Label("No Inbox Items", systemImage: store.indexView == .archived ? "archivebox" : "tray")
                } description: {
                    if !store.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("No items match “\(store.searchQuery)”.")
                    } else if let tag = store.selectedTag {
                        Text("No \(store.indexView.title.lowercased()) items tagged “\(tag)”.")
                    } else {
                        Text("No \(store.indexView.title.lowercased()) items right now.")
                    }
                } actions: {
                    if !store.searchQuery.isEmpty {
                        Button("Clear Search") {
                            store.setSearchQuery("")
                        }
                        .buttonStyle(.glass)
                    } else if store.selectedTag != nil {
                        Button("Show All Tags") {
                            store.selectTag(nil)
                        }
                        .buttonStyle(.glass)
                    }
                }
            } else {
                List(selection: Binding(
                    get: { store.selectedInboxID },
                    set: { store.selectInbox(id: $0) }
                )) {
                    ForEach(store.filteredInboxes) { inbox in
                        InboxRow(
                            inbox: inbox,
                            tagColor: store.tagColor(for: inbox.tag)
                        )
                        .tag(inbox.id)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button {
                                Task { await store.toggleArchive(inbox: inbox) }
                            } label: {
                                Label(
                                    inbox.archived ? "Unarchive" : "Archive",
                                    systemImage: inbox.archived ? "arrow.uturn.backward" : "archivebox"
                                )
                            }
                            .tint(inbox.archived ? .green : .orange)
                        }
                        .contextMenu {
                            Button {
                                Task { await store.toggleArchive(inbox: inbox) }
                            } label: {
                                Label(
                                    inbox.archived ? "Unarchive" : "Archive",
                                    systemImage: inbox.archived ? "arrow.uturn.backward" : "archivebox"
                                )
                            }

                            if let summary = inbox.summary, !summary.isEmpty {
                                Button {
                                    UIPasteboard.general.string = summary
                                    store.showToast("Copied summary", isError: false)
                                } label: {
                                    Label("Copy Summary", systemImage: "doc.on.doc")
                                }
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle(store.currentListTitle)
        .searchable(
            text: searchBinding,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Search inbox"
        )
        .refreshable {
            await store.reloadAll()
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    store.toggleIndexView()
                } label: {
                    Label(
                        store.indexView == .processed ? "Show Archived" : "Show Processed",
                        systemImage: store.indexView == .processed ? "archivebox" : "tray.full"
                    )
                }
                .keyboardShortcut("t", modifiers: [.command, .shift])
            }
        }
    }
}

private struct InboxRow: View {
    let inbox: Inbox
    let tagColor: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(inbox.displayName)
                .font(.headline)
                .lineLimit(2)

            if let summary = inbox.summary?.trimmingCharacters(in: .whitespacesAndNewlines),
               !summary.isEmpty {
                Text(summary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            HStack(spacing: 8) {
                if let tag = inbox.tag?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !tag.isEmpty {
                    Text(tag)
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(tagColor.opacity(0.15), in: .capsule)
                        .foregroundStyle(tagColor)
                        .lineLimit(1)
                }

                if inbox.hasImage {
                    Image(systemName: "photo")
                        .font(.caption2)
                        .foregroundStyle(.cyan)
                }

                if inbox.hasAudio {
                    Image(systemName: "waveform")
                        .font(.caption2)
                        .foregroundStyle(.purple)
                }

                if !inbox.attachments.isEmpty {
                    Label("\(inbox.attachments.count)", systemImage: "paperclip")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 4)

                let created = Formatting.dateShort(inbox.createdAt)
                if !created.isEmpty {
                    Text(created)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 3)
    }
}
