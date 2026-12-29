import PalmwaveCore
import SwiftUI

/// A small icon near the top of the screen. It never takes focus and clicks go through it.
final class HUD {
    private var panel: NSPanel?
    private var hide: DispatchWorkItem?

    func show(_ gesture: HandGesture) { show(icon: gesture.icon) }

    func show(icon: String) {
        let p = panel ?? makePanel()
        panel = p
        p.contentView = NSHostingView(rootView:
            Image(systemName: icon).font(.system(size: 30, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 72, height: 72)
                .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 18)))
        // The screen with the pointer is most likely the one in use.
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let f = screen?.visibleFrame {
            p.setFrame(NSRect(x: f.midX - 36, y: f.maxY - 92, width: 72, height: 72), display: true)
        }
        p.orderFrontRegardless()
        hide?.cancel()
        let work = DispatchWorkItem { [weak p] in p?.orderOut(nil) }
        hide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    private func makePanel() -> NSPanel {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .statusBar
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        return p
    }
}

extension HandGesture {
    var icon: String {
        switch self {
        case .wake: return "hand.raised.fill"
        case .fist: return "playpause.fill"
        case .threeFingers: return "forward.fill"
        case .volumeUp: return "speaker.plus.fill"
        case .volumeDown: return "speaker.minus.fill"
        case .swipeLeft: return "arrow.right.square.fill"
        case .swipeRight: return "arrow.left.square.fill"
        }
    }
}
