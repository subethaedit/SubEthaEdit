//  DocumentView.swift
//  SubEthaEdit-iOS

import Observation
import SwiftUI
import UniformTypeIdentifiers

/// The document's text as a .txt file named after it, for the share sheet.
/// The text is read when the share sheet asks for it, so it is current.
struct DocumentTextFile: Transferable {
    let document: SEEiOSDocument

    var filename: String {
        var name = document.session.filename() ?? document.displayName
        name = name.replacingOccurrences(of: "/", with: "-")
        if name.isEmpty { name = String(localized: "Untitled") }
        return (name as NSString).pathExtension.isEmpty ? name + ".txt" : name
    }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .plainText) { file in
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("Shared", isDirectory: true)
                .appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appendingPathComponent(file.filename)
            try file.document.textStorage.string.write(to: url, atomically: true, encoding: .utf8)
            return SentTransferredFile(url)
        }
        ProxyRepresentation { file in file.document.textStorage.string }
    }
}

/// Tracks a SEEiOSDocument's notifications for SwiftUI.
@Observable
final class DocumentObserver {
    let document: SEEiOSDocument
    private(set) var state: SEEiOSDocumentState
    private(set) var isEditable: Bool
    private(set) var endReason: String?
    private(set) var percentReceived: Double = 0
    private(set) var participants: [TCMMMUser] = []
    private(set) var readOnlyParticipants: [TCMMMUser] = []
    private(set) var remoteSelections: [RemoteSelection] = []
    private(set) var title: String

    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var progressTimer: Timer?

    init(document: SEEiOSDocument) {
        self.document = document
        state = document.state
        isEditable = document.isEditable
        title = document.displayName
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .SEEiOSDocumentStateDidChange, object: document, queue: .main) { [weak self] _ in
            self?.update()
        })
        observers.append(center.addObserver(forName: .SEEiOSDocumentParticipantsDidChange, object: document, queue: .main) { [weak self] _ in
            self?.updateParticipants()
        })
        update()
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
        progressTimer?.invalidate()
    }

    private func update() {
        state = document.state
        isEditable = document.isEditable
        endReason = document.endReason
        title = document.displayName
        percentReceived = document.percentReceived
        if state == .receivingContent {
            if progressTimer == nil {
                progressTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
                    guard let self else { return }
                    self.percentReceived = self.document.percentReceived
                }
            }
        } else {
            progressTimer?.invalidate()
            progressTimer = nil
        }
        updateParticipants()
    }

    private func updateParticipants() {
        participants = document.otherParticipants()
        readOnlyParticipants = document.readOnlyParticipants()
        remoteSelections = participants.compactMap { user in
            let range = document.selectedRange(of: user)
            guard range.location != NSNotFound, let userID = user.userID else { return nil }
            return RemoteSelection(userID: userID, name: user.see_displayName, color: user.see_color, range: range)
        }
    }
}

struct DocumentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var observer: DocumentObserver
    @AppStorage("ShowsChanges") private var showsChanges = false

    init(document: SEEiOSDocument) {
        _observer = State(initialValue: DocumentObserver(document: document))
    }

    var body: some View {
        CollaborativeEditor(document: observer.document,
                            remoteSelections: observer.remoteSelections,
                            isEditable: observer.isEditable,
                            showsChanges: showsChanges)
            .ignoresSafeArea(.container, edges: .bottom)
            .opacity(observer.state == .editing || observer.state == .ended ? 1 : 0)
            .overlay { statusOverlay }
            .safeAreaInset(edge: .top, spacing: 0) {
                if observer.state == .ended {
                    endedBanner
                } else if observer.state == .editing && !observer.isEditable {
                    banner(Text("Read only"), systemImage: "eye")
                }
            }
            .navigationTitle(observer.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if observer.state == .editing || observer.state == .ended {
                    ToolbarItem(placement: .primaryAction) {
                        let file = DocumentTextFile(document: observer.document)
                        ShareLink(item: file, preview: SharePreview(file.filename)) {
                            Label("Share", systemImage: "square.and.arrow.up")
                        }
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    participantsMenu
                }
            }
    }

    @ViewBuilder
    private var statusOverlay: some View {
        switch observer.state {
        case .joining:
            VStack(spacing: 16) {
                ProgressView()
                Text("Waiting for the host to let you in…")
                    .foregroundStyle(.secondary)
                Button("Cancel", role: .cancel) {
                    model.close(observer.document)
                }
            }
            .padding()
        case .receivingContent:
            VStack(spacing: 16) {
                ProgressView(value: min(max(observer.percentReceived / 100, 0), 1))
                    .frame(maxWidth: 240)
                Text("Receiving document…")
                    .foregroundStyle(.secondary)
            }
            .padding()
        default:
            EmptyView()
        }
    }

    private var endedBanner: some View {
        HStack {
            Label(observer.endReason ?? String(localized: "You left this document."), systemImage: "bolt.horizontal.circle")
                .font(.footnote)
            Spacer()
            Button("Close") {
                model.close(observer.document)
            }
            .font(.footnote.weight(.semibold))
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func banner(_ text: Text, systemImage: String) -> some View {
        HStack {
            Label { text } icon: { Image(systemName: systemImage) }
                .font(.footnote)
            Spacer()
        }
        .padding(.horizontal)
        .padding(.vertical, 6)
        .background(.bar)
    }

    private var participantsMenu: some View {
        Menu {
            Section("Editing") {
                Label(model.myName + String(localized: " (you)"), systemImage: "person.fill")
                ForEach(observer.participants, id: \.self) { user in
                    Label(user.see_displayName, systemImage: "circle.fill")
                        .tint(Color(user.see_color))
                }
            }
            if !observer.readOnlyParticipants.isEmpty {
                Section("Watching") {
                    ForEach(observer.readOnlyParticipants, id: \.self) { user in
                        Label(user.see_displayName, systemImage: "eye")
                    }
                }
            }
            Toggle("Highlight Changes", systemImage: "highlighter", isOn: $showsChanges)
            Divider()
            Button("Leave Document", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                model.close(observer.document)
            }
        } label: {
            HStack(spacing: -6) {
                ForEach(observer.participants.prefix(3), id: \.self) { user in
                    UserAvatar(user: user, size: 26)
                }
                if observer.participants.isEmpty {
                    Image(systemName: "person.2")
                }
            }
        }
        .accessibilityLabel("Participants")
    }
}
