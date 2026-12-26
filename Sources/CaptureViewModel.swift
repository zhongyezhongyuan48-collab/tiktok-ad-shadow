import Foundation

struct LogEntry: Identifiable {
    let id = UUID()
    let result: DetectionResult
    /// 3点以上が2回連続した「広告確定」の回かどうか
    let isConfirmed: Bool
}

@MainActor
final class CaptureViewModel: ObservableObject {
    @Published var isRunning = false
    @Published var statusText = "停止中"
    @Published var latest: DetectionResult?
    @Published var consecutiveAdCount = 0
    @Published var logs: [LogEntry] = []

    private let engine = CaptureEngine()

    init() {
        engine.onDetection = { [weak self] result in
            Task { @MainActor in
                self?.handle(result)
            }
        }
        engine.onStatus = { [weak self] text in
            Task { @MainActor in
                self?.statusText = text
            }
        }
        engine.onRunningChanged = { [weak self] running in
            Task { @MainActor in
                self?.isRunning = running
                if !running {
                    self?.consecutiveAdCount = 0
                }
            }
        }
    }

    func start() {
        statusText = "開始しています…"
        engine.start()
    }

    func stop() {
        engine.stop()
    }

    func clearLogs() {
        logs.removeAll()
    }

    private func handle(_ result: DetectionResult) {
        latest = result
        if result.isAd {
            consecutiveAdCount += 1
        } else {
            consecutiveAdCount = 0
        }
        let confirmed = result.isAd && consecutiveAdCount >= 2
        logs.insert(LogEntry(result: result, isConfirmed: confirmed), at: 0)
        if logs.count > 50 {
            logs.removeLast(logs.count - 50)
        }
    }
}
