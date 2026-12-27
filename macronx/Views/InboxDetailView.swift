import QuickLook
import SwiftUI

struct InboxDetailView: View {
    @Environment(MacronXStore.self) private var store
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private var loadedDetail: Inbox? {
        guard let selectedID = store.selectedInboxID,
              let detail = store.currentInbox,
              detail.id == selectedID else {
            return nil
        }
        return detail
    }

    private var activeSummary: Inbox? {
        loadedDetail ?? store.selectedInboxSummary
    }

    var body: some View {
        let detail = loadedDetail
        let summary = activeSummary

        Group {
            if let summary {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        headerView(for: summary)

                        Divider()

                        if let detail {
                            bodySection(for: detail)
                        } else {
                            ProgressView("Loading item…")
                                .frame(maxWidth: .infinity)
                                .padding(.top, 36)
                        }
                    }
                    .padding()
                    .frame(maxWidth: 820, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .center)
                }
                .focusable()
                .onKeyPress(.space) {
                    guard store.hasAudioToPlay else { return .ignored }
                    store.toggleAudioPlayback()
                    return .handled
                }
                .onKeyPress(.leftArrow) {
                    guard store.audio.activeAttachmentID != nil else { return .ignored }
                    store.audio.seek(by: -5)
                    return .handled
                }
                .onKeyPress(.rightArrow) {
                    guard store.audio.activeAttachmentID != nil else { return .ignored }
                    store.audio.seek(by: 5)
                    return .handled
                }
                .refreshable {
                    await store.loadDetail(id: summary.id)
                }
            } else if store.isLoadingDetail {
                ProgressView("Loading brief…")
            } else {
                ContentUnavailableView(
                    "Select an Inbox Item",
                    systemImage: "sidebar.left",
                    description: Text("Choose an item from the list to view its contents and attachments.")
                )
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .inspector(
            isPresented: Binding(
                get: {
                    horizontalSizeClass == .regular && store.isInspectorVisible && activeSummary != nil
                },
                set: { newValue in
                    if horizontalSizeClass == .regular {
                        store.isInspectorVisible = newValue
                    }
                }
            )
        ) {
            if let inspectorInbox = detail ?? summary {
                AttachmentInspectorView(inbox: inspectorInbox, showMetadata: true)
                    .inspectorColumnWidth(min: 250, ideal: 300, max: 380)
            }
        }
        .toolbar {
            if let summary {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if store.hasAudioToPlay {
                        Button {
                            store.toggleAudioPlayback()
                        } label: {
                            Label(
                                store.audio.isPlaying ? "Pause Audio" : "Play Audio",
                                systemImage: store.audio.isPlaying ? "pause.circle.fill" : "play.circle"
                            )
                        }
                        .tint(.purple)
                    }

                    Button {
                        Task { await store.toggleArchive(inbox: detail ?? summary) }
                    } label: {
                        Label(
                            summary.archived ? "Unarchive" : "Archive",
                            systemImage: summary.archived ? "arrow.uturn.backward.circle" : "archivebox"
                        )
                    }
                    .keyboardShortcut("a", modifiers: [.command, .shift])

                    Button {
                        if horizontalSizeClass == .regular {
                            store.toggleInspector()
                        } else {
                            store.presentedSheet = .attachments(inbox: detail ?? summary)
                        }
                    } label: {
                        Label(
                            "Details & Files",
                            systemImage: horizontalSizeClass == .regular ? "sidebar.right" : "paperclip"
                        )
                    }
                    .keyboardShortcut("i", modifiers: [.command, .shift])

                    Menu {
                        Button {
                            if let detail {
                                store.copyBody(of: detail)
                            }
                        } label: {
                            Label("Copy Markdown Body", systemImage: "doc.on.doc")
                        }
                        .disabled(detail == nil)
                        .keyboardShortcut("c", modifiers: [.command, .shift])

                        Button {
                            UIPasteboard.general.string = summary.displayName
                            store.showToast("Copied name", isError: false)
                        } label: {
                            Label("Copy Name", systemImage: "textformat")
                        }

                        Button {
                            Task { await store.loadDetail(id: summary.id) }
                        } label: {
                            Label("Refresh Item", systemImage: "arrow.clockwise")
                        }
                    } label: {
                        Label("More", systemImage: "ellipsis.circle")
                    }
                }
            }
        }
    }

    private func headerView(for summary: Inbox) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(summary.displayName)
                .font(.title3.weight(.semibold))
                .textSelection(.enabled)

            if let summaryText = summary.summary?.trimmingCharacters(in: .whitespacesAndNewlines),
               !summaryText.isEmpty {
                Text(summaryText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Label("#\(summary.id)", systemImage: "number")
                        .font(.caption.monospacedDigit().weight(.medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.secondary.opacity(0.14), in: .capsule)
                        .foregroundStyle(.secondary)

                    if !summary.source.isEmpty {
                        Label(summary.source, systemImage: "antenna.radiowaves.left.and.right")
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.cyan.opacity(0.14), in: .capsule)
                            .foregroundStyle(.cyan)
                    }

                    if let tag = summary.tag?.trimmingCharacters(in: .whitespacesAndNewlines), !tag.isEmpty {
                        let tint = store.tagColor(for: tag)
                        Label(tag, systemImage: "tag.fill")
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(tint.opacity(0.14), in: .capsule)
                            .foregroundStyle(tint)
                    }

                    Button {
                        if horizontalSizeClass == .regular {
                            store.toggleInspector()
                        } else {
                            store.presentedSheet = .attachments(inbox: loadedDetail ?? summary)
                        }
                    } label: {
                        Label(
                            "\(summary.attachments.count) file\(summary.attachments.count == 1 ? "" : "s")",
                            systemImage: "paperclip"
                        )
                        .font(.caption.monospacedDigit().weight(.medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.blue.opacity(0.14), in: .capsule)
                        .foregroundStyle(.blue)
                    }
                    .buttonStyle(.plain)

                    let createdLong = Formatting.dateTimeLong(summary.createdAt)
                    if !createdLong.isEmpty {
                        Label(createdLong, systemImage: "clock")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func bodySection(for detail: Inbox) -> some View {
        let bodyText = detail.body ?? ""
        if bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            ContentUnavailableView(
                "No Body Content",
                systemImage: "doc.text",
                description: Text("This inbox item does not include a Markdown body.")
            )
            .padding(.top, 24)
        } else {
            ReadOnlyMarkdownView(blocks: MarkdownBlockParser.parse(bodyText))
        }
    }
}

struct ReadOnlyMarkdownView: View {
    let blocks: [MarkdownBlock]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(blocks) { block in
                switch block {
                case .heading(_, let level, let text):
                    inlineMarkdownText(text)
                        .font(headingFont(for: level))
                        .fontWeight(.bold)
                        .foregroundStyle(level == 1 ? .orange : (level == 2 ? .cyan : .primary))
                        .padding(.top, level == 1 ? 10 : 6)
                        .textSelection(.enabled)

                case .codeBlock(_, let language, let code):
                    VStack(alignment: .leading, spacing: 4) {
                        if let language {
                            Text(language.uppercased())
                                .font(.caption2.monospaced().weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        ScrollView(.horizontal, showsIndicators: false) {
                            Text(code)
                                .font(.system(.callout, design: .monospaced))
                                .foregroundStyle(.green)
                                .textSelection(.enabled)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 10))
                    .padding(.vertical, 4)

                case .blockquote(_, let text):
                    HStack(alignment: .top, spacing: 10) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color.blue.opacity(0.7))
                            .frame(width: 3)
                        inlineMarkdownText(text)
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    .padding(.vertical, 2)

                case .listItem(_, let indentLevel, let marker, let text):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(listMarkerText(for: marker, indentLevel: indentLevel))
                            .font(listMarkerFont(for: marker))
                            .foregroundStyle(.secondary)
                            .frame(
                                minWidth: listMarkerMinWidth(for: marker),
                                alignment: listMarkerAlignment(for: marker)
                            )

                        inlineMarkdownText(text)
                            .font(.body)
                            .textSelection(.enabled)
                    }
                    .padding(.leading, CGFloat(min(indentLevel, 6)) * 16)
                    .padding(.vertical, 1)

                case .divider:
                    Divider()
                        .padding(.vertical, 6)

                case .table(_, let headers, let alignments, let rows):
                    MarkdownTableView(
                        headers: headers,
                        alignments: alignments,
                        rows: rows
                    )
                    .padding(.vertical, 4)

                case .text(_, let text):
                    inlineMarkdownText(text)
                        .font(.body)
                        .textSelection(.enabled)

                case .spacer:
                    Color.clear.frame(height: 6)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func headingFont(for level: Int) -> Font {
        switch level {
        case 1: return .title2
        case 2: return .title3
        default: return .headline
        }
    }

    private func listMarkerText(for marker: MarkdownListMarker, indentLevel: Int) -> String {
        switch marker {
        case .bullet:
            switch indentLevel {
            case 0: return "•"
            case 1: return "◦"
            default: return "▪"
            }
        case .ordered(let number):
            return "\(number)."
        }
    }

    private func listMarkerFont(for marker: MarkdownListMarker) -> Font {
        switch marker {
        case .bullet:
            return .body
        case .ordered:
            return .body.monospacedDigit()
        }
    }

    private func listMarkerMinWidth(for marker: MarkdownListMarker) -> CGFloat {
        switch marker {
        case .bullet:
            return 12
        case .ordered:
            return 22
        }
    }

    private func listMarkerAlignment(for marker: MarkdownListMarker) -> Alignment {
        switch marker {
        case .bullet:
            return .center
        case .ordered:
            return .trailing
        }
    }

    private func inlineMarkdownText(_ raw: String) -> Text {
        Self.makeInlineMarkdownText(raw)
    }

    fileprivate static func makeInlineMarkdownText(_ raw: String) -> Text {
        if let attributed = try? AttributedString(
            markdown: raw,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            return Text(attributed)
        }
        return Text(raw)
    }
}

private struct MarkdownTableView: View {
    let headers: [String]
    let alignments: [MarkdownTableAlignment]
    let rows: [[String]]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: true) {
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow {
                    ForEach(Array(headers.enumerated()), id: \.offset) { colIndex, header in
                        let colAlignment = alignment(at: colIndex)
                        cellView(
                            text: header,
                            alignment: colAlignment,
                            isHeader: true,
                            background: Color(.secondarySystemBackground)
                        )
                        .gridColumnAlignment(horizontalAlignment(for: colAlignment))
                    }
                }

                if !rows.isEmpty {
                    Divider()
                        .gridCellUnsizedAxes(.horizontal)
                }

                ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                    let rowBackground = rowIndex.isMultiple(of: 2)
                        ? Color.clear
                        : Color(.secondarySystemBackground).opacity(0.45)

                    GridRow {
                        ForEach(Array(headers.indices), id: \.self) { colIndex in
                            let value = colIndex < row.count ? row[colIndex] : ""
                            cellView(
                                text: value,
                                alignment: alignment(at: colIndex),
                                isHeader: false,
                                background: rowBackground
                            )
                        }
                    }

                    if rowIndex < rows.count - 1 {
                        Divider()
                            .gridCellUnsizedAxes(.horizontal)
                    }
                }
            }
            .background(Color(.systemBackground))
            .clipShape(.rect(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
            }
        }
    }

    private func cellView(
        text: String,
        alignment: MarkdownTableAlignment,
        isHeader: Bool,
        background: Color
    ) -> some View {
        MaxWidthCellLayout(maxWidth: 280) {
            ReadOnlyMarkdownView.makeInlineMarkdownText(text)
                .font(isHeader ? .subheadline.weight(.semibold) : .subheadline)
                .foregroundStyle(.primary)
                .multilineTextAlignment(textAlignment(for: alignment))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(minWidth: 72, maxWidth: .infinity, maxHeight: .infinity, alignment: frameAlignment(for: alignment))
        .background(background)
        .textSelection(.enabled)
    }

    private func alignment(at index: Int) -> MarkdownTableAlignment {
        index < alignments.count ? alignments[index] : .leading
    }

    private func horizontalAlignment(for alignment: MarkdownTableAlignment) -> HorizontalAlignment {
        switch alignment {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }

    private func frameAlignment(for alignment: MarkdownTableAlignment) -> Alignment {
        switch alignment {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }

    private func textAlignment(for alignment: MarkdownTableAlignment) -> TextAlignment {
        switch alignment {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }
}

/// Clamps the width proposed to table cell text inside a horizontal `ScrollView`,
/// allowing short cells to hug their content while long cells wrap instead of truncating.
private struct MaxWidthCellLayout: Layout {
    let maxWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let subview = subviews.first else { return .zero }
        let clampedWidth: CGFloat
        if let proposed = proposal.width, proposed.isFinite {
            clampedWidth = min(proposed, maxWidth)
        } else {
            clampedWidth = maxWidth
        }
        return subview.sizeThatFits(ProposedViewSize(width: clampedWidth, height: proposal.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let subview = subviews.first else { return }
        let clampedWidth = min(bounds.width, maxWidth)
        subview.place(
            at: bounds.origin,
            anchor: .topLeading,
            proposal: ProposedViewSize(width: clampedWidth, height: bounds.height)
        )
    }
}
