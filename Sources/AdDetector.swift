import CoreImage
import CoreVideo
import Foundation
import Vision

/// 1回分の判定結果。画像は含まない（点数と内訳のみ）。
struct DetectionResult: Identifiable, Sendable {
    let id = UUID()
    let date: Date
    let score: Int
    let hasAdLabel: Bool
    let hasCTA: Bool
    /// コインROI内の金色ピクセル率（0.0〜1.0）
    let coinRatio: Double
    /// OCRで読めた文字列（デバッグ用、ログ表示のみ）
    let recognizedText: String

    var isAd: Bool { score >= 3 }
    var coinMissing: Bool { coinRatio < AdDetector.coinThreshold }
}

/// 点数制の広告判定。フレームは保存せず、外部送信もしない。
enum AdDetector {
    static let coinThreshold = 0.03

    private static let ctaKeywords = [
        "詳細を見る",
        "詳しくはこちら",
        "購入する",
        "アプリを入手",
        "今すぐ",
        "ダウンロード",
        "予約する",
        "申し込む",
        "インストール",
    ]

    private static let ciContext = CIContext(options: [.cacheIntermediates: false])

    /// iOSのScreenCaptureKitはpixelFormat指定不可で、既定形式（YUV系）で届く。
    /// OCRと金色判定の前提である32BGRAへ変換する。
    private static func convertToBGRA(_ pixelBuffer: CVPixelBuffer) -> CVPixelBuffer? {
        if CVPixelBufferGetPixelFormatType(pixelBuffer) == kCVPixelFormatType_32BGRA {
            return pixelBuffer
        }
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        var output: CVPixelBuffer?
        let attrs: [String: Any] = [
            kCVPixelBufferIOSurfacePropertiesKey as String: [:],
        ]
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault, width, height,
            kCVPixelFormatType_32BGRA, attrs as CFDictionary, &output
        )
        guard status == kCVReturnSuccess, let output else { return nil }
        let image = CIImage(cvPixelBuffer: pixelBuffer)
        ciContext.render(image, to: output)
        return output
    }

    static func evaluate(pixelBuffer originalPixelBuffer: CVPixelBuffer) -> DetectionResult {
        let pixelBuffer = convertToBGRA(originalPixelBuffer) ?? originalPixelBuffer
        // VisionのregionOfInterestは左下原点・正規化座標。
        // 設計メモの割合（上原点）から変換する。
        // 「広告」ラベル: 横0〜18% / 縦78〜86%（上原点）→ y = 1 - 0.86
        let labelROI = CGRect(x: 0.0, y: 1.0 - 0.86, width: 0.18, height: 0.08)
        // 広告ボタン: 横0〜80% / 縦82〜91%（上原点）→ y = 1 - 0.91
        let ctaROI = CGRect(x: 0.0, y: 1.0 - 0.91, width: 0.80, height: 0.09)

        let labelRequest = makeOCRRequest(roi: labelROI)
        let ctaRequest = makeOCRRequest(roi: ctaROI)

        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, options: [:])
        do {
            try handler.perform([labelRequest, ctaRequest])
        } catch {
            // OCR失敗時は文字なしとして扱う（コイン判定のみ残る）
        }

        let labelText = recognizedText(from: labelRequest)
        let ctaText = recognizedText(from: ctaRequest)

        let hasAdLabel = labelText.contains("広告")
        let hasCTA = ctaKeywords.contains { ctaText.contains($0) }
        let coinRatio = goldPixelRatio(pixelBuffer: pixelBuffer)

        var score = 0
        if hasAdLabel { score += 3 }
        if hasCTA { score += 2 }
        if coinRatio < coinThreshold { score += 1 }

        let joined = [labelText, ctaText]
            .filter { !$0.isEmpty }
            .joined(separator: " / ")

        return DetectionResult(
            date: Date(),
            score: score,
            hasAdLabel: hasAdLabel,
            hasCTA: hasCTA,
            coinRatio: coinRatio,
            recognizedText: joined
        )
    }

    private static func makeOCRRequest(roi: CGRect) -> VNRecognizeTextRequest {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["ja-JP"]
        request.usesLanguageCorrection = true
        request.regionOfInterest = roi
        return request
    }

    private static func recognizedText(from request: VNRecognizeTextRequest) -> String {
        guard let observations = request.results else { return "" }
        let strings = observations.compactMap { $0.topCandidates(1).first?.string }
        return strings.joined(separator: " ")
    }

    /// 左上 横0〜18% / 縦17〜29%（上原点）の金色ピクセル率。
    /// 前提: ピクセルフォーマットは32BGRA（CaptureEngine側で指定）。
    private static func goldPixelRatio(pixelBuffer: CVPixelBuffer) -> Double {
        guard CVPixelBufferGetPixelFormatType(pixelBuffer) == kCVPixelFormatType_32BGRA else {
            return 1.0 // 形式が違う場合は「コインあり」扱いにして誤判定を避ける
        }

        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else {
            return 1.0
        }

        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let bytes = baseAddress.assumingMemoryBound(to: UInt8.self)

        let xEnd = Int(Double(width) * 0.18)
        let yStart = Int(Double(height) * 0.17)
        let yEnd = Int(Double(height) * 0.29)

        var total = 0
        var gold = 0
        let step = 4 // 間引きサンプリングで十分（実測 19.8% vs 0.0% と差が大きい）

        var y = yStart
        while y < yEnd {
            let rowOffset = y * bytesPerRow
            var x = 0
            while x < xEnd {
                let offset = rowOffset + x * 4
                // BGRA順
                let b = Int(bytes[offset])
                let g = Int(bytes[offset + 1])
                let r = Int(bytes[offset + 2])
                if r > 180, g > 110, g < 220, b < 110, r - b > 100 {
                    gold += 1
                }
                total += 1
                x += step
            }
            y += step
        }

        guard total > 0 else { return 1.0 }
        return Double(gold) / Double(total)
    }
}
