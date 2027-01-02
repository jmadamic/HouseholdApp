// PlantPhotoTimeline.swift
// A plant's dated photos: add one, look back through them, and
// compare then and now. Storage and its limits are in Firebase/PhotoStore.swift.

import ImageIO
import PhotosUI
import SwiftUI

struct PlantPhotoSection: View {
    @EnvironmentObject private var plantStore:    HousePlantStore
    @EnvironmentObject private var gardenStore:   GardenStore
    @EnvironmentObject private var householdCtrl: HouseholdController
    @EnvironmentObject private var subscriptions: SubscriptionStore

    let plant: any PlantDoc

    private enum Source { case camera, library }

    @State private var showingLibrary = false
    @State private var showingCamera = false
    @State private var pick: PhotosPickerItem?
    @State private var confirmingReplace: Source?
    @State private var replaceConfirmed = false   // only then may an upload delete a photo
    @State private var viewing: PlantPhoto?
    @State private var comparing = false
    @State private var showingPaywall = false
    @State private var isUploading = false
    @State private var errorMessage: String?
    @State private var missing: Set<String> = []

    private var householdId: String { householdCtrl.household?.id ?? "" }
    private var stores: PlantStores { PlantStores(indoor: plantStore, outdoor: gardenStore, householdId: householdId) }
    private var photos: [PlantPhoto] { plant.timeline.filter { !missing.contains($0.id) } }

    var body: some View {
        Section {
            // One row view, so the presentations below attach once.
            VStack(alignment: .leading, spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 8) {
                        addTile
                        ForEach(photos.reversed()) { photo in
                            Button { viewing = photo } label: {
                                VStack(spacing: 4) {
                                    PhotoThumbnail(id: photo.id, householdId: householdId) { missing.insert(photo.id) }
                                    Text(photo.takenAt.formatted(.dateTime.month(.abbreviated).year()))
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("Photo from \(photo.takenAt.formatted(date: .long, time: .omitted))")
                            .accessibilityAddTraits(.isButton)
                        }
                    }
                    .padding(.vertical, 4)
                }
                if let errorMessage { Text(errorMessage).font(.caption).foregroundStyle(.red) }
            }
            .photosPicker(isPresented: $showingLibrary, selection: $pick, matching: .images)
            .onChange(of: pick) { _, item in
                guard let item else { return }
                pick = nil
                Task {
                    guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
                        errorMessage = PhotoStore.PhotoError.unreadable.localizedDescription
                        return
                    }
                    await add(image, takenAt: Self.dateTaken(data) ?? .now)
                }
            }
            .fullScreenCover(isPresented: $showingCamera) {
                CameraPicker { image in Task { await add(image, takenAt: .now) } }.ignoresSafeArea()
            }
            .fullScreenCover(item: $viewing) { PlantPhotoViewer(plantId: plant.id, startId: $0.id) }
            .confirmationDialog("This plant has \(PlantPhoto.limit) photos", isPresented: Binding(
                get: { confirmingReplace != nil }, set: { if !$0 { confirmingReplace = nil } }),
                titleVisibility: .visible, presenting: confirmingReplace) { source in
                Button("Replace That Photo") { replaceConfirmed = true; open(source) }
            } message: { _ in
                Text("That's the most it keeps. Adding one deletes the photo from \(plant.photoToReplace?.takenAt.formatted(date: .abbreviated, time: .omitted) ?? ""). The first photo stays.")
            }
            .paywall(isPresented: $showingPaywall, feature: .photos)

            if photos.count >= 2 {
                Button { comparing = true } label: { Label("Then and Now", systemImage: "rectangle.split.2x1") }
                    .sheet(isPresented: $comparing) { PlantCompareView(photos: photos, householdId: householdId) }
            }
        } header: {
            Text("Photos")
        } footer: {
            if let due = plant.nextPhotoDue {
                Text(PlantCareSchedule.daysLeft(due) <= 0
                     ? "Time for a new photo."
                     : "\(photos.count) of \(PlantPhoto.limit). Next photo reminder \(due.formatted(date: .abbreviated, time: .omitted)).")
            } else {
                Text("\(photos.count) of \(PlantPhoto.limit)")
            }
        }
    }

    private var addTile: some View {
        Group {
            if isUploading {
                ProgressView().accessibilityLabel("Uploading photo")
            } else if !subscriptions.isUnlocked(.photos) {
                Button { showingPaywall = true } label: { addIcon }.buttonStyle(.plain).accessibilityLabel("Add photo")
            } else {
                Menu {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button { start(.camera) } label: { Label("Take Photo", systemImage: "camera") }
                    }
                    Button { start(.library) } label: { Label("Choose from Library", systemImage: "photo.on.rectangle") }
                } label: { addIcon }
                .accessibilityLabel("Add photo")
            }
        }
        .frame(width: PhotoThumbnail.side, height: PhotoThumbnail.side)
        .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }

    private var addIcon: some View {
        Image(systemName: "camera.fill")
            .font(.title3).foregroundStyle(Color.accentColor)
            .frame(width: PhotoThumbnail.side, height: PhotoThumbnail.side)
            .contentShape(Rectangle())
    }

    private func start(_ source: Source) {
        errorMessage = nil
        replaceConfirmed = false
        if plant.photoToReplace != nil { confirmingReplace = source } else { open(source) }
    }

    private func open(_ source: Source) {
        if source == .camera { showingCamera = true } else { showingLibrary = true }
    }

    private func add(_ image: UIImage, takenAt: Date) async {
        isUploading = true
        defer { isUploading = false }
        do {
            let id = try await PhotoStore.upload(image, householdId: householdId)
            // The stored copy: it may have changed during the upload.
            guard let current = stores.plant(plant.id) else {
                PhotoStore.delete(ids: [id], householdId: householdId)
                return
            }
            let replaced = replaceConfirmed ? current.photoToReplace : nil
            var list = current.plantPhotos
            list.removeAll { $0.id == replaced?.id || missing.contains($0.id) }
            list.append(PlantPhoto(id: id, takenAt: min(takenAt, .now)))
            stores.setPhotos(list, of: plant.id)
            if let replaced { PhotoStore.delete(ids: [replaced.id], householdId: householdId) }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// When a library photo was taken, so older photos land in the right
    /// place. Read here only; the stored copy has no metadata.
    static func dateTaken(_ data: Data) -> Date? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any],
              let text = exif[kCGImagePropertyExifDateTimeOriginal] as? String else { return nil }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return format.date(from: text)
    }
}

// MARK: - Viewer

private struct PlantPhotoViewer: View {
    @EnvironmentObject private var plantStore:    HousePlantStore
    @EnvironmentObject private var gardenStore:   GardenStore
    @EnvironmentObject private var householdCtrl: HouseholdController
    @Environment(\.dismiss) private var dismiss

    let plantId: String
    @State private var current: String
    @State private var confirmingDelete = false

    init(plantId: String, startId: String) {
        self.plantId = plantId
        _current = State(initialValue: startId)
    }

    private var householdId: String { householdCtrl.household?.id ?? "" }
    private var stores: PlantStores { PlantStores(indoor: plantStore, outdoor: gardenStore, householdId: householdId) }
    private var photos: [PlantPhoto] { stores.plant(plantId)?.timeline ?? [] }

    var body: some View {
        NavigationStack {
            TabView(selection: $current) {
                ForEach(photos) { FullPhoto(id: $0.id, householdId: householdId).tag($0.id) }
            }
            .tabViewStyle(.page(indexDisplayMode: photos.count > 1 ? .automatic : .never))
            .background(Color.black.ignoresSafeArea())
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .navigationTitle(photos.first { $0.id == current }?.takenAt.formatted(date: .abbreviated, time: .omitted) ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .destructiveAction) {
                    Button(role: .destructive) { confirmingDelete = true } label: { Label("Delete Photo", systemImage: "trash") }
                }
            }
            .confirmationDialog("Delete this photo?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete Photo", role: .destructive, action: delete)
            }
        }
    }

    private func delete() {
        let gone = current
        let left = photos.filter { $0.id != gone }
        let index = photos.firstIndex { $0.id == gone } ?? 0
        stores.setPhotos(left, of: plantId)
        PhotoStore.delete(ids: [gone], householdId: householdId)
        if left.isEmpty { dismiss() } else { current = left[min(index, left.count - 1)].id }
    }
}

// MARK: - Then and now

private struct PlantCompareView: View {
    @Environment(\.dismiss) private var dismiss
    let photos: [PlantPhoto]        // oldest first
    let householdId: String
    @State private var thenId: String
    @State private var nowId: String

    init(photos: [PlantPhoto], householdId: String) {
        self.photos = photos
        self.householdId = householdId
        _thenId = State(initialValue: photos.first?.id ?? "")
        _nowId = State(initialValue: photos.last?.id ?? "")
    }

    var body: some View {
        NavigationStack {
            HStack(spacing: 8) {
                side("Then", $thenId)
                side("Now", $nowId)
            }
            .padding()
            .navigationTitle("Then and Now")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func side(_ label: String, _ id: Binding<String>) -> some View {
        VStack(spacing: 8) {
            Text(label).font(.headline)
            FullPhoto(id: id.wrappedValue, householdId: householdId)
                .id(id.wrappedValue)   // reload when another date is picked
            Picker(label, selection: id) {
                ForEach(photos) { Text($0.takenAt.formatted(date: .abbreviated, time: .omitted)).tag($0.id) }
            }
        }
        .frame(maxWidth: .infinity)
    }
}
