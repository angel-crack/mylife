//
//  AppConfig.swift
//  MyLife (app and widgets)
//
//  Where the app talks to. The Auth0 values belong to the "MyLife iOS" Native
//  application in the shared Negentropix tenant; a Native client ID is not a secret.
//

import Foundation

nonisolated enum AppConfig {
    static let apiBase = URL(string: "https://life.negentropix.app")!
    static let auth0Domain = "dev-xc2ob42ujd1uxovv.us.auth0.com"
    static let auth0ClientId = "fZQIhAU2mjrql5oR2ehkl01dkPMzBrgd"
    static let auth0Audience = "https://life.negentropix.app"
    /// Lowercased bundle id: Auth0 compares callback URLs as exact strings.
    static let callbackScheme = "com.aubarnes.mylife"

    /// Auth0's recommended iOS callback: <bundle id>://<domain>/ios/<bundle id>/callback
    static var callbackURL: URL {
        URL(string: "\(callbackScheme)://\(auth0Domain)/ios/\(callbackScheme)/callback")!
    }
}
