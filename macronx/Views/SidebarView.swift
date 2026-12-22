import SwiftUI

struct SidebarView: View {
    @Environment(MacronXStore.self) private var store
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Binding var preferredCompactColumn: NavigationSplitViewColumn

    var body: some View {
        List(selection: selectionBinding) {
            Section("Views") {
                scopeRow(
                    title: "Processed",
                    systemImage: "tray.full",
                    count: store.processedCount,
                    iconColor: .cyan
                )
                .tag(SidebarSelection.view(.processed))

                scopeRow(
                    title: "Archived",
                    systemImage: "archivebox",
                    count: store.archivedCount,
                    iconColor: .orange
                )
                .tag(SidebarSelection.view(.archived))
            }

            Section("\(store.availableTags.count) Tags") {
                scopeRow(
                    title: "All",
                    systemImage: "tag.slash",
                    count: store.indexView == .processed ? store.processedCount : store.archivedCount,
                    iconColor: .cyan
                )
                .tag(SidebarSelection.tag(""))

                ForEach(store.availableTags) { tag in
                    scopeRow(
                        title: tag.name,
                        systemImage: "tag.fill",
                        count: store.count(forTag: tag.name),
                        iconColor: TagPalette.color(for: tag.color)
                    )
                    .tag(SidebarSelection.tag(tag.name))
                }
            }

            Section("Server") {
                Button {
                    store.presentedSheet = .settings
                } label: {
                    HStack(spacing: 10) {
                        Circle()
                            .fill(statusColor)
                            .frame(width: 8, height: 8)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(EndpointConfig.displayHost(for: store.baseURL))
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text(statusCaption)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
                .accessibilityLabel("Server endpoint and token settings")
            }
        }
        .listStyle(.sidebar)
        .contentMargins(.top, 12, for: .scrollContent)
        .refreshable {
            await store.reloadAll()
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    store.presentedSheet = .settings
                } label: {
                    Label("Settings", systemImage: "gearshape")
                }
                .keyboardShortcut(",", modifiers: .command)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await store.reloadAll() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .keyboardShortcut("r", modifiers: .command)
            }
        }
    }

    private var activeSelection: SidebarSelection {
        if let tag = store.selectedTag {
            return .tag(tag)
        }
        return .view(store.indexView)
    }

    private var selectionBinding: Binding<SidebarSelection?> {
        Binding(
            get: {
                if horizontalSizeClass == .compact && preferredCompactColumn == .sidebar {
                    return nil
                }
                return activeSelection
            },
            set: { newValue in
                guard let newValue else { return }
                switch newValue {
                case .view(let view):
                    store.selectView(view)
                case .tag(let tagName):
                    store.selectTag(tagName.isEmpty ? nil : tagName)
                }
                if horizontalSizeClass == .compact {
                    preferredCompactColumn = .content
                }
            }
        )
    }

    private func scopeRow(title: String, systemImage: String, count: Int, iconColor: Color? = nil) -> some View {
        HStack {
            Label {
                Text(title)
                    .lineLimit(1)
            } icon: {
                if let iconColor {
                    Image(systemName: systemImage)
                        .foregroundStyle(iconColor)
                } else {
                    Image(systemName: systemImage)
                }
            }
            Spacer()
            Text("\(count)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }

    private var statusColor: Color {
        switch store.connectionState {
        case .connected: return .green
        case .connecting: return .orange
        case .needsToken: return .yellow
        case .unauthorized, .failed: return .red
        case .unknown: return .gray
        }
    }

    private var statusCaption: String {
        switch store.connectionState {
        case .connected:
            return "\(store.processedCount) processed · \(store.archivedCount) archived · \(store.availableTags.count) tags"
        case .connecting:
            return "Connecting…"
        case .needsToken:
            return "Token required — tap to configure"
        case .unauthorized:
            return "Unauthorized — check API token"
        case .failed:
            return "Unreachable — tap to configure"
        case .unknown:
            return "Tap to configure endpoint"
        }
    }
}
