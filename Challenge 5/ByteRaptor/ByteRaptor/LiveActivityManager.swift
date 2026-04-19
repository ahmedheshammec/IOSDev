#if canImport(ActivityKit)
import ActivityKit
import BackgroundTasks
import Foundation
import UIKit

@available(iOS 16.2, *)
@MainActor
final class LiveActivityManager {
    static let shared = LiveActivityManager()

    private var activity: Activity<DownloadActivityAttributes>?

    private var downloadStartTime: Date = Date()
    private var currentProgress: Double = 0
    private var lastKnownVelocity: Double = 0

    private var bgTaskID: UIBackgroundTaskIdentifier = .invalid
    private var bgExpiryTimer: DispatchSourceTimer?
    private var processingTaskCompletion: (() -> Void)?

    private var currentStatus: String = ""
    private var currentPhase: DownloadActivityAttributes.ContentState.Phase = .downloading

    init() {}

    // MARK: - Public API

    func start(title: String, platform: String) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        endImmediate()
        downloadStartTime = Date()
        currentProgress = 0
        lastKnownVelocity = 0
        currentStatus = "Starting download…"
        currentPhase = .downloading
        scheduleBackgroundRefresh()

        let content = ActivityContent(
            state: DownloadActivityAttributes.ContentState(
                progress: 0,
                statusText: currentStatus,
                phase: .downloading,
                progressDate: Date(),
                progressVelocity: 0,
                isIndeterminate: false
            ),
            staleDate: nil
        )
        activity = try? Activity.request(
            attributes: DownloadActivityAttributes(videoTitle: title, platform: platform),
            content: content,
            pushType: nil
        )
    }

    func update(
        progress: Double,
        status: String,
        phase: DownloadActivityAttributes.ContentState.Phase = .downloading
    ) {
        guard let activity else { return }
        currentStatus = status
        currentPhase = phase

        let now = Date()
        if phase == .downloading {
            currentProgress = progress

            // Re-arm a background task on every real update. When the OS wakes the
            // app (e.g. to flush queued URLSession callbacks), this gives us another
            // ~30 seconds of execution so the Live Activity keeps moving.
            if bgTaskID == .invalid {
                startBackgroundTask()
            }
        }

        push(to: activity, progress: progress, status: status, phase: phase, date: now)
    }

    func end(success: Bool) {
        stopBackgroundTask()
        cancelBackgroundRefresh()
        processingTaskCompletion?()
        processingTaskCompletion = nil
        guard let activity else { return }
        currentProgress = 0

        let content = ActivityContent(
            state: DownloadActivityAttributes.ContentState(
                progress: success ? 1.0 : 0.0,
                statusText: success ? "Saved to Photos" : "Download failed",
                phase: success ? .done : .failed,
                progressDate: Date(),
                progressVelocity: 0,
                isIndeterminate: false
            ),
            staleDate: nil
        )
        Task { await activity.end(content, dismissalPolicy: .after(.now + 4)) }
        self.activity = nil
    }

    // MARK: - BGProcessingTask

    /// Called by AppDelegate when the system grants the processing task.
    /// We keep it alive (don't call setTaskCompleted) until end() is called,
    /// giving URLSession callbacks real-time delivery for the full download.
    func handleProcessingTask(_ task: BGProcessingTask) {
        processingTaskCompletion = { task.setTaskCompleted(success: true) }
        task.expirationHandler = { [weak self] in
            self?.processingTaskCompletion = nil
        }
    }

    private func submitProcessingTask() {
        let request = BGProcessingTaskRequest(identifier: "com.ahmed.ByteRaptor.processing")
        request.requiresNetworkConnectivity = true
        request.requiresExternalPower = false
        request.earliestBeginDate = nil   // grant ASAP
        try? BGTaskScheduler.shared.submit(request)
    }

    // MARK: - BGAppRefreshTask scheduling

    /// Requests a background app refresh ~30 s from now. The system wakes the app,
    /// flushes queued URLSession progress callbacks, and we get another real update.
    func scheduleBackgroundRefresh() {
        guard activity != nil, currentPhase == .downloading else { return }
        let request = BGAppRefreshTaskRequest(identifier: "com.ahmed.ByteRaptor.liverefresh")
        request.earliestBeginDate = Date(timeIntervalSinceNow: 30)
        try? BGTaskScheduler.shared.submit(request)
    }

    private func cancelBackgroundRefresh() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: "com.ahmed.ByteRaptor.liverefresh")
    }

    // MARK: - Background task

    func appDidEnterBackground() {
        guard activity != nil, currentPhase == .downloading else { return }
        startBackgroundTask()
        submitProcessingTask()
    }

    func appDidBecomeActive() {
        stopBackgroundTask()
    }

    private func startBackgroundTask() {
        guard bgTaskID == .invalid else { return }
        bgTaskID = UIApplication.shared.beginBackgroundTask(withName: "ByteRaptorLiveProgress") {
            self.bgExpiryTimer?.cancel()
            self.bgExpiryTimer = nil
            self.stopBackgroundTask()
        }
        startExpiryWatchTimer()
    }

    private func startExpiryWatchTimer() {
        bgExpiryTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + 1, repeating: 1)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            let remaining = UIApplication.shared.backgroundTimeRemaining
            if remaining < 5, remaining > 0 {
                self.bgExpiryTimer?.cancel()
                self.bgExpiryTimer = nil
                self.pushIndeterminate()
            }
        }
        timer.resume()
        bgExpiryTimer = timer
    }

    private func pushIndeterminate() {
        guard let activity else { return }
        let content = ActivityContent(
            state: DownloadActivityAttributes.ContentState(
                progress: currentProgress,
                statusText: currentStatus,
                phase: .downloading,
                progressDate: Date(),
                progressVelocity: velocitySinceStart(progress: currentProgress),
                isIndeterminate: true
            ),
            staleDate: nil
        )
        Task { await activity.update(content) }
    }

    private func stopBackgroundTask() {
        bgExpiryTimer?.cancel()
        bgExpiryTimer = nil
        guard bgTaskID != .invalid else { return }
        UIApplication.shared.endBackgroundTask(bgTaskID)
        bgTaskID = .invalid
    }

    // MARK: - Helpers

    /// Average velocity since download start, capped at 1 %/sec.
    /// Using wall-clock time since start is immune to callback bursts where
    /// many didWriteData calls fire within milliseconds of each other.
    private func velocitySinceStart(progress: Double) -> Double {
        let elapsed = Date().timeIntervalSince(downloadStartTime)
        guard elapsed > 2.0, progress > 0 else { return lastKnownVelocity }
        let v = min(progress / elapsed, 0.01)
        if v > 0 { lastKnownVelocity = v }
        return v
    }

    private func push(
        to activity: Activity<DownloadActivityAttributes>,
        progress: Double,
        status: String,
        phase: DownloadActivityAttributes.ContentState.Phase,
        date: Date
    ) {
        let content = ActivityContent(
            state: DownloadActivityAttributes.ContentState(
                progress: progress,
                statusText: status,
                phase: phase,
                progressDate: date,
                progressVelocity: phase == .downloading ? velocitySinceStart(progress: progress) : 0,
                isIndeterminate: false
            ),
            staleDate: nil
        )
        Task { await activity.update(content) }
    }

    private func endImmediate() {
        guard let activity else { return }
        Task { await activity.end(dismissalPolicy: .immediate) }
        self.activity = nil
    }
}
#endif
