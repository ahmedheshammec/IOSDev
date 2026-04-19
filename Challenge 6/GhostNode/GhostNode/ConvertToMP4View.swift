@preconcurrency import AVFoundation
import Photos
import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct ConvertToMP4View: View {
    @State private var isFileImporterPresented = false
    @State private var selectedFilename = ""
    @State private var progress: Double = 0
    @State private var phase: ConversionPhase = .idle
    @State private var statusMessage = "Choose a video file from Files."
    @State private var errorMessage = ""
    @State private var conversionTask: Task<Void, Never>?

    private var isWorking: Bool {
        phase == .importing || phase == .converting || phase == .saving
    }

    var body: some View {
        Form {
            Section("Source") {
                Button {
                    isFileImporterPresented = true
                } label: {
                    Label("Choose Video File", systemImage: "folder")
                }
                .disabled(isWorking)

                Text(selectedFilename.isEmpty ? "No video selected" : selectedFilename)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Conversion") {
                VStack(spacing: 18) {
                    ConversionProgressCircle(progress: progress, phase: phase)
                        .frame(maxWidth: .infinity)

                    ProgressView(value: progress, total: 1)
                        .progressViewStyle(.linear)

                    Text("\(Int(progress * 100))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)

                    Text(statusMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.vertical, 8)
            }

            if isWorking {
                Section {
                    Button(role: .destructive) {
                        conversionTask?.cancel()
                    } label: {
                        Label("Cancel Conversion", systemImage: "xmark.circle")
                    }
                }
            }

            if !errorMessage.isEmpty {
                Section {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                        .font(.footnote)
                }
            }
        }
        .navigationTitle("Convert to MP4")
        .fileImporter(
            isPresented: $isFileImporterPresented,
            allowedContentTypes: [.item]
        ) { result in
            handleFileSelection(result)
        }
        .onDisappear {
            if phase == .idle || phase == .done || phase == .failed {
                conversionTask?.cancel()
            }
        }
    }

    private func handleFileSelection(_ result: Result<URL, Error>) {
        switch result {
        case let .success(url):
            conversionTask?.cancel()
            selectedFilename = url.lastPathComponent
            errorMessage = ""
            progress = 0
            phase = .importing
            statusMessage = "Preparing selected file..."

            conversionTask = Task {
                await convertAndSave(url)
            }
        case let .failure(error):
            phase = .failed
            errorMessage = error.localizedDescription
            statusMessage = "File selection failed."
        }
    }

    @MainActor
    private func convertAndSave(_ sourceURL: URL) async {
        let hasAccess = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if hasAccess {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }

        do {
            if #available(iOS 16.2, *) {
                ConversionLiveActivityManager.shared.start(filename: sourceURL.lastPathComponent)
            }

            let workingURL = try copyIntoTemporaryStorage(sourceURL)
            defer { try? FileManager.default.removeItem(at: workingURL) }

            updateProgress(0.05, "Analyzing video...", .importing)
            let outputURL = try await VideoMP4Converter.convertToPhotosMP4(
                sourceURL: workingURL,
                preferredFilename: sourceURL.deletingPathExtension().lastPathComponent
            ) { value in
                Task { @MainActor in
                    updateProgress(0.05 + (Double(value) * 0.88), "Converting to Photos-compatible MP4...", .converting)
                }
            }
            defer { try? FileManager.default.removeItem(at: outputURL) }

            updateProgress(0.96, "Saving to Photos...", .saving)
            try await PhotoLibraryVideoSaver.saveVideo(fileURL: outputURL)

            progress = 1
            phase = .done
            statusMessage = "Done. Video saved to Photos."
            if #available(iOS 16.2, *) {
                ConversionLiveActivityManager.shared.end(success: true)
            }
        } catch is CancellationError {
            phase = .failed
            statusMessage = "Conversion canceled."
            errorMessage = ""
            if #available(iOS 16.2, *) {
                ConversionLiveActivityManager.shared.end(success: false)
            }
        } catch {
            phase = .failed
            statusMessage = "Conversion failed."
            errorMessage = VideoConversionErrorPresenter.message(for: error)
            if #available(iOS 16.2, *) {
                ConversionLiveActivityManager.shared.end(success: false)
            }
        }
    }

    @MainActor
    private func updateProgress(_ value: Double, _ status: String, _ newPhase: ConversionPhase) {
        progress = min(max(value, 0), 1)
        statusMessage = status
        phase = newPhase

        if #available(iOS 16.2, *) {
            ConversionLiveActivityManager.shared.update(
                progress: progress,
                status: status,
                phase: newPhase.activityPhase
            )
        }
    }

    private func copyIntoTemporaryStorage(_ sourceURL: URL) throws -> URL {
        let fileExtension = sourceURL.pathExtension.isEmpty ? "mov" : sourceURL.pathExtension
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(fileExtension)

        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.copyItem(at: sourceURL, to: destination)
        return destination
    }
}

private enum ConversionPhase {
    case idle
    case importing
    case converting
    case saving
    case done
    case failed

    var iconName: String {
        switch self {
        case .idle: return "film"
        case .importing: return "doc.badge.gearshape"
        case .converting: return "arrow.triangle.2.circlepath"
        case .saving: return "square.and.arrow.down"
        case .done: return "checkmark"
        case .failed: return "exclamationmark"
        }
    }

    var tint: Color {
        switch self {
        case .done: return .green
        case .failed: return .red
        default: return Color(red: 0.16, green: 0.48, blue: 0.95)
        }
    }

    @available(iOS 16.2, *)
    var activityPhase: ConversionActivityAttributes.ContentState.Phase {
        switch self {
        case .idle, .importing: return .importing
        case .converting: return .converting
        case .saving: return .saving
        case .done: return .done
        case .failed: return .failed
        }
    }
}

private struct ConversionProgressCircle: View {
    let progress: Double
    let phase: ConversionPhase

    var body: some View {
        ZStack {
            Circle()
                .stroke(phase.tint.opacity(0.18), lineWidth: 10)

            Circle()
                .trim(from: 0, to: max(progress, 0.001))
                .stroke(phase.tint, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeInOut(duration: 0.25), value: progress)

            Image(systemName: phase.iconName)
                .font(.title2.weight(.semibold))
                .foregroundStyle(phase.tint)
        }
        .frame(width: 86, height: 86)
        .accessibilityLabel("Conversion progress")
        .accessibilityValue("\(Int(progress * 100)) percent")
    }
}

private enum VideoMP4Converter {
    static func convertToPhotosMP4(
        sourceURL: URL,
        preferredFilename: String,
        progressHandler: @escaping @Sendable (Float) -> Void
    ) async throws -> URL {
        let asset = AVURLAsset(url: sourceURL)
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(sanitizedFilename(preferredFilename))
            .appendingPathExtension("mp4")

        try? FileManager.default.removeItem(at: outputURL)

        guard let exportSession = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else {
            throw ConvertToMP4Error.unsupportedInput
        }

        guard exportSession.supportedFileTypes.contains(.mp4) else {
            throw ConvertToMP4Error.unsupportedOutput
        }

        exportSession.outputURL = outputURL
        exportSession.outputFileType = .mp4
        exportSession.shouldOptimizeForNetworkUse = true

        let progressTask = Task {
            while !Task.isCancelled {
                progressHandler(exportSession.progress)
                if exportSession.status != .waiting && exportSession.status != .exporting {
                    break
                }
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
        }

        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                exportSession.exportAsynchronously {
                    continuation.resume()
                }
            }
        } onCancel: {
            exportSession.cancelExport()
        }

        progressTask.cancel()

        switch exportSession.status {
        case .completed:
            progressHandler(1)
            return outputURL
        case .cancelled:
            try? FileManager.default.removeItem(at: outputURL)
            throw CancellationError()
        case .failed:
            try? FileManager.default.removeItem(at: outputURL)
            throw exportSession.error ?? ConvertToMP4Error.unsupportedInput
        default:
            try? FileManager.default.removeItem(at: outputURL)
            throw ConvertToMP4Error.unsupportedInput
        }
    }

    private static func sanitizedFilename(_ filename: String) -> String {
        let invalid = CharacterSet(charactersIn: "/\\?%*|\"<>:")
        let cleaned = filename
            .components(separatedBy: invalid)
            .joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Converted Video" : "\(cleaned)-Photos"
    }
}

private enum PhotoLibraryVideoSaver {
    static func saveVideo(fileURL: URL) async throws {
        let auth = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard auth == .authorized || auth == .limited else {
            throw ConvertToMP4Error.photoAccessDenied
        }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: fileURL)
            } completionHandler: { success, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if success {
                    continuation.resume(returning: ())
                } else {
                    continuation.resume(throwing: ConvertToMP4Error.saveFailed)
                }
            }
        }
    }
}

private enum ConvertToMP4Error: LocalizedError {
    case unsupportedInput
    case unsupportedOutput
    case photoAccessDenied
    case saveFailed

    var errorDescription: String? {
        switch self {
        case .unsupportedInput:
            return "This video could not be opened by iOS for conversion."
        case .unsupportedOutput:
            return "This video cannot be exported as MP4 on this device."
        case .photoAccessDenied:
            return "Photos permission denied. Enable add access in Settings."
        case .saveFailed:
            return "The conversion completed but saving to Photos failed."
        }
    }
}

private enum VideoConversionErrorPresenter {
    static func message(for error: Error) -> String {
        if let localized = error as? LocalizedError, let description = localized.errorDescription {
            return description
        }

        let nsError = error as NSError
        if nsError.domain == AVFoundationErrorDomain {
            return "iOS could not decode this video. Some codecs inside MKV/AVI files may require conversion on a Mac first."
        }
        return error.localizedDescription
    }
}

#Preview {
    NavigationStack {
        ConvertToMP4View()
    }
}
