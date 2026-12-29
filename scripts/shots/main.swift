//
//  Takes Synonym's pictures: the real app, naming real images, in front of a
//  painting. Run it through scripts/shots.sh, which builds the app and passes:
//
//      shots <Synonym.app> <backdrop image> <images folder> <home folder> <output folder>
//
//  Glass shows whatever is behind the window, so the painting is a window of our
//  own, and pictures are taken of the screen rather than of Synonym's window.
//

import AppKit
import ApplicationServices
import ScreenCaptureKit

struct Failure: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

let arguments = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }
guard arguments.count == 5 else { print("Run scripts/shots.sh instead."); exit(2) }
let (app, backdrop, images, home, out) = (arguments[0], arguments[1], arguments[2], arguments[3], arguments[4])
let downloads = home.appending(path: "Downloads"), screenshots = home.appending(path: "Pictures/Screenshots")
let automations = home.appending(path: "Library/Application Support/Synonym/Automations.json")

// MARK: - The stage

/// The painting, in a window just big enough to be all the camera sees.
@MainActor final class Stage {
    let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
    /// What the camera sees, from the screen's top left as Accessibility and capture count it.
    private(set) var frame = CGRect.zero
    private let painting: NSImage

    init(painting: NSImage) {
        self.painting = painting
        window.isReleasedWhenClosed = false
        // On whichever Space Synonym opens in.
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
    }

    /// `look` is the part of the painting to show, 0...1 from its top left.
    func set(_ size: CGSize, look: CGPoint) {
        let screen = NSScreen.screens[0].frame
        frame = CGRect(x: ((screen.width - size.width) / 2).rounded(), y: ((screen.height - size.height) / 2).rounded(),
                       width: size.width, height: size.height)
        // A little over the edges, so blurred glass never samples the desktop.
        let outer = frame.insetBy(dx: -160, dy: -160)
        window.setFrame(CGRect(x: outer.minX, y: screen.height - outer.maxY, width: outer.width, height: outer.height), display: false)

        let scale = max(outer.width / painting.size.width, outer.height / painting.size.height)
        let drawn = CGSize(width: painting.size.width * scale, height: painting.size.height * scale)
        let view = NSView(frame: CGRect(origin: .zero, size: outer.size))
        let image = NSImageView(frame: CGRect(x: (outer.width - drawn.width) * look.x, y: (outer.height - drawn.height) * (1 - look.y),
                                              width: drawn.width, height: drawn.height))
        image.image = painting
        image.imageScaling = .scaleAxesIndependently
        view.addSubview(image)
        window.contentView = view
        window.orderFrontRegardless()
    }

    /// Throws unless the camera sees only Synonym and, right behind it, the painting:
    /// anything else would put your desktop in a public picture.
    func check(_ synonym: Synonym) throws {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        for info in windows {   // front to back
            guard let bounds = CGRect(dictionaryRepresentation: info[kCGWindowBounds as String] as! CFDictionary),
                  bounds.intersects(frame), info[kCGWindowAlpha as String] as? Double != 0,
                  // The menu bar's own layer, which is clear but covers the whole screen.
                  info[kCGWindowOwnerName as String] as? String != "MenuBarAgent" else { continue }
            if info[kCGWindowNumber as String] as? Int == window.windowNumber, bounds.contains(frame) { return }
            guard info[kCGWindowOwnerPID as String] as? pid_t == synonym.pid else {
                throw Failure("\(info[kCGWindowOwnerName as String] ?? "Another app") got in the picture. Try again without touching anything.")
            }
        }
        throw Failure("The painting isn't on screen, so your desktop would be in the picture. Try again without switching Spaces.")
    }
}

// MARK: - The app

/// One launch of Synonym, in a home folder of its own, driven through Accessibility.
@MainActor final class Synonym {
    private let process = Process()
    private let element: AXUIElement
    var pid: pid_t { process.processIdentifier }

    /// The one that's open, so a failure doesn't leave it running.
    static var open: Synonym?

    init() async throws {
        // Fresh copies: the last launch may have renamed them.
        try? FileManager.default.removeItem(at: downloads)
        try FileManager.default.copyItem(at: images, to: downloads)
        try FileManager.default.createDirectory(at: screenshots, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: automations.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Like SynonymKit's Automations.Saved. There from the start, so Synonym doesn't ask to open at login.
        let list = [("folder", downloads), ("screenshots", screenshots)].map { kind, folder in
            ["id": UUID().uuidString, "kind": kind, "folder": folder.absoluteString, "since": Date.now.ISO8601Format(), "on": true] as [String: Any]
        }
        try JSONSerialization.data(withJSONObject: ["automations": list]).write(to: automations)

        process.executableURL = app.appending(path: "Contents/MacOS/Synonym")
        process.environment = ProcessInfo.processInfo.environment.merging(["HOME": home.path, "CFFIXED_USER_HOME": home.path]) { $1 }
        // `location` stands in for the Screenshot app's setting, which would point it at your real screenshots.
        process.arguments = ["-location", screenshots.path, "-AppleInterfaceStyle", "Dark"]
        try process.run()
        element = AXUIElementCreateApplication(process.processIdentifier)
        Self.open = self

        _ = try await window()
        try checkFolders()
    }

    /// It renames files, so it must only ever watch the folders made here.
    private func checkFolders() throws {
        struct Saved: Decodable { struct Automation: Decodable { let folder: URL }; let automations: [Automation] }
        let saved = try JSONDecoder().decode(Saved.self, from: Data(contentsOf: automations))
        let inside = home.resolvingSymlinksInPath().path + "/"
        guard saved.automations.count == 2, saved.automations.allSatisfy({ $0.folder.resolvingSymlinksInPath().path.hasPrefix(inside) }) else {
            process.terminate()
            throw Failure("Synonym was watching a folder outside its temporary home.")
        }
    }

    func quit() async throws {
        process.terminate()
        while process.isRunning { try await Task.sleep(for: .milliseconds(50)) }
    }

    /// Looked up each time: an old reference stops working once the window shows something else.
    private func window() async throws -> AXUIElement {
        try await find("a window", in: element) { Self.value($0, kAXRoleAttribute) as? String == kAXWindowRole }
    }

    /// The window fits itself to what it shows: its size once that has settled.
    func size() async throws -> CGSize {
        var last = CGSize.zero
        for _ in 1...20 {
            try await Task.sleep(for: .milliseconds(400))
            var size = CGSize.zero
            if let value = Self.value(try await window(), kAXSizeAttribute) { AXValueGetValue(value as! AXValue, .cgSize, &size) }
            if size == last { return size }
            last = size
        }
        throw Failure("The window never settled on a size.")
    }

    func place(_ origin: CGPoint) async throws {
        var origin = origin
        AXUIElementSetAttributeValue(element, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        let window = try await window()
        AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &origin)!)
        try await Task.sleep(for: .seconds(1))
        var placed = CGPoint.zero
        if let value = Self.value(window, kAXPositionAttribute) { AXValueGetValue(value as! AXValue, .cgPoint, &placed) }
        guard placed == origin else { throw Failure("The window wouldn't move to its place.") }
    }

    /// Hands it files or folders, as Finder's Open With does.
    func open(_ urls: [URL]) throws {
        let event = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEOpenDocuments),
                                           targetDescriptor: NSAppleEventDescriptor(processIdentifier: pid),
                                           returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        let list = NSAppleEventDescriptor.list()
        for url in urls { list.insert(NSAppleEventDescriptor(fileURL: url), at: 0) }
        event.setParam(list, forKeyword: keyDirectObject)
        _ = try event.sendEvent(options: .noReply, timeout: 10)
    }

    /// Presses the button whose name starts with `name`, once it's there.
    func press(_ name: String, within seconds: Double = 10) async throws {
        let button = try await button(name, within: seconds)
        AXUIElementPerformAction(button, kAXPressAction as CFString)
    }

    @discardableResult
    func button(_ name: String, within seconds: Double = 10) async throws -> AXUIElement {
        try await find("the “\(name)” button", in: element, within: seconds) { element in
            guard Self.value(element, kAXRoleAttribute) as? String == kAXButtonRole else { return false }
            return [kAXTitleAttribute, kAXDescriptionAttribute].contains { (Self.value(element, $0) as? String)?.hasPrefix(name) == true }
        }
    }

    func text(_ start: String) async throws {
        _ = try await find("“\(start)”", in: element) { (Self.value($0, kAXValueAttribute) as? String)?.hasPrefix(start) == true }
    }

    private static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, name as CFString, &value)
        return value
    }

    private func find(_ what: String, in root: AXUIElement, within seconds: Double = 10,
                      where matches: (AXUIElement) -> Bool) async throws -> AXUIElement {
        func search(_ element: AXUIElement) -> AXUIElement? {
            if matches(element) { return element }
            for child in Self.value(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
                if let found = search(child) { return found }
            }
            return nil
        }
        for _ in 1...Int(seconds * 25) {
            if let found = search(root) { return found }
            try await Task.sleep(for: .milliseconds(40))
        }
        throw Failure("Couldn't find \(what) in Synonym.")
    }
}

// MARK: - The camera

@MainActor final class Camera: NSObject, SCStreamDelegate, SCRecordingOutputDelegate {
    private var stream: SCStream?
    private var started: CheckedContinuation<Void, Never>?
    private var finished: CheckedContinuation<Void, Never>?
    private var start = ContinuousClock.now

    private func setup(_ frame: CGRect) async throws -> (SCContentFilter, SCStreamConfiguration) {
        let content = try await SCShareableContent.current
        guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) else { throw Failure("No display.") }
        let config = SCStreamConfiguration()
        config.sourceRect = frame
        config.width = Int(frame.width) * 2
        config.height = Int(frame.height) * 2
        config.showsCursor = false
        config.colorSpaceName = CGColorSpace.sRGB
        config.captureResolution = .best
        return (SCContentFilter(display: display, excludingWindows: []), config)
    }

    func record(_ frame: CGRect, to url: URL) async throws {
        try? FileManager.default.removeItem(at: url)
        let (filter, config) = try await setup(frame)
        config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        let output = SCRecordingOutputConfiguration()
        output.outputURL = url
        output.outputFileType = .mov
        output.videoCodecType = .hevc
        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addRecordingOutput(SCRecordingOutput(configuration: output, delegate: self))
        self.stream = stream
        try await stream.startCapture()
        if !running { await withCheckedContinuation { started = $0 } }
    }

    /// Seconds into the recording.
    var time: Double { (ContinuousClock.now - start) / .seconds(1) }
    private var running = false

    nonisolated func recordingOutputDidStartRecording(_ recordingOutput: SCRecordingOutput) {
        let now = ContinuousClock.now
        Task { @MainActor in (start, running) = (now, true); started?.resume(); started = nil }
    }

    func stop() async throws {
        await withCheckedContinuation { continuation in
            finished = continuation
            Task { try? await stream?.stopCapture() }
        }
        stream = nil
    }

    nonisolated func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
        Task { @MainActor in finished?.resume(); finished = nil }
    }

    nonisolated func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: any Error) {
        Task { @MainActor in print("Recording failed: \(error)"); finished?.resume(); finished = nil }
    }
}

// MARK: - The pictures

@MainActor func takePictures() async throws {
    guard AXIsProcessTrusted(), CGPreflightScreenCaptureAccess() else {
        throw Failure("Your terminal needs Accessibility and Screen Recording, in System Settings › Privacy & Security.")
    }
    guard let painting = NSImage(contentsOf: backdrop) else { throw Failure("Can't read \(backdrop.path).") }
    let stage = Stage(painting: painting), camera = Camera()

    // The pointer would light up whatever row it's over.
    let pointer = CGEvent(source: nil)?.location ?? .zero
    CGWarpMouseCursorPosition(CGPoint(x: 2, y: NSScreen.screens[0].frame.height / 2))
    defer { CGWarpMouseCursorPosition(pointer) }

    /// With the system's own tool, which keeps the window's shadow.
    func shoot(_ synonym: Synonym, _ name: String) throws {
        try stage.check(synonym)
        let frame = stage.frame, region = [frame.minX, frame.minY, frame.width, frame.height].map { String(Int($0)) }.joined(separator: ",")
        let process = try Process.run(URL(fileURLWithPath: "/usr/sbin/screencapture"), arguments: ["-x", "-R", region, out.appending(path: name).path])
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Failure("Couldn't take \(name).") }
        try stage.check(synonym)
        print("  \(name)")
    }

    // A folder of images, named and waiting for a look. The names are whatever the model says.
    stage.set(CGSize(width: 720, height: 480), look: CGPoint(x: 0.5, y: 0.5))
    var synonym = try await Synonym()
    try synonym.open([downloads])
    try await synonym.button("Rename ", within: 60)
    var size = try await synonym.size()
    let spot = CGPoint(x: stage.frame.minX + 80, y: stage.frame.minY + ((480 - size.height) / 2).rounded())
    try await synonym.quit()

    // Again from the start, now that its place is known: opened, named, renamed. shots.sh starts the loop at `ready`
    // and holds it at `listed`, as the first name comes too soon after to see what it replaces.
    synonym = try await Synonym()
    try await synonym.place(spot)
    try stage.check(synonym)
    try await camera.record(stage.frame, to: out.appending(path: "rename.mov"))
    try synonym.open([downloads])
    try await synonym.text("Naming 2 ")
    let listed = camera.time - 0.1   // just before the first name
    try await synonym.button("Rename ", within: 60)
    try await Task.sleep(for: .seconds(1))
    let ready = camera.time
    try stage.check(synonym)
    try await Task.sleep(for: .seconds(1.5))
    try await synonym.press("Rename ")
    try await synonym.button("Undo All")
    try await Task.sleep(for: .seconds(2.5))
    try stage.check(synonym)
    let end = camera.time
    try await camera.stop()
    try "listed=\(listed)\nready=\(ready)\nend=\(end)\n".write(to: out.appending(path: "times"), atomically: true, encoding: .utf8)
    print("  rename.mov")

    // The same batch renamed, with the way back. The window runs off the top.
    stage.set(CGSize(width: 640, height: 330), look: CGPoint(x: 1, y: 1))
    size = try await synonym.size()
    try await synonym.place(CGPoint(x: stage.frame.minX + 40, y: stage.frame.maxY - 40 - size.height))
    try shoot(synonym, "undo.png")
    try await synonym.quit()

    // The Automations tray. The window runs off the bottom. The site opens this and undo.png 640 wide, so they're
    // taken at that size: any smaller and they'd be stretched.
    stage.set(CGSize(width: 640, height: 330), look: CGPoint(x: 1, y: 0))
    synonym = try await Synonym()
    size = try await synonym.size()
    try await synonym.place(CGPoint(x: stage.frame.maxX - 40 - size.width, y: stage.frame.minY + 40))
    try await synonym.press("Automations")
    try await Task.sleep(for: .seconds(1.5))
    try shoot(synonym, "automations.png")
    try await synonym.quit()
}

NSApplication.shared.setActivationPolicy(.accessory)
Task { @MainActor in
    do {
        try await takePictures()
        exit(0)
    } catch {
        print("Stopped: \(error.localizedDescription)")
        try? await Synonym.open?.quit()
        exit(1)
    }
}
NSApplication.shared.run()
