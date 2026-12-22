import QuickLook
import SwiftUI

struct AttachmentInspectorView: View {
    @Environment(MacronXStore.self) private var store
    let inbox: Inbox
    var showMetadata = true

    var body: some View {
        @Bindable var bindableStore = store

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if showMetadata {
                    metadataCard
                }

                attachmentsSection
            }
            .padding(14)
        }
        .background(Color(.systemGroupedBackground))
        .quickLookPreview($bindableStore.previewFileURL)
    }

    private var metadataCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Details")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            VStack(spacing: 8) {
                metadataRow(key: "ID", value: "\(inbox.id)", valueColor: .cyan)
                metadataRow(key: "Source", value: inbox.source.isEmpty ? "—" : inbox.source, valueColor: .cyan)
                metadataRow(
                    key: "Tag",
                    value: inbox.tag?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? inbox.tag! : "—",
                    valueColor: store.tagColor(for: inbox.tag)
                )
                metadataRow(key: "Created", value: Formatting.dateTimeCompact(inbox.createdAt), valueColor: .primary)
                metadataRow(key: "Files", value: "\(inbox.attachments.count)", valueColor: .primary)
            }
            .padding(12)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 12))
        }
    }

    private func metadataRow(key: String, value: String, valueColor: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(key)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(width: 58, alignment: .leading)
            Text(value)
                .font(.caption.monospaced())
                .foregroundStyle(valueColor)
                .lineLimit(2)
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private var attachmentsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Attachments")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            if inbox.attachments.isEmpty {
                ContentUnavailableView(
                    "No Attachments",
                    systemImage: "paperclip",
                    description: Text("This inbox item has no attached files.")
                )
                .padding(.vertical, 12)
            } else {
                VStack(spacing: 6) {
                    ForEach(inbox.attachments) { attachment in
                        attachmentRow(attachment)
                    }
                }

                if let selected = store.selectedAttachment {
                    Divider()
                        .padding(.vertical, 4)
                    selectedPreview(for: selected)
                }
            }
        }
    }

    private func attachmentRow(_ attachment: Attachment) -> some View {
        let isSelected = store.selectedAttachment?.id == attachment.id
        let accent: Color = attachment.isImage ? .cyan : (attachment.isAudio ? .purple : .secondary)

        return Button {
            store.selectAttachment(attachment)
        } label: {
            HStack(spacing: 8) {
                Text(attachment.typeTag)
                    .font(.caption2.monospaced().weight(.bold))
                    .foregroundStyle(accent)
                    .frame(width: 44, alignment: .leading)

                Text(attachment.sanitizedFilename)
                    .font(.subheadline.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer(minLength: 4)

                Text(Formatting.humanSize(attachment.byteSize))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                isSelected ? accent.opacity(0.14) : Color(.secondarySystemGroupedBackground),
                in: .rect(cornerRadius: 10)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(isSelected ? accent.opacity(0.5) : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func selectedPreview(for attachment: Attachment) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if attachment.isImage {
                imagePreviewPanel(for: attachment)
            } else if attachment.isAudio {
                AudioMiniPlayerView(
                    attachment: attachment,
                    audio: store.audio,
                    isActive: store.audio.activeAttachmentID == attachment.id,
                    isLoaded: store.rawBytesCache[attachment.id] != nil,
                    loadState: store.assetStates[attachment.id],
                    onPlayPause: {
                        store.playAttachment(attachment)
                    },
                    onRetry: {
                        store.requestAttachment(attachment)
                    }
                )
            } else {
                filePreviewPanel(for: attachment)
            }

            // Open / Share actions
            HStack(spacing: 8) {
                Button {
                    Task { await store.openAttachmentPreview(attachment) }
                } label: {
                    Label("Open", systemImage: "eye")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                if let fileURL = store.temporaryFileURL(for: attachment) {
                    ShareLink(item: fileURL) {
                        Label("Share", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
    }

    @ViewBuilder
    private func imagePreviewPanel(for attachment: Attachment) -> some View {
        let state = store.assetStates[attachment.id]

        Group {
            if let image = store.image(for: attachment.id) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 300)
                    .clipShape(.rect(cornerRadius: 12))
                    .onTapGesture {
                        Task { await store.openAttachmentPreview(attachment) }
                    }
                    .accessibilityLabel("Preview of \(attachment.sanitizedFilename). Tap to expand.")
            } else if state == .loading {
                VStack(spacing: 8) {
                    ProgressView()
                    Text("Loading image…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 160)
                .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 12))
            } else if case .failed(let message) = state {
                VStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                    Button("Retry") {
                        store.requestAttachment(attachment)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding()
                .frame(maxWidth: .infinity)
                .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 12))
            } else {
                Button {
                    store.requestAttachment(attachment)
                } label: {
                    VStack(spacing: 8) {
                        Image(systemName: "photo")
                            .font(.title2)
                            .foregroundStyle(.cyan)
                        Text("Load image preview")
                            .font(.caption.weight(.medium))
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 120)
                    .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 12))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func filePreviewPanel(for attachment: Attachment) -> some View {
        let state = store.assetStates[attachment.id]

        return HStack(spacing: 10) {
            Image(systemName: "doc.fill")
                .font(.title2)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 2) {
                Text(attachment.sanitizedFilename)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                Text("\(attachment.contentType.isEmpty ? "File" : attachment.contentType) · \(Formatting.humanSize(attachment.byteSize))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            if state == .loading {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 12))
    }
}

struct AttachmentInspectorSheet: View {
    @Environment(\.dismiss) private var dismiss
    let inbox: Inbox

    var body: some View {
        NavigationStack {
            AttachmentInspectorView(inbox: inbox, showMetadata: true)
                .navigationTitle("Details & Files")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
        .presentationDetents([.medium, .large])
    }
}
