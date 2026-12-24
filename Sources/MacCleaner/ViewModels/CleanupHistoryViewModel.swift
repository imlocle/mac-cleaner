import Combine
import Foundation

@MainActor
final class CleanupHistoryViewModel: ObservableObject {
    @Published private(set) var records: [CleanupHistoryRecord]

    private let key = "MacCleaner.CleanupHistory.v1"

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([CleanupHistoryRecord].self, from: data) {
            records = saved.sorted { $0.date > $1.date }
        } else {
            records = []
        }
    }

    func append(_ newRecords: [CleanupHistoryRecord]) {
        records = Array((newRecords + records).sorted { $0.date > $1.date }.prefix(500))
        guard let data = try? JSONEncoder().encode(records) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}
