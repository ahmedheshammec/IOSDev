import SwiftUI
import Foundation

struct DownloadProgressIndicator: View {
    let progress: Double?

    var body: some View {
        VStack(spacing: 8) {
            ProgressView()

            if let progress {
                VStack(spacing: 6) {
                    ProgressView(value: progress, total: 1)
                        .progressViewStyle(.linear)
                    Text("\(Int(progress * 100))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: 260)
            }
        }
    }
}

/// Downloads a file with progress reporting using a background URLSession so
/// the transfer continues even when the app is suspended.
func performProgressDownload(
    request: URLRequest,
    onProgress: ((Double) -> Void)? = nil
) async throws -> (URL, URLResponse) {
    try await BackgroundDownloadManager.shared.download(
        request: request,
        onProgress: onProgress ?? { _ in }
    )
}
