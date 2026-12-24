import Foundation

public struct StorageInfoService: Sendable {
    public enum StorageInfoError: LocalizedError {
        case capacityUnavailable

        public var errorDescription: String? {
            "macOS did not return storage capacity for this volume."
        }
    }

    public init() {}

    public func readSystemVolume(at url: URL = URL(fileURLWithPath: "/")) throws -> StorageUsage {
        let attributes = try FileManager.default.attributesOfFileSystem(forPath: url.path)

        guard
            let total = (attributes[.systemSize] as? NSNumber)?.uint64Value,
            let available = (attributes[.systemFreeSize] as? NSNumber)?.uint64Value
        else {
            throw StorageInfoError.capacityUnavailable
        }

        return StorageUsage(totalBytes: total, availableBytes: available)
    }
}
