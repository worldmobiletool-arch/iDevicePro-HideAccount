// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import SwiftUI
import UniformTypeIdentifiers

/// The reference's `ContainerBrowseVC`: a directory inside a container.
///
/// The reference gives this screen a right bar button "Import" that opens a
/// document picker for `public.data`, and a trailing swipe action "Delete" that
/// asks "Delete file?" before removing.  Its failure strings are "Import failed",
/// "The selected file is empty.", "Delete failed".  This is the same screen.
struct ContainerBrowseView: View {

    let root: ContainerRoots.Root
    let entry: ContainerBrowser.Entry

    @State private var entries: [ContainerBrowser.Entry] = []
    @State private var loading = true
    @State private var error: String?
    @State private var notice: String?
    @State private var importing = false
    @State private var pendingDelete: ContainerBrowser.Entry?

    /// The absolute path this screen is showing.
    private var path: String { root.path + "/" + entry.rel }

    var body: some View {
        Group {
            if loading {
                ProgressView(loadingTitle())
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error {
                ContentUnavailableView(error, systemImage: "exclamationmark.triangle.fill")
            } else if entries.isEmpty {
                ContentUnavailableView(emptyTitle(), systemImage: "folder")
            } else {
                List(entries) { item in
                    NavigationLink {
                        destination(for: item)
                    } label: {
                        row(item)
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            pendingDelete = item
                        } label: {
                            Label(deleteTitle(), systemImage: "trash")
                        }
                    }
                }
            }
        }
        .navigationTitle(entry.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(importTitle()) { importing = true }
            }
        }
        .fileImporter(isPresented: $importing,
                      allowedContentTypes: [.data],
                      allowsMultipleSelection: false) { result in
            handleImport(result)
        }
        .alert(deleteQuestion(), isPresented: Binding(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        )) {
            Button(cancelTitle(), role: .cancel) { pendingDelete = nil }
            Button(deleteTitle(), role: .destructive) { confirmDelete() }
        }
        .alert(notice ?? "", isPresented: Binding(
            get: { notice != nil },
            set: { if !$0 { notice = nil } }
        )) {
            Button(okTitle(), role: .cancel) { notice = nil }
        }
        .task { await load() }
    }

    // MARK: - Rows

    private func row(_ item: ContainerBrowser.Entry) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.name)
                .lineLimit(1)
                .truncationMode(.middle)
            Text(item.detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func destination(for item: ContainerBrowser.Entry) -> some View {
        if item.isDirectory {
            ContainerBrowseView(root: root, entry: item)
        } else {
            FileViewView(path: path + "/" + item.rel, name: item.name)
        }
    }

    // MARK: - Load

    private func load() async {
        loading = true
        error = nil
        let path = self.path
        do {
            let list = try await Task.detached(priority: .userInitiated) {
                try ContainerBrowser.listPath(path)
            }.value
            entries = list
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        loading = false
    }

    // MARK: - Import

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            notice = "\(importFailedTitle()): \(error.localizedDescription)"
        case .success(let urls):
            guard let url = urls.first else { return }
            let target = path + "/" + url.lastPathComponent
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }

            guard let data = try? Data(contentsOf: url) else {
                notice = importFailedTitle()
                return
            }
            guard !data.isEmpty else {
                notice = emptyFileTitle()
                return
            }
            do {
                try ContainerBrowser.write(data, to: target)
                Task { await load() }
            } catch {
                notice = "\(importFailedTitle()): \(error.localizedDescription)"
            }
        }
    }

    // MARK: - Delete

    private func confirmDelete() {
        guard let item = pendingDelete else { return }
        let target = path + "/" + item.rel
        pendingDelete = nil
        do {
            try ContainerBrowser.delete(target)
            Task { await load() }
        } catch {
            notice = "\(deleteFailedTitle()): \(error.localizedDescription)"
        }
    }

    // MARK: - Strings

    @inline(never)
    @_optimize(none)
    private func loadingTitle() -> String { "Loading..." }

    @inline(never)
    @_optimize(none)
    private func emptyTitle() -> String { "Empty" }

    @inline(never)
    @_optimize(none)
    private func importTitle() -> String { "Import" }

    @inline(never)
    @_optimize(none)
    private func importFailedTitle() -> String { "Import failed" }

    @inline(never)
    @_optimize(none)
    private func emptyFileTitle() -> String { "The selected file is empty." }

    @inline(never)
    @_optimize(none)
    private func deleteTitle() -> String { "Delete" }

    @inline(never)
    @_optimize(none)
    private func deleteQuestion() -> String { "Delete file?" }

    @inline(never)
    @_optimize(none)
    private func deleteFailedTitle() -> String { "Delete failed" }

    @inline(never)
    @_optimize(none)
    private func cancelTitle() -> String { "Cancel" }

    @inline(never)
    @_optimize(none)
    private func okTitle() -> String { "OK" }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
