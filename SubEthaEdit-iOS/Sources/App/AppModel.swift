//  AppModel.swift
//  SubEthaEdit-iOS

import Observation
import SwiftUI

/// A joined document as a navigation destination.
struct DocumentRoute: Hashable {
    let document: SEEiOSDocument

    static func == (lhs: DocumentRoute, rhs: DocumentRoute) -> Bool {
        lhs.document === rhs.document
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(document))
    }
}

/// Mirrors SEECollaboration for SwiftUI. The Objective-C objects change in
/// place, so every change notification re-reads them.
@Observable
final class AppModel {
    private(set) var connections: [SEEConnection] = []
    /// Bumped on every refresh. The connection and document objects change in
    /// place, so views read this to update even when the arrays are unchanged.
    private(set) var revision = 0
    private(set) var documents: [SEEiOSDocument] = []
    var path: [DocumentRoute] = []
    var alertMessage: String?

    @ObservationIgnored private let collaboration = SEECollaboration.sharedInstance
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init() {
        collaboration.start()
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .SEECollaborationDidChange, object: nil, queue: .main) { [weak self] _ in
            self?.refresh()
        })
        observers.append(center.addObserver(forName: .SEEiOSDocumentDidOpen, object: nil, queue: .main) { [weak self] notification in
            guard let self, let document = notification.object as? SEEiOSDocument else { return }
            self.refresh()
            self.show(document)
        })
        refresh()
        #if DEBUG
        // e.g. launch with: -SEEDebugOpenURL see://host:6942/name?sessionID=…
        if let string = UserDefaults.standard.string(forKey: "SEEDebugOpenURL"), let url = URL(string: string) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.open(url) }
        }
        #endif
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    func refresh() {
        revision += 1
        connections = collaboration.connections
        documents = collaboration.documents
    }

    var myName: String {
        get { collaboration.myName }
        set { collaboration.myName = newValue }
    }

    var myHue: Double {
        get { collaboration.myHue.doubleValue }
        set { collaboration.myHue = NSNumber(value: newValue) }
    }

    @discardableResult
    func open(_ url: URL) -> Bool {
        let didOpen = collaboration.open(url)
        if !didOpen {
            alertMessage = String(localized: "“\(url.absoluteString)” is not a SubEthaEdit address.")
        }
        return didOpen
    }

    @discardableResult
    func open(address: String) -> Bool {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let candidate = trimmed.lowercased().hasPrefix("see://") ? trimmed : "see://" + trimmed
        guard let url = URL(string: candidate), url.host() != nil else {
            alertMessage = String(localized: "“\(trimmed)” is not a valid address.")
            return false
        }
        return open(url)
    }

    func join(_ session: TCMMMSession, on connection: SEEConnection) {
        if let document = collaboration.join(session, on: connection) {
            show(document)
        }
    }

    func show(_ document: SEEiOSDocument) {
        let route = DocumentRoute(document: document)
        if path.last != route {
            path = [route]
        }
    }

    func close(_ document: SEEiOSDocument) {
        path.removeAll { $0.document === document }
        collaboration.closeDocument(document)
    }

    func remove(_ connection: SEEConnection) {
        collaboration.removeConnection(connection)
    }

    func reconnect(_ connection: SEEConnection) {
        collaboration.reconnect(connection)
    }
}
