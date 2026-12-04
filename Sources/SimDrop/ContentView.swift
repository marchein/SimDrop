import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @State private var isTargeted = false
    @State private var showImporter = false

    var body: some View {
        @Bindable var model = model

        VStack(alignment: .leading, spacing: 16) {
            simulatorSection

            VStack(alignment: .leading, spacing: 6) {
                Picker("Ziel", selection: $model.mode) {
                    ForEach(TransferMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                Text(model.mode.hint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            dropZone
            logSection
        }
        .padding(20)
        .frame(minWidth: 580, minHeight: 640)
        .toolbar {
            ToolbarItemGroup {
                Button {
                    showImporter = true
                } label: {
                    Label("Dateien wählen…", systemImage: "doc.badge.plus")
                }
                Button {
                    Task { await model.refresh() }
                } label: {
                    Label("Aktualisieren", systemImage: "arrow.clockwise")
                }
                .keyboardShortcut("r")
            }
        }
        .task {
            // Liste der gebooteten Simulatoren aktuell halten
            while !Task.isCancelled {
                await model.refresh()
                try? await Task.sleep(for: .seconds(4))
            }
        }
        .fileImporter(isPresented: $showImporter,
                      allowedContentTypes: [.item, .folder],
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result {
                Task { await model.transfer(urls) }
            }
        }
        .alert("Hinweis",
               isPresented: Binding(get: { model.errorMessage != nil },
                                    set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    // MARK: - Simulatoren

    private var simulatorSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                if let error = model.listError {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                } else if model.simulators.isEmpty {
                    Text("Kein Simulator gebootet. Starte einen in Xcode oder im Device Hub, er taucht hier automatisch auf.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(model.simulators) { sim in
                        Toggle(isOn: binding(for: sim)) {
                            HStack(spacing: 6) {
                                Text(sim.name)
                                Text(sim.runtime)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .toggleStyle(.checkbox)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(4)
        } label: {
            Label("Gebootete Simulatoren", systemImage: "iphone")
        }
    }

    private func binding(for sim: Simulator) -> Binding<Bool> {
        Binding(
            get: { model.selection.contains(sim.id) },
            set: { isOn in
                if isOn { model.selection.insert(sim.id) } else { model.selection.remove(sim.id) }
            }
        )
    }

    // MARK: - Drop-Zone

    private var targetSummary: String {
        let names = model.simulators.filter { model.selection.contains($0.id) }.map(\.name)
        switch names.count {
        case 0: return "Kein Simulator ausgewählt"
        case 1: return "→ \(names[0])"
        default: return "→ \(names.count) Simulatoren"
        }
    }

    private var dropZone: some View {
        RoundedRectangle(cornerRadius: 14)
            .fill(isTargeted ? Color.accentColor.opacity(0.08) : Color.clear)
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                    .foregroundStyle(isTargeted ? Color.accentColor : Color.secondary.opacity(0.5))
            )
            .overlay {
                VStack(spacing: 8) {
                    if model.isBusy {
                        ProgressView()
                            .controlSize(.large)
                    } else {
                        Image(systemName: model.mode.symbol)
                            .font(.system(size: 34))
                            .foregroundStyle(isTargeted ? Color.accentColor : Color.secondary)
                    }
                    Text("Dateien hierher ziehen")
                        .font(.headline)
                    Text(targetSummary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(minHeight: 170)
            .contentShape(Rectangle())
            .onDrop(of: [.fileURL], isTargeted: $isTargeted) { providers in
                Task {
                    let urls = await loadURLs(from: providers)
                    await model.transfer(urls)
                }
                return true
            }
    }

    private func loadURLs(from providers: [NSItemProvider]) async -> [URL] {
        var urls: [URL] = []
        for provider in providers {
            let url: URL? = await withCheckedContinuation { continuation in
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    continuation.resume(returning: url)
                }
            }
            if let url { urls.append(url) }
        }
        return urls
    }

    // MARK: - Protokoll

    private var logSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Protokoll").font(.headline)
                Spacer()
                Button("Leeren") { model.clearLog() }
                    .disabled(model.log.isEmpty)
            }

            List(model.log) { entry in
                HStack(alignment: .top, spacing: 10) {
                    statusIcon(entry.status)
                        .frame(width: 18)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.fileName)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text("\(entry.simulatorName) · \(entry.mode.label)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if case .failure(let message) = entry.status {
                            Text(message)
                                .font(.caption)
                                .foregroundStyle(.red)
                                .textSelection(.enabled)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true))
            .frame(minHeight: 160)
        }
    }

    @ViewBuilder
    private func statusIcon(_ status: LogEntry.Status) -> some View {
        switch status {
        case .running:
            ProgressView().controlSize(.small)
        case .success:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .failure:
            Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
        }
    }
}
