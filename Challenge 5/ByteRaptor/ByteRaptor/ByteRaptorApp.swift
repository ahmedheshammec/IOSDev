import SwiftUI
import BackgroundTasks

@MainActor
class AppDelegate: NSObject, UIApplicationDelegate {

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // BGProcessingTask: several minutes of execution — covers most downloads entirely.
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: "com.ahmed.ByteRaptor.processing",
            using: nil
        ) { task in
            guard let processingTask = task as? BGProcessingTask else {
                task.setTaskCompleted(success: false)
                return
            }
            Task { @MainActor in
                if #available(iOS 16.2, *) {
                    // Hand the task to LiveActivityManager; it will complete it when
                    // the download ends or the system calls the expiration handler.
                    LiveActivityManager.shared.handleProcessingTask(processingTask)
                } else {
                    processingTask.setTaskCompleted(success: false)
                }
            }
        }

        // BGAppRefreshTask: periodic 30-sec wakes as a fallback for very long downloads.
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: "com.ahmed.ByteRaptor.liverefresh",
            using: nil
        ) { task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            Task { @MainActor in
                if #available(iOS 16.2, *) {
                    LiveActivityManager.shared.scheduleBackgroundRefresh()
                }
                refreshTask.setTaskCompleted(success: true)
            }
            refreshTask.expirationHandler = {
                refreshTask.setTaskCompleted(success: false)
            }
        }
        return true
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        if #available(iOS 16.2, *) {
            LiveActivityManager.shared.appDidEnterBackground()
        }
    }

    func applicationWillEnterForeground(_ application: UIApplication) {
        if #available(iOS 16.2, *) {
            LiveActivityManager.shared.appDidBecomeActive()
        }
    }

    func application(
        _ application: UIApplication,
        handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        if identifier == BackgroundDownloadManager.sessionID {
            BackgroundDownloadManager.shared.backgroundCompletionHandler = completionHandler
            _ = BackgroundDownloadManager.shared.session
        } else {
            completionHandler()
        }
    }
}

@main
struct ByteRaptorApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
