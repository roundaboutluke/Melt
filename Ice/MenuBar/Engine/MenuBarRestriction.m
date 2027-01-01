//
//  MenuBarRestriction.m
//  Melt
//

#import "MenuBarRestriction.h"
#import <dlfcn.h>

// Declarations of the private interfaces, for the compiler's benefit only.
// The classes are looked up by name at runtime.
@protocol MeltAssessmentModeConfiguration
- (instancetype)initWithAllowedSystemItems:(NSArray<NSNumber *> *)systemItems
                  allowedBundleIdentifiers:(NSArray<NSString *> *)bundleIdentifiers;
@end

@protocol MeltAssessmentModeAssertion
- (void)activateWithConfiguration:(id)configuration
                completionHandler:(void (^)(NSError *_Nullable error))completionHandler;
- (void)invalidate;
@end

@implementation MenuBarRestriction {
    id<MeltAssessmentModeAssertion> _assertion;
}

+ (Class)configurationClass {
    return NSClassFromString(@"MBAssessmentModeConfiguration");
}

+ (Class)assertionClass {
    return NSClassFromString(@"MBAssessmentModeAssertion");
}

+ (BOOL)isSupported {
    static BOOL isSupported;
    static dispatch_once_t token;
    dispatch_once(&token, ^{
        dlopen("/System/Library/PrivateFrameworks/MenuBarClientCore.framework/MenuBarClientCore", RTLD_NOW);
        isSupported =
            [self.configurationClass instancesRespondToSelector:@selector(initWithAllowedSystemItems:allowedBundleIdentifiers:)] &&
            [self.assertionClass instancesRespondToSelector:@selector(activateWithConfiguration:completionHandler:)] &&
            [self.assertionClass instancesRespondToSelector:@selector(invalidate)];
    });
    return isSupported;
}

- (nullable instancetype)initAllowingBundleIDs:(NSArray<NSString *> *)bundleIDs
                                   systemItems:(NSArray<NSNumber *> *)systemItems
                                    completion:(void (^)(NSError *_Nullable))completion {
    self = [super init];
    if (!self || !MenuBarRestriction.isSupported) {
        return nil;
    }
    @try {
        id configuration = [(id<MeltAssessmentModeConfiguration>)[MenuBarRestriction.configurationClass alloc]
            initWithAllowedSystemItems:systemItems
              allowedBundleIdentifiers:bundleIDs];
        _assertion = [[MenuBarRestriction.assertionClass alloc] init];
        if (!configuration || !_assertion) {
            return nil;
        }
        [_assertion activateWithConfiguration:configuration completionHandler:^(NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(error);
            });
        }];
    } @catch (NSException *exception) {
        NSLog(@"Menu bar restriction failed: %@", exception);
        return nil;
    }
    return self;
}

- (void)invalidate {
    @try {
        [_assertion invalidate];
    } @catch (NSException *exception) {
        NSLog(@"Lifting the menu bar restriction failed: %@", exception);
    }
    _assertion = nil;
}

- (void)dealloc {
    [self invalidate];
}

@end
