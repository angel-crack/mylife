//
//  MyLifeApp.swift
//  MyLife
//
//  Created by Angel Ubarnes on 2/09/26.
//

import SwiftUI

// SwiftData persistence (local storage of Events, Transactions, etc.) will be
// wired up here in a later step. The app runs entirely on mock data for now.
@main
struct MyLifeApp: App {
    var body: some Scene {
        WindowGroup {
            RootTabView()
        }
    }
}
