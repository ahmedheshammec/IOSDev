//
//  GhostNodeApp.swift
//  GhostNode
//
//  Created by Ahmed Hesham on 19/02/2026.
//

import SwiftUI
import BackgroundTasks
import UIKit

@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: "com.ahmed.GhostNode.conversion",
            using: nil
        ) { task in
            guard let processingTask = task as? BGProcessingTask else {
                task.setTaskCompleted(success: false)
                return
            }
            Task { @MainActor in
                if #available(iOS 16.2, *) {
                    ConversionLiveActivityManager.shared.handleProcessingTask(processingTask)
                } else {
                    processingTask.setTaskCompleted(success: false)
                }
            }
        }

        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: "com.ahmed.GhostNode.conversionRefresh",
            using: nil
        ) { task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            Task { @MainActor in
                if #available(iOS 16.2, *) {
                    ConversionLiveActivityManager.shared.scheduleBackgroundRefresh()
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
            ConversionLiveActivityManager.shared.appDidEnterBackground()
        }
    }

    func applicationWillEnterForeground(_ application: UIApplication) {
        if #available(iOS 16.2, *) {
            ConversionLiveActivityManager.shared.appDidBecomeActive()
        }
    }
}

@main
struct GhostNodeApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
