import Foundation
import MultipeerConnectivity
import UIKit

final class NearbyChatService: NSObject, ObservableObject {
    private static let serviceType = "lb-chat"
    private static let deviceIDKey = "OfflineChat.deviceID"
    private static let displayNameKey = "OfflineChat.displayName"

    @Published private(set) var messages: [ChatMessage] = []
    @Published private(set) var peers: [NearbyPeer] = []
    @Published private(set) var isRunning = false
    @Published private(set) var connectionSummary = "Поиск устройств рядом"
    @Published var displayName: String

    private let attachmentStore = AttachmentStore()
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private let deviceID: String

    private var localPeer: MCPeerID
    private var session: MCSession
    private var advertiser: MCNearbyServiceAdvertiser
    private var browser: MCNearbyServiceBrowser
    private var discoveredPeers: [MCPeerID: String] = [:]
    private var transferErrors: [UUID: String] = [:]

    override init() {
        let defaults = UserDefaults.standard
        let storedDeviceID = defaults.string(forKey: Self.deviceIDKey) ?? UUID().uuidString
        defaults.set(storedDeviceID, forKey: Self.deviceIDKey)

        deviceID = storedDeviceID
        displayName = defaults.string(forKey: Self.displayNameKey) ?? UIDevice.current.name
        localPeer = MCPeerID(displayName: displayName)
        session = MCSession(peer: localPeer, securityIdentity: nil, encryptionPreference: .required)
        advertiser = MCNearbyServiceAdvertiser(
            peer: localPeer,
            discoveryInfo: ["id": storedDeviceID],
            serviceType: Self.serviceType
        )
        browser = MCNearbyServiceBrowser(peer: localPeer, serviceType: Self.serviceType)

        super.init()

        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601
        session.delegate = self
        advertiser.delegate = self
        browser.delegate = self
        start()
    }

    deinit {
        stop()
    }

    var connectedCount: Int {
        session.connectedPeers.count
    }

    func start() {
        guard !isRunning else {
            return
        }

        advertiser.startAdvertisingPeer()
        browser.startBrowsingForPeers()
        isRunning = true
        refreshPeers()
    }

    func stop() {
        guard isRunning else {
            return
        }

        advertiser.stopAdvertisingPeer()
        browser.stopBrowsingForPeers()
        session.disconnect()
        isRunning = false
        discoveredPeers.removeAll()
        refreshPeers()
    }

    func toggleRunning() {
        isRunning ? stop() : start()
    }

    func updateDisplayName(_ name: String) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let safeName = String(cleanName.prefix(40))
        guard !safeName.isEmpty, safeName != displayName else {
            return
        }

        UserDefaults.standard.set(safeName, forKey: Self.displayNameKey)
        displayName = safeName
        rebuildNetworkStack()
    }

    func sendText(_ rawText: String) {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            return
        }

        let message = ChatMessage(
            id: UUID(),
            senderID: deviceID,
            senderName: displayName,
            sentAt: Date(),
            text: text,
            attachment: nil,
            direction: .outgoing,
            status: session.connectedPeers.isEmpty ? .failed("нет связи") : .sending
        )

        append(message)
        sendWireMessage(message)
    }

    func sendAttachment(at sourceURL: URL, kind: AttachmentKind, text: String = "") {
        do {
            let localURL = try attachmentStore.copyLocalAttachment(from: sourceURL)
            let attachment = AttachmentInfo(
                fileName: localURL.lastPathComponent,
                kind: kind,
                byteCount: attachmentStore.byteCount(for: localURL),
                localURL: localURL
            )
            let message = ChatMessage(
                id: UUID(),
                senderID: deviceID,
                senderName: displayName,
                sentAt: Date(),
                text: text,
                attachment: attachment,
                direction: .outgoing,
                status: session.connectedPeers.isEmpty ? .failed("нет связи") : .sending
            )

            append(message)
            sendWireMessage(message)
            sendResource(for: message, fileURL: localURL)
        } catch {
            appendSystemMessage("Не удалось подготовить файл: \(error.localizedDescription)")
        }
    }

    func addLocalNotice(_ text: String) {
        appendSystemMessage(text)
    }

    private func rebuildNetworkStack() {
        let wasRunning = isRunning
        if wasRunning {
            stop()
        }

        localPeer = MCPeerID(displayName: displayName)
        session = MCSession(peer: localPeer, securityIdentity: nil, encryptionPreference: .required)
        advertiser = MCNearbyServiceAdvertiser(
            peer: localPeer,
            discoveryInfo: ["id": deviceID],
            serviceType: Self.serviceType
        )
        browser = MCNearbyServiceBrowser(peer: localPeer, serviceType: Self.serviceType)
        session.delegate = self
        advertiser.delegate = self
        browser.delegate = self

        if wasRunning {
            start()
        }
    }

    private func sendWireMessage(_ message: ChatMessage) {
        guard !session.connectedPeers.isEmpty else {
            return
        }

        do {
            let envelope = WireEnvelope(type: "message", message: message.wireMessage)
            let data = try encoder.encode(envelope)
            try session.send(data, toPeers: session.connectedPeers, with: .reliable)

            if message.attachment == nil {
                updateStatus(for: message.id, status: .sent)
            }
        } catch {
            updateStatus(for: message.id, status: .failed("ошибка отправки"))
        }
    }

    private func sendResource(for message: ChatMessage, fileURL: URL) {
        guard let attachment = message.attachment, !session.connectedPeers.isEmpty else {
            return
        }

        let resourceName = resourceName(messageID: message.id, fileName: attachment.fileName)
        let group = DispatchGroup()
        var failedError: Error?

        for peer in session.connectedPeers {
            group.enter()
            session.sendResource(at: fileURL, withName: resourceName, toPeer: peer) { error in
                if let error {
                    failedError = error
                }
                group.leave()
            }
        }

        group.notify(queue: .main) { [weak self] in
            if failedError == nil {
                self?.updateStatus(for: message.id, status: .sent)
            } else {
                self?.updateStatus(for: message.id, status: .failed("файл не отправлен"))
            }
        }
    }

    private func append(_ message: ChatMessage) {
        DispatchQueue.main.async { [weak self] in
            guard let self else {
                return
            }

            if !messages.contains(where: { $0.id == message.id }) {
                messages.append(message)
            }
        }
    }

    private func appendSystemMessage(_ text: String) {
        let message = ChatMessage(
            id: UUID(),
            senderID: "system",
            senderName: "OfflineChat",
            sentAt: Date(),
            text: text,
            attachment: nil,
            direction: .system,
            status: .local
        )
        append(message)
    }

    private func updateStatus(for id: UUID, status: DeliveryStatus) {
        DispatchQueue.main.async { [weak self] in
            guard let self, let index = messages.firstIndex(where: { $0.id == id }) else {
                return
            }

            messages[index].status = status
        }
    }

    private func updateAttachmentURL(for id: UUID, localURL: URL, status: DeliveryStatus) {
        DispatchQueue.main.async { [weak self] in
            guard let self, let index = messages.firstIndex(where: { $0.id == id }) else {
                return
            }

            messages[index].attachment?.localURL = localURL
            messages[index].status = status
        }
    }

    private func refreshPeers() {
        DispatchQueue.main.async { [weak self] in
            guard let self else {
                return
            }

            let connected = Set(session.connectedPeers)
            var rows: [NearbyPeer] = session.connectedPeers.map {
                NearbyPeer(id: "\($0.displayName)-\($0.hash)", name: $0.displayName, state: .connected)
            }

            for peer in discoveredPeers.keys where !connected.contains(peer) {
                rows.append(NearbyPeer(id: "\(peer.displayName)-\(peer.hash)", name: peer.displayName, state: .available))
            }

            peers = rows.sorted { left, right in
                if left.state.sortOrder == right.state.sortOrder {
                    return left.name.localizedCaseInsensitiveCompare(right.name) == .orderedAscending
                }
                return left.state.sortOrder < right.state.sortOrder
            }

            let count = session.connectedPeers.count
            if count == 0 {
                connectionSummary = isRunning ? "Ищем людей рядом" : "Поиск выключен"
            } else {
                connectionSummary = "Подключено: \(count)"
            }
        }
    }

    private func shouldInvite(peerID: MCPeerID, discoveryInfo: [String: String]?) -> Bool {
        guard !session.connectedPeers.contains(peerID) else {
            return false
        }

        if let remoteID = discoveryInfo?["id"], remoteID != deviceID {
            return deviceID < remoteID
        }

        return localPeer.displayName < peerID.displayName
    }

    private func resourceName(messageID: UUID, fileName: String) -> String {
        "\(messageID.uuidString)__\(fileName)"
    }

    private func parseResourceName(_ name: String) -> (UUID, String)? {
        let parts = name.split(separator: "__", maxSplits: 1).map(String.init)
        guard parts.count == 2, let id = UUID(uuidString: parts[0]) else {
            return nil
        }
        return (id, parts[1])
    }
}

extension NearbyChatService: MCNearbyServiceAdvertiserDelegate {
    func advertiser(
        _ advertiser: MCNearbyServiceAdvertiser,
        didReceiveInvitationFromPeer peerID: MCPeerID,
        withContext context: Data?,
        invitationHandler: @escaping (Bool, MCSession?) -> Void
    ) {
        invitationHandler(true, session)
    }

    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer error: Error) {
        appendSystemMessage("Не удалось включить поиск: \(error.localizedDescription)")
    }
}

extension NearbyChatService: MCNearbyServiceBrowserDelegate {
    func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        discoveredPeers[peerID] = info?["id"] ?? peerID.displayName
        refreshPeers()

        if shouldInvite(peerID: peerID, discoveryInfo: info) {
            browser.invitePeer(peerID, to: session, withContext: nil, timeout: 15)
        }
    }

    func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        discoveredPeers.removeValue(forKey: peerID)
        refreshPeers()
    }

    func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: Error) {
        appendSystemMessage("Не удалось искать устройства: \(error.localizedDescription)")
    }
}

extension NearbyChatService: MCSessionDelegate {
    func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.refreshPeers()
        }
    }

    func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        do {
            let envelope = try decoder.decode(WireEnvelope.self, from: data)
            guard envelope.type == "message", envelope.message.senderID != deviceID else {
                return
            }
            append(ChatMessage.incoming(from: envelope.message))
        } catch {
            appendSystemMessage("Получены данные неизвестного формата от \(peerID.displayName)")
        }
    }

    func session(
        _ session: MCSession,
        didStartReceivingResourceWithName resourceName: String,
        fromPeer peerID: MCPeerID,
        with progress: Progress
    ) {
        guard let (id, _) = parseResourceName(resourceName) else {
            return
        }
        updateStatus(for: id, status: .receiving)
    }

    func session(
        _ session: MCSession,
        didFinishReceivingResourceWithName resourceName: String,
        fromPeer peerID: MCPeerID,
        at localURL: URL?,
        withError error: Error?
    ) {
        guard let (id, fileName) = parseResourceName(resourceName) else {
            return
        }

        if let error {
            updateStatus(for: id, status: .failed(error.localizedDescription))
            return
        }

        guard let localURL else {
            updateStatus(for: id, status: .failed("файл не найден"))
            return
        }

        do {
            let savedURL = try attachmentStore.saveIncomingTemporaryFile(localURL, fileName: fileName)
            updateAttachmentURL(for: id, localURL: savedURL, status: .received)
        } catch {
            updateStatus(for: id, status: .failed("не удалось сохранить"))
        }
    }

    func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {
    }
}

struct NearbyPeer: Identifiable, Equatable {
    enum State: Equatable {
        case connected
        case available

        var title: String {
            switch self {
            case .connected: return "подключен"
            case .available: return "рядом"
            }
        }

        var sortOrder: Int {
            switch self {
            case .connected: return 0
            case .available: return 1
            }
        }
    }

    var id: String
    var name: String
    var state: State
}
