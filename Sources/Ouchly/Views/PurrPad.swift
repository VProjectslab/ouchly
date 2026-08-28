import SwiftUI
import AppKit

/// The petting area: drag a finger across the trackpad over this view and the
/// Mac purrs under your hand.
///
/// Touches are read through a local event monitor, which only sees events
/// delivered to THIS app. That's the whole point: a global monitor would
/// require the Accessibility permission — "observe everything you type and
/// click" — which is far too much to ask for a cat sound.
struct PurrPadView: NSViewRepresentable {
    let onPetting: (Bool) -> Void

    func makeNSView(context: Context) -> TouchReportingView {
        let view = TouchReportingView()
        view.onPetting = onPetting
        return view
    }

    func updateNSView(_ nsView: TouchReportingView, context: Context) {
        nsView.onPetting = onPetting
    }
}

/// Reports whether a finger is currently moving on the trackpad above it.
final class TouchReportingView: NSView {
    var onPetting: ((Bool) -> Void)?

    private var lastTouchAt: Date?
    private var idleTimer: Timer?
    /// A finger resting still sends no events, so purring stops shortly after
    /// movement stops rather than the instant a touch is lifted.
    private let idleTimeout = 0.2

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        allowedTouchTypes = [.indirect]        // trackpad, not the screen
        wantsRestingTouches = true
    }

    override func touchesMoved(with event: NSEvent) {
        super.touchesMoved(with: event)
        lastTouchAt = Date()
        onPetting?(true)
        startIdleWatch()
    }

    override func touchesBegan(with event: NSEvent) {
        super.touchesBegan(with: event)
        lastTouchAt = Date()
        onPetting?(true)
        startIdleWatch()
    }

    override func touchesEnded(with event: NSEvent) {
        super.touchesEnded(with: event)
        stopPetting()
    }

    override func touchesCancelled(with event: NSEvent) {
        super.touchesCancelled(with: event)
        stopPetting()
    }

    private func startIdleWatch() {
        guard idleTimer == nil else { return }
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self, let last = self.lastTouchAt else { return }
            if Date().timeIntervalSince(last) > self.idleTimeout { self.stopPetting() }
        }
        RunLoop.main.add(timer, forMode: .common)
        idleTimer = timer
    }

    private func stopPetting() {
        idleTimer?.invalidate()
        idleTimer = nil
        lastTouchAt = nil
        onPetting?(false)
    }

    deinit { idleTimer?.invalidate() }
}
