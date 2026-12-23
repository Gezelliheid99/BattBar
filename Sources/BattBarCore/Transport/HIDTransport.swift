import Foundation
import IOKit
import IOKit.hid

public struct HIDReturnError: Error, LocalizedError, Sendable {
    public let code: IOReturn
    public init(_ code: IOReturn) { self.code = code }
    public var errorDescription: String? {
        String(format: "IOReturn 0x%08x (%d)", UInt32(bitPattern: code), code)
    }
}

public struct HIDReportFrame: Sendable {
    public var reportID: UInt8
    public var data: Data
    public var timestamp: Date

    public init(reportID: UInt8, data: Data, timestamp: Date = Date()) {
        self.reportID = reportID
        self.data = data
        self.timestamp = timestamp
    }
}

public enum HIDEnumerator {
    /// Read-only enumeration of all connected HID interfaces without opening any device.
    public static func enumerateDevices() -> [HIDDeviceInfo] {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(manager, nil)
        guard let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else { return [] }
        return devices.compactMap { describe($0) }.sorted {
            if $0.vendorID != $1.vendorID { return $0.vendorID < $1.vendorID }
            if $0.productID != $1.productID { return $0.productID < $1.productID }
            if $0.usagePage != $1.usagePage { return $0.usagePage < $1.usagePage }
            return $0.usage < $1.usage
        }
    }

    public static func describe(_ device: IOHIDDevice) -> HIDDeviceInfo? {
        func prop(_ key: String) -> AnyObject? {
            IOHIDDeviceGetProperty(device, key as CFString)
        }
        guard let vendor = prop(kIOHIDVendorIDKey) as? NSNumber,
              let product = prop(kIOHIDProductIDKey) as? NSNumber else { return nil }
        let service = IOHIDDeviceGetService(device)
        let iface = service != 0
            ? IORegistryEntrySearchCFProperty(
                service,
                "IOService",
                "bInterfaceNumber" as CFString,
                kCFAllocatorDefault,
                IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)
            )
            : nil
        return HIDDeviceInfo(
            vendorID: vendor.uint16Value,
            productID: product.uint16Value,
            product: (prop(kIOHIDProductKey) as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
            manufacturer: (prop(kIOHIDManufacturerKey) as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
            transport: (prop(kIOHIDTransportKey) as? String) ?? "USB",
            usagePage: (prop(kIOHIDPrimaryUsagePageKey) as? NSNumber)?.uint16Value ?? 0,
            usage: (prop(kIOHIDPrimaryUsageKey) as? NSNumber)?.uint16Value ?? 0,
            locationID: (prop(kIOHIDLocationIDKey) as? NSNumber)?.uint32Value ?? 0,
            interfaceNumber: (iface as? NSNumber)?.intValue,
            reportDescriptor: (prop(kIOHIDReportDescriptorKey) as? Data) ?? Data(),
            batteryElements: readBatteryElements(from: device)
        )
    }

    public static func findMatchingHandles(vendorID: UInt16, productID: UInt16) -> [(info: HIDDeviceInfo, device: IOHIDDevice)] {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let match: [String: Any] = [
            kIOHIDVendorIDKey: Int(vendorID),
            kIOHIDProductIDKey: Int(productID)
        ]
        IOHIDManagerSetDeviceMatching(manager, match as CFDictionary)
        guard let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else { return [] }
        return devices.compactMap { dev in
            guard let info = describe(dev) else { return nil }
            return (info, dev)
        }
    }

    public static func hasInputMonitoringAccess() -> Bool {
        IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    }

    @discardableResult
    public static func requestInputMonitoringAccess() -> Bool {
        IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
    }

    /// Scans a HID report descriptor's Global Usage Page items (`type=1, tag=0`)
    /// to detect vendor collections (`0xFF00–0xFFFF`) even when the interface's
    /// PrimaryUsagePage is `0x0001` (Generic Desktop).
    public static func reportDescriptorDeclaresVendorUsagePage(_ descriptor: Data?) -> Bool {
        guard let descriptor, !descriptor.isEmpty else { return false }
        let bytes = [UInt8](descriptor)
        var index = 0
        while index < bytes.count {
            let prefix = bytes[index]; index += 1
            if prefix == 0xFE {
                guard index + 1 < bytes.count else { return false }
                let longLen = Int(bytes[index])
                index += 2 + longLen
                continue
            }
            var length = Int(prefix & 3)
            if length == 3 { length = 4 }
            if length > bytes.count - index { return false }
            var value = 0
            for offset in 0..<length {
                value |= Int(bytes[index + offset]) << (8 * offset)
            }
            index += length
            let type = (prefix >> 2) & 3
            let tag = prefix >> 4
            if type == 1 && tag == 0 && (0xFF00...0xFFFF).contains(value) {
                return true
            }
        }
        return false
    }

    private static func readBatteryElements(from device: IOHIDDevice) -> [HIDElementInfo] {
        let matching: [String: Any] = [kIOHIDElementTypeKey: kIOHIDElementTypeFeature]
        guard let elements = IOHIDDeviceCopyMatchingElements(device, matching as CFDictionary, 0) as? [IOHIDElement] else {
            return []
        }
        let pages = Set(StandardHIDBattery.usages.map(\.page))
        return elements.compactMap { element in
            let page = UInt16(truncatingIfNeeded: IOHIDElementGetUsagePage(element))
            guard pages.contains(page) else { return nil }
            return HIDElementInfo(
                usagePage: page,
                usage: UInt16(truncatingIfNeeded: IOHIDElementGetUsage(element)),
                reportID: UInt8(truncatingIfNeeded: IOHIDElementGetReportID(element)),
                reportSize: Int(IOHIDElementGetReportSize(element)),
                reportCount: Int(IOHIDElementGetReportCount(element)),
                logicalMinimum: Int(truncatingIfNeeded: IOHIDElementGetLogicalMin(element)),
                logicalMaximum: Int(truncatingIfNeeded: IOHIDElementGetLogicalMax(element)),
                isFeature: true
            )
        }
    }

    /// Reads a Feature report from a specific device handle (opens briefly if needed).
    public static func getFeatureReport(device: IOHIDDevice, reportID: UInt8, byteCount: Int = 64) -> Result<Data, HIDReturnError> {
        let openResult = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
        guard openResult == kIOReturnSuccess else { return .failure(HIDReturnError(openResult)) }
        defer { IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone)) }
        var buffer = [UInt8](repeating: 0, count: max(1, min(byteCount, 1024)))
        if reportID != 0 { buffer[0] = reportID }
        var length = buffer.count
        let res = IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, CFIndex(reportID), &buffer, &length)
        guard res == kIOReturnSuccess, length > 0 else { return .failure(HIDReturnError(res)) }
        return .success(Data(buffer.prefix(length)))
    }

    /// Sends one explicit output or feature report (used only by explicit query protocols or CLI `--confirm-write`).
    public static func sendReport(
        device: IOHIDDevice,
        reportID: UInt8,
        payload: Data,
        type: IOHIDReportType = kIOHIDReportTypeOutput
    ) -> IOReturn {
        let openResult = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
        guard openResult == kIOReturnSuccess else { return openResult }
        defer { IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone)) }
        var packet = Data()
        if reportID != 0 && payload.first != reportID {
            packet.append(reportID)
        }
        packet.append(payload)
        return packet.withUnsafeBytes { raw in
            guard let base = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                return kIOReturnBadArgument
            }
            return IOHIDDeviceSetReport(device, type, CFIndex(reportID), base, CFIndex(packet.count))
        }
    }

    /// Sends one explicit report and listens for input replies on a **single** standalone device open.
    public static func exchangeReport(
        device: IOHIDDevice,
        reportID: UInt8,
        payload: Data,
        type: IOHIDReportType = kIOHIDReportTypeOutput,
        timeout: TimeInterval = 1.5
    ) -> (sendResult: IOReturn, replies: [HIDReportFrame]) {
        let service = IOHIDDeviceGetService(device)
        let handle: IOHIDDevice
        if service != 0, let standalone = IOHIDDeviceCreate(kCFAllocatorDefault, service) {
            handle = standalone
        } else {
            handle = device
        }

        final class Box: @unchecked Sendable {
            let lock = NSLock()
            var frames: [HIDReportFrame] = []
            let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 1024)
            deinit { buffer.deallocate() }
            func append(_ frame: HIDReportFrame) {
                lock.withLock { frames.append(frame) }
            }
            func snapshot() -> [HIDReportFrame] {
                lock.withLock { frames }
            }
        }
        let box = Box()
        let loop = CFRunLoopGetCurrent()!

        IOHIDDeviceRegisterInputReportCallback(
            handle,
            box.buffer,
            1024,
            { context, result, _, _, reportID, pointer, length in
                guard result == kIOReturnSuccess, length > 0, length <= 1024, let context else { return }
                let b = Unmanaged<Box>.fromOpaque(context).takeUnretainedValue()
                let data = Data(bytes: pointer, count: length)
                b.append(HIDReportFrame(reportID: UInt8(truncatingIfNeeded: reportID), data: data))
            },
            Unmanaged.passUnretained(box).toOpaque()
        )

        let openResult = IOHIDDeviceOpen(handle, IOOptionBits(kIOHIDOptionsTypeNone))
        guard openResult == kIOReturnSuccess else {
            IOHIDDeviceRegisterInputReportCallback(handle, box.buffer, 0, nil, nil)
            withExtendedLifetime(box) {}
            return (openResult, [])
        }
        IOHIDDeviceScheduleWithRunLoop(handle, loop, CFRunLoopMode.defaultMode.rawValue)

        var packet = Data()
        if reportID != 0 && payload.first != reportID {
            packet.append(reportID)
        }
        packet.append(payload)
        let sendResult = packet.withUnsafeBytes { raw in
            guard let base = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                return kIOReturnBadArgument
            }
            return IOHIDDeviceSetReport(handle, type, CFIndex(reportID), base, CFIndex(packet.count))
        }

        if sendResult == kIOReturnSuccess && timeout > 0 {
            let deadline = Date().addingTimeInterval(timeout)
            while Date() < deadline {
                CFRunLoopRunInMode(.defaultMode, min(0.05, deadline.timeIntervalSinceNow), true)
            }
        }

        IOHIDDeviceRegisterInputReportCallback(handle, box.buffer, 0, nil, nil)
        IOHIDDeviceUnscheduleFromRunLoop(handle, loop, CFRunLoopMode.defaultMode.rawValue)
        IOHIDDeviceClose(handle, IOOptionBits(kIOHIDOptionsTypeNone))
        let replies = box.snapshot()
        withExtendedLifetime(box) {}
        return (sendResult, replies)
    }

    /// Passively watches input reports on a device for `duration` seconds on the current thread's run loop.
    public static func watchInputReports(
        device: IOHIDDevice,
        duration: TimeInterval,
        onFrame: @escaping @Sendable (HIDReportFrame) -> Void
    ) -> IOReturn {
        let openResult = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
        guard openResult == kIOReturnSuccess else { return openResult }

        final class Box: @unchecked Sendable {
            let onFrame: @Sendable (HIDReportFrame) -> Void
            let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 1024)
            init(onFrame: @escaping @Sendable (HIDReportFrame) -> Void) { self.onFrame = onFrame }
            deinit { buffer.deallocate() }
        }
        let box = Box(onFrame: onFrame)
        let loop = CFRunLoopGetCurrent()!

        IOHIDDeviceRegisterInputReportCallback(
            device,
            box.buffer,
            1024,
            { context, result, _, _, reportID, pointer, length in
                guard result == kIOReturnSuccess, length > 0, length <= 1024, let context else { return }
                let b = Unmanaged<Box>.fromOpaque(context).takeUnretainedValue()
                let data = Data(bytes: pointer, count: length)
                b.onFrame(HIDReportFrame(reportID: UInt8(truncatingIfNeeded: reportID), data: data))
            },
            Unmanaged.passUnretained(box).toOpaque()
        )
        IOHIDDeviceScheduleWithRunLoop(device, loop, CFRunLoopMode.defaultMode.rawValue)

        let deadline = Date().addingTimeInterval(max(0.1, duration))
        while Date() < deadline {
            CFRunLoopRunInMode(.defaultMode, min(0.05, deadline.timeIntervalSinceNow), true)
        }

        IOHIDDeviceUnscheduleFromRunLoop(device, loop, CFRunLoopMode.defaultMode.rawValue)
        IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
        withExtendedLifetime(box) {}
        return kIOReturnSuccess
    }
}

/// Event-driven HID monitor running on a single dedicated serial `CFRunLoop` thread.
/// Uses `IOHIDManagerRegisterDeviceMatchingCallback` / `DeviceRemovalCallback` — NO 10s polling.
public final class HIDTransportMonitor: @unchecked Sendable {
    public var shouldOpenDevice: (@Sendable (HIDDeviceInfo) -> Bool)?
    public var onDeviceMatched: (@Sendable (HIDDeviceInfo) -> Void)?
    public var onDeviceRemoved: (@Sendable (HIDDeviceInfo) -> Void)?
    public var onInputFrame: (@Sendable (HIDDeviceInfo, HIDReportFrame) -> Void)?

    private final class ChannelBox: @unchecked Sendable {
        let device: IOHIDDevice
        let service: io_service_t
        let info: HIDDeviceInfo
        let buffer: UnsafeMutablePointer<UInt8>
        let bufferCapacity: Int
        weak var monitor: HIDTransportMonitor?

        init(device: IOHIDDevice, service: io_service_t, info: HIDDeviceInfo, monitor: HIDTransportMonitor) {
            self.device = device
            self.service = service
            self.info = info
            self.bufferCapacity = 1024
            self.buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 1024)
            self.monitor = monitor
        }

        deinit {
            buffer.deallocate()
        }
    }

    private final class PendingQuery: @unchecked Sendable {
        let accept: @Sendable (HIDReportFrame) -> Bool
        let semaphore = DispatchSemaphore(value: 0)
        var matchedFrame: HIDReportFrame?

        init(accept: @escaping @Sendable (HIDReportFrame) -> Bool) {
            self.accept = accept
        }
    }

    private let stateLock = NSLock()
    private var thread: Thread?
    private var runLoop: CFRunLoop?
    private var manager: IOHIDManager?
    private var running = false
    private var pausedKeys = Set<String>()
    private var openChannels: [String: ChannelBox] = [:]
    private var pendingQueries: [String: [PendingQuery]] = [:]

    public init() {}

    deinit {
        stop()
    }

    public func start() {
        let shouldStart = stateLock.withLock { () -> Bool in
            guard !running else { return false }
            running = true
            return true
        }
        guard shouldStart else { return }

        let thread = Thread { [weak self] in
            self?.runLoopThread()
        }
        thread.name = "com.battbar.hid.runloop"
        thread.qualityOfService = .utility
        stateLock.withLock { self.thread = thread }
        thread.start()
    }

    public func stop() {
        let loop = stateLock.withLock { () -> CFRunLoop? in
            running = false
            return runLoop
        }
        if let loop {
            CFRunLoopPerformBlock(loop, CFRunLoopMode.defaultMode.rawValue) { [weak self] in
                self?.teardownOnRunLoop()
                CFRunLoopStop(loop)
            }
            CFRunLoopWakeUp(loop)
        }
    }

    public func hasOpenChannel(for deviceKey: String) -> Bool {
        stateLock.withLock { openChannels[deviceKey] != nil }
    }

    public func openChannelKeys() -> [String] {
        stateLock.withLock { Array(openChannels.keys).sorted() }
    }

    /// Retries opening any matched HID device whose channel previously failed to open.
    public func ensureChannelsOpen() {
        let (loop, isSameThread) = stateLock.withLock { (runLoop, Thread.current === thread) }
        guard let loop else { return }

        let scanBlock = { [weak self] in
            guard let self else { return }
            guard let mgr = self.stateLock.withLock({ self.manager }),
                  let devices = IOHIDManagerCopyDevices(mgr) as? Set<IOHIDDevice> else { return }
            for device in devices {
                guard let info = HIDEnumerator.describe(device) else { continue }
                let (isPaused, alreadyOpen) = self.stateLock.withLock {
                    (self.pausedKeys.contains(info.vidPidHex), self.openChannels[info.deviceId] != nil)
                }
                if !isPaused && !alreadyOpen && (self.shouldOpenDevice?(info) ?? false) {
                    self.handleDeviceMatchedOnRunLoop(device)
                }
            }
        }

        if isSameThread {
            scanBlock()
        } else {
            CFRunLoopPerformBlock(loop, CFRunLoopMode.defaultMode.rawValue) {
                scanBlock()
            }
            CFRunLoopWakeUp(loop)
        }
    }

    /// Sends a single query report over an **already-open** channel on the runloop thread
    /// and waits for a matching input frame (1 retry if no reply within `0.35s`).
    /// Never closes the channel between send and receive.
    public func performQuery(
        deviceKey: String,
        reportID: UInt8,
        payload: Data,
        timeout: TimeInterval = 0.7,
        accept: @escaping @Sendable (HIDReportFrame) -> Bool
    ) -> HIDReportFrame? {
        let (loop, isSameThread, hasChannel) = stateLock.withLock {
            (runLoop, Thread.current === thread, openChannels[deviceKey] != nil)
        }
        guard let loop, !isSameThread, hasChannel else { return nil }

        var packet = Data()
        if reportID != 0 && payload.first != reportID {
            packet.append(reportID)
        }
        packet.append(payload)

        let totalTimeout = max(0.1, timeout)
        let firstAttempt = min(totalTimeout, 0.35)
        let remaining = totalTimeout - firstAttempt
        let attempts: [TimeInterval] = remaining > 0.05 ? [firstAttempt, remaining] : [totalTimeout]

        for attemptTimeout in attempts {
            let waiter = PendingQuery(accept: accept)
            stateLock.withLock {
                pendingQueries[deviceKey, default: []].append(waiter)
            }

            let sendDone = DispatchSemaphore(value: 0)
            let sendResultBox = SendResultBox()
            CFRunLoopPerformBlock(loop, CFRunLoopMode.defaultMode.rawValue) { [weak self] in
                defer { sendDone.signal() }
                guard let self else { return }
                guard let box = self.stateLock.withLock({ self.openChannels[deviceKey] }) else {
                    sendResultBox.code = kIOReturnNotOpen
                    return
                }
                sendResultBox.code = packet.withUnsafeBytes { raw in
                    guard let base = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                        return kIOReturnBadArgument
                    }
                    return IOHIDDeviceSetReport(box.device, kIOHIDReportTypeOutput, CFIndex(reportID), base, CFIndex(packet.count))
                }
            }
            CFRunLoopWakeUp(loop)
            _ = sendDone.wait(timeout: .now() + min(0.25, attemptTimeout))

            if sendResultBox.code != kIOReturnSuccess {
                removePendingQuery(waiter, for: deviceKey)
                continue
            }

            let waitResult = waiter.semaphore.wait(timeout: .now() + attemptTimeout)
            if waitResult == .success, let frame = waiter.matchedFrame {
                return frame
            }
            removePendingQuery(waiter, for: deviceKey)
        }
        return nil
    }

    /// Sends a single Feature report over an already-open channel on the runloop thread.
    public func sendFeatureReport(deviceKey: String, reportID: UInt8, payload: Data) -> IOReturn {
        let (loop, isSameThread, hasChannel) = stateLock.withLock {
            (runLoop, Thread.current === thread, openChannels[deviceKey] != nil)
        }
        guard let loop, !isSameThread, hasChannel else { return kIOReturnNotOpen }

        var packet = Data()
        if reportID != 0 && payload.first != reportID {
            packet.append(reportID)
        }
        packet.append(payload)

        let sendDone = DispatchSemaphore(value: 0)
        let sendResultBox = SendResultBox()
        CFRunLoopPerformBlock(loop, CFRunLoopMode.defaultMode.rawValue) { [weak self] in
            defer { sendDone.signal() }
            guard let self else { return }
            guard let box = self.stateLock.withLock({ self.openChannels[deviceKey] }) else {
                sendResultBox.code = kIOReturnNotOpen
                return
            }
            sendResultBox.code = packet.withUnsafeBytes { raw in
                guard let base = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                    return kIOReturnBadArgument
                }
                return IOHIDDeviceSetReport(box.device, kIOHIDReportTypeFeature, CFIndex(reportID), base, CFIndex(packet.count))
            }
        }
        CFRunLoopWakeUp(loop)
        guard sendDone.wait(timeout: .now() + 1.0) == .success else { return kIOReturnTimeout }
        return sendResultBox.code
    }

    /// Reads a Feature report from an already-open channel on the runloop thread.
    public func readFeatureReport(deviceKey: String, reportID: UInt8, byteCount: Int = 64) -> Data? {
        let (loop, isSameThread, hasChannel) = stateLock.withLock {
            (runLoop, Thread.current === thread, openChannels[deviceKey] != nil)
        }
        guard let loop, !isSameThread, hasChannel else { return nil }

        let done = DispatchSemaphore(value: 0)
        let resultBox = DataResultBox()
        let clampedCount = max(1, min(byteCount, 1024))

        CFRunLoopPerformBlock(loop, CFRunLoopMode.defaultMode.rawValue) { [weak self] in
            defer { done.signal() }
            guard let self else { return }
            guard let box = self.stateLock.withLock({ self.openChannels[deviceKey] }) else { return }
            var buffer = [UInt8](repeating: 0, count: clampedCount)
            if reportID != 0 { buffer[0] = reportID }
            var length = buffer.count
            let res = IOHIDDeviceGetReport(box.device, kIOHIDReportTypeFeature, CFIndex(reportID), &buffer, &length)
            if res == kIOReturnSuccess, length > 0 {
                resultBox.data = Data(buffer.prefix(length))
            }
        }
        CFRunLoopWakeUp(loop)
        guard done.wait(timeout: .now() + 1.0) == .success else { return nil }
        return resultBox.data
    }

    public func pauseDevice(vendorID: UInt16, productID: UInt16) {
        let key = String(format: "%04x:%04x", vendorID, productID)
        let (loop, isSameThread) = stateLock.withLock { () -> (CFRunLoop?, Bool) in
            pausedKeys.insert(key)
            return (runLoop, Thread.current === thread)
        }
        guard let loop else { return }

        let closeBlock = { [weak self] in
            guard let self else { return }
            let toClose = self.stateLock.withLock { () -> [ChannelBox] in
                var list: [ChannelBox] = []
                for (id, box) in self.openChannels where box.info.vidPidHex == key {
                    list.append(box)
                    self.openChannels.removeValue(forKey: id)
                }
                return list
            }
            for box in toClose {
                IOHIDDeviceRegisterInputReportCallback(box.device, box.buffer, 0, nil, nil)
                IOHIDDeviceUnscheduleFromRunLoop(box.device, loop, CFRunLoopMode.defaultMode.rawValue)
                IOHIDDeviceClose(box.device, IOOptionBits(kIOHIDOptionsTypeNone))
            }
        }

        if isSameThread {
            closeBlock()
        } else {
            let done = DispatchSemaphore(value: 0)
            CFRunLoopPerformBlock(loop, CFRunLoopMode.defaultMode.rawValue) {
                closeBlock()
                done.signal()
            }
            CFRunLoopWakeUp(loop)
            _ = done.wait(timeout: .now() + 1.0)
        }
    }

    public func resumeAllPaused() {
        let (loop, isSameThread) = stateLock.withLock { () -> (CFRunLoop?, Bool) in
            pausedKeys.removeAll()
            return (runLoop, Thread.current === thread)
        }
        guard let loop else { return }

        let rescanBlock = { [weak self] in
            guard let self else { return }
            guard let mgr = self.stateLock.withLock({ self.manager }),
                  let devices = IOHIDManagerCopyDevices(mgr) as? Set<IOHIDDevice> else { return }
            for device in devices {
                self.handleDeviceMatchedOnRunLoop(device)
            }
        }

        if isSameThread {
            rescanBlock()
        } else {
            CFRunLoopPerformBlock(loop, CFRunLoopMode.defaultMode.rawValue) {
                rescanBlock()
            }
            CFRunLoopWakeUp(loop)
        }
    }

    private func removePendingQuery(_ target: PendingQuery, for deviceKey: String) {
        stateLock.withLock {
            guard var list = pendingQueries[deviceKey] else { return }
            list.removeAll { $0 === target }
            if list.isEmpty {
                pendingQueries.removeValue(forKey: deviceKey)
            } else {
                pendingQueries[deviceKey] = list
            }
        }
    }

    private func handleInputFrame(_ info: HIDDeviceInfo, frame: HIDReportFrame) {
        let deviceKey = info.deviceId
        let waiters = stateLock.withLock { pendingQueries[deviceKey] ?? [] }
        for waiter in waiters {
            if waiter.accept(frame) {
                let matched = stateLock.withLock { () -> Bool in
                    guard var list = pendingQueries[deviceKey],
                          let idx = list.firstIndex(where: { $0 === waiter }) else { return false }
                    waiter.matchedFrame = frame
                    list.remove(at: idx)
                    if list.isEmpty {
                        pendingQueries.removeValue(forKey: deviceKey)
                    } else {
                        pendingQueries[deviceKey] = list
                    }
                    return true
                }
                if matched {
                    waiter.semaphore.signal()
                }
            }
        }
        onInputFrame?(info, frame)
    }

    private func handleDeviceMatchedOnRunLoop(_ device: IOHIDDevice) {
        guard let info = HIDEnumerator.describe(device),
              let loop = stateLock.withLock({ runLoop }) else { return }

        let shouldOpen = shouldOpenDevice?(info) ?? false
        let isPaused = stateLock.withLock { pausedKeys.contains(info.vidPidHex) }
        let alreadyOpen = stateLock.withLock { openChannels[info.deviceId] != nil }

        if shouldOpen && !isPaused && !alreadyOpen {
            // Use a standalone IOHIDDevice handle so callbacks are not suppressed by the
            // IOHIDManager-owned handle on composite interfaces (e.g. Rapoo if1).
            let service = IOHIDDeviceGetService(device)
            let handle: IOHIDDevice
            if service != 0, let standalone = IOHIDDeviceCreate(kCFAllocatorDefault, service) {
                handle = standalone
            } else {
                handle = device
            }
            let box = ChannelBox(device: handle, service: service, info: info, monitor: self)
            // Register callback BEFORE IOHIDDeviceOpen and scheduling on the run loop.
            IOHIDDeviceRegisterInputReportCallback(
                handle,
                box.buffer,
                box.bufferCapacity,
                { context, result, _, _, reportID, pointer, length in
                    guard result == kIOReturnSuccess, length > 0, length <= 1024, let context else { return }
                    let box = Unmanaged<ChannelBox>.fromOpaque(context).takeUnretainedValue()
                    guard let monitor = box.monitor else { return }
                    let data = Data(bytes: pointer, count: length)
                    let frame = HIDReportFrame(reportID: UInt8(truncatingIfNeeded: reportID), data: data)
                    monitor.handleInputFrame(box.info, frame: frame)
                },
                Unmanaged.passUnretained(box).toOpaque()
            )
            let openResult = IOHIDDeviceOpen(handle, IOOptionBits(kIOHIDOptionsTypeNone))
            if openResult == kIOReturnSuccess {
                stateLock.withLock {
                    openChannels[info.deviceId] = box
                }
                IOHIDDeviceScheduleWithRunLoop(handle, loop, CFRunLoopMode.defaultMode.rawValue)
            } else {
                IOHIDDeviceRegisterInputReportCallback(handle, box.buffer, 0, nil, nil)
            }
        }

        onDeviceMatched?(info)
    }

    private func handleDeviceRemovedOnRunLoop(_ device: IOHIDDevice) {
        guard let info = HIDEnumerator.describe(device),
              let loop = stateLock.withLock({ runLoop }) else { return }

        let service = IOHIDDeviceGetService(device)
        let removedBox = stateLock.withLock { () -> ChannelBox? in
            if let existing = openChannels[info.deviceId],
               existing.device == device || (service != 0 && existing.service == service) {
                openChannels.removeValue(forKey: info.deviceId)
                return existing
            }
            return nil
        }

        if let box = removedBox {
            IOHIDDeviceRegisterInputReportCallback(box.device, box.buffer, 0, nil, nil)
            IOHIDDeviceUnscheduleFromRunLoop(box.device, loop, CFRunLoopMode.defaultMode.rawValue)
            IOHIDDeviceClose(box.device, IOOptionBits(kIOHIDOptionsTypeNone))
        }

        onDeviceRemoved?(info)
    }

    private func runLoopThread() {
        let loop = CFRunLoopGetCurrent()!
        let mgr = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(mgr, nil)

        stateLock.withLock {
            runLoop = loop
            manager = mgr
        }

        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(mgr, { ctx, _, _, device in
            guard let ctx else { return }
            let monitor = Unmanaged<HIDTransportMonitor>.fromOpaque(ctx).takeUnretainedValue()
            monitor.handleDeviceMatchedOnRunLoop(device)
        }, context)

        IOHIDManagerRegisterDeviceRemovalCallback(mgr, { ctx, _, _, device in
            guard let ctx else { return }
            let monitor = Unmanaged<HIDTransportMonitor>.fromOpaque(ctx).takeUnretainedValue()
            monitor.handleDeviceRemovedOnRunLoop(device)
        }, context)

        IOHIDManagerScheduleWithRunLoop(mgr, loop, CFRunLoopMode.defaultMode.rawValue)
        IOHIDManagerOpen(mgr, IOOptionBits(kIOHIDOptionsTypeNone))

        // Parking timer keeps the run loop alive cleanly without busy-waiting.
        let timer = Timer(timeInterval: 3600, repeats: true) { _ in }
        timer.tolerance = 600
        RunLoop.current.add(timer, forMode: .default)

        while stateLock.withLock({ running }) {
            CFRunLoopRunInMode(.defaultMode, 300, false)
        }
        teardownOnRunLoop()
    }

    private func teardownOnRunLoop() {
        let (mgr, loop, boxes, queries) = stateLock.withLock {
            let m = manager
            let l = runLoop
            let b = Array(openChannels.values)
            let q = pendingQueries.values.flatMap { $0 }
            manager = nil
            runLoop = nil
            openChannels.removeAll()
            pendingQueries.removeAll()
            return (m, l, b, q)
        }
        for waiter in queries {
            waiter.semaphore.signal()
        }
        if let loop {
            for box in boxes {
                IOHIDDeviceRegisterInputReportCallback(box.device, box.buffer, 0, nil, nil)
                IOHIDDeviceUnscheduleFromRunLoop(box.device, loop, CFRunLoopMode.defaultMode.rawValue)
                IOHIDDeviceClose(box.device, IOOptionBits(kIOHIDOptionsTypeNone))
            }
            if let mgr {
                IOHIDManagerUnscheduleFromRunLoop(mgr, loop, CFRunLoopMode.defaultMode.rawValue)
                IOHIDManagerClose(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
            }
        }
    }
}

private final class SendResultBox: @unchecked Sendable {
    var code: IOReturn = kIOReturnError
}

private final class DataResultBox: @unchecked Sendable {
    var data: Data?
}
