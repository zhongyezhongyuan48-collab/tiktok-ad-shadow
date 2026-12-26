import CoreMedia
import CoreVideo
import Foundation
import ScreenCaptureKit
import UIKit

/// ScreenCaptureKitで全画面フレームを受け取り、2秒に1回だけ判定する。
/// フレームは保存せず、外部送信もしない。スワイプ等の操作は一切しない（影モード）。
final class CaptureEngine: NSObject, SCContentSharingPickerObserver, SCStreamDelegate, SCStreamOutput, @unchecked Sendable {

    var onDetection: (@Sendable (DetectionResult) -> Void)?
    var onStatus: (@Sendable (String) -> Void)?
    var onRunningChanged: (@Sendable (Bool) -> Void)?

    private var stream: SCStream?
    private let frameQueue = DispatchQueue(label: "com.example.tiktokadshadow.frames")
    private var lastProcessedAt = Date.distantPast // frameQueue上でのみ触る

    private let lock = NSLock()
    private var running = false

    private var isRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return running
    }

    private func setRunning(_ value: Bool) {
        lock.lock()
        running = value
        lock.unlock()
        onRunningChanged?(value)
    }

    // MARK: - 開始 / 停止

    func start() {
        DispatchQueue.main.async { [weak self] in
            self?.presentPicker()
        }
    }

    func stop() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let picker = SCContentSharingPicker.shared
            picker.remove(self)
            picker.isActive = false
            if let stream = self.stream {
                self.stream = nil
                Task {
                    try? await stream.stopCapture()
                }
            }
            self.setRunning(false)
            self.onStatus?("停止しました")
        }
    }

    private func presentPicker() {
        let picker = SCContentSharingPicker.shared
        guard picker.isAvailable else {
            onStatus?("この端末では画面キャプチャを利用できません")
            return
        }
        var config = SCContentSharingPickerConfiguration()
        config.showsMicrophoneControl = false
        config.showsCameraControl = false
        picker.defaultConfiguration = config
        picker.add(self)
        picker.isActive = true
        onStatus?("共有ピッカーで全画面を選んでください")
        picker.present()
    }

    private func startStream(filter: SCContentFilter) {
        // 既存ストリームがあれば止めてから作り直す（Appleサンプルと同じ形）
        if let old = stream {
            stream = nil
            Task {
                try? await old.stopCapture()
            }
        }

        let config = SCStreamConfiguration()
        // 端末解像度の半分で十分（判定はROIの色とOCRのみ）
        let bounds = UIScreen.main.bounds
        let scale = UIScreen.main.scale
        config.width = max(2, Int(bounds.width * scale / 2))
        config.height = max(2, Int(bounds.height * scale / 2))
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.showsCursor = false
        // 注意: minimumFrameInterval / queueDepth はiOS 27 SDKで
        // 使えないという報告があるため設定しない。間引きは受信側で行う。

        let newStream = SCStream(filter: filter, configuration: config, delegate: self)
        do {
            try newStream.addStreamOutput(self, type: .screen, sampleHandlerQueue: frameQueue)
        } catch {
            onStatus?("出力の追加に失敗しました: \(error.localizedDescription)")
            return
        }
        stream = newStream

        Task { [weak self] in
            do {
                try await newStream.startCapture()
                self?.setRunning(true)
                self?.onStatus?("監視中（2秒ごとに判定）")
            } catch {
                self?.setRunning(false)
                self?.onStatus?("キャプチャ開始に失敗しました: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - SCContentSharingPickerObserver

    func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        DispatchQueue.main.async { [weak self] in
            self?.startStream(filter: filter)
        }
    }

    func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let picker = SCContentSharingPicker.shared
            picker.remove(self)
            picker.isActive = false
            self.setRunning(false)
            self.onStatus?("キャンセルされました")
        }
    }

    func contentSharingPickerStartDidFailWithError(_ error: Error) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let picker = SCContentSharingPicker.shared
            picker.remove(self)
            picker.isActive = false
            self.setRunning(false)
            self.onStatus?("共有の開始に失敗しました: \(error.localizedDescription)")
        }
    }

    // MARK: - SCStreamDelegate

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.stream === stream {
                self.stream = nil
            }
            self.setRunning(false)
            self.onStatus?("キャプチャが止まりました: \(error.localizedDescription)")
        }
    }

    // MARK: - SCStreamOutput

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, isRunning else { return }

        let now = Date()
        guard now.timeIntervalSince(lastProcessedAt) >= 2.0 else { return }
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastProcessedAt = now

        let result = AdDetector.evaluate(pixelBuffer: pixelBuffer)
        onDetection?(result)
    }
}
