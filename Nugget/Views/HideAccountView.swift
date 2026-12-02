// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import SwiftUI
import UIKit

/// The Hide Account screen — the app's only page.
///
/// Flow, in the order the user sees it:
///   1. read the device identity (model, product type, iOS version, serial)
///   2. check the serial against the iDevicePro panel
///   3. start the tunnel / pairing record
///   4. restore the bundled backup that hides the account
///   5. offer a reboot so the change takes effect
///
/// Every step writes one line to the run log, so a failure is always visible
/// instead of leaving the button spinning.
struct HideAccountView: View {

    // MARK: - State

    @StateObject private var model = HideAccountModel()

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                header
                deviceCard
                serialCard
                logCard
                if let notice = model.notice {
                    noticeCard(notice)
                }
                actionButton
                footer
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .task { await model.refreshDevice() }
    }

    // MARK: - Header

    private var header: some View {
        VStack(spacing: 6) {
            Text("iDevicePro")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(Color.accentColor)
            Text("Hide Account — iCloud without password. iOS 27.0 – 27.2.1 only.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }

    // MARK: - Device

    private var deviceCard: some View {
        VStack(spacing: 0) {
            row("Model", model.deviceModel)
            divider
            row("Product Type", model.productType)
            divider
            row("iOS Version", model.iosVersion)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Serial

    private var serialCard: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Serial Number")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(model.serial.isEmpty ? "—" : model.serial)
                    .font(.system(.body, design: .monospaced))
                    .fontWeight(.semibold)
            }
            Spacer()
            Button {
                Task { await model.refreshSerial() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 18))
            }
            .disabled(model.busy)
            Button {
                UIPasteboard.general.string = model.serial
            } label: {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 18))
            }
            .disabled(model.serial.isEmpty)
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Log

    private var logCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Log")
                .font(.caption)
                .foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    if model.log.isEmpty {
                        Text("No logs yet…")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    } else {
                        ForEach(Array(model.log.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(size: 12, design: .monospaced))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
            .frame(minHeight: 120, maxHeight: 200)
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Notice

    private func noticeCard(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text(text)
                    .font(.footnote)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            // The pairing code, when the device is waiting for one. Shown large
            // and monospaced so it can be read across a desk.
            if let pin = model.pin {
                HStack {
                    Text("PIN")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(pin)
                        .font(.system(size: 28, weight: .bold, design: .monospaced))
                        .tracking(4)
                    Spacer()
                    Button {
                        UIPasteboard.general.string = pin
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 18))
                    }
                }
                .padding(.top, 4)
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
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
                Text(model.busy ? "Processing…" : "Do Hide")
                    .fontWeight(.semibold)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
        }
        .buttonStyle(.borderedProminent)
        .disabled(model.busy || model.serial.isEmpty)
    }

    // MARK: - Footer

    private var footer: some View {
        VStack(spacing: 4) {
            Link("Contact: @idevice_channel1",
                 destination: URL(string: "https://t.me/idevice_channel1")!)
                .font(.footnote)
            Link("www.idevicepro.ru",
                 destination: URL(string: "https://www.idevicepro.ru")!)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.bottom, 8)
    }

    // MARK: - Helpers

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            Spacer()
            Text(value.isEmpty ? "—" : value).font(.subheadline)
        }
        .padding(.vertical, 10)
    }

    private var divider: some View {
        Divider()
    }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
