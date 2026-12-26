import Foundation
import UserNotifications

/// 本地通知封装。权限请求与提醒调度通过 UNUserNotificationCenter 真实执行；
/// 时间解析保持纯函数以便单元测试。
enum NotificationService {
    static func reminderDate(for timeText: String, from now: Date = Date()) -> Date? {
        // 提取末尾 HH:mm
        let pattern = #"(\d{1,2}):(\d{2})"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.matches(in: timeText, range: NSRange(timeText.startIndex..., in: timeText)).last,
              let hourRange = Range(match.range(at: 1), in: timeText),
              let minRange = Range(match.range(at: 2), in: timeText),
              let hour = Int(timeText[hourRange]), let minute = Int(timeText[minRange]),
              hour < 24, minute < 60 else { return nil }

        let calendar = Calendar.current
        var base = calendar.startOfDay(for: now)
        if let range = timeText.range(of: #"(\d{1,2})月(\d{1,2})日"#, options: .regularExpression) {
            let text = String(timeText[range])
            let nums = text.components(separatedBy: CharacterSet.decimalDigits.inverted).filter { !$0.isEmpty }.compactMap { Int($0) }
            if nums.count == 2, let adjusted = calendar.date(byAdding: .month, value: 0, to: base) {
                var comps = calendar.dateComponents([.year], from: adjusted)
                comps.month = nums[0]
                comps.day = nums[1]
                if let specific = calendar.date(from: comps) { base = specific }
            }
        }
        var comps = calendar.dateComponents([.year, .month, .day], from: base)
        comps.hour = hour
        comps.minute = minute
        guard let start = calendar.date(from: comps) else { return nil }
        return start.addingTimeInterval(-30 * 60)
    }

    static func authorizationStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    static func requestAccess() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    /// 调度一条 3 秒后触发的测试通知，验证系统通知通道可用。
    static func scheduleTestNotification() async throws {
        let content = UNMutableNotificationContent()
        content.title = "Summer 通知测试 🐾"
        content.body = "遛狗提醒与活动通知已开启，出门遛狗别忘带水～"
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 3, repeats: false)
        try await UNUserNotificationCenter.current().add(UNNotificationRequest(
            identifier: "summer_test_\(Int(Date().timeIntervalSince1970))", content: content, trigger: trigger
        ))
    }

    static func scheduleDailyQuestReminder() async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["summer_daily_quest"])
        let content = UNMutableNotificationContent()
        content.title = "今日遛狗任务已刷新 🌱"
        content.body = "打开 Summer 看看今天的新手 / 每日随机任务，带毛孩子出门赚经验。"
        content.sound = .default
        var comps = DateComponents()
        comps.hour = 9
        comps.minute = 0
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
        try? await center.add(UNNotificationRequest(identifier: "summer_daily_quest", content: content, trigger: trigger))
    }

    static func cancelDailyQuestReminder() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["summer_daily_quest"])
    }

    /// 报名后调度出行提醒：优先在开场前 30 分钟提醒；若时间已过或无法解析，则 10 秒后发送报名确认提醒。
    static func scheduleWalkReminder(walkId: String, title: String, place: String, timeText: String) {
        let content = UNMutableNotificationContent()
        content.title = "遛狗出行提醒 · \(title)"
        content.body = "地点：\(place) · 时间：\(timeText)。记得带水和拾便袋 🐕"
        content.sound = .default

        let now = Date()
        var trigger: UNNotificationTrigger
        if let reminder = reminderDate(for: timeText, from: now), reminder.timeIntervalSince(now) > 60 {
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: reminder)
            trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        } else {
            trigger = UNTimeIntervalNotificationTrigger(timeInterval: 10, repeats: false)
        }
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "walk_reminder_\(walkId)", content: content, trigger: trigger),
            withCompletionHandler: nil
        )
    }

    static func cancelWalkReminder(walkId: String) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["walk_reminder_\(walkId)"])
    }
}
