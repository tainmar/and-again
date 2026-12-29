import AndAgainKit
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            List {
                if let user = model.user {
                    Section("Account") {
                        LabeledContent("Name", value: user.name.isEmpty ? "—" : user.name)
                        if let email = user.email { LabeledContent("Email", value: email) }
                    }
                }
                Section {
                    NavigationLink("Recently deleted") { RecentlyDeletedView() }
                } footer: {
                    Text("Deleted tracks, and photos on and-again Cloud, can be restored for 7 days.")
                }
                Section {
                    NavigationLink("Connect an AI agent") { ConnectionsView() }
                } footer: {
                    Text("Claude can look at your photos, make videos from them, or add old ones.")
                }
                Section {
                    Button("Sign out") {
                        Task {
                            await model.signOut()
                            dismiss()
                        }
                    }
                    Button("Delete account", role: .destructive) { confirmDelete = true }
                }
            }
            .paperList()
            .navigationTitle("Settings")
            .toolbar { Button("Done") { dismiss() } }
            .confirmationDialog("Delete your account?", isPresented: $confirmDelete) {
                Button("Delete account and server data", role: .destructive) {
                    Task {
                        await model.deleteAccount()
                        dismiss()
                    }
                }
            } message: {
                Text("Removes your tracks and anything stored on and-again's servers. Photos in Apple Photos, iCloud or Drive are not touched.")
            }
        }
    }
}

struct ConnectionsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var connections: [Connection] = []

    private var address: String { Config.apiURL.appending(path: "api/mcp").absoluteString }

    var body: some View {
        List {
            Section {
                LabeledContent("1. On claude.ai, open Customize › Connectors and add a custom connector.") {
                    CopyButton("Copy address", text: address)
                }
                Text("2. Sign in with the Apple Account you use here, and choose Connect.")
                Text("3. Ask: “Make a video of my track”.")
            } header: {
                Text("Connect Claude")
            } footer: {
                Text("It can look at your photos and add new ones, never delete. Photos that aren't on and-again's servers are sent only after you say yes on this phone.")
            }
            Section {
                LabeledContent("Run this on your computer, then type /mcp in Claude Code to sign in.") {
                    CopyButton("Copy command", text: "claude mcp add --transport http and-again \(address)")
                }
            } header: {
                Text("Connect Claude Code")
            } footer: {
                Text("It can also add old photos from your files, and build videos.")
            }

            if !connections.isEmpty {
                Section {
                    ForEach(connections) { connection in
                        VStack(alignment: .leading) {
                            Text(connection.name)
                            Text(connection.lastUsedAt.map { "Used \($0.formatted(.relative(presentation: .named)))" } ?? "Never used")
                                .font(.tiny).foregroundStyle(.secondary)
                        }
                    }
                    .onDelete { offsets in
                        for index in offsets { disconnect(connections[index]) }
                    }
                } header: {
                    Text("Connected")
                } footer: {
                    Text("Swipe left to disconnect one.")
                }
            }
        }
        .paperList()
        .navigationTitle("AI agents")
        // Connecting happens in the browser, so the list may have grown when the person comes back.
        .task(id: scenePhase) { if scenePhase == .active { await load() } }
    }

    private func load() async {
        if let loaded = await model.run({ try await model.api.connections() }) { connections = loaded }
    }

    /// The list is read again either way: an agent that is still connected must not look gone.
    private func disconnect(_ connection: Connection) {
        Task {
            await model.run { try await model.api.disconnect(connection.id) }
            await load()
        }
    }
}

private struct CopyButton: View {
    let title: LocalizedStringKey
    let text: String
    @State private var isCopied = false

    init(_ title: LocalizedStringKey, text: String) {
        self.title = title
        self.text = text
    }

    var body: some View {
        Button(isCopied ? "Copied" : title) {
            UIPasteboard.general.string = text
            isCopied = true
        }
        .buttonStyle(.bordered)
    }
}
