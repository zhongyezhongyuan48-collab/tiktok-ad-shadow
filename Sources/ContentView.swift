import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = CaptureViewModel()

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Text("影モード：判定とログのみ。スワイプはしません。画面画像の保存・送信もありません。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                Text(viewModel.statusText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                scoreSection

                if viewModel.isRunning {
                    Button(role: .destructive) {
                        viewModel.stop()
                    } label: {
                        Text("停止")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Button {
                        viewModel.start()
                    } label: {
                        Text("開始（全画面キャプチャ）")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }

                HStack {
                    Text("判定ログ（最新50件）")
                        .font(.headline)
                    Spacer()
                    Button("ログ全消去") {
                        viewModel.clearLogs()
                    }
                    .font(.subheadline)
                    .disabled(viewModel.logs.isEmpty)
                }

                logList
            }
            .padding()
            .navigationTitle("広告判定（影）")
        }
    }

    @ViewBuilder
    private var scoreSection: some View {
        if let latest = viewModel.latest {
            VStack(spacing: 8) {
                Text("現在の点数")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("\(latest.score) 点")
                    .font(.system(size: 48, weight: .bold))
                    .foregroundStyle(latest.isAd ? .red : .primary)
                if latest.isAd {
                    Text(viewModel.consecutiveAdCount >= 2 ? "広告確定（2回連続）" : "広告判定（\(viewModel.consecutiveAdCount)回連続）")
                        .font(.headline)
                        .foregroundStyle(.red)
                } else {
                    Text("通常判定")
                        .font(.headline)
                        .foregroundStyle(.green)
                }

                Divider()

                breakdownRow(
                    label: "「広告」ラベル",
                    value: latest.hasAdLabel ? "あり" : "なし",
                    points: latest.hasAdLabel ? 3 : 0
                )
                breakdownRow(
                    label: "広告ボタン",
                    value: latest.hasCTA ? "あり" : "なし",
                    points: latest.hasCTA ? 2 : 0
                )
                breakdownRow(
                    label: "コイン金色率",
                    value: String(format: "%.1f%%", latest.coinRatio * 100),
                    points: latest.coinMissing ? 1 : 0
                )
                if !latest.recognizedText.isEmpty {
                    Text("OCR: \(latest.recognizedText)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding()
            .background(Color.secondary.opacity(0.1))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        } else {
            Text("まだ判定結果がありません。開始してTikTokを開いてください。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding()
        }
    }

    private func breakdownRow(label: String, value: String, points: Int) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
            Text("+\(points)")
                .monospacedDigit()
                .frame(width: 36, alignment: .trailing)
        }
        .font(.subheadline)
    }

    private var logList: some View {
        List(viewModel.logs) { entry in
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(entry.result.date, format: .dateTime.hour().minute().second())
                        .monospacedDigit()
                    Text("\(entry.result.score)点")
                        .bold()
                        .foregroundStyle(entry.result.isAd ? .red : .primary)
                    if entry.isConfirmed {
                        Text("広告確定")
                            .font(.caption)
                            .bold()
                            .foregroundStyle(.red)
                    } else if entry.result.isAd {
                        Text("広告判定")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
                Text(breakdownText(entry.result))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if !entry.result.recognizedText.isEmpty {
                    Text("OCR: \(entry.result.recognizedText)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .listStyle(.plain)
    }

    private func breakdownText(_ result: DetectionResult) -> String {
        let label = result.hasAdLabel ? "ラベルあり(+3)" : "ラベルなし"
        let cta = result.hasCTA ? "ボタンあり(+2)" : "ボタンなし"
        let coin = String(format: "コイン%.1f%%%@", result.coinRatio * 100, result.coinMissing ? "(+1)" : "")
        return "\(label) / \(cta) / \(coin)"
    }
}
