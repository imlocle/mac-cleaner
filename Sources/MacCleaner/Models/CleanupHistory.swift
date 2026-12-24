import Foundation

struct CleanupHistoryRecord: Codable, Equatable, Identifiable {
    let id: UUID
    let date: Date
    let name: String
    let path: String
    let category: String
    let allocatedBytes: UInt64
    let succeeded: Bool
    let trashPath: String?
    let errorMessage: String?

    init(
        id: UUID = UUID(),
        date: Date = Date(),
        name: String,
        path: String,
        category: String,
        allocatedBytes: UInt64,
        succeeded: Bool,
        trashPath: String? = nil,
        errorMessage: String? = nil
    ) {
        self.id = id
        self.date = date
        self.name = name
        self.path = path
        self.category = category
        self.allocatedBytes = allocatedBytes
        self.succeeded = succeeded
        self.trashPath = trashPath
        self.errorMessage = errorMessage
    }
}
