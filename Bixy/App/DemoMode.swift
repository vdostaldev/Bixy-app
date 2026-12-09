#if DEBUG
import Foundation
import SwiftData
import simd

/// Debug-only screenshot mode for the simulator (which has no AirPods).
/// Launch arguments:
///   -ui-demo                          enable
///   -ui-tab home|progress|settings    initial tab
///   -ui-state idle|calibrating|upright|slouching|break
/// Uses an in-memory store with sample history; never touches real data.
/// Not compiled into Release builds.
enum DemoMode {
    static var isEnabled: Bool { ProcessInfo.processInfo.arguments.contains("-ui-demo") }

    static func value(for flag: String) -> String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    static var initialTab: AppTab {
        switch value(for: "-ui-tab") {
        case "progress": return .progress
        case "settings": return .settings
        default: return .home
        }
    }

    static var state: String { value(for: "-ui-state") ?? "upright" }

    static func seed(_ context: ModelContext) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        // (upright minutes, slouch minutes, slouches) per day, oldest first
        let days: [(Double, Double, Int)] = [
            (38, 14, 6), (52, 9, 4), (0, 0, 0), (61, 11, 5), (44, 6, 3), (70, 8, 4), (27, 5, 2),
        ]
        for (offset, day) in days.enumerated() where day.0 + day.1 > 0 {
            let dayStart = calendar.date(byAdding: .day, value: offset - (days.count - 1), to: today)!
            let start = dayStart.addingTimeInterval(8.5 * 3600)
            let record = SessionRecord(start: start)
            record.uprightSeconds = day.0 * 60
            record.slouchSeconds = day.1 * 60
            record.slouchCount = day.2
            record.end = start.addingTimeInterval(record.trackedSeconds)
            context.insert(record)
        }
        try? context.save()
    }

    /// Head pose for the screenshot, in SceneKit space.
    static var pose: simd_quatf {
        let yaw = simd_quatf(angle: 0.32, axis: SIMD3<Float>(0, 1, 0))
        switch state {
        case "slouching":
            let pitch = simd_quatf(angle: 0.38, axis: SIMD3<Float>(1, 0, 0))
            return yaw * pitch
        default:
            let pitch = simd_quatf(angle: -0.04, axis: SIMD3<Float>(1, 0, 0))
            return yaw * pitch
        }
    }
}
#endif
