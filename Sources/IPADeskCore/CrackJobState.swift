import Foundation

public enum CrackJobStage: String, Codable, CaseIterable, Sendable {
    case idle
    case downloading
    case preparingModel
    case verifying
    case decrypting
    case completed
    case failed
    case cancelled

    public var isTerminal: Bool {
        self == .completed || self == .failed || self == .cancelled
    }
}

public struct CrackJobState: Equatable, Sendable {
    public private(set) var stage: CrackJobStage = .idle

    public init() {}

    @discardableResult
    public mutating func advance(to next: CrackJobStage) -> Bool {
        guard !stage.isTerminal else { return false }

        if next == .failed || next == .cancelled {
            stage = next
            return true
        }

        let order: [CrackJobStage] = [.idle, .downloading, .preparingModel, .verifying, .decrypting, .completed]
        guard let currentIndex = order.firstIndex(of: stage),
              let nextIndex = order.firstIndex(of: next),
              nextIndex > currentIndex else {
            return false
        }

        stage = next
        return true
    }
}
