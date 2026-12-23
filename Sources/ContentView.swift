import Photos
import SwiftUI
import UIKit

@main
struct LiventApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct ContentView: View {
    private static let excludedKey = "excludedLivePhotoIDs"

    @State private var authStatus: PHAuthorizationStatus = .notDetermined
    @State private var items: [LivePhotoItem] = []
    @State private var excludedIDs: Set<String> = Set(
        UserDefaults.standard.stringArray(forKey: Self.excludedKey) ?? []
    )
    @State private var isLoading = false
    @State private var isProcessing = false
    @State private var progress: (current: Int, total: Int) = (0, 0)
    @State private var alertMessage: String?

    private var selectedItems: [LivePhotoItem] {
        items.filter { !excludedIDs.contains($0.id) }
    }

    private var totalEstimatedSavings: Int64 {
        selectedItems.reduce(0) { $0 + $1.estimatedSavings }
    }

    var body: some View {
        NavigationStack {
            Group {
                switch authStatus {
                case .authorized, .limited:
                    mainContent
                case .denied, .restricted:
                    ContentUnavailableView(
                        "Sin acceso a Fotos",
                        systemImage: "photo.badge.exclamationmark",
                        description: Text("Activa el acceso a Fotos en Ajustes para detectar tus Live Photos locales.")
                    )
                default:
                    ProgressView("Solicitando permiso…")
                }
            }
            .navigationTitle("Liven't")
            .toolbar {
                if authStatus == .authorized || authStatus == .limited {
                    Button {
                        Task { await loadPhotos() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(isLoading || isProcessing)
                }
            }
            .task {
                authStatus = await LivePhotoService.requestAuthorization()
                if authStatus == .authorized || authStatus == .limited {
                    await loadPhotos()
                }
            }
            .alert("Resultado", isPresented: Binding(
                get: { alertMessage != nil },
                set: { if !$0 { alertMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(alertMessage ?? "")
            }
        }
    }

    private var mainContent: some View {
        VStack(spacing: 0) {
            List {
                Section {
                    Label {
                        Text("Al limpiar, los originales van a **Eliminado recientemente** durante 30 días. El espacio ocupado **aumentará temporalmente** hasta vaciar esa carpeta.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                }

                if items.isEmpty && !isLoading {
                    ContentUnavailableView(
                        "No hay Live Photos locales",
                        systemImage: "livephoto.slash",
                        description: Text("Las fotos en iCloud no descargadas se omiten automáticamente.")
                    )
                } else {
                    Section("\(selectedItems.count) de \(items.count) seleccionadas · ahorro est. \(formatBytes(totalEstimatedSavings))") {
                        ForEach(items) { item in
                            HStack(spacing: 12) {
                                AssetThumbnail(asset: item.asset)
                                    .frame(width: 48, height: 48)
                                    .clipShape(RoundedRectangle(cornerRadius: 6))

                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Ahorro est. \(formatBytes(item.estimatedSavings))")
                                        .font(.subheadline.weight(.medium))
                                    Text("Original: \(formatBytes(item.totalSize))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }

                                Spacer()

                                Button {
                                    toggleExclusion(item.id)
                                } label: {
                                    Image(systemName: excludedIDs.contains(item.id) ? "circle" : "checkmark.circle.fill")
                                        .font(.title3)
                                        .foregroundStyle(excludedIDs.contains(item.id) ? Color.secondary : Color.accentColor)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(excludedIDs.contains(item.id) ? "Incluir foto" : "Excluir foto")
                            }
                            .opacity(excludedIDs.contains(item.id) ? 0.55 : 1)
                        }
                    }
                }
            }
            .refreshable {
                await loadPhotos()
            }

            Divider()

            VStack(spacing: 8) {
                if isProcessing {
                    ProgressView(value: Double(progress.current), total: Double(max(1, progress.total))) {
                        Text("Procesando \(progress.current) de \(progress.total)…")
                            .font(.caption)
                    }
                }

                Button {
                    Task { await runCleanup() }
                } label: {
                    Text(isProcessing
                         ? "Limpiando…"
                         : "Limpiar \(selectedItems.count) Live Photos (\(formatBytes(totalEstimatedSavings)))")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .disabled(isProcessing || isLoading || selectedItems.isEmpty)
            }
            .padding()
        }
    }

    private func loadPhotos() async {
        isLoading = true
        defer { isLoading = false }
        let fetched = await Task.detached(priority: .userInitiated) {
            LivePhotoService.fetchLocalLivePhotos()
        }.value
        items = fetched
        let validIDs = Set(fetched.map(\.id))
        excludedIDs.formIntersection(validIDs)
        UserDefaults.standard.set(Array(excludedIDs), forKey: Self.excludedKey)
    }

    private func runCleanup() async {
        let targets = selectedItems
        guard !targets.isEmpty else { return }

        isProcessing = true
        progress = (0, targets.count)
        let report = await LivePhotoService.process(items: targets) { current, total in
            progress = (current, total)
        }
        isProcessing = false

        var lines = [
            "Reemplazadas: \(report.replaced)",
            "Omitidas: \(report.skipped)",
            "Ahorro real est. tras vaciar Eliminado recientemente: \(formatBytes(report.savedBytes))"
        ]
        if let error = report.error {
            lines.append(error)
        }
        alertMessage = lines.joined(separator: "\n")
        await loadPhotos()
    }

    private func toggleExclusion(_ id: String) {
        if excludedIDs.contains(id) {
            excludedIDs.remove(id)
        } else {
            excludedIDs.insert(id)
        }
        UserDefaults.standard.set(Array(excludedIDs), forKey: Self.excludedKey)
    }

    private func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

private struct AssetThumbnail: View {
    let asset: PHAsset
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Color.secondary.opacity(0.2)
            }
        }
        .task(id: asset.localIdentifier) {
            let options = PHImageRequestOptions()
            options.deliveryMode = .opportunistic
            options.isNetworkAccessAllowed = false
            PHImageManager.default().requestImage(
                for: asset,
                targetSize: CGSize(width: 96, height: 96),
                contentMode: .aspectFill,
                options: options
            ) { result, _ in
                if let result {
                    image = result
                }
            }
        }
    }
}
