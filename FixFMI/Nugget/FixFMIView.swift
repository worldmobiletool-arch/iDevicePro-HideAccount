// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import SwiftUI
import UIKit

/// The one screen.
///
/// Layout follows the tool's job: the device it is about to change, the
/// identifier the operator knows it by, the log of what it did, and the button
/// that starts it.  Nothing else - there is no registration card, because this
/// build has no registration step.
///
/// The whole screen scrolls as one column, so a long log never pushes the button
/// off the bottom and a short one never leaves a gap: the log has a fixed
/// height, and everything above and below it is sized by its content.
struct FixFMIView: View {

    @StateObject private var model = FixFMIModel()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 10) {
                    header
                    deviceCard
                    identifierCard
                    logCard
                    actionButton
                    if let notice = model.notice {
                        noticeCard(notice)
                    }
                    filesButton
                    footer
                }
                .padding(.horizontal, 14)
                .padding(.top, 4)
                .padding(.bottom, 20)
            }
            .background(Color.black.ignoresSafeArea())
            .navigationDestination(for: String.self) { _ in
                FilesView()
            }
        }
        .preferredColorScheme(.dark)
        .task { await model.refresh() }
    }

    // MARK: - Files

    /// The entry point to the container browser.
    ///
    /// The reference reaches its `FilesVC` from the same screen; this is the
    /// same door, as a row under the Start button.
    private var filesButton: some View {
        NavigationLink(value: filesRoute()) {
            HStack(spacing: 10) {
                Image(systemName: "folder")
                Text(filesTitle())
                    .font(.headline)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .padding(.horizontal, 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(cardBackground)
        .foregroundStyle(Color(red: 0.16, green: 0.55, blue: 1.0))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    @inline(never)
    @_optimize(none)
    private func filesTitle() -> String { "Files" }

    @inline(never)
    @_optimize(none)
    private func filesRoute() -> String { "files" }

    // MARK: - Header

    private var header: some View {
        Text("iDevicePro")
            .font(.system(size: 34, weight: .bold))
            .foregroundStyle(Color(red: 0.16, green: 0.55, blue: 1.0))
            .padding(.top, 4)
            .padding(.bottom, 10)
    }

    // MARK: - Device

    private var deviceCard: some View {
        VStack(spacing: 0) {
            row("Model", model.model)
            divider
            row("Product Type", model.productType)
            divider
            row("iOS Version", model.iosVersion)
            divider
            row("Serial Number", model.identifier)
        }
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text(value.isEmpty ? "\u{2014}" : value)
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .font(.subheadline)
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.08))
            .frame(height: 1)
            .padding(.leading, 16)
    }

    // MARK: - Identifier

    private var identifierCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Unique ID for this device")
                .font(.caption)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            Text(model.identifier.isEmpty ? "\u{2014}" : model.identifier)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(Color(red: 0.17, green: 0.17, blue: 0.18))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .textSelection(.enabled)

            smallButton(copyTitle()) {
                UIPasteboard.general.string = model.identifier
            }
        }
        .padding(14)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    /// The copy button's title.
    ///
    /// A function, not a literal at the call site, and `@_optimize(none)` on
    /// purpose: a short literal that only reaches a button label is a value the
    /// optimiser folds away, and a folded-away title is a blank button.
    @inline(never)
    @_optimize(none)
    private func copyTitle() -> String { "Copy UUID" }

    private func smallButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
        }
        .buttonStyle(.plain)
        .background(Color(red: 0.17, green: 0.17, blue: 0.18))
        .foregroundStyle(Color(red: 0.16, green: 0.55, blue: 1.0))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - Log

    private var logCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Log")
                .font(.caption)
                .foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    if model.log.isEmpty {
                        Text("Press Start to begin.")
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }
                    ForEach(Array(model.log.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // A range, not a fixed height.
            //
            // The log is the one block whose content length is unknown, so it is
            // the one block that takes the slack: 150pt is the floor (about eight
            // lines, a full run's worth), 190pt is what it asks for on a phone
            // that has the room, and 190pt is also the ceiling so a long run
            // scrolls inside the card instead of pushing the Start button under
            // the home indicator.
            .frame(minHeight: 150, idealHeight: 190, maxHeight: 190)
        }
        .padding(14)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - Action

    private var actionButton: some View {
        Button {
            Task { await model.run() }
        } label: {
            HStack(spacing: 8) {
                if model.busy {
                    ProgressView().tint(.white)
                }
                Text(model.busy ? "Working\u{2026}" : "Start")
                    .font(.headline)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .background(Color(red: 0.16, green: 0.55, blue: 1.0))
        .foregroundStyle(.white)
        .clipShape(Capsule())
        .disabled(!model.canRun)
        .opacity(model.canRun ? 1 : 0.45)
    }

    // MARK: - Notice

    private func noticeCard(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(text)
                .font(.footnote)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - Footer

    private var footer: some View {
        VStack(spacing: 4) {
            Text("Contact: @idevice_channel1")
            Text("www.idevicepro.ru")
        }
        .font(.footnote)
        .foregroundStyle(Color(red: 0.16, green: 0.55, blue: 1.0))
        .padding(.top, 4)
    }

    // MARK: - Style

    private var cardBackground: Color {
        Color(red: 0.11, green: 0.11, blue: 0.12)
    }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
