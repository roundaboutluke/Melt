//
//  VisibilityController.swift
//  Melt
//

import Foundation
import MeltCore
import OSLog

/// Makes the menu bar match a ``VisibilityPlan``.
@MainActor
final class VisibilityController {
    private let logger = Logger(category: "VisibilityController")

    /// The plan in effect, or `nil` if nothing is being hidden.
    private(set) var currentPlan: VisibilityPlan?

    private var restriction: MenuBarRestriction?

    /// A plan that macOS rejected. It isn't tried again until the plan changes,
    /// as retrying the same thing would only make the menu bar flicker.
    private var rejectedPlan: VisibilityPlan?

    /// A Boolean value that indicates whether macOS rejected the last plan.
    var wasRejected: Bool {
        rejectedPlan != nil
    }

    /// Applies a plan. Pass `nil` to show everything.
    ///
    /// - Returns: Whether the menu bar was changed.
    @discardableResult
    func apply(_ plan: VisibilityPlan?) -> Bool {
        guard let plan else {
            rejectedPlan = nil
            guard restriction != nil else {
                return false
            }
            logger.debug("Showing all items")
            restriction?.invalidate()
            restriction = nil
            currentPlan = nil
            return true
        }

        guard plan.requiresUpdate(from: currentPlan), plan != rejectedPlan else {
            return false
        }

        logger.debug("Hiding \(plan.concealed.map(\.description).sorted(), privacy: .public)")

        // The newest restriction wins. Keep the previous one for a moment, as
        // macOS briefly shows all items if there is a gap between the two.
        if let previous = restriction {
            Task {
                try? await Task.sleep(for: .milliseconds(100))
                previous.invalidate()
            }
        }

        let new = MenuBarRestriction(
            allowingBundleIDs: plan.allowedBundleIDs.sorted(),
            systemItems: plan.allowedSystemItems.map { NSNumber(value: $0.rawValue) }
        ) { [weak self] error in
            guard let self, let error, currentPlan == plan else {
                return
            }
            reject(plan, reason: error.localizedDescription)
        }

        restriction = new
        currentPlan = plan
        if new == nil {
            reject(plan, reason: "Not supported by this version of macOS")
        }
        return true
    }

    private func reject(_ plan: VisibilityPlan, reason: String) {
        logger.error("macOS rejected the restriction: \(reason, privacy: .public)")
        restriction?.invalidate()
        restriction = nil
        currentPlan = nil
        rejectedPlan = plan
    }
}
