import WatchConnectivity
import Foundation

// One replaceable background snapshot in each direction. The watch snapshot
// contains its entire unacknowledged queue, so a delayed message can be retried.
final class WorkoutLink: NSObject, WCSessionDelegate {
    var refresh: (() -> Void)?
    var receive: ((Data) -> Void)?
    var receivePulse: ((UUID, Int, Date) -> Void)?

    // Heart rate is transient. Never queue readings for delayed delivery.
    func sendPulse(sessionID: UUID, bpm: Int, date: Date) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated,
              WCSession.default.isReachable else { return }
        WCSession.default.sendMessage(["id": sessionID.uuidString, "pulse": bpm, "date": date], replyHandler: nil)
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let raw = message["id"] as? String, let id = UUID(uuidString: raw),
              let bpm = message["pulse"] as? Int, let date = message["date"] as? Date else { return }
        DispatchQueue.main.async { self.receivePulse?(id, bpm, date) }
    }

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func send<T: Encodable>(_ value: T) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        #if os(iOS)
        guard session.isPaired, session.isWatchAppInstalled else { return }
        #endif
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        do {
            let encoded = try encoder.encode(value)
            let data = try (encoded as NSData).compressed(using: .lzfse) as Data
            if data.count > 55_000 {
                // A long offline backlog or large library can exceed message limits.
                let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                try data.write(to: url, options: .atomic)
                session.transferFile(url, metadata: ["gym": true])
                return
            }
            if session.isReachable { session.sendMessageData(data, replyHandler: nil) }
            try session.updateApplicationContext(["gym": data])
        } catch {
            print("GYM sync: \(error)")
        }
    }

    func session(_ session: WCSession, didReceive file: WCSessionFile) {
        guard file.metadata?["gym"] as? Bool == true,
              let data = try? Data(contentsOf: file.fileURL) else { return }
        DispatchQueue.main.async { self.decode(data) }
    }

    func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        if fileTransfer.file.metadata?["gym"] as? Bool == true {
            try? FileManager.default.removeItem(at: fileTransfer.file.fileURL)
        }
    }

    private func decode(_ data: Data) {
        guard let decoded = try? (data as NSData).decompressed(using: .lzfse) else { return }
        receive?(decoded as Data)
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        guard state == .activated else { return }
        let data = session.receivedApplicationContext["gym"] as? Data
        DispatchQueue.main.async {
            if let data { self.decode(data) }
            self.refresh?()
        }
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        if session.isReachable { DispatchQueue.main.async { self.refresh?() } }
    }

    func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        if let data = context["gym"] as? Data {
            DispatchQueue.main.async { self.decode(data) }
        }
    }

    func session(_ session: WCSession, didReceiveMessageData messageData: Data) {
        DispatchQueue.main.async { self.decode(messageData) }
    }

    #if os(iOS)
    func sessionWatchStateDidChange(_ session: WCSession) { DispatchQueue.main.async { self.refresh?() } }
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    #endif
}
