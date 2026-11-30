//
//  SettingsView.swift
//  MyLife
//

import SwiftUI

struct SettingsView: View {
    @AppStorage("appearanceMode") private var appearanceModeRaw: String = AppearanceMode.system.rawValue
    @Environment(AuthService.self) private var auth

    var body: some View {
        Form {
            Section {
                switch auth.state {
                case .signedIn:
                    Label("Signed in", systemImage: "checkmark.seal.fill")
                        .foregroundStyle(AppColors.positive)
                    Button("Sign Out", role: .destructive) {
                        Task { await auth.signOut() }
                    }
                case .signingIn:
                    HStack {
                        ProgressView()
                        Text("Signing in…")
                    }
                case .signedOut:
                    Button("Sign In") {
                        Task { await auth.signIn() }
                    }
                }
                if let error = auth.lastError {
                    Text(error)
                        .font(AppTypography.caption)
                        .foregroundStyle(AppColors.negative)
                }
            } header: {
                Text("Account")
            } footer: {
                Text("Uses your Negentropix sign-in. Bank notifications sent with the Report Transaction shortcut need you to be signed in here.")
            }

            Section("Appearance") {
                Picker("Appearance", selection: $appearanceModeRaw) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Text(mode.label).tag(mode.rawValue)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
        }
        .navigationTitle("Settings")
    }
}

#Preview {
    NavigationStack {
        SettingsView()
    }
    .environment(AuthService.shared)
}
