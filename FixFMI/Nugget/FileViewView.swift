// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import SwiftUI

/// The reference's `FileViewVC`: one file, editable, with a Save button.
///
/// The reference reads the file, shows it in a `UITextView`, and offers "Save".
/// A file that is not valid UTF-8 is shown as a hex dump - its format string is
/// `%02x ` - with the header "Binary file".  Its failure strings are
/// "read failed", "Save failed", and its success string is "Saved".
struct FileViewView: View {

    let path: String
    let name: String

    @State private var text = ""
    @State private var original = ""
    @State private var binary = false
    @State private var loading = true
    @State private var notice: String?

    private var dirty: Bool { !binary && text != original }

    var body: some View {
        Group {
            if loading {
                ProgressView(loadingTitle())
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if binary {
                ScrollView([.horizontal, .vertical]) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(binaryTitle())
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(text)
                        .font(.system(.caption2, design: .monospaced))
                        .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(12)
                }
            } else {
                TextEditor(text: $text)
                    .font(.system(.caption, design: .monospaced))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .padding(.horizontal, 8)
            }
        }
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(saveTitle()) { save() }
                    .disabled(!dirty)
            }
        }
        .alert(notice ?? "", isPresented: Binding(
            get: { notice != nil },
            set: { if !$0 { notice = nil } }
        )) {
            Button(okTitle(), role: .cancel) { notice = nil }
        }
        .task { await load() }
    }

    // MARK: - Load

    private func load() async {
        loading = true
        let path = self.path
        let result = await Task.detached(priority: .userInitiated) { () -> (String, Bool) in
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else {
                return ("", false)
            }
            if let decoded = String(data: data, encoding: .utf8) {
                return (decoded, false)
            }
            // Not UTF-8: the reference shows a hex dump with "%02x ".
            var dump = ""
            for byte in data {
                dump += String(format: "%02x ", byte)
            }
            return (dump, true)
        }.value

        text = result.0
        original = result.0
        binary = result.1
        loading = false
    }

    // MARK: - Save

    private func save() {
        guard !binary else { return }
        let data = Data(text.utf8)
        do {
            try ContainerBrowser.write(data, to: path)
            original = text
            notice = savedTitle()
        } catch {
            notice = "\(saveFailedTitle()): \(error.localizedDescription)"
        }
    }

    // MARK: - Strings

    @inline(never)
    @_optimize(none)
    private func loadingTitle() -> String { "Loading..." }

    @inline(never)
    @_optimize(none)
    private func binaryTitle() -> String { "Binary file" }

    @inline(never)
    @_optimize(none)
    private func saveTitle() -> String { "Save" }

    @inline(never)
    @_optimize(none)
    private func savedTitle() -> String { "Saved" }

    @inline(never)
    @_optimize(none)
    private func saveFailedTitle() -> String { "Save failed" }

    @inline(never)
    @_optimize(none)
    private func okTitle() -> String { "OK" }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
