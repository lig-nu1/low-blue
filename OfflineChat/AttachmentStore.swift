import Foundation
import UniformTypeIdentifiers

final class AttachmentStore {
    private let fileManager = FileManager.default
    let attachmentsDirectory: URL

    init() {
        let documents = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first!
        attachmentsDirectory = documents
            .appendingPathComponent("OfflineChat", isDirectory: true)
            .appendingPathComponent("Attachments", isDirectory: true)
        try? fileManager.createDirectory(at: attachmentsDirectory, withIntermediateDirectories: true)
    }

    func copyLocalAttachment(from sourceURL: URL, preferredName: String? = nil) throws -> URL {
        let didStartAccess = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if didStartAccess {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }

        let fileName = sanitizeFileName(preferredName ?? sourceURL.lastPathComponent)
        let targetURL = uniqueURL(for: fileName)
        try fileManager.copyItem(at: sourceURL, to: targetURL)
        return targetURL
    }

    func saveIncomingTemporaryFile(_ sourceURL: URL, fileName: String) throws -> URL {
        let targetURL = uniqueURL(for: sanitizeFileName(fileName))
        try fileManager.copyItem(at: sourceURL, to: targetURL)
        return targetURL
    }

    func temporaryFileURL(fileName: String) -> URL {
        fileManager.temporaryDirectory.appendingPathComponent(sanitizeFileName(fileName))
    }

    func byteCount(for url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        return Int64(values?.fileSize ?? 0)
    }

    private func uniqueURL(for fileName: String) -> URL {
        let cleanName = fileName.isEmpty ? "file" : fileName
        let base = (cleanName as NSString).deletingPathExtension
        let ext = (cleanName as NSString).pathExtension
        var candidate = attachmentsDirectory.appendingPathComponent(cleanName)
        var counter = 1

        while fileManager.fileExists(atPath: candidate.path) {
            let numbered = ext.isEmpty ? "\(base)-\(counter)" : "\(base)-\(counter).\(ext)"
            candidate = attachmentsDirectory.appendingPathComponent(numbered)
            counter += 1
        }

        return candidate
    }

    private func sanitizeFileName(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = trimmed.isEmpty ? "file" : trimmed
        let invalid = CharacterSet(charactersIn: "/\\?%*|\"<>:")
        return fallback
            .components(separatedBy: invalid)
            .joined(separator: "-")
    }
}

extension AttachmentKind {
    static func from(contentType: UTType?) -> AttachmentKind {
        guard let contentType else {
            return .file
        }

        if contentType.conforms(to: .image) {
            return .photo
        }

        if contentType.conforms(to: .movie) || contentType.conforms(to: .video) {
            return .video
        }

        if contentType.conforms(to: .audio) {
            return .audio
        }

        return .file
    }
}

