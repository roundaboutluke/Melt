//
//  MenuBarRestriction.h
//  Melt
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Limits which items macOS draws in the menu bar.
///
/// Items are normally hidden by a `SectionDivider`, which has to be to the
/// right of them. That isn't possible for the clock and Control Center, as
/// macOS doesn't allow them to be moved. They take the mechanism macOS uses
/// itself to lock down the menu bar during exams: `MBAssessmentModeAssertion`,
/// in the private MenuBarClientCore framework. It takes a list of what is
/// *allowed*, and hides everything else, including some indicators of macOS.
///
/// The restriction is tied to this process. If the app quits or crashes, macOS
/// drops it and every item comes back, so nothing can end up lost.
///
/// This is private API. Every use is checked at runtime, and exceptions are
/// caught, so if a macOS update changes it, hiding stops working but the app
/// keeps running with all items visible.
///
/// The approach was first worked out by the Thaw project, and published by
/// Floe (https://github.com/ovidijusr/floe). Both are licensed under GPL-3.0.
@interface MenuBarRestriction : NSObject

/// Whether this version of macOS has the required API.
@property (class, readonly) BOOL isSupported;

/// Activates a restriction. Returns `nil` if that is not possible.
///
/// - Parameters:
///   - bundleIDs: The apps whose items are allowed.
///   - systemItems: Raw values of the Apple items that are allowed.
///   - completion: Called on the main queue with the outcome.
- (nullable instancetype)initAllowingBundleIDs:(NSArray<NSString *> *)bundleIDs
                                   systemItems:(NSArray<NSNumber *> *)systemItems
                                    completion:(void (^)(NSError *_Nullable error))completion;

- (instancetype)init NS_UNAVAILABLE;

/// Lifts the restriction.
- (void)invalidate;

@end

NS_ASSUME_NONNULL_END
