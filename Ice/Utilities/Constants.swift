//
//  Constants.swift
//  Ice
//

import Foundation

enum Constants {
    // swiftlint:disable force_unwrapping

    /// The version string in the app's bundle.
    static let versionString = Bundle.main.versionString!

    /// The build string in the app's bundle.
    static let buildString = Bundle.main.buildString!

    /// The user-readable copyright string in the app's bundle.
    static let copyrightString = Bundle.main.copyrightString!

    /// The app's bundle identifier.
    static let bundleIdentifier = Bundle.main.bundleIdentifier!

    /// The app's display name.
    static let displayName = Bundle.main.displayName!

    /// The URL of the project.
    static let projectURL = URL(string: "https://github.com/roundaboutluke/Melt")!

    /// The GitHub username of the project's maintainer.
    static let maintainerName = "roundaboutluke"

    /// The URL of the maintainer's GitHub profile.
    static let maintainerURL = URL(string: "https://github.com/\(maintainerName)")!

    /// The URL of Ice, which the project is based on.
    static let iceURL = URL(string: "https://github.com/jordanbaird/Ice")!

    /// The URL to download new versions from.
    static let releasesURL = projectURL.appending(path: "releases")

    // swiftlint:enable force_unwrapping
}
