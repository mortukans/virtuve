//  LocalNotifications.swift — local notifications only (no server push in v2):
//  the 12:00 game reminder (12d), cook-mode timer end (05b), and "a vote / taste test
//  started" when another member starts one while the app is open (realtime).

import Foundation
import UserNotifications
import UIKit

enum LocalNotifications {
    private static let reminderID = "virtuve.game.reminder"
    private static let reminderFlag = "virtuve.reminder.enabled"
    private static let timerID = "virtuve.cook.timer"

    static var reminderEnabled: Bool { UserDefaults.standard.bool(forKey: reminderFlag) }

    static func requestPermissionIfNeeded() {
        UNUserNotificationCenter.current().getNotificationSettings { s in
            guard s.authorizationStatus == .notDetermined else { return }
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
        }
    }

    /// Asks for permission when needed. false = denied (show "Atļauj paziņojumus" toast).
    static func ensurePermission() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let s = await center.notificationSettings()
        switch s.authorizationStatus {
        case .authorized, .provisional, .ephemeral: return true
        case .notDetermined: return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        default: return false
        }
    }

    /// Daily 12:00 "Ko ēdam šovakar?" → opens virtuve://game. Returns false if not allowed.
    static func setGameReminder(_ on: Bool) async -> Bool {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [reminderID])
        guard on else { UserDefaults.standard.set(false, forKey: reminderFlag); return true }
        guard await ensurePermission() else { UserDefaults.standard.set(false, forKey: reminderFlag); return false }
        let content = UNMutableNotificationContent()
        content.title = "Ko ēdam šovakar?"
        content.body = "Pašvīko receptes un atrodi vakariņas."
        content.sound = .default
        content.userInfo = ["url": "virtuve://game"]
        let trigger = UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: 12, minute: 0), repeats: true)
        try? await center.add(UNNotificationRequest(identifier: reminderID, content: content, trigger: trigger))
        UserDefaults.standard.set(true, forKey: reminderFlag)
        return true
    }

    /// Cook-mode timer end, fires even when backgrounded.
    static func scheduleTimer(seconds: Int, stepText: String) {
        let content = UNMutableNotificationContent()
        content.title = "Taimeris pabeigts!"
        content.body = stepText
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(max(1, seconds)), repeats: false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: timerID, content: content, trigger: trigger))
    }

    static func cancelTimer() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [timerID])
    }

    /// Immediate local notice (vote / taste test started by someone else).
    static func notifyNow(title: String, body: String, url: String) {
        let content = UNMutableNotificationContent()
        content.title = title; content.body = body; content.sound = .default
        content.userInfo = ["url": url]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    static func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }
}

/// Shows banners in the foreground and routes taps to the URL in userInfo.
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationRouter()
    var onOpen: ((URL) -> Void)?

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let s = response.notification.request.content.userInfo["url"] as? String, let url = URL(string: s) else { return }
        await MainActor.run { onOpen?(url) }
    }
}
