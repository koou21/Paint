#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import "../headers/IconHeaders.h"
#import "CIPreferences.h"
#import "CIconProcessor.h"

#pragma mark - Helpers & Live Registry

static NSHashTable *gTrackedIconViews = nil;

static id CIGetObjectIvar(id obj, const char *ivarName) {
    if (!obj || !ivarName) return nil;
    Ivar ivar = class_getInstanceVariable(object_getClass(obj), ivarName);
    if (!ivar) return nil;
    CFTypeRef *slot = (CFTypeRef *)((uint8_t *)(__bridge void *)obj + ivar_getOffset(ivar));
    return (__bridge id)(*slot);
}

static void CIRegisterIconView(id iconView) {
    if (!iconView) return;
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            CIRegisterIconView(iconView);
        });
        return;
    }
    if (!gTrackedIconViews) {
        gTrackedIconViews = [NSHashTable weakObjectsHashTable];
    }
    [gTrackedIconViews addObject:iconView];
}

static NSString *CIBundleIDForIcon(SBIcon *icon) {
    if (!icon) return @"unknown";
    if ([icon respondsToSelector:@selector(applicationBundleID)]) {
        NSString *bid = [icon applicationBundleID];
        if (bid.length > 0) return bid;
    }
    if ([icon respondsToSelector:@selector(leafIdentifier)]) {
        NSString *lid = [icon leafIdentifier];
        if (lid.length > 0) return lid;
    }
    return [NSString stringWithFormat:@"icon_%p", icon];
}

static const void *kCIClockThemedKey = &kCIClockThemedKey;

static void CIUpdateClockHandsForView(id clockView) {
    if (!clockView) return;
    CIPreferences *prefs = [CIPreferences sharedPreferences];
    BOOL shouldTheme = (prefs.enabled && prefs.themeLiveIcons);
    BOOL wasThemed = [objc_getAssociatedObject(clockView, kCIClockThemedKey) boolValue];
    if (!shouldTheme && !wasThemed) {
        return;
    }

    CALayer *hours = CIGetObjectIvar(clockView, "_hours");
    CALayer *minutes = CIGetObjectIvar(clockView, "_minutes");
    CALayer *seconds = CIGetObjectIvar(clockView, "_seconds");
    CALayer *blackDot = CIGetObjectIvar(clockView, "_blackDot");
    CALayer *redDot = CIGetObjectIvar(clockView, "_redDot");

    UIColor *handColor = nil;
    UIColor *accentColor = nil;

    if (!shouldTheme) {
        handColor = [UIColor blackColor];
        accentColor = [UIColor colorWithRed:1.0f green:0.23f blue:0.19f alpha:1.0f];
        objc_setAssociatedObject(clockView, kCIClockThemedKey, @NO, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else {
        objc_setAssociatedObject(clockView, kCIClockThemedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (prefs.mode == CIIconModeDark) {
            handColor = [UIColor colorWithWhite:0.94f alpha:1.0f];
            accentColor = [UIColor colorWithRed:1.0f green:0.58f blue:0.0f alpha:1.0f];
        } else if (prefs.mode == CIIconModeTinted) {
            handColor = [prefs resolvedTintColor];
            accentColor = [prefs resolvedTintColor];
        } else {
            handColor = [UIColor colorWithWhite:0.12f alpha:1.0f];
            accentColor = [UIColor colorWithRed:0.85f green:0.20f blue:0.16f alpha:1.0f];
        }
    }

    if ([hours isKindOfClass:[CALayer class]]) hours.backgroundColor = handColor.CGColor;
    if ([minutes isKindOfClass:[CALayer class]]) minutes.backgroundColor = handColor.CGColor;
    if ([blackDot isKindOfClass:[CALayer class]]) blackDot.backgroundColor = handColor.CGColor;
    if ([seconds isKindOfClass:[CALayer class]]) seconds.backgroundColor = accentColor.CGColor;
    if ([redDot isKindOfClass:[CALayer class]]) redDot.backgroundColor = accentColor.CGColor;
}

static void CIRefreshAllIcons(void) {
    void (^refresh)(void) = ^{
        [[CIconProcessor sharedProcessor] clearCache];

        Class ctrlCls = NSClassFromString(@"SBIconController");
        if (ctrlCls && [ctrlCls respondsToSelector:@selector(sharedInstance)]) {
            id ctrl = [ctrlCls sharedInstance];
            if (ctrl && [ctrl respondsToSelector:@selector(model)]) {
                id model = [ctrl model];
                if (model && [model respondsToSelector:@selector(leafIcons)]) {
                    NSArray *icons = [model leafIcons];
                    for (SBIcon *icon in icons) {
                        if ([icon respondsToSelector:@selector(reloadIconImagePurgingImageCache:)]) {
                            [icon reloadIconImagePurgingImageCache:YES];
                        } else {
                            if ([icon respondsToSelector:@selector(purgeCachedImages)]) {
                                [icon purgeCachedImages];
                            }
                            if ([icon respondsToSelector:@selector(reloadIconImage)]) {
                                [icon reloadIconImage];
                            }
                        }
                    }
                }
            }
        }

        if (gTrackedIconViews) {
            Class clockCls = NSClassFromString(@"SBClockApplicationIconImageView");
            for (SBIconImageView *iv in [gTrackedIconViews allObjects]) {
                if ([iv respondsToSelector:@selector(_clearCachedImages)]) {
                    [iv _clearCachedImages];
                }
                if ([iv respondsToSelector:@selector(updateImageAnimated:)]) {
                    [iv updateImageAnimated:NO];
                }
                if (clockCls && [iv isKindOfClass:clockCls]) {
                    CIUpdateClockHandsForView(iv);
                }
            }
        }
    };

    if ([NSThread isMainThread]) {
        refresh();
    } else {
        dispatch_async(dispatch_get_main_queue(), refresh);
    }
}

#pragma mark - SpringBoard Hooks

%group SpringBoardHooks

%hook SBApplicationIcon

- (UIImage *)generateIconImage:(int)format {
    UIImage *orig = %orig;
    CIPreferences *prefs = [CIPreferences sharedPreferences];
    if (!prefs.enabled || !orig) {
        return orig;
    }

    Class calCls = NSClassFromString(@"SBCalendarApplicationIcon");
    if (calCls && [self isKindOfClass:calCls] && !prefs.themeLiveIcons) {
        return orig;
    }

    NSString *key = [NSString stringWithFormat:@"sb_gen_%@_%d", CIBundleIDForIcon(self), format];
    return [[CIconProcessor sharedProcessor] processedImageFromImage:orig cacheKey:key preferences:prefs];
}

- (UIImage *)getUnmaskedIconImage:(int)format {
    UIImage *orig = %orig;
    CIPreferences *prefs = [CIPreferences sharedPreferences];
    if (!prefs.enabled || !orig) {
        return orig;
    }

    Class calCls = NSClassFromString(@"SBCalendarApplicationIcon");
    if (calCls && [self isKindOfClass:calCls] && !prefs.themeLiveIcons) {
        return orig;
    }

    NSString *key = [NSString stringWithFormat:@"sb_unm_%@_%d", CIBundleIDForIcon(self), format];
    return [[CIconProcessor sharedProcessor] processedImageFromImage:orig cacheKey:key preferences:prefs];
}

%end

%hook SBCalendarApplicationIcon

- (UIImage *)generateIconImage:(int)format {
    UIImage *orig = %orig;
    CIPreferences *prefs = [CIPreferences sharedPreferences];
    if (!prefs.enabled || !prefs.themeLiveIcons || !orig) {
        return orig;
    }
    NSString *key = [NSString stringWithFormat:@"sb_cal_%d", format];
    return [[CIconProcessor sharedProcessor] processedImageFromImage:orig cacheKey:key preferences:prefs];
}

- (UIImage *)getUnmaskedIconImage:(int)format {
    UIImage *orig = %orig;
    CIPreferences *prefs = [CIPreferences sharedPreferences];
    if (!prefs.enabled || !prefs.themeLiveIcons || !orig) {
        return orig;
    }
    NSString *key = [NSString stringWithFormat:@"sb_cal_unm_%d", format];
    return [[CIconProcessor sharedProcessor] processedImageFromImage:orig cacheKey:key preferences:prefs];
}

%end

%hook SBIconImageView

- (void)didMoveToWindow {
    %orig;
    if (self.window) {
        CIRegisterIconView(self);
    }
}

- (UIImage *)contentsImage {
    UIImage *orig = %orig;
    CIPreferences *prefs = [CIPreferences sharedPreferences];
    if (!prefs.enabled || !orig) {
        return orig;
    }

    Class folderCls = NSClassFromString(@"SBFolderIconImageView");
    if (folderCls && [self isKindOfClass:folderCls]) {
        return orig;
    }

    Class clockCls = NSClassFromString(@"SBClockApplicationIconImageView");
    if (clockCls && [self isKindOfClass:clockCls] && !prefs.themeLiveIcons) {
        return orig;
    }

    if ([[CIconProcessor sharedProcessor] isImageAlreadyProcessed:orig forRevision:prefs.revision]) {
        return orig;
    }

    NSString *key = [NSString stringWithFormat:@"iv_%@_%p", CIBundleIDForIcon(self.icon), orig];
    return [[CIconProcessor sharedProcessor] processedImageFromImage:orig cacheKey:key preferences:prefs];
}

%end

%hook SBClockApplicationIconImageView

- (void)layoutSubviews {
    %orig;
    CIUpdateClockHandsForView(self);
}

- (void)updateImageAnimated:(BOOL)animated {
    %orig;
    CIUpdateClockHandsForView(self);
}

%end

%end

#pragma mark - System UIImage Icon Hook (Spotlight / Switcher / Settings)

%group UIKitIconHooks

%hook UIImage

+ (UIImage *)_applicationIconImageForBundleIdentifier:(NSString *)bundleIdentifier
                                               format:(int)format
                                                scale:(CGFloat)scale {
    UIImage *orig = %orig;
    CIPreferences *prefs = [CIPreferences sharedPreferences];
    if (!prefs.enabled || !prefs.themeSystemSurfaces || !orig || bundleIdentifier.length == 0) {
        return orig;
    }

    // Only apply to standard app icon formats (skip tiny 0/1 settings table icons if unwanted? Actually format 0 is 29pt Settings icon, format 2 is 60pt Home icon, format 10 is Switcher/Spotlight)
    // Apply cleanly to all standard app icons including Spotlight, App Switcher, and Notifications!
    NSString *key = [NSString stringWithFormat:@"ui_%@_%d_%.0f", bundleIdentifier, format, (double)scale];
    return [[CIconProcessor sharedProcessor] processedImageFromImage:orig cacheKey:key preferences:prefs];
}

%end

%end

#pragma mark - Constructor

%ctor {
    @autoreleasepool {
        [CIPreferences sharedPreferences];
        [CIconProcessor sharedProcessor];

        [[NSNotificationCenter defaultCenter] addObserverForName:kCIPrefsDidReloadLocalNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification *note) {
                                                          CIRefreshAllIcons();
                                                      }];

        if (NSClassFromString(@"SBIconImageView") != Nil) {
            %init(SpringBoardHooks);
        }
        if ([UIImage respondsToSelector:@selector(_applicationIconImageForBundleIdentifier:format:scale:)]) {
            %init(UIKitIconHooks);
        }

        NSLog(@"[Paint] Initialized (iOS %@, SB=%d, mode=%ld)",
              [[UIDevice currentDevice] systemVersion],
              NSClassFromString(@"SBIconImageView") != Nil,
              (long)[CIPreferences sharedPreferences].mode);
    }
}
