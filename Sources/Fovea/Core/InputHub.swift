import AppKit
import GameController
import IOKit.hid
import CCore

/// Feeds the engine's event queue from one of three sources.
///  raw    – GameController mouse deltas: unaccelerated, delivered on our own thread
///  hid    – IOKit HID reports straight from the driver with hardware timestamps (needs Input Monitoring)
///  system – the normal macOS pointer, including its acceleration curve
final class InputHub {
    private(set) var source: InputSource = .raw
    private var wanted: InputSource = .raw
    private(set) var hidStatus = "Not started"
    var fireKey = -1
    private(set) var capturing = false
    var onKey: ((UInt16) -> Bool)?            // return true to swallow
    weak var window: NSWindow?                // the game window; keys in panels and popovers are left alone
    private let q = DispatchQueue(label: "fovea.mouse", qos: .userInteractive)
    private var monitor: Any?
    private var observers: [Any] = []
    private var hid: HIDMouse?

    // Diagnostics
    final class Meter {
        private let l = NSLock(); private var times: [Double] = []; private(set) var total = 0
        func tick(_ t: Double) { l.lock(); total += 1; times.append(t); if times.count > 4000 { times.removeFirst(2000) }; l.unlock() }
        /// Median report rate over recent motion, ignoring pauses.
        var hz: Double {
            l.lock(); let t = times.suffix(1500); l.unlock()
            let d = zip(t.dropFirst(), t).map { $0 - $1 }.filter { $0 > 1e-6 && $0 < 0.03 }.sorted()
            return d.count < 20 ? 0 : 1 / d[d.count / 2]
        }
    }
    let rawMeter = Meter(), sysMeter = Meter()
    private(set) var pointerNames: [String] = []

    func start() {
        NSEvent.isMouseCoalescingEnabled = false
        let c = NotificationCenter.default
        observers.append(c.addObserver(forName: .GCMouseDidConnect, object: nil, queue: .main) { [weak self] n in (n.object as? GCMouse).map { self?.attach($0) } })
        observers.append(c.addObserver(forName: .GCMouseDidDisconnect, object: nil, queue: .main) { [weak self] _ in self?.names() })
        GCMouse.mice().forEach(attach)
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .keyDown, .keyUp, .scrollWheel]) { [weak self] e in
            guard let self else { return e }
            return self.handle(e)                  // nil swallows the event, so never fall back to e here
        }
    }
    private func names() { pointerNames = GCMouse.mice().compactMap { $0.vendorName } }

    private func attach(_ m: GCMouse) {
        names()
        m.handlerQueue = q
        guard let i = m.mouseInput else { return }
        i.mouseMovedHandler = { [weak self] _, dx, dy in
            let t = fv_now()
            guard let s = self else { return }
            s.rawMeter.tick(t)
            if s.source == .raw { fv_input_push(t, dx, dy, Int32(FV_MOVE), 0) }
        }
        i.leftButton.pressedChangedHandler = { [weak self] _, _, down in
            if self?.source == .raw { fv_input_push(fv_now(), 0, 0, Int32(down ? FV_FIRE_DOWN : FV_FIRE_UP), 0) }
        }
    }

    func setSource(_ s: InputSource) {
        source = s; wanted = s
        if s == .hid {
            if hid == nil { hid = HIDMouse() }
            hidStatus = hid!.open()
            if !hid!.running { source = .raw }
        } else { hid?.close(); hid = nil; hidStatus = "Off" }
    }
    var hidHz: Double { hid?.meter.hz ?? 0 }

    // MARK: AppKit events
    private var sysMotion = 0, rawAtStart = 0
    private func handle(_ e: NSEvent) -> NSEvent? {
        switch e.type {
        case .keyDown:
            if !capturing, let w = e.window, w !== window { return e }
            // Esc belongs to Fovea. If macOS sees it, even as a key repeat, it leaves full screen.
            if e.keyCode == 53 { if !e.isARepeat { _ = onKey?(53) }; return nil }
            if capturing, Int(e.keyCode) == fireKey { if !e.isARepeat { fv_input_push(e.timestamp, 0, 0, Int32(FV_FIRE_DOWN), 0) }; return nil }
            if !e.isARepeat, onKey?(e.keyCode) == true { return nil }
            if capturing {
                if !e.isARepeat && !e.modifierFlags.contains(.command) { fv_input_push(e.timestamp, 0, 0, Int32(FV_KEY_DOWN), Int32(e.keyCode)) }
                return e.modifierFlags.contains(.command) ? e : nil
            }
            return e
        case .keyUp:
            if capturing, Int(e.keyCode) == fireKey { fv_input_push(e.timestamp, 0, 0, Int32(FV_FIRE_UP), 0); return nil }
            fv_input_push(e.timestamp, 0, 0, Int32(FV_KEY_UP), Int32(e.keyCode)); return e
        case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            sysMeter.tick(e.timestamp)
            guard capturing else { return e }          // mouse events always pass on; during a run nothing under them reacts
            if source == .system { fv_input_push(e.timestamp, Float(e.deltaX), Float(-e.deltaY), Int32(FV_MOVE), 0) }
            else if source == .raw {
                // If the pointer clearly moves but no raw data arrives, fall back so the game stays playable.
                sysMotion += 1
                if sysMotion > 60 && rawMeter.total == rawAtStart { source = .system }
            }
            return e
        case .leftMouseDown, .leftMouseUp:
            guard capturing else { return e }
            if source == .system { fv_input_push(e.timestamp, 0, 0, Int32(e.type == .leftMouseDown ? FV_FIRE_DOWN : FV_FIRE_UP), 0) }
            return e
        default: return e
        }
    }

    // MARK: cursor
    func capture(in w: NSWindow) {
        guard !capturing else { return }
        if wanted == .raw { source = .raw }        // undo a fallback from an earlier run
        capturing = true; sysMotion = 0; rawAtStart = rawMeter.total
        let f = w.frame, top = NSScreen.screens.first?.frame.maxY ?? 0
        CGWarpMouseCursorPosition(CGPoint(x: f.midX, y: top - f.midY))
        CGAssociateMouseAndMouseCursorPosition(0)
        NSCursor.hide()
        fv_input_clear(); fv_input_enable(true)
    }
    func release() {
        guard capturing else { return }
        capturing = false
        fv_input_enable(false)
        CGAssociateMouseAndMouseCursorPosition(1)
        NSCursor.unhide()
    }
}

/// Reads mouse reports directly from the HID driver on a dedicated real-time thread.
final class HIDMouse {
    let meter = InputHub.Meter()
    private(set) var running = false
    private var mgr: IOHIDManager?, loop: CFRunLoop?

    func open() -> String {
        if IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) != kIOHIDAccessTypeGranted, !IOHIDRequestAccess(kIOHIDRequestTypeListenEvent) {
            return "Allow Fovea under System Settings > Privacy & Security > Input Monitoring, then reopen Fovea. Using Raw for now."
        }
        let m = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(m, [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: kHIDUsage_GD_Mouse] as CFDictionary)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterInputValueCallback(m, { ctx, _, _, v in
            let s = Unmanaged<HIDMouse>.fromOpaque(ctx!).takeUnretainedValue()
            let e = IOHIDValueGetElement(v), page = Int(IOHIDElementGetUsagePage(e)), use = Int(IOHIDElementGetUsage(e))
            let n = IOHIDValueGetIntegerValue(v), t = fv_ticks_to_sec(IOHIDValueGetTimeStamp(v))
            if page == kHIDPage_GenericDesktop {
                if n == 0 { return }
                if use == kHIDUsage_GD_X { s.meter.tick(t); fv_input_push(t, Float(n), 0, Int32(FV_MOVE), 0) }
                else if use == kHIDUsage_GD_Y { fv_input_push(t, 0, Float(-n), Int32(FV_MOVE), 0) }
            } else if page == kHIDPage_Button && use == 1 { fv_input_push(t, 0, 0, Int32(n != 0 ? FV_FIRE_DOWN : FV_FIRE_UP), 0) }
        }, ctx)
        let r = IOHIDManagerOpen(m, IOOptionBits(kIOHIDOptionsTypeNone))
        guard r == kIOReturnSuccess else { return "macOS refused direct access (code \(String(UInt32(bitPattern: r), radix: 16))). Using Raw." }
        mgr = m; running = true
        let th = Thread { [weak self] in
            _ = fv_thread_boost()
            self?.loop = CFRunLoopGetCurrent()
            IOHIDManagerScheduleWithRunLoop(m, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
            while self?.running == true { CFRunLoopRunInMode(.defaultMode, 0.25, false) }
            IOHIDManagerUnscheduleFromRunLoop(m, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
            IOHIDManagerClose(m, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        th.name = "fovea.hid"; th.start()
        return "Reading the mouse directly"
    }
    func close() { running = false }
}
