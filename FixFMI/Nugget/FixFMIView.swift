// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import SwiftUI
import Minimuxer

/// The one screen.
///
/// Layout follows the tool's job: the device it is about to change, the log of
/// what it did, and the button that starts it.  Nothing else - a second button
/// or a settings page would only be a way to run the same five steps with less
/// clarity about which one ran.
struct FixFMIView: View {

    @StateObject private var model = FixFMIModel()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    header
                    deviceCard
                    logCard
                    actionButton
                    if let notice = model.notice {
                        noticeCard(notice)
                    }
                    footer
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationBarTitleDisplayMode(.inline)
        }
        .task { await model.refresh() }
    }

    // MARK: - Header

    private var header: some View {
        VStack(spacing: 6) {
            Text("iDevicePro")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(.tint)
            Text("Fix FMI \u{2014} clears the device's Find My state so a restore is accepted.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 8)
    }

    // MARK: - Device

    private var deviceCard: some View {
        VStack(spacing: 0) {
            row("Model", model.model)
            Divider().padding(.leading, 16)
            row("Product Type", model.productType)
            Divider().padding(.leading, 16)
            row("iOS Version", model.iosVersion)
            Divider().padding(.leading, 16)
            row("Serial Number", model.serial)
        }
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value.isEmpty ? "\u{2014}" : value)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    // MARK: - Log

    private var logCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Log")
                .font(.caption)
                .foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    if model.log.isEmpty {
                        Text("Press Fix FMI to start.")
                            .foregroundStyle(.tertiary)
                    }
                    ForEach(Array(model.log.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(.caption, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .frame(minHeight: 160, maxHeight: 260, alignment: .top)
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground))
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
                Text(model.busy ? "Working\u{2026}" : "Fix FMI")
                    .font(.headline)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
        }
        .buttonStyle(.borderedProminent)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .disabled(model.busy)
    }

    // MARK: - Notice

    private func noticeCard(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(text)
                .font(.footnote)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - Footer

    private var footer: some View {
        VStack(spacing: 4) {
            Text("Contact: @idevice_channel1")
            Text("www.idevicepro.ru")
        }
        .font(.footnote)
        .foregroundStyle(.tint)
        .padding(.top, 4)
    }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
