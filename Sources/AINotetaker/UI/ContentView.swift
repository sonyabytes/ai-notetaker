import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var store: SessionStore
    @StateObject private var capture = CaptureController()

    @State private var selectedSessionID: String?
    @State private var showSettings = false

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            detail
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        .task {
            reconfigureStore()
        }
        .onChange(of: settings.data.storage) { _, _ in
            reconfigureStore()
        }
        .onChange(of: settings.data.convexAuthToken) { _, _ in
            reconfigureStore()
        }
    }

    // Fires per keystroke while typing the token in Settings — harmless, it
    // just swaps a struct and reloads; a paste is the normal flow.
    private func reconfigureStore() {
        store.configure(with: settings.data.storage, convexAuthToken: settings.data.convexAuthToken)
    }

    private var sidebar: some View {
        List(selection: $selectedSessionID) {
            Section("Calls · \(store.backendName)") {
                ForEach(store.sessions) { session in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(session.title)
                            .lineLimit(1)
                        Text("\(session.createdDate.formatted(date: .abbreviated, time: .shortened)) · \(formatClock(session.durationSec))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .tag(session.id)
                    .contextMenu {
                        Button("Delete", role: .destructive) {
                            Task { await store.delete(sessionId: session.id) }
                        }
                    }
                }
            }
        }
        .navigationSplitViewColumnWidth(min: 240, ideal: 280)
        .toolbar {
            ToolbarItem {
                Button {
                    Task { await store.reload() }
                } label: {
                    Label("Reload", systemImage: "arrow.clockwise")
                }
                .disabled(capture.isRecording)
            }
            ToolbarItem {
                Button {
                    showSettings = true
                } label: {
                    Label("Settings", systemImage: "gearshape")
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            recordBar
        }
    }

    private var recordBar: some View {
        VStack(spacing: 8) {
            if let error = store.lastError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(3)
            }
            if capture.isRecording {
                Button {
                    stopRecording()
                } label: {
                    Label("Stop · \(formatClock(capture.elapsed))", systemImage: "stop.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            } else {
                Button {
                    startRecording()
                } label: {
                    Label("Record call", systemImage: "record.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(12)
        .background(.bar)
    }

    @ViewBuilder
    private var detail: some View {
        if capture.isRecording {
            RecordingView(capture: capture, onStop: stopRecording)
        } else if let id = selectedSessionID,
                  let session = store.sessions.first(where: { $0.id == id }) {
            SessionDetailView(session: session)
        } else {
            ContentUnavailableView(
                "No call selected",
                systemImage: "waveform",
                description: Text("Hit “Record call” before joining a meeting. Everything is captured and transcribed on this Mac — only note generation talks to the model you configured.")
            )
        }
    }

    private func startRecording() {
        selectedSessionID = nil
        Task {
            await capture.start(captureSystemAudio: settings.data.captureSystemAudio)
        }
    }

    private func stopRecording() {
        Task {
            let session = await capture.stop()
            await store.save(session)
            selectedSessionID = session.id
        }
    }
}
