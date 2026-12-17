//  ConnectionsView.swift
//  SubEthaEdit-iOS

import SwiftUI

struct ConnectionsView: View {
    @Environment(AppModel.self) private var model
    @State private var isShowingConnect = false
    @State private var isShowingSettings = false

    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.path) {
            List {
                if !model.documents.isEmpty {
                    Section("Joined Documents") {
                        ForEach(model.documents, id: \.self) { document in
                            NavigationLink(value: DocumentRoute(document: document)) {
                                JoinedDocumentRow(document: document, revision: model.revision)
                            }
                            .swipeActions {
                                Button("Leave", role: .destructive) { model.close(document) }
                            }
                        }
                    }
                }
                ForEach(model.connections, id: \.self) { connection in
                    ConnectionSection(connection: connection, revision: model.revision)
                }
            }
            .overlay {
                if model.connections.isEmpty && model.documents.isEmpty {
                    ContentUnavailableView {
                        Label("No Connections", systemImage: "network")
                    } description: {
                        Text("Open a see:// link, enter a host address, or wait for people sharing documents on this network.")
                    } actions: {
                        Button("Connect to Host…") { isShowingConnect = true }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
            .navigationTitle("SubEthaEdit")
            .navigationDestination(for: DocumentRoute.self) { route in
                DocumentView(document: route.document)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Settings", systemImage: "person.crop.circle") { isShowingSettings = true }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Connect to Host", systemImage: "plus") { isShowingConnect = true }
                }
            }
            .sheet(isPresented: $isShowingConnect) {
                ConnectSheet()
            }
            .sheet(isPresented: $isShowingSettings) {
                SettingsView()
            }
        }
    }
}

private struct JoinedDocumentRow: View {
    let document: SEEiOSDocument
    let revision: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(document.displayName)
            Text(statusText)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var statusText: String {
        switch document.state {
        case .joining: String(localized: "Waiting for the host")
        case .receivingContent: String(localized: "Receiving")
        case .editing: document.isEditable ? String(localized: "Editing") : String(localized: "Read only")
        case .ended: document.endReason ?? String(localized: "Closed")
        @unknown default: ""
        }
    }
}

private struct ConnectionSection: View {
    @Environment(AppModel.self) private var model
    let connection: SEEConnection
    let revision: Int

    var body: some View {
        Section {
            let sessions = (connection.announcedSessions as? [TCMMMSession]) ?? []
            if sessions.isEmpty {
                Text(emptyText)
                    .foregroundStyle(.secondary)
            }
            ForEach(sessions, id: \.self) { session in
                Button {
                    model.join(session, on: connection)
                } label: {
                    AnnouncedSessionRow(session: session)
                }
                .disabled(!isConnected)
            }
        } header: {
            HStack(spacing: 8) {
                if let user = connection.user, isConnected {
                    UserAvatar(user: user, size: 20)
                }
                Text(title)
                Spacer()
                Menu {
                    if connection.connectionStatus == ConnectionStatusNoConnection, connection.url != nil {
                        Button("Reconnect", systemImage: "arrow.clockwise") { model.reconnect(connection) }
                    }
                    Button(connection.connectionStatus == ConnectionStatusNoConnection ? "Remove" : "Disconnect",
                           systemImage: "xmark", role: .destructive) { model.remove(connection) }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .textCase(nil)
            }
        } footer: {
            Text(statusText)
        }
    }

    private var isConnected: Bool {
        connection.connectionStatus == ConnectionStatusConnected
    }

    private var title: String {
        if let user = connection.user, isConnected {
            return user.see_displayName
        }
        if let host = connection.url?.host() {
            return host
        }
        return String(localized: "Nearby")
    }

    private var emptyText: String {
        isConnected ? String(localized: "No shared documents") : String(localized: "Not connected")
    }

    private var statusText: String {
        let source = connection.isBonjour ? String(localized: "On this network") : (connection.url?.absoluteString ?? "")
        let status: String
        switch connection.hostStatus ?? "" {
        case "HostEntryStatusResolving": status = String(localized: "Looking up host…")
        case "HostEntryStatusResolveFailed": status = String(localized: "Host not found")
        case "HostEntryStatusContacting": status = String(localized: "Connecting…")
        case "HostEntryStatusContactFailed": status = String(localized: "Could not connect")
        case "HostEntryStatusSessionOpen", "HostEntryStatusSessionInvisible": status = String(localized: "Connected")
        case "HostEntryStatusCancelling": status = String(localized: "Disconnecting…")
        case "HostEntryStatusCancelled": status = String(localized: "Disconnected")
        default: status = String(localized: "Not connected")
        }
        return source.isEmpty ? status : "\(source) · \(status)"
    }
}

private struct AnnouncedSessionRow: View {
    let session: TCMMMSession

    var body: some View {
        HStack {
            Label {
                Text(session.filename() ?? String(localized: "Untitled"))
                    .foregroundStyle(.primary)
            } icon: {
                Image(systemName: "doc.text")
            }
            Spacer()
            accessBadge
        }
    }

    @ViewBuilder
    private var accessBadge: some View {
        switch session.accessState().rawValue {
        case TCMMMSessionAccessReadWriteState.rawValue:
            Image(systemName: "pencil").foregroundStyle(.secondary).accessibilityLabel("Anyone can edit")
        case TCMMMSessionAccessReadOnlyState.rawValue:
            Image(systemName: "eye").foregroundStyle(.secondary).accessibilityLabel("Read only")
        default:
            Image(systemName: "lock").foregroundStyle(.secondary).accessibilityLabel("Host must approve")
        }
    }
}

private struct ConnectSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("see://host:6942", text: $address)
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit(connect)
                    PasteButton(payloadType: String.self) { strings in
                        if let string = strings.first {
                            address = string.trimmingCharacters(in: .whitespacesAndNewlines)
                        }
                    }
                } footer: {
                    Text("Enter a host name or IP address, optionally with a port, or paste a see:// document link.")
                }
            }
            .navigationTitle("Connect to Host")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Connect", action: connect)
                        .disabled(address.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func connect() {
        if model.open(address: address) {
            dismiss()
        }
    }
}
