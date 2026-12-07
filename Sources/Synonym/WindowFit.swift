import AppKit
import SwiftUI

/// Sizes the window to what it shows: `height` below the toolbar, and `width` (nil keeps the
/// width the person chose). Changes animate, keeping the top edge where it is.
struct WindowFit: NSViewRepresentable {
    var height: CGFloat
    var width: CGFloat?

    func makeNSView(context: Context) -> Probe { Probe() }

    func updateNSView(_ probe: Probe, context: Context) {
        probe.wanted = Size(height: height, width: width)
    }

    struct Size: Equatable {
        var height: CGFloat
        var width: CGFloat?
    }

    final class Probe: NSView {
        var wanted: Size? {
            didSet {
                // After SwiftUI's update, so the window's own sizing is done first.
                let animated = oldValue != nil
                if wanted != oldValue { DispatchQueue.main.async { self.fit(animated: animated) } }
            }
        }

        override func viewDidMoveToWindow() {
            window?.standardWindowButton(.zoomButton)?.isEnabled = false   // the window fits itself; zoomed, it wouldn't
            DispatchQueue.main.async { self.fit(animated: false) }
        }

        private func fit(animated: Bool) {
            guard let window, let wanted else { return }
            let chrome = window.frame.height - window.contentLayoutRect.height   // title bar and toolbar
            var frame = window.frame
            frame.size.height = wanted.height + chrome
            if let width = wanted.width {
                frame.origin.x += (frame.width - width) / 2
                frame.size.width = width
            }
            frame.origin.y = window.frame.maxY - frame.height
            guard frame != window.frame else { return }
            if animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                animate(window, to: frame)
            } else {
                window.setFrame(frame, display: true)
            }
        }

        // AppKit's own animated resize shows no frames in between on macOS 27, so step it on the display's beat.
        private var link: CADisplayLink?
        private var from = NSRect.zero, to = NSRect.zero, start: CFTimeInterval = 0
        private let duration: CFTimeInterval = 0.35

        private func animate(_ window: NSWindow, to frame: NSRect) {
            from = window.frame
            to = frame
            start = CACurrentMediaTime()
            link?.invalidate()
            link = displayLink(target: self, selector: #selector(step))
            link?.add(to: .main, forMode: .common)
        }

        @objc private func step(_ link: CADisplayLink) {
            let t = min((CACurrentMediaTime() - start) / duration, 1)
            let e = 1 - pow(1 - t, 3)   // eases out, like .smooth
            func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * e }
            window?.setFrame(NSRect(x: mix(from.minX, to.minX), y: mix(from.minY, to.minY),
                                    width: mix(from.width, to.width), height: mix(from.height, to.height)), display: true)
            if t == 1 {
                link.invalidate()
                self.link = nil
            }
        }
    }
}
