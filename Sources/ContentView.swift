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
    @AppStorage("moveOriginalsToRecentlyDeleted") private var moveOriginalsToRecentlyDeleted = true
    @AppStorage("addToAlbum") private var addToAlbum = false
    @AppStorage("albumName") private var albumName = "Liven't"
    @AppStorage("includeHidden") private var includeHidden = false

    @State private var authStatus: PHAuthorizationStatus = .notDetermined
    @State private var items: [LivePhotoItem] = []
    @State private var selectedIDs: Set<String> = []
    @State private var showSettings = false
    @State private var previewItem: LivePhotoItem?
    @State private var showConfirmation = false
    @State private var isLoading = false
    @State private var isProcessing = false
    @State private var loadTask: Task<Void, Never>?
    @State private var currentScanID = UUID()
    @State private var freeBytes: Int64?
    @State private var progress: (current: Int, total: Int) = (0, 0)
    @State private var alertMessage: String?
    @State private var showOpenPhotosInAlert = false

    private var selectedItems: [LivePhotoItem] {
        items.filter { selectedIDs.contains($0.id) }
    }

    private var allSelected: Bool {
        !items.isEmpty && selectedIDs.count == items.count
    }

    private var totalEstimatedSavings: Int64 {
        selectedItems.reduce(0) { $0 + $1.estimatedSavings }
    }

    private var trimmedAlbumName: String {
        albumName.trimmingCharacters(in: .whitespacesAndNewlines)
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
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button {
                            Task { await loadPhotos() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .disabled(isLoading || isProcessing)

                        Button {
                            showSettings = true
                        } label: {
                            Image(systemName: "gearshape")
                        }
                        .disabled(isProcessing)
                    }
                }
            }
            .task {
                authStatus = await LivePhotoService.requestAuthorization()
                if authStatus == .authorized || authStatus == .limited {
                    await loadPhotos()
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView(
                    moveOriginalsToRecentlyDeleted: $moveOriginalsToRecentlyDeleted,
                    addToAlbum: $addToAlbum,
                    albumName: $albumName,
                    includeHidden: $includeHidden
                )
            }
            .onChange(of: includeHidden) { _, _ in
                if authStatus == .authorized || authStatus == .limited {
                    Task { await loadPhotos() }
                }
            }
            .sheet(item: $previewItem) { item in
                PhotoPreviewSheet(item: item)
            }
            .alert("Confirmar limpieza", isPresented: $showConfirmation) {
                Button("Cancelar", role: .cancel) {}
                Button("Limpiar", role: moveOriginalsToRecentlyDeleted ? .destructive : nil) {
                    Task { await runCleanup() }
                }
            } message: {
                Text(confirmationMessage)
            }
            .alert("Resultado", isPresented: Binding(
                get: { alertMessage != nil },
                set: { if !$0 { alertMessage = nil } }
            )) {
                if showOpenPhotosInAlert {
                    Button("Abrir Fotos") {
                        if let url = URL(string: "photos-redirect://") {
                            UIApplication.shared.open(url)
                        }
                    }
                }
                Button("OK", role: .cancel) {}
            } message: {
                Text(alertMessage ?? "")
            }
        }
    }

    private var confirmationMessage: String {
        var lines = [
            "Se convertirán \(selectedItems.count) Live Photos en imágenes estáticas.",
            "Ahorro estimado: \(formatBytes(totalEstimatedSavings)).",
            moveOriginalsToRecentlyDeleted
                ? "Los originales se moverán a Eliminado recientemente (30 días)."
                : "Los originales se conservarán en tu galería."
        ]
        if addToAlbum, !trimmedAlbumName.isEmpty {
            lines.append("Las copias se añadirán también al álbum \"\(trimmedAlbumName)\".")
        }
        return lines.joined(separator: "\n")
    }

    private var mainContent: some View {
        VStack(spacing: 0) {
            List {
                if items.isEmpty && !isLoading {
                    ContentUnavailableView(
                        "No hay Live Photos locales",
                        systemImage: "livephoto.slash",
                        description: Text("Las fotos en iCloud no descargadas se omiten automáticamente.")
                    )
                } else {
                    Section {
                        ForEach(items) { item in
                            HStack(spacing: 12) {
                                AssetThumbnail(asset: item.asset)
                                    .frame(width: 48, height: 48)
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                                    .onTapGesture { previewItem = item }

                                VStack(alignment: .leading, spacing: 2) {
                                    if !item.isInspected {
                                        Text("Live Photo")
                                            .font(.subheadline.weight(.medium))
                                        Text("Calculando tamaño…")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    } else if !item.isLocal {
                                        Text("Solo en iCloud")
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(.secondary)
                                    } else {
                                        Text("Ahorro est. \(formatBytes(item.estimatedSavings))")
                                            .font(.subheadline.weight(.medium))
                                        HStack(spacing: 6) {
                                            Text("Original: \(formatBytes(item.totalSize))")
                                            if item.asset.isHidden {
                                                Image(systemName: "eye.slash")
                                            }
                                            if item.asset.isFavorite {
                                                Image(systemName: "heart.fill")
                                                    .foregroundStyle(.pink)
                                            }
                                        }
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    }
                                }

                                Spacer()

                                Button {
                                    toggleSelection(item.id)
                                } label: {
                                    Image(systemName: selectedIDs.contains(item.id) ? "checkmark.circle.fill" : "circle")
                                        .font(.title3)
                                        .foregroundStyle(selectedIDs.contains(item.id) ? Color.accentColor : Color.secondary)
                                }
                                .buttonStyle(.plain)
                                .disabled(item.isInspected && !item.isLocal)
                                .accessibilityLabel(selectedIDs.contains(item.id) ? "Deseleccionar foto" : "Seleccionar foto")
                            }
                            .opacity(selectedIDs.contains(item.id) ? 1 : 0.6)
                            .contextMenu {
                                Button {
                                    previewItem = item
                                } label: {
                                    Label("Ver en grande", systemImage: "eye")
                                }
                                Button {
                                    toggleSelection(item.id)
                                } label: {
                                    Label(
                                        selectedIDs.contains(item.id) ? "Deseleccionar" : "Seleccionar",
                                        systemImage: selectedIDs.contains(item.id) ? "circle" : "checkmark.circle"
                                    )
                                }
                            }
                        }
                    } header: {
                        HStack {
                            Text("\(selectedItems.count) de \(items.count) · ahorro est. \(formatBytes(totalEstimatedSavings))")
                            if isLoading {
                                ProgressView()
                                    .controlSize(.mini)
                            }
                            Spacer()
                            Button(allSelected ? "Deseleccionar todo" : "Seleccionar todo") {
                                toggleAllSelection()
                            }
                            .font(.caption.weight(.semibold))
                            .textCase(nil)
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
                } else if let freeBytes {
                    Text("Espacio libre: \(formatBytes(freeBytes))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                Button {
                    showConfirmation = true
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
        loadTask?.cancel()
        let scanID = UUID()
        let showHidden = includeHidden
        currentScanID = scanID
        freeBytes = LivePhotoService.availableFreeBytes()
        selectedIDs.removeAll()
        isLoading = true

        // Phase 1: fetch PHAssets immediately so the list appears once with no row jumping
        let fetched = await Task.detached(priority: .userInitiated) {
            LivePhotoService.fetchLivePhotoItems(includeHidden: showHidden)
        }.value
        guard currentScanID == scanID else { return }
        items = fetched

        // Phase 2: inspect local availability & sizes in the background, updating rows in place
        let assets = fetched.map(\.asset)
        let indexByID = Dictionary(uniqueKeysWithValues: fetched.enumerated().map { ($0.element.id, $0.offset) })
        let task = Task.detached(priority: .utility) {
            await LivePhotoService.inspectResources(for: assets) { batch in
                await MainActor.run {
                    guard currentScanID == scanID else { return }
                    for (id, result) in batch {
                        guard let idx = indexByID[id], idx < items.count, items[idx].id == id else { continue }
                        items[idx].isInspected = true
                        if let sizes = result {
                            items[idx].photoSize = sizes.photo
                            items[idx].videoSize = sizes.video
                            items[idx].isLocal = true
                        } else {
                            items[idx].isLocal = false
                        }
                    }
                }
            }
        }
        loadTask = task
        await task.value
        if currentScanID == scanID {
            let nonLocalIDs = Set(items.filter { $0.isInspected && !$0.isLocal }.map(\.id))
            if !nonLocalIDs.isEmpty {
                selectedIDs.subtract(nonLocalIDs)
                items.removeAll { nonLocalIDs.contains($0.id) }
            }
            isLoading = false
        }
    }

    private func runCleanup() async {
        let targets = selectedItems
        guard !targets.isEmpty else { return }

        isProcessing = true
        progress = (0, targets.count)
        let report = await LivePhotoService.process(
            items: targets,
            moveOriginalsToRecentlyDeleted: moveOriginalsToRecentlyDeleted,
            targetAlbumName: addToAlbum ? trimmedAlbumName : nil
        ) { current, total in
            progress = (current, total)
        }
        isProcessing = false
        freeBytes = LivePhotoService.availableFreeBytes()

        // Update UI immediately without blocking on a full library rescan
        if !report.replacedIDs.isEmpty {
            selectedIDs.subtract(report.replacedIDs)
            if moveOriginalsToRecentlyDeleted && report.error == nil {
                items.removeAll { report.replacedIDs.contains($0.id) }
            }
        }

        let didDelete = moveOriginalsToRecentlyDeleted && report.replaced > 0 && report.error == nil
        showOpenPhotosInAlert = didDelete

        var lines = [
            "Reemplazadas: \(report.replaced)",
            "Omitidas: \(report.skipped)",
            moveOriginalsToRecentlyDeleted
                ? "Ahorro real est. tras vaciar Eliminado recientemente: \(formatBytes(report.savedBytes))"
                : "Originales conservados (ahorro est. cuando los borres: \(formatBytes(report.savedBytes)))"
        ]
        if didDelete {
            lines.append("Para recuperar el espacio real, abre Fotos → Eliminado recientemente → Eliminar todo.")
        }
        if let error = report.error {
            lines.append(error)
        }
        alertMessage = lines.joined(separator: "\n")
    }

    private func toggleSelection(_ id: String) {
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
        } else {
            selectedIDs.insert(id)
        }
    }

    private func toggleAllSelection() {
        if allSelected {
            selectedIDs.removeAll()
        } else {
            selectedIDs = Set(items.map(\.id))
        }
    }

    private func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

private struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var moveOriginalsToRecentlyDeleted: Bool
    @Binding var addToAlbum: Bool
    @Binding var albumName: String
    @Binding var includeHidden: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Mover originales a Eliminado recientemente", isOn: $moveOriginalsToRecentlyDeleted)
                }

                Section {
                    Toggle("Incluir fotos ocultas", isOn: $includeHidden)
                } footer: {
                    Text("Si el álbum Oculto está protegido con Face ID en iOS, las apps de terceros no pueden acceder a esas fotos. Las ocultas que se procesen se conservan ocultas.")
                }

                Section("Álbum de copias") {
                    Toggle("Añadir copias a un álbum", isOn: $addToAlbum)
                    if addToAlbum {
                        TextField("Nombre del álbum", text: $albumName)
                            .textInputAutocapitalization(.sentences)
                    }
                }

                Section {
                } footer: {
                    Text("iOS no permite borrar fotos saltándose Eliminado recientemente (30 días). El espacio ocupado aumentará temporalmente hasta vaciar esa carpeta.")
                }
            }
            .navigationTitle("Ajustes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                }
            }
        }
    }
}

private struct PhotoPreviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    let item: LivePhotoItem
    @State private var image: UIImage?
    @State private var filename = "—"
    @State private var albumNames: [String] = []

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Group {
                        if let image {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: .infinity)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        } else {
                            RoundedRectangle(cornerRadius: 12)
                                .fill(Color.secondary.opacity(0.15))
                                .frame(height: 260)
                                .overlay { ProgressView() }
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        detailRow("Archivo", filename)
                        detailRow("Foto estática", formatBytes(item.photoSize))
                        detailRow("Vídeo Live", formatBytes(item.videoSize))
                        detailRow("Ahorro est.", formatBytes(item.estimatedSavings))
                        if let date = item.asset.creationDate {
                            detailRow("Fecha", date.formatted(date: .abbreviated, time: .shortened))
                        }
                        if let loc = item.asset.location {
                            detailRow("GPS", String(format: "%.4f, %.4f", loc.coordinate.latitude, loc.coordinate.longitude))
                        }
                        if item.asset.isFavorite {
                            detailRow("Estado", "Favorita")
                        }
                        if item.asset.isHidden {
                            detailRow("Privacidad", "Oculta")
                        }
                        if !albumNames.isEmpty {
                            detailRow("Álbumes", albumNames.joined(separator: ", "))
                        }
                    }
                    .font(.subheadline)
                }
                .padding()
            }
            .navigationTitle("Detalle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
            .task {
                let resources = PHAssetResource.assetResources(for: item.asset)
                if let photo = resources.first(where: { $0.type == .fullSizePhoto }) ?? resources.first(where: { $0.type == .photo }),
                   !photo.originalFilename.isEmpty {
                    filename = photo.originalFilename
                }
                albumNames = LivePhotoService.editableAlbumsContaining(item.asset)
                    .compactMap(\.localizedTitle)

                let options = PHImageRequestOptions()
                options.deliveryMode = .highQualityFormat
                options.isNetworkAccessAllowed = false
                PHImageManager.default().requestImage(
                    for: item.asset,
                    targetSize: CGSize(width: 1200, height: 1200),
                    contentMode: .aspectFit,
                    options: options
                ) { result, _ in
                    if let result {
                        image = result
                    }
                }
            }
        }
    }

    private func detailRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(label)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .multilineTextAlignment(.trailing)
        }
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
