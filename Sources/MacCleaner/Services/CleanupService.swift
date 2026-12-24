import AppKit
import Foundation
import MacCleanerCore

struct TrashRequest: Sendable {
    let path: String
    let approvedPath: String
    let allowedRoot: String
    let name: String
    let category: String
    let allocatedBytes: UInt64
    let protectedPaths: [String]
    let inspectDirectoryContents: Bool
    let contentPolicy: CleanupContentPolicy
}

struct TrashResult: Sendable {
    let request: TrashRequest
    let succeeded: Bool
    let trashPath: String?
    let errorMessage: String?
}

struct CleanupService: Sendable {
    func moveToTrash(_ requests: [TrashRequest]) async -> [TrashResult] {
        let validator = CleanupPathValidator()
        var results: [TrashResult] = []

        for request in requests {
            if Task.isCancelled { break }
            do {
                _ = try await Task.detached(priority: .utility) {
                    try validator.validate(
                        path: request.path,
                        approvedPath: request.approvedPath,
                        allowedRoot: request.allowedRoot,
                        protectedPaths: request.protectedPaths,
                        inspectDirectoryContents: request.inspectDirectoryContents,
                        contentPolicy: request.contentPolicy
                    )
                }.value

                // Recheck the exact path and its parents immediately before asking Finder to recycle it.
                let finalURL = try validator.validate(
                    path: request.path,
                    approvedPath: request.approvedPath,
                    allowedRoot: request.allowedRoot,
                    protectedPaths: request.protectedPaths,
                    inspectDirectoryContents: false,
                    contentPolicy: request.contentPolicy
                )
                let movedURLs = try await NSWorkspace.shared.recycle([finalURL])
                if let trashURL = movedURLs[finalURL] {
                    results.append(TrashResult(
                        request: request,
                        succeeded: true,
                        trashPath: trashURL.path,
                        errorMessage: nil
                    ))
                } else {
                    results.append(TrashResult(
                        request: request,
                        succeeded: false,
                        trashPath: nil,
                        errorMessage: "Finder did not report that this item was moved to Trash."
                    ))
                }
            } catch {
                results.append(TrashResult(
                    request: request,
                    succeeded: false,
                    trashPath: nil,
                    errorMessage: error.localizedDescription
                ))
            }
        }

        return results
    }
}
