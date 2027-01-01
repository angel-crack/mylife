//
//  AppLock.swift
//  MyLife
//
//  Asks for Face ID (or the iPhone's code) to open Dawn. The cover is its own
//  window, so it also hides sheets and what the app switcher shows. Widgets,
//  shortcuts and bank messages keep working while it's locked.
//

import LocalAuthentication
import SwiftUI
import UIKit

@Observable
final class AppLock {
    static let shared = AppLock()

    private(set) var isOn = UserDefaults.standard.bool(forKey: AppSettings.Key.appLock)
    private(set) var isLocked = false
    var error: String?

    @ObservationIgnored private var window: UIWindow?
    @ObservationIgnored private var leftAt: Date?
    @ObservationIgnored private var isAsking = false
    /// The prompt appears by itself once; after cancelling, only with the button.
    @ObservationIgnored private var wasAsked = false

    private init() { isLocked = isOn }

    /// Proves it works before turning it on (or off).
    func set(_ on: Bool) async {
        guard on != isOn, await authenticate(on ? tr("Turn on the lock") : tr("Turn off the lock")) else { return }
        isOn = on
        UserDefaults.standard.set(on, forKey: AppSettings.Key.appLock)
    }

    func sceneChanged(_ phase: ScenePhase) {
        guard isOn else { return }
        switch phase {
        case .background:
            if leftAt == nil { leftAt = Date() }
            cover()
        case .active:
            if let leftAt, Date().timeIntervalSince(leftAt) >= Double(UserDefaults.standard.integer(forKey: AppSettings.Key.appLockDelay)) {
                isLocked = true
                wasAsked = false
            }
            leftAt = nil
            guard isLocked else { return uncover() }
            cover()
            if !wasAsked { Task { await unlock() } }
        default: break
        }
    }

    func unlock() async {
        wasAsked = true
        guard await authenticate(tr("Open Dawn")) else { return }
        isLocked = false
        uncover()
    }

    private func authenticate(_ reason: String) async -> Bool {
        guard !isAsking else { return false }
        isAsking = true
        defer { isAsking = false }
        error = nil
        do {
            // Falls back to the iPhone's code, so a failed Face ID never locks you out.
            return try await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        } catch let e as LAError where [.userCancel, .systemCancel, .appCancel].contains(e.code) {
            return false
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    private func cover() {
        guard window == nil, let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.rootViewController = UIHostingController(rootView: LockedView())
        window.isHidden = false
        self.window = window
    }

    private func uncover() {
        window?.isHidden = true
        window = nil
    }
}

struct LockedView: View {
    private let lock = AppLock.shared

    var body: some View {
        VStack(spacing: AppSpacing.lg) {
            Image(systemName: "sun.horizon.fill").font(.system(size: 56)).foregroundStyle(AppColors.sun)
            Text("Dawn").font(.largeTitle.bold())
            if lock.isLocked {
                Button("Unlock") { Task { await lock.unlock() } }
                    .buttonStyle(.bordered)
                    .tint(.white)
                    .controlSize(.large)
                if let error = lock.error { Text(error).font(AppTypography.caption).multilineTextAlignment(.center) }
            }
        }
        .foregroundStyle(.white)
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DawnColors.sky(Date()).ignoresSafeArea())
    }
}
