import Foundation

enum MediaSource: String, Codable, CaseIterable, Sendable {
    case youtube
    case telegram
    case custom

    var title: String {
        switch self {
        case .youtube: return "YouTube"
        case .telegram: return "Telegram"
        case .custom: return "自定义"
        }
    }

    var shortLabel: String {
        switch self {
        case .youtube: return "YT"
        case .telegram: return "TG"
        case .custom: return "C"
        }
    }

    var icon: String {
        switch self {
        case .youtube: return "play.rectangle.fill"
        case .telegram: return "paperplane.fill"
        case .custom: return "link.badge.plus"
        }
    }

    var accentHex: UInt {
        switch self {
        case .youtube: return 0xFF5E68
        case .telegram: return 0x59A9E8
        case .custom: return 0x8B7CF6
        }
    }
}
