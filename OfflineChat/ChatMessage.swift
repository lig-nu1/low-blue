import Foundation

enum AttachmentKind: String, Codable, Equatable {
    case photo
    case video
    case audio
    case file

    var title: String {
        switch self {
        case .photo: return "Фото"
        case .video: return "Видео"
        case .audio: return "Аудио"
        case .file: return "Файл"
        }
    }

    var systemImage: String {
        switch self {
        case .photo: return "photo"
        case .video: return "video"
        case .audio: return "waveform"
        case .file: return "doc"
        }
    }
}

enum MessageDirection: Equatable {
    case outgoing
    case incoming
    case system
}

enum DeliveryStatus: Equatable {
    case local
    case sending
    case sent
    case receiving
    case received
    case failed(String)

    var title: String {
        switch self {
        case .local: return "локально"
        case .sending: return "отправка"
        case .sent: return "доставлено"
        case .receiving: return "получение"
        case .received: return "получено"
        case .failed(let text): return text
        }
    }
}

struct AttachmentInfo: Equatable {
    var fileName: String
    var kind: AttachmentKind
    var byteCount: Int64
    var localURL: URL?

    var sizeTitle: String {
        ByteCountFormatter.string(fromByteCount: byteCount, countStyle: .file)
    }
}

struct ChatMessage: Identifiable, Equatable {
    var id: UUID
    var senderID: String
    var senderName: String
    var sentAt: Date
    var text: String
    var attachment: AttachmentInfo?
    var direction: MessageDirection
    var status: DeliveryStatus
}

struct WireAttachment: Codable {
    var fileName: String
    var kind: AttachmentKind
    var byteCount: Int64
}

struct WireMessage: Codable {
    var id: UUID
    var senderID: String
    var senderName: String
    var sentAt: Date
    var text: String
    var attachment: WireAttachment?
}

struct WireEnvelope: Codable {
    var type: String
    var message: WireMessage
}

extension ChatMessage {
    var wireMessage: WireMessage {
        WireMessage(
            id: id,
            senderID: senderID,
            senderName: senderName,
            sentAt: sentAt,
            text: text,
            attachment: attachment.map {
                WireAttachment(fileName: $0.fileName, kind: $0.kind, byteCount: $0.byteCount)
            }
        )
    }

    static func incoming(from wire: WireMessage) -> ChatMessage {
        ChatMessage(
            id: wire.id,
            senderID: wire.senderID,
            senderName: wire.senderName,
            sentAt: wire.sentAt,
            text: wire.text,
            attachment: wire.attachment.map {
                AttachmentInfo(fileName: $0.fileName, kind: $0.kind, byteCount: $0.byteCount, localURL: nil)
            },
            direction: .incoming,
            status: wire.attachment == nil ? .received : .receiving
        )
    }
}

