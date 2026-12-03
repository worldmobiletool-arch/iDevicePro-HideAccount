// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import SwiftUI

/// The reference's `FilesVC`: the seven container roots.
///
/// The reference is a `UITableViewController` with one section, the header
/// "Files", the footer "Full MCM container access: app data, app groups, system
/// groups and system data.", and one row per root.  This is the same screen in
/// SwiftUI, with the same strings and the same order.
struct FilesView: View {

    @State private var roots = ContainerRoots.all

    var body: some View {
        List {
            Section {
                ForEach(roots) { root in
                    NavigationLink {
                        ContainerListView(root: root)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(root.title)
                            Text(root.path)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        .padding(.vertical, 2)
                    }
                }
            } header: {
                Text(ContainerRoots.sectionTitle())
            } footer: {
                Text(ContainerRoots.footer())
            }
        }
        .navigationTitle(ContainerRoots.sectionTitle())
        .navigationBarTitleDisplayMode(.inline)
    }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
