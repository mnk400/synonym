import SwiftUI

/// The panels that open from the pill of buttons at the toolbar's trailing end. A case adds a button to the pill;
/// the window supplies the panel's content.
enum Tray: CaseIterable, Identifiable {
    case automations, history

    var id: Self { self }
    var title: String {
        switch self {
        case .automations: "Automations"
        case .history: "History"
        }
    }
    var symbol: String {
        switch self {
        case .automations: "wand.and.sparkles"
        case .history: "clock.arrow.circlepath"
        }
    }
    var width: CGFloat { 320 }
}

/// Which tray is open. The toolbar's buttons observe it themselves: the toolbar doesn't redraw its items from
/// the window's state. While one is open, a click anywhere in the window outside it closes it, and only that.
@Observable final class Trays {
    private(set) var open: Tray?
    private(set) var shown = Tray.allCases[0]   // what the panel shows, kept while it closes
    private(set) var active = false   // open or closing: the panel's content is only built then
    private(set) var settled = false   // open, and done opening
    /// Where the toolbar put each button: its centre's distance from the window's top-right corner, as it reports.
    fileprivate(set) var centers: [Tray: CGSize] = [:]

    @ObservationIgnored fileprivate var willOpen: (Tray) -> Void = { _ in }
    @ObservationIgnored fileprivate weak var window: NSWindow?
    @ObservationIgnored fileprivate var panelFrame = CGRect.null   // in the window's content, from its top-left
    @ObservationIgnored private var run = 0   // which open or close is under way, so an old one's end doesn't count
    @ObservationIgnored private var monitor: Any?

    /// Quick, with a little give as the glass settles.
    static let motion = Animation.spring(duration: 0.3, bounce: 0.15)

    init() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self, open != nil, let window, event.window === window,
                  let point = window.contentView?.convert(event.locationInWindow, from: nil),
                  !panelFrame.contains(point) else { return event }
            close()
            return nil
        }
    }

    isolated deinit {
        if let monitor { NSEvent.removeMonitor(monitor) }
    }

    func toggle(_ tray: Tray) {
        if open == nil { show(tray) } else { close() }
    }

    /// `shown` and `open` change together: changed on its own, `shown` rebuilds the toolbar, which then misses `open`.
    func show(_ tray: Tray) {
        willOpen(tray)   // before the motion starts, so the panel opens at its final size
        run += 1
        let this = run
        withAnimation(Self.motion) {
            (shown, open, active, settled) = (tray, tray, true, false)
        } completion: {
            if self.run == this { self.settled = true }
        }
    }

    func close() {
        guard open != nil else { return }
        run += 1
        let this = run
        withAnimation(Self.motion) {
            (open, settled) = (nil, false)
        } completion: {
            if self.run == this { self.active = false }
        }
    }
}

extension View {
    /// The pill of tray buttons in the toolbar and the panel it stretches into, over this view. `willOpen` runs
    /// just before a tray opens. While one is open, a click outside it, Escape, or the window losing focus closes it.
    func trays<Panel: View>(_ trays: Trays, willOpen: @escaping (Tray) -> Void = { _ in },
                            @ViewBuilder panel: @escaping (Tray) -> Panel) -> some View {
        modifier(TrayHost(trays: trays, willOpen: willOpen, panel: panel))
    }
}

private enum Metrics {
    static let height: CGFloat = 34   // the pill's; half of it is the glass's corner radius, the panel's too
    static let margin: CGFloat = 16   // between the panel and the window's bottom edge
}

private struct TrayHost<Panel: View>: ViewModifier {
    let trays: Trays
    let willOpen: (Tray) -> Void
    let panel: (Tray) -> Panel

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .topTrailing) {
                TrayGlass(trays: trays, panel: panel).ignoresSafeArea()
            }
            .background {
                if trays.open != nil { Button("Close") { trays.close() }.keyboardShortcut(.cancelAction).hidden() }   // Escape
            }
            .toolbar(removing: .title)
            .toolbar {
                ToolbarSpacer(.flexible)
                ForEach(Tray.allCases) { tray in
                    ToolbarItem { TrayButton(tray: tray, trays: trays) }
                        .sharedBackgroundVisibility(.hidden)   // the pill in the content is their glass
                }
            }
            .onAppear { trays.willOpen = willOpen }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { note in
                if note.object as? NSWindow === trays.window { trays.close() }
            }
    }
}

/// A real toolbar button over the pill. Hidden while a panel is open: the pill is the panel then.
private struct TrayButton: View {
    let tray: Tray
    let trays: Trays

    var body: some View {
        Button(tray.title, systemImage: tray.symbol) { trays.toggle(tray) }
            .opacity(trays.open == nil ? 1 : 0)
            .background(CenterProbe { window, center in   // the pill goes where the toolbar put the buttons
                trays.window = window
                if trays.centers[tray] != center { trays.centers[tray] = center }
            })
    }
}

/// One glass shape, the pill or the panel: a 34 pt high pill is a rect with a 17 pt corner radius, so animating
/// its frame stretches one into the other, and the panel's content scales with it. With Reduce Motion the pill
/// stays and the panel fades in over it. It waits for the buttons to say where they are.
private struct TrayGlass<Panel: View>: View {
    let trays: Trays
    let panel: (Tray) -> Panel
    @State private var height: CGFloat = 0   // the window's
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if let pill {
                if reduceMotion {
                    glass(open: false, pill: pill)
                    if trays.open != nil { glass(open: true, pill: pill).transition(.opacity) }
                } else {
                    glass(open: trays.open != nil, pill: pill)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
    }

    /// The pill's distance from the window's top and right edges, and its width: around the buttons' centres.
    private var pill: (top: CGFloat, trailing: CGFloat, width: CGFloat)? {
        let centers = Tray.allCases.compactMap { trays.centers[$0] }
        guard height > 0, centers.count == Tray.allCases.count,
              let near = centers.map(\.width).min(), let far = centers.map(\.width).max() else { return nil }
        return (centers[0].height - Metrics.height / 2, near - Metrics.height / 2, far - near + Metrics.height)
    }

    private func glass(open: Bool, pill: (top: CGFloat, trailing: CGFloat, width: CGFloat)) -> some View {
        let tray = trays.shown
        return VStack(alignment: .leading, spacing: 0) {
            Text(tray.title)   // the header row sits behind the toolbar's buttons
                .font(.headline)
                .padding(.leading, 16)
                .frame(height: Metrics.height)
            if open || (trays.active && !reduceMotion) {   // Reduce Motion's pill never holds it
                panel(tray)
                    .scrollIndicators(trays.settled ? .automatic : .hidden)   // a scroll view flashes its scroll bars while it stretches
            }
        }
        .frame(width: tray.width, alignment: .topLeading)
        .frame(maxHeight: max(0, height - pill.top - Metrics.margin), alignment: .top)
        .fixedSize(horizontal: false, vertical: true)   // as tall as the panel's content, down to the window's bottom edge
        .scaleEffect(open ? 1 : 0.2, anchor: .topTrailing)
        .opacity(open ? 1 : 0)
        .blur(radius: open ? 0 : 6)
        .frame(width: open ? tray.width : pill.width, height: open ? nil : Metrics.height, alignment: .topTrailing)
        .clipShape(.rect(cornerRadius: Metrics.height / 2))
        .glassEffect(.regular, in: .rect(cornerRadius: Metrics.height / 2))
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { if open { trays.panelFrame = $0 } }
        .allowsHitTesting(open)
        .accessibilityHidden(!open)
        .padding(.top, pill.top)
        .padding(.trailing, pill.trailing)
    }
}

/// Reports the window and where the view it's behind sits in it: its centre's distance from the window's
/// top-right corner. A toolbar item lives in its own view, outside the window's content, so SwiftUI's geometry
/// can't reach it.
private struct CenterProbe: NSViewRepresentable {
    let report: (NSWindow, CGSize) -> Void

    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ probe: Probe, context: Context) {
        probe.report = report
        probe.send()
    }

    final class Probe: NSView {
        var report: (NSWindow, CGSize) -> Void = { _, _ in }

        override func viewDidMoveToWindow() { send() }
        override func setFrameSize(_ size: NSSize) { super.setFrameSize(size); send() }
        override func setFrameOrigin(_ origin: NSPoint) { super.setFrameOrigin(origin); send() }

        func send() {
            DispatchQueue.main.async { [self] in   // once the toolbar has laid out
                guard let window else { return }
                let frame = convert(bounds, to: nil)
                report(window, CGSize(width: window.frame.width - frame.midX, height: window.frame.height - frame.midY))
            }
        }
    }
}
