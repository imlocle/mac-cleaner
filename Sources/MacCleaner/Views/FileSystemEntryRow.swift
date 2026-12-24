import MacCleanerCore
import SwiftUI

struct FileSystemEntryRow: View {
    let entry: FileSystemEntry
    var depth = 0
    var canExpand = false
    var isExpanded = false
    var showsLogicalSize = false
    var onToggle: () -> Void = {}

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 10) {
                Color.clear.frame(width: CGFloat(depth) * 20)

                if canExpand {
                    Button(action: onToggle) {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.caption.weight(.semibold))
                            .frame(width: 16, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isExpanded ? "Collapse \(entry.name)" : "Expand \(entry.name)")
                } else {
                    Color.clear.frame(width: 16, height: 22)
                }

                Image(systemName: symbol)
                    .font(.body)
                    .foregroundStyle(entry.kind == .directory ? Color.accentColor : Color.secondary)
                    .frame(width: 20)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 7) {
                        Text(entry.name)
                            .font(.body.weight(entry.kind == .directory ? .medium : .regular))
                            .lineLimit(1)

                        if entry.isHidden {
                            Text("Hidden")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(.quaternary, in: Capsule())
                        }
                    }
                    Text(entry.path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(entry.category.rawValue)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: 120, alignment: .leading)

            VStack(alignment: .trailing, spacing: 2) {
                Text(formatBytes(entry.allocatedBytes))
                    .font(.body.monospacedDigit().weight(.medium))
                if showsLogicalSize {
                    Text("Logical \(formatBytes(entry.logicalBytes))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 112, alignment: .trailing)

            Menu {
                Button("Reveal in Finder", systemImage: "folder") {
                    FinderActions.reveal(entry.path)
                }
                Button("Copy Path", systemImage: "doc.on.doc") {
                    FinderActions.copyPath(entry.path)
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
            }
            .menuStyle(.borderlessButton)
            .accessibilityLabel("Actions for \(entry.name)")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 12)
        .padding(.trailing, 12)
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }

    private var symbol: String {
        switch entry.kind {
        case .directory: "folder.fill"
        case .file: "doc"
        case .symbolicLink: "link"
        case .other: "doc.questionmark"
        }
    }
}
