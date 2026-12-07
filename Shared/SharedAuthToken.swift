//
//  SharedAuthToken.swift
//  MyLife (app and widgets)
//
//  The app's current access token, shared with the widgets through the App
//  Group's keychain so a habit tapped in a widget reaches the server right away.
//  Only the short-lived access token: the refresh token stays with the app (it
//  rotates, and two processes refreshing it would sign the app out).
//

import Foundation
import Security

nonisolated enum SharedAuthToken {
    private static let service = "com.aubarnes.mylife.shared-access"
    private static let account = "access"

    private struct Stored: Codable {
        let token: String
        let expiry: Date
    }

    private static var base: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessGroup as String: AppGroup.identifier,
        ]
    }

    static func save(_ token: String, expiry: Date) {
        SecItemDelete(base as CFDictionary)
        guard let data = try? JSONEncoder().encode(Stored(token: token, expiry: expiry)) else { return }
        var add = base
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }

    static func clear() {
        SecItemDelete(base as CFDictionary)
    }

    /// The token if it's good for at least another minute.
    static func valid() -> String? {
        var query = base
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess, let data = out as? Data,
              let stored = try? JSONDecoder().decode(Stored.self, from: data),
              stored.expiry > Date().addingTimeInterval(60) else { return nil }
        return stored.token
    }
}

/// Posted by the widgets after a tap so a running app saves it right away.
nonisolated enum HabitTapSignal {
    static let name = "com.aubarnes.mylife.habit-tapped"

    static func post() {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(name as CFString), nil, nil, true)
    }
}
