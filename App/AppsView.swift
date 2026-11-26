import LCManagerKit
import SwiftUI

struct AppsView: View {
    let repository: AppRepository
    let switchMode: () -> Void
    @State private var snapshot: AppRepository.Snapshot?
    @State private var query = ""
    @State private var isRefreshing = false
    @State private var showsHost = false

    var body: some View {
        if #available(iOS 16, *) {
            NavigationStack {
                screen.navigationDestination(for: LCManagedApp.self) { app in
                    AppDetailView(app: app, isDemo: snapshot?.host.connection == .demo)
                }
            }
        } else {
            NavigationView { screen }
                .navigationViewStyle(.stack)
        }
    }

    private var screen: some View {
        List {
            if let snapshot {
                Section {
                    Text(message(for: snapshot.host.connection))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("connection-message")
                }
                if let error = snapshot.error {
                    Section("Apps") {
                        Text(error == .disconnected ? "No compatible host is connected." : "The host cannot supply a filtered app list.")
                    }
                } else {
                    appsSection(snapshot)
                }
            } else {
                ProgressView("Checking host…")
            }
        }
        .navigationTitle("Apps")
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "Name or bundle identifier")
        .refreshable { await refresh() }
        .task { await refresh() }
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button {
                    Task { await refresh() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .disabled(isRefreshing)
                .accessibilityIdentifier("refresh")
                Button {
                    showsHost = true
                } label: {
                    Label("Host diagnostics", systemImage: "info.circle")
                }
                .disabled(snapshot == nil)
                .accessibilityIdentifier("host-diagnostics")
            }
        }
        .sheet(isPresented: $showsHost) {
            if let host = snapshot?.host {
                HostStatusView(host: host, switchMode: switchMode)
            }
        }
    }

    private func appsSection(_ snapshot: AppRepository.Snapshot) -> some View {
        let apps = AppRepository.filter(snapshot.apps, query: query)
        return Section(snapshot.host.connection == .demo ? "Sample apps" : "Installed apps") {
            if apps.isEmpty {
                Text(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "No apps available." : "No matching apps.")
                    .foregroundStyle(.secondary)
            }
            ForEach(apps) { app in
                if #available(iOS 16, *) {
                    NavigationLink(value: app) { appLabel(app) }
                } else {
                    NavigationLink {
                        AppDetailView(app: app, isDemo: snapshot.host.connection == .demo)
                    } label: {
                        appLabel(app)
                    }
                }
            }
        }
    }

    private func appLabel(_ app: LCManagedApp) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(app.name).font(.headline)
            Text("\(app.id.scope.rawValue) · \(app.version)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .accessibilityIdentifier("app-\(app.id.scope.rawValue)-\(app.id.relativeBundleDirectory)")
    }

    private func message(for connection: HostInfo.Connection) -> String {
        switch connection {
        case .disconnected: "Disconnected"
        case .unsupported: "LiveContainer runtime hints detected"
        case .connected: "Connected to LiveContainer"
        case .demo: "Demo mode · Sample data"
        }
    }

    @MainActor
    private func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        let updated = await repository.refresh()
        if !Task.isCancelled {
            snapshot = updated
        }
    }
}
