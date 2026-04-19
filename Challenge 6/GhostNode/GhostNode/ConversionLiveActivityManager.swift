#if canImport(ActivityKit)
import ActivityKit
import BackgroundTasks
import Foundation
import UIKit

@available(iOS 16.2, *)
@MainActor
final class ConversionLiveActivityManager {
    static let shared = ConversionLiveActivityManager()

    private var activity: Activity<ConversionActivityAttributes>?
    private var conversionStartTime = Date()
    private var currentProgress: Double = 0
    private var lastKnownVelocity: Double = 0
    private var currentStatus = ""
    private var currentPhase: ConversionActivityAttributes.ContentState.Phase = .importing

    private var bgTaskID: UIBackgroundTaskIdentifier = .invalid
    private var bgExpiryTimer: DispatchSourceTimer?
    private var processingTaskCompletion: (() -> Void)?

    func start(filename: String) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        endImmediate()
        conversionStartTime = Date()
        currentProgress = 0
        lastKnownVelocity = 0
        currentStatus = "Preparing video..."
        currentPhase = .importing

        let content = ActivityContent(
            state: ConversionActivityAttributes.ContentState(
                progress: 0,
                statusText: currentStatus,
                phase: .importing,
                progressDate: Date(),
                progressVelocity: 0,
                isIndeterminate: false
            ),
            staleDate: nil
        )

        activity = try? Activity.request(
            attributes: ConversionActivityAttributes(filename: filename),
            content: content,
            pushType: nil
        )
        scheduleBackgroundRefresh()
    }

    func update(
        progress: Double,
        status: String,
        phase: ConversionActivityAttributes.ContentState.Phase
    ) {
        guard let activity else { return }
        let clampedProgress = min(max(progress, 0), 1)
        currentProgress = clampedProgress
        currentStatus = status
        currentPhase = phase

        if phase == .converting || phase == .saving, bgTaskID == .invalid {
            startBackgroundTask()
        }

        push(
            to: activity,
            progress: clampedProgress,
            status: status,
            phase: phase,
            date: Date()
        )
    }

    func end(success: Bool) {
        stopBackgroundTask()
        cancelBackgroundRefresh()
        processingTaskCompletion?()
        processingTaskCompletion = nil

        guard let activity else { return }
        let content = ActivityContent(
            state: ConversionActivityAttributes.ContentState(
                progress: success ? 1 : currentProgress,
                statusText: success ? "Saved to Photos" : "Conversion failed",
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

    func handleProcessingTask(_ task: BGProcessingTask) {
        processingTaskCompletion = { task.setTaskCompleted(success: true) }
        task.expirationHandler = { [weak self] in
            self?.processingTaskCompletion = nil
            Task { @MainActor in
                self?.pushIndeterminate()
            }
        }
    }

    func scheduleBackgroundRefresh() {
        guard activity != nil, currentPhase == .converting || currentPhase == .importing else { return }
        let request = BGAppRefreshTaskRequest(identifier: "com.ahmed.GhostNode.conversionRefresh")
        request.earliestBeginDate = Date(timeIntervalSinceNow: 30)
        try? BGTaskScheduler.shared.submit(request)
    }

    func appDidEnterBackground() {
        guard activity != nil, currentPhase == .converting || currentPhase == .saving else { return }
        startBackgroundTask()
        submitProcessingTask()
    }

    func appDidBecomeActive() {
        stopBackgroundTask()
    }

    private func submitProcessingTask() {
        let request = BGProcessingTaskRequest(identifier: "com.ahmed.GhostNode.conversion")
        request.requiresNetworkConnectivity = false
        request.requiresExternalPower = false
        request.earliestBeginDate = nil
        try? BGTaskScheduler.shared.submit(request)
    }

    private func cancelBackgroundRefresh() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: "com.ahmed.GhostNode.conversionRefresh")
    }

    private func startBackgroundTask() {
        guard bgTaskID == .invalid else { return }
        bgTaskID = UIApplication.shared.beginBackgroundTask(withName: "GhostNodeVideoConversion") {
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

    private func stopBackgroundTask() {
        bgExpiryTimer?.cancel()
        bgExpiryTimer = nil
        guard bgTaskID != .invalid else { return }
        UIApplication.shared.endBackgroundTask(bgTaskID)
        bgTaskID = .invalid
    }

    private func pushIndeterminate() {
        guard let activity else { return }
        let content = ActivityContent(
            state: ConversionActivityAttributes.ContentState(
                progress: currentProgress,
                statusText: currentStatus,
                phase: currentPhase,
                progressDate: Date(),
                progressVelocity: velocitySinceStart(progress: currentProgress),
                isIndeterminate: true
            ),
            staleDate: nil
        )
        Task { await activity.update(content) }
    }

    private func push(
        to activity: Activity<ConversionActivityAttributes>,
        progress: Double,
        status: String,
        phase: ConversionActivityAttributes.ContentState.Phase,
        date: Date
    ) {
        let content = ActivityContent(
            state: ConversionActivityAttributes.ContentState(
                progress: progress,
                statusText: status,
                phase: phase,
                progressDate: date,
                progressVelocity: phase == .converting ? velocitySinceStart(progress: progress) : 0,
                isIndeterminate: false
            ),
            staleDate: nil
        )
        Task { await activity.update(content) }
    }

    private func velocitySinceStart(progress: Double) -> Double {
        let elapsed = Date().timeIntervalSince(conversionStartTime)
        guard elapsed > 2, progress > 0 else { return lastKnownVelocity }
        let velocity = min(progress / elapsed, 0.01)
        if velocity > 0 { lastKnownVelocity = velocity }
        return velocity
    }

    private func endImmediate() {
        guard let activity else { return }
        Task { await activity.end(dismissalPolicy: .immediate) }
        self.activity = nil
    }
}
#endif
