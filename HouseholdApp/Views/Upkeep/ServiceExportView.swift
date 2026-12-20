// ServiceExportView.swift
// Export options and the share button for service history: one item's, or
// everything's when `itemId` is nil.

import SwiftUI
import QuickLook

struct ServiceExportView: View {

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var upkeepStore:   UpkeepStore
    @EnvironmentObject private var householdCtrl: HouseholdController

    let itemId: String?

    private enum FileKind: String, CaseIterable, Identifiable {
        case pdf = "PDF", csv = "Spreadsheet"
        var id: String { rawValue }
    }

    private struct Request: Hashable {
        var kind: FileKind
        var options: ServiceHistoryExport.Options
    }

    @State private var kind = FileKind.pdf
    @State private var options = ServiceHistoryExport.Options()
    @State private var file: URL? = nil
    @State private var preview: URL? = nil
    @State private var problem: String? = nil
    @State private var missingPhotos = 0

    private var items: [UpkeepItemDoc] {
        if let itemId { return upkeepStore.item(itemId).map { [$0] } ?? [] }
        return upkeepStore.items.filter { item in upkeepStore.records.contains { $0.itemId == item.id } }
    }

    private var photoCount: Int {
        items.flatMap { upkeepStore.records(for: $0.id) }.reduce(0) { $0 + ($1.photoIds?.count ?? 0) }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Format", selection: $kind) {
                        ForEach(FileKind.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                } footer: {
                    Text(kind == .pdf
                         ? "A document to hand to a buyer, or keep with the manual."
                         : "A CSV file that opens in Numbers, Excel or Google Sheets.")
                }

                Section("Include") {
                    Toggle("Cost of each job", isOn: $options.costs)
                    if kind == .pdf {
                        if items.contains(where: { $0.price != nil }) {
                            Toggle("What you paid for \(itemId == nil ? "them" : "it")", isOn: $options.price)
                        }
                        if items.contains(where: { $0.serial != nil }) {
                            Toggle(itemId == nil ? "Serial numbers and VINs" : items.first?.kindEnum.serialLabel ?? "Serial number",
                                   isOn: $options.serial)
                        }
                        if photoCount > 0 {
                            Toggle("Receipts and photos (\(photoCount))", isOn: $options.photos)
                        }
                    }
                }

                Section {
                    if let file {
                        if kind == .pdf {
                            Button { preview = file } label: { Label("Preview", systemImage: "doc.text.magnifyingglass") }
                        }
                        ShareLink(item: file) {
                            Label("Share or Save", systemImage: "square.and.arrow.up").fontWeight(.semibold)
                        }
                    } else if let problem {
                        Text(problem).foregroundStyle(.red)
                    } else {
                        HStack(spacing: 8) { ProgressView(); Text("Preparing…").foregroundStyle(.secondary) }
                    }
                } footer: {
                    if missingPhotos > 0 {
                        Text("\(missingPhotos == 1 ? "1 photo" : "\(missingPhotos) photos") couldn't be loaded and \(missingPhotos == 1 ? "isn't" : "aren't") in the file. Check your connection, then turn photos off and on.")
                    }
                }
            }
            .navigationTitle(itemId == nil ? "Export All History" : "Export History")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .quickLookPreview($preview)
            .task(id: Request(kind: kind, options: options)) { await build() }
        }
    }

    private func build() async {
        file = nil; problem = nil; missingPhotos = 0
        var chapters: [ServiceHistoryExport.Chapter] = []
        var missing = 0
        for item in items {
            let records = ServiceHistoryExport.sorted(upkeepStore.records(for: item.id))
            var chapter = ServiceHistoryExport.Chapter(item: item, records: records)
            if kind == .pdf, options.photos {
                for record in records {
                    for id in record.photoIds ?? [] {
                        if Task.isCancelled { return }
                        if case .image(let image) = await PhotoStore.image(
                            id: id, householdId: householdCtrl.household?.id ?? "") {
                            chapter.photos[record.id, default: []].append(image)
                        } else { missing += 1 }
                    }
                }
            }
            chapters.append(chapter)
        }
        if Task.isCancelled { return }
        let export = ServiceHistoryExport(chapters: chapters, options: options)
        do {
            file = kind == .pdf ? try export.write(export.pdf(), ext: "pdf")
                                : try export.write(Data(export.csv().utf8), ext: "csv")
            missingPhotos = missing
        } catch {
            problem = "The file couldn't be made. Free up some space and try again."
        }
    }
}
