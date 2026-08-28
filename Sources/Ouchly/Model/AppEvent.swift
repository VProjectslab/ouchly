import Foundation

/// Every physical event Ouchly can react to.
enum AppEvent: String, CaseIterable, Identifiable, Codable {
    case lidOpen
    case lidClose
    case lidMove
    case slapSoft
    case slapHard
    case powerConnected
    case powerDisconnected
    case petIdle

    var id: String { rawValue }

    var title: String {
        switch self {
        case .lidOpen:           return "Lid Opened"
        case .lidClose:          return "Lid Closed"
        case .lidMove:           return "Lid Moving"
        case .slapSoft:          return "Light Slap"
        case .slapHard:          return "Hard Slap"
        case .powerConnected:    return "Charger Plugged In"
        case .powerDisconnected: return "Charger Unplugged"
        case .petIdle:           return "Pet Mode"
        }
    }

    var subtitle: String {
        switch self {
        case .lidOpen:           return "Plays when you open the lid"
        case .lidClose:          return "Plays right before the Mac goes to sleep"
        case .lidMove:           return "Creaks while the lid is moving"
        case .slapSoft:          return "A gentle tap on the case"
        case .slapHard:          return "A proper smack"
        case .powerConnected:    return "Power cable in"
        case .powerDisconnected: return "Power cable out"
        case .petIdle:           return "Little sounds now and then, like a pet living in your Mac"
        }
    }

    var sfSymbol: String {
        switch self {
        case .lidOpen:           return "laptopcomputer"
        case .lidClose:          return "laptopcomputer.slash"
        case .lidMove:           return "arrow.up.and.down"
        case .slapSoft:          return "hand.tap"
        case .slapHard:          return "hand.raised.fill"
        case .powerConnected:    return "bolt.fill"
        case .powerDisconnected: return "bolt.slash"
        case .petIdle:           return "pawprint.fill"
        }
    }

    /// Which sensor this event depends on. Used by Diagnostics and for
    /// greying out events whose sensor is missing on this Mac.
    var sensor: SensorKind {
        switch self {
        case .lidOpen, .lidClose, .lidMove: return .lidAngle
        case .slapSoft, .slapHard:          return .accelerometer
        case .powerConnected, .powerDisconnected: return .power
        case .petIdle:                      return .timer
        }
    }
}

enum SensorKind: String, Codable {
    case lidAngle
    case accelerometer
    case power
    case timer
}
