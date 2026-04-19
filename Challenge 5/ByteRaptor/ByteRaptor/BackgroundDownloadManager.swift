import Foundation

/// Singleton URLSession manager using a background session so downloads survive
/// app suspension (lock screen, switching apps). The OS download daemon handles
/// the actual transfer; the app only needs to be alive to receive progress callbacks.
final class BackgroundDownloadManager: NSObject {
    static let shared = BackgroundDownloadManager()
    static let sessionID = "com.ahmed.ByteRaptor.bgdownload"

    /// Called by the app delegate after all background-session events are delivered.
    var backgroundCompletionHandler: (() -> Void)?

    private let lock = NSLock()
    private var progressHandlers: [Int: (Double) -> Void] = [:]
    private var completionHandlers: [Int: (Result<(URL, URLResponse), Error>) -> Void] = [:]
    private var downloadedURLs: [Int: URL] = [:]

    /// Lazily created so the app delegate can trigger creation before any
    /// downloads start, re-attaching the delegate to any in-flight tasks.
    private(set) lazy var session: URLSession = {
        let config = URLSessionConfiguration.background(withIdentifier: Self.sessionID)
        config.isDiscretionary = false
        config.sessionSendsLaunchEvents = true
        config.timeoutIntervalForRequest = 120
        config.timeoutIntervalForResource = 3600
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }()

    func download(
        request: URLRequest,
        onProgress: @escaping (Double) -> Void
    ) async throws -> (URL, URLResponse) {
        try await withCheckedThrowingContinuation { continuation in
            let task = session.downloadTask(with: request)
            lock.lock()
            progressHandlers[task.taskIdentifier] = onProgress
            completionHandlers[task.taskIdentifier] = { result in
                continuation.resume(with: result)
            }
            lock.unlock()
            task.resume()
        }
    }
}

extension BackgroundDownloadManager: URLSessionDownloadDelegate {
    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }

        let taskID = downloadTask.taskIdentifier
        lock.lock()
        let handler = progressHandlers[taskID]
        lock.unlock()

        let progress = min(max(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite), 0), 1)
        Task { @MainActor in handler?(progress) }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        let ext = location.pathExtension.isEmpty ? "tmp" : location.pathExtension
        let dest = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(ext)

        try? FileManager.default.removeItem(at: dest)

        lock.lock()
        if (try? FileManager.default.copyItem(at: location, to: dest)) != nil {
            downloadedURLs[downloadTask.taskIdentifier] = dest
        }
        lock.unlock()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        progressHandlers.removeValue(forKey: task.taskIdentifier)
        let completion = completionHandlers.removeValue(forKey: task.taskIdentifier)
        let dest = downloadedURLs.removeValue(forKey: task.taskIdentifier)
        lock.unlock()

        if let error {
            completion?(.failure(error))
            return
        }

        guard let dest, let response = task.response else {
            completion?(.failure(CocoaError(.fileNoSuchFile)))
            return
        }

        completion?(.success((dest, response)))
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        Task { @MainActor in
            backgroundCompletionHandler?()
            backgroundCompletionHandler = nil
        }
    }
}
