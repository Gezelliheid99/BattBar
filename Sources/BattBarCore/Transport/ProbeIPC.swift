import AppKit
import Foundation

public struct ProbeLockfile: Codable, Equatable, Sendable {
    public var pid: Int32
    public var command: String
    public var expiresAt: TimeInterval

    public init(pid: Int32, command: String, expiresAt: TimeInterval) {
        self.pid = pid
        self.command = command
        self.expiresAt = expiresAt
    }

    public func isExpired(now: TimeInterval = Date().timeIntervalSince1970) -> Bool {
        now >= expiresAt
    }
}

public final class ProbeIPC: @unchecked Sendable {
    public static let pauseNotification = Notification.Name("com.battbar.probe.pause")
    public static let pauseAckNotification = Notification.Name("com.battbar.probe.pauseAck")
    public static let resumeNotification = Notification.Name("com.battbar.probe.resume")
    public static let appBundleIdentifier = "com.battbar.app"

    public let lockDirectoryURL: URL
    private let center: DistributedNotificationCenter
    private let lock = NSLock()
    private var pausedTokens: [String: (deviceId: String, timer: DispatchSourceTimer)] = [:]
    private var observers: [NSObjectProtocol] = []
    private var onPauseDevice: (@Sendable (UInt16, UInt16, String, TimeInterval) -> Void)?
    private var onResumeDevice: (@Sendable (String) -> Void)?

    public static var defaultLockDirectoryURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Caches/battbar", isDirectory: true)
    }

    public init(
        lockDirectoryURL: URL = ProbeIPC.defaultLockDirectoryURL,
        center: DistributedNotificationCenter = .default()
    ) {
        self.lockDirectoryURL = lockDirectoryURL
        self.center = center
    }

    deinit {
        stopListening()
    }

    public func lockfileURL(vendorID: UInt16, productID: UInt16) -> URL {
        lockDirectoryURL.appendingPathComponent(String(format: "%04x-%04x.lock", vendorID, productID))
    }

    public func acquireLockfile(vendorID: UInt16, productID: UInt16, command: String, ttlSec: TimeInterval = 30) throws -> URL {
        try FileManager.default.createDirectory(at: lockDirectoryURL, withIntermediateDirectories: true)
        let url = lockfileURL(vendorID: vendorID, productID: productID)
        let record = ProbeLockfile(
            pid: ProcessInfo.processInfo.processIdentifier,
            command: command,
            expiresAt: Date().timeIntervalSince1970 + ttlSec
        )
        let data = try JSONEncoder().encode(record)
        try data.write(to: url, options: .atomic)
        return url
    }

    public func releaseLockfile(vendorID: UInt16, productID: UInt16) {
        let url = lockfileURL(vendorID: vendorID, productID: productID)
        try? FileManager.default.removeItem(at: url)
    }

    public func readLockfile(vendorID: UInt16, productID: UInt16) -> ProbeLockfile? {
        let url = lockfileURL(vendorID: vendorID, productID: productID)
        guard let data = try? Data(contentsOf: url),
              let record = try? JSONDecoder().decode(ProbeLockfile.self, from: data) else {
            return nil
        }
        if record.isExpired() {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        return record
    }

    public static func isAppRunning(bundleIdentifier: String = appBundleIdentifier) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).isEmpty
    }

    // MARK: - App Side (Responder)

    public func startListening(
        onPause: @escaping @Sendable (UInt16, UInt16, String, TimeInterval) -> Void,
        onResume: @escaping @Sendable (String) -> Void
    ) {
        stopListening()
        lock.withLock {
            onPauseDevice = onPause
            onResumeDevice = onResume
        }
        let pauseObs = center.addObserver(forName: Self.pauseNotification, object: nil, queue: nil) { [weak self] note in
            self?.handlePauseRequest(note)
        }
        let resumeObs = center.addObserver(forName: Self.resumeNotification, object: nil, queue: nil) { [weak self] note in
            self?.handleResumeRequest(note)
        }
        lock.withLock {
            observers = [pauseObs, resumeObs]
        }
    }

    public func stopListening() {
        let (obs, timers) = lock.withLock { () -> ([NSObjectProtocol], [DispatchSourceTimer]) in
            let o = observers
            observers.removeAll()
            let t = pausedTokens.values.map(\.timer)
            pausedTokens.removeAll()
            onPauseDevice = nil
            onResumeDevice = nil
            return (o, t)
        }
        for o in obs { center.removeObserver(o) }
        for t in timers { t.cancel() }
    }

    private func handlePauseRequest(_ note: Notification) {
        guard let userInfo = note.userInfo,
              let token = userInfo["token"] as? String,
              let vidNum = userInfo["vid"] as? NSNumber,
              let pidNum = userInfo["pid"] as? NSNumber else { return }
        let ttlSec = (userInfo["ttlSec"] as? NSNumber)?.doubleValue ?? 30
        let vid = vidNum.uint16Value
        let pid = pidNum.uint16Value
        let key = String(format: "%04x:%04x", vid, pid)

        let pauseCb = lock.withLock { () -> (@Sendable (UInt16, UInt16, String, TimeInterval) -> Void)? in
            if let existing = pausedTokens.removeValue(forKey: token) {
                existing.timer.cancel()
            }
            let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
            timer.schedule(deadline: .now() + ttlSec + 5.0)
            timer.setEventHandler { [weak self] in
                self?.resumeToken(token)
            }
            pausedTokens[token] = (deviceId: key, timer: timer)
            timer.resume()
            return onPauseDevice
        }

        pauseCb?(vid, pid, token, ttlSec)
        center.postNotificationName(
            Self.pauseAckNotification,
            object: nil,
            userInfo: [
                "token": token,
                "paused": true,
                "appPid": NSNumber(value: ProcessInfo.processInfo.processIdentifier)
            ],
            deliverImmediately: true
        )
    }

    private func handleResumeRequest(_ note: Notification) {
        guard let token = note.userInfo?["token"] as? String else { return }
        resumeToken(token)
    }

    private func resumeToken(_ token: String) {
        let (timer, resumeCb) = lock.withLock { () -> (DispatchSourceTimer?, (@Sendable (String) -> Void)?) in
            guard let entry = pausedTokens.removeValue(forKey: token) else { return (nil, nil) }
            return (entry.timer, onResumeDevice)
        }
        timer?.cancel()
        if timer != nil {
            resumeCb?(token)
        }
    }

    // MARK: - CLI Side (Requester)

    public func requestPause(
        vendorID: UInt16,
        productID: UInt16,
        ttlSec: TimeInterval = 30,
        timeout: TimeInterval = 1.5
    ) -> String? {
        let token = UUID().uuidString
        let sem = DispatchSemaphore(value: 0)
        final class AckBox: @unchecked Sendable {
            var acked = false
        }
        let box = AckBox()

        let observer = center.addObserver(forName: Self.pauseAckNotification, object: nil, queue: nil) { note in
            guard let info = note.userInfo,
                  let replyToken = info["token"] as? String,
                  replyToken == token,
                  (info["paused"] as? Bool) == true else { return }
            box.acked = true
            sem.signal()
        }
        defer { center.removeObserver(observer) }

        center.postNotificationName(
            Self.pauseNotification,
            object: nil,
            userInfo: [
                "vid": NSNumber(value: vendorID),
                "pid": NSNumber(value: productID),
                "token": token,
                "ttlSec": NSNumber(value: ttlSec)
            ],
            deliverImmediately: true
        )

        let waitEnd = Date().addingTimeInterval(timeout)
        while Date() < waitEnd {
            if sem.wait(timeout: .now()) == .success {
                return box.acked ? token : nil
            }
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02))
        }
        return box.acked ? token : nil
    }

    public func sendResume(token: String) {
        center.postNotificationName(
            Self.resumeNotification,
            object: nil,
            userInfo: ["token": token],
            deliverImmediately: true
        )
    }
}
