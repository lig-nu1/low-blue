import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var chatService = NearbyChatService()
    @StateObject private var audioRecorder = AudioRecorder()

    @State private var draftText = ""
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var isShowingFileImporter = false
    @State private var isShowingSettings = false
    @State private var previewItem: PreviewItem?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                statusBar
                peersStrip
                Divider()
                messagesView
                composer
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("OfflineChat")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        chatService.toggleRunning()
                    } label: {
                        Image(systemName: chatService.isRunning ? "antenna.radiowaves.left.and.right" : "antenna.radiowaves.left.and.right.slash")
                    }
                    .accessibilityLabel(chatService.isRunning ? "Выключить поиск" : "Включить поиск")
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isShowingSettings = true
                    } label: {
                        Image(systemName: "person.crop.circle")
                    }
                    .accessibilityLabel("Профиль")
                }
            }
            .sheet(isPresented: $isShowingSettings) {
                SettingsView(chatService: chatService)
            }
            .sheet(item: $previewItem) { item in
                QuickLookPreview(url: item.url)
            }
            .fileImporter(
                isPresented: $isShowingFileImporter,
                allowedContentTypes: [.item],
                allowsMultipleSelection: true
            ) { result in
                handleImportedFiles(result)
            }
            .onChange(of: selectedPhotoItems) { newItems in
                handlePickedPhotoItems(newItems)
            }
            .alert("Аудио", isPresented: Binding(
                get: { audioRecorder.errorText != nil },
                set: { if !$0 { audioRecorder.errorText = nil } }
            )) {
                Button("OK", role: .cancel) {
                    audioRecorder.errorText = nil
                }
            } message: {
                Text(audioRecorder.errorText ?? "")
            }
        }
    }

    private var statusBar: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(chatService.connectedCount > 0 ? Color.green : Color.orange)
                .frame(width: 10, height: 10)

            VStack(alignment: .leading, spacing: 2) {
                Text(chatService.connectionSummary)
                    .font(.subheadline.weight(.semibold))
                Text("Wi-Fi и Bluetooth должны быть включены")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(.systemBackground))
    }

    private var peersStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if chatService.peers.isEmpty {
                    Label("Ждем устройства рядом", systemImage: "dot.radiowaves.left.and.right")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                } else {
                    ForEach(chatService.peers) { peer in
                        HStack(spacing: 6) {
                            Image(systemName: peer.state == .connected ? "checkmark.circle.fill" : "circle.dotted")
                                .foregroundStyle(peer.state == .connected ? .green : .secondary)
                            Text(peer.name)
                                .lineLimit(1)
                            Text(peer.state.title)
                                .foregroundStyle(.secondary)
                        }
                        .font(.footnote)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Color(.secondarySystemGroupedBackground), in: Capsule())
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(Color(.systemBackground))
    }

    private var messagesView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(chatService.messages) { message in
                        MessageBubble(message: message) { url in
                            previewItem = PreviewItem(url: url)
                        }
                        .id(message.id)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 16)
            }
            .onChange(of: chatService.messages) { messages in
                guard let last = messages.last else {
                    return
                }
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
        }
    }

    private var composer: some View {
        VStack(spacing: 6) {
            if audioRecorder.isRecording {
                HStack(spacing: 8) {
                    Image(systemName: "waveform")
                        .foregroundStyle(.red)
                    Text("Запись \(formatDuration(audioRecorder.duration))")
                        .font(.footnote.weight(.semibold))
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)
            }

            HStack(spacing: 8) {
                PhotosPicker(selection: $selectedPhotoItems, maxSelectionCount: 6, matching: .any(of: [.images, .videos])) {
                    Image(systemName: "photo.on.rectangle")
                        .frame(width: 34, height: 34)
                }
                .accessibilityLabel("Отправить фото или видео")

                Button {
                    isShowingFileImporter = true
                } label: {
                    Image(systemName: "paperclip")
                        .frame(width: 34, height: 34)
                }
                .accessibilityLabel("Отправить файл")

                TextField("Сообщение", text: $draftText, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(1...5)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))

                Button {
                    toggleAudioRecording()
                } label: {
                    Image(systemName: audioRecorder.isRecording ? "stop.fill" : "mic.fill")
                        .foregroundStyle(audioRecorder.isRecording ? .red : .primary)
                        .frame(width: 34, height: 34)
                }
                .accessibilityLabel(audioRecorder.isRecording ? "Остановить запись" : "Записать аудио")

                Button {
                    sendDraftText()
                } label: {
                    Image(systemName: "paperplane.fill")
                        .frame(width: 34, height: 34)
                }
                .disabled(draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel("Отправить")
            }
            .buttonStyle(.borderless)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
        .background(.regularMaterial)
    }

    private func sendDraftText() {
        let text = draftText
        draftText = ""
        chatService.sendText(text)
    }

    private func toggleAudioRecording() {
        if audioRecorder.isRecording {
            guard let url = audioRecorder.stop() else {
                return
            }
            chatService.sendAttachment(at: url, kind: .audio)
        } else {
            audioRecorder.start()
        }
    }

    private func handleImportedFiles(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            for url in urls {
                let type = UTType(filenameExtension: url.pathExtension)
                chatService.sendAttachment(at: url, kind: AttachmentKind.from(contentType: type))
            }
        case .failure:
            break
        }
    }

    private func handlePickedPhotoItems(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else {
            return
        }

        Task {
            for item in items {
                await sendPickedPhotoItem(item)
            }

            await MainActor.run {
                selectedPhotoItems = []
            }
        }
    }

    private func sendPickedPhotoItem(_ item: PhotosPickerItem) async {
        let type = item.supportedContentTypes.first
        let ext = type?.preferredFilenameExtension ?? "dat"
        let kind = AttachmentKind.from(contentType: type)

        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                return
            }

            let fileName = "\(kind.rawValue)-\(Int(Date().timeIntervalSince1970)).\(ext)"
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
            try data.write(to: url, options: .atomic)

            await MainActor.run {
                chatService.sendAttachment(at: url, kind: kind)
            }
        } catch {
            await MainActor.run {
                chatService.addLocalNotice("Не удалось отправить медиа: \(error.localizedDescription)")
            }
        }
    }

    private func formatDuration(_ duration: TimeInterval) -> String {
        let seconds = Int(duration.rounded())
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}

private struct MessageBubble: View {
    let message: ChatMessage
    let openAttachment: (URL) -> Void

    var body: some View {
        HStack {
            if message.direction == .outgoing {
                Spacer(minLength: 44)
            }

            VStack(alignment: .leading, spacing: 7) {
                if message.direction != .outgoing {
                    Text(message.senderName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                if !message.text.isEmpty {
                    Text(message.text)
                        .font(.body)
                        .textSelection(.enabled)
                }

                if let attachment = message.attachment {
                    AttachmentTile(attachment: attachment, status: message.status, openAttachment: openAttachment)
                }

                HStack(spacing: 6) {
                    Text(message.sentAt, style: .time)
                    Text(message.status.title)
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(bubbleColor, in: RoundedRectangle(cornerRadius: 16))

            if message.direction != .outgoing {
                Spacer(minLength: 44)
            }
        }
    }

    private var bubbleColor: Color {
        switch message.direction {
        case .outgoing:
            return Color.green.opacity(0.22)
        case .incoming:
            return Color(.systemBackground)
        case .system:
            return Color.orange.opacity(0.16)
        }
    }
}

private struct AttachmentTile: View {
    let attachment: AttachmentInfo
    let status: DeliveryStatus
    let openAttachment: (URL) -> Void

    var body: some View {
        Button {
            if let url = attachment.localURL {
                openAttachment(url)
            }
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color(.tertiarySystemGroupedBackground))
                        .frame(width: 48, height: 48)

                    Image(systemName: attachment.kind.systemImage)
                        .font(.title3)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(attachment.kind.title)
                        .font(.subheadline.weight(.semibold))
                    Text(attachment.fileName)
                        .font(.caption)
                        .lineLimit(1)
                        .foregroundStyle(.secondary)
                    Text("\(attachment.sizeTitle) · \(status.title)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(attachment.localURL == nil)
    }
}

private struct SettingsView: View {
    @ObservedObject var chatService: NearbyChatService
    @Environment(\.dismiss) private var dismiss
    @State private var name: String = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Имя в сети") {
                    TextField("Имя", text: $name)
                        .textInputAutocapitalization(.words)
                }

                Section("Связь") {
                    HStack {
                        Label(chatService.connectionSummary, systemImage: "dot.radiowaves.left.and.right")
                        Spacer()
                        Text(chatService.isRunning ? "активна" : "выкл.")
                            .foregroundStyle(.secondary)
                    }

                    Button(chatService.isRunning ? "Выключить поиск" : "Включить поиск") {
                        chatService.toggleRunning()
                    }
                }
            }
            .navigationTitle("Профиль")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        chatService.updateDisplayName(name)
                        dismiss()
                    }
                }
            }
            .onAppear {
                name = chatService.displayName
            }
        }
    }
}
