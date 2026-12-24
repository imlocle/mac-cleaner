import SwiftUI

struct CleanupHistoryView: View {
    @ObservedObject var viewModel: CleanupHistoryViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("History").font(.largeTitle.weight(.bold))
                    Text("Recent scan-related cleanup actions, stored locally on this Mac.")
                        .foregroundStyle(.secondary)
                }
                if viewModel.records.isEmpty {
                    MessageCard(symbol: "clock.arrow.circlepath", title: "No cleanup activity yet", message: "Items moved to Trash and any errors will appear here. MacCleaner never empties Trash.")
                } else {
                    VStack(spacing: 0) {
                        ForEach(viewModel.records) { record in
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: record.succeeded ? "trash.circle" : "exclamationmark.circle")
                                    .font(.title3)
                                    .foregroundStyle(record.succeeded ? Color.secondary : Color.orange)
                                    .frame(width: 28)
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(record.name).font(.callout.weight(.semibold))
                                        Text(record.succeeded ? "Moved to Trash" : "Could not move")
                                            .font(.caption2).foregroundStyle(record.succeeded ? Color.secondary : Color.orange)
                                        Spacer()
                                        Text(formatBytes(record.allocatedBytes)).font(.callout.monospacedDigit())
                                    }
                                    Text(record.date.formatted(date: .abbreviated, time: .shortened) + " · " + record.category)
                                        .font(.caption).foregroundStyle(.secondary)
                                    Text(record.path)
                                        .font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1).textSelection(.enabled)
                                    if let error = record.errorMessage {
                                        Text(error).font(.caption).foregroundStyle(.orange)
                                    }
                                    if let trashPath = record.trashPath {
                                        HStack(spacing: 8) {
                                            Text("Trash: \(trashPath)").font(.caption2.monospaced()).foregroundStyle(.tertiary).lineLimit(1)
                                            Button("Reveal", systemImage: "folder") { FinderActions.reveal(trashPath) }
                                                .labelStyle(.iconOnly).buttonStyle(.borderless)
                                        }
                                    }
                                }
                            }
                            .padding(14)
                            if record.id != viewModel.records.last?.id { Divider().padding(.leading, 54) }
                        }
                    }
                    .background(.background, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(.quaternary))
                }
            }
            .padding(28)
            .frame(maxWidth: 1_100, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }
}
