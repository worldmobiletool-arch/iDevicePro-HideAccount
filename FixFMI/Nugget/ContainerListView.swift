// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import SwiftUI

/// The reference's `ContainerListVC`: the containers inside one root.
///
/// The reference loads the list on a background queue, shows "Loading..." while
/// it runs, and shows "Empty" when the root has no entries.  A row is the
/// container's `MCMMetadataIdentifier` when its metadata plist carries one, and
/// the directory name otherwise.
struct ContainerListView: View {

    let root: ContainerRoots.Root

    @State private var entries: [ContainerBrowser.Entry] = []
    @State private var loading = true
    @State private var error: String?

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
                List(entries) { entry in
                    NavigationLink {
                        ContainerBrowseView(root: root, entry: entry)
                    } label: {
                        row(entry)
                    }
                }
            }
        }
        .navigationTitle(root.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func row(_ entry: ContainerBrowser.Entry) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(entry.name)
                .lineLimit(1)
                .truncationMode(.middle)
            Text(entry.detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    private func load() async {
        loading = true
        error = nil
        let root = self.root
        do {
            let list = try await Task.detached(priority: .userInitiated) {
                try ContainerBrowser.listContainers(root: root, log: { _ in })
            }.value
            entries = list
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        loading = false
    }

    // MARK: - Strings

    @inline(never)
    @_optimize(none)
    private func loadingTitle() -> String { "Loading..." }

    @inline(never)
    @_optimize(none)
    private func emptyTitle() -> String { "Empty" }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
