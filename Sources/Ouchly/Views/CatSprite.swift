import SwiftUI
import AppKit

/// The cat's animations, as laid out in Elthen's 32×32 sprite sheet.
/// Row order was read off the sheet itself, not guessed.
enum CatAnimation: CaseIterable {
    case sitting        // row 0 — calm, tail still
    case sittingTail    // row 1 — calm, tail flicks
    case washing        // row 2 — licking a paw
    case washingLong    // row 3
    case walking        // row 4
    case running        // row 5
    case sleeping       // row 6
    case pawing         // row 7 — waves a paw at you
    case jumping        // row 8
    case scared         // row 9 — tail up, startled

    var row: Int {
        switch self {
        case .sitting:     return 0
        case .sittingTail: return 1
        case .washing:     return 2
        case .washingLong: return 3
        case .walking:     return 4
        case .running:     return 5
        case .sleeping:    return 6
        case .pawing:      return 7
        case .jumping:     return 8
        case .scared:      return 9
        }
    }

    var frameCount: Int {
        switch self {
        case .walking, .running, .scared: return 8
        case .jumping:                    return 7
        case .pawing:                     return 6
        default:                          return 4
        }
    }

    /// Seconds per frame. Sleeping breathes slowly; being startled is quick.
    var frameDuration: Double {
        switch self {
        case .sleeping:              return 0.35
        case .sitting, .sittingTail: return 0.28
        case .washing, .washingLong: return 0.18
        case .pawing:                return 0.14
        case .scared, .jumping:      return 0.09
        case .running:               return 0.07
        case .walking:               return 0.12
        }
    }

    /// Whether it plays once and hands back to idle, or loops forever.
    var loops: Bool {
        switch self {
        case .pawing, .jumping, .scared: return false
        default:                          return true
        }
    }
}

/// Cuts frames out of the sheet once and hands them over as images.
enum CatSpriteSheet {
    static let frameSize = 32

    private static let sheet: NSImage? = {
        guard let url = Bundle.main.resourceURL?
            .appendingPathComponent("Sprites/cat.png"),
              let image = NSImage(contentsOf: url) else { return nil }
        return image
    }()

    private static var cache: [String: Image] = [:]

    static func frame(_ animation: CatAnimation, _ index: Int) -> Image? {
        let key = "\(animation.row)-\(index)"
        if let hit = cache[key] { return hit }
        guard let sheet,
              let rep = sheet.representations.first as? NSBitmapImageRep else { return nil }

        let s = frameSize
        let rect = NSRect(x: index * s, y: animation.row * s, width: s, height: s)
        guard let cg = rep.cgImage?.cropping(to: rect) else { return nil }
        let image = Image(decorative: cg, scale: 1)
        cache[key] = image
        return image
    }
}

/// Draws the cat and steps through its frames.
struct CatView: View {
    let animation: CatAnimation
    var scale: CGFloat = 6
    /// Called when a one-shot animation (pawing, jumping, scared) finishes.
    var onFinished: (() -> Void)?

    @State private var frame = 0
    @State private var timer: Timer?
    /// Minimising the window or covering it does NOT call onDisappear, so the
    /// frame timer would keep redrawing an invisible cat — the exact pattern
    /// that ate a quarter of the main thread before.
    @Environment(\.controlActiveState) private var activeState

    var body: some View {
        Group {
            if let image = CatSpriteSheet.frame(animation, frame) {
                image
                    .interpolation(.none)          // keep pixels crisp
                    .resizable()
                    .frame(width: CGFloat(CatSpriteSheet.frameSize) * scale,
                           height: CGFloat(CatSpriteSheet.frameSize) * scale)
            } else {
                // Sprite sheet missing — fall back to a symbol rather than
                // showing an empty box.
                Image(systemName: "cat.fill")
                    .font(.system(size: 60))
                    .foregroundStyle(.secondary)
            }
        }
        .onAppear { restart() }
        .onChange(of: activeState) { state in
            if state == .inactive {
                timer?.invalidate()
                timer = nil
            } else if timer == nil {
                restart()
            }
        }
        // Old-style onChange: this builds against macOS 13, and the
        // parameterless form only arrived in 14.
        .onChange(of: animation) { _ in restart() }
        .onDisappear { timer?.invalidate() }
    }

    private func restart() {
        timer?.invalidate()
        timer = nil
        frame = 0
        // No sheet in the bundle → a static SF symbol is drawn; animating it
        // would burn cycles for nothing.
        guard CatSpriteSheet.frame(animation, 0) != nil else { return }
        let t = Timer(timeInterval: animation.frameDuration, repeats: true) { _ in
            let next = frame + 1
            if next >= animation.frameCount {
                if animation.loops {
                    frame = 0
                } else {
                    timer?.invalidate()
                    onFinished?()
                }
            } else {
                frame = next
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
}
