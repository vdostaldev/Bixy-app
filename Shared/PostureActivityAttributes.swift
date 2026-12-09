import ActivityKit
import Foundation
import SwiftUI

/// Posture state shown in the app, the Live Activity and the Dynamic Island.
enum PostureState: String, Codable, Hashable {
    case upright
    case slouching
    case onBreak
    case disconnected

    var title: String {
        switch self {
        case .upright: return "Sitting tall"
        case .slouching: return "Slouching"
        case .onBreak: return "On break"
        case .disconnected: return "AirPods disconnected"
        }
    }

    var shortTitle: String {
        switch self {
        case .upright: return "Tall"
        case .slouching: return "Slouch"
        case .onBreak: return "Break"
        case .disconnected: return "Paused"
        }
    }

    var symbol: String {
        switch self {
        case .upright: return "checkmark.circle.fill"
        case .slouching: return "exclamationmark.triangle.fill"
        case .onBreak: return "pause.circle.fill"
        case .disconnected: return "airpodspro"
        }
    }

    var color: Color {
        switch self {
        case .upright: return Color(red: 0.40, green: 0.80, blue: 0.45)
        case .slouching: return Color(red: 1.0, green: 0.48, blue: 0.25)
        case .onBreak: return Color(red: 0.55, green: 0.65, blue: 0.95)
        case .disconnected: return Color(white: 0.6)
        }
    }
}

struct PostureActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var state: PostureState
        var slouchCount: Int
        var breakEnds: Date?
    }

    var sessionStart: Date
}
