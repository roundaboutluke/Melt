//
//  AppNavigationState.swift
//  Ice
//

import Combine

/// The model for app-wide navigation.
@MainActor
final class AppNavigationState: ObservableObject {
    @Published var isAppFrontmost = false
    @Published var isSettingsPresented = false
    @Published var isIceBarPresented = false
    @Published var isSearchPresented = false
    @Published var settingsNavigationIdentifier: SettingsNavigationIdentifier = .general

    /// A Boolean value that indicates whether any part of the interface that
    /// displays menu bar items is visible.
    var isShowingItems: Bool {
        isSettingsPresented || isIceBarPresented || isSearchPresented
    }
}
