#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import "../headers/IconHeaders.h"
#import "CIPreferences.h"
#import "CIconProcessor.h"
#import "CIHomeEditor.h"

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
            accentColor = [UIColor whiteColor];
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

static void CIReloadSingleIcon(SBIcon *icon) {
    if (!icon) return;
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

static void CIRefreshIcons(BOOL visibleOnly) {
    void (^refresh)(void) = ^{
        [[CIconProcessor sharedProcessor] clearCache];
        Class clockCls = NSClassFromString(@"SBClockApplicationIconImageView");

        if (visibleOnly) {
            if (gTrackedIconViews) {
                NSMutableSet *reloadedIcons = [NSMutableSet set];
                for (SBIconImageView *iv in [gTrackedIconViews allObjects]) {
                    if (!iv.window || iv.hidden || iv.alpha < 0.01f) continue;
                    SBIcon *icon = iv.icon;
                    if (icon && ![reloadedIcons containsObject:icon]) {
                        [reloadedIcons addObject:icon];
                        CIReloadSingleIcon(icon);
                    }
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
            return;
        }

        Class ctrlCls = NSClassFromString(@"SBIconController");
        if (ctrlCls && [ctrlCls respondsToSelector:@selector(sharedInstance)]) {
            id ctrl = [ctrlCls sharedInstance];
            if (ctrl && [ctrl respondsToSelector:@selector(model)]) {
                id model = [ctrl model];
                if (model && [model respondsToSelector:@selector(leafIcons)]) {
                    NSArray *icons = [model leafIcons];
                    for (SBIcon *icon in icons) {
                        CIReloadSingleIcon(icon);
                    }
                }
            }
        }

        if (gTrackedIconViews) {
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

%hook SBIconController

- (void)setIsEditing:(BOOL)editing {
    %orig;
    BOOL actualEditing = [self respondsToSelector:@selector(isEditing)] ? [self isEditing] : editing;
    [[CIHomeEditorManager sharedManager] setHomeEditingActive:actualEditing];
}

- (void)setIsEditing:(BOOL)editing animated:(BOOL)animated {
    %orig;
    BOOL actualEditing = [self respondsToSelector:@selector(isEditing)] ? [self isEditing] : editing;
    [[CIHomeEditorManager sharedManager] setHomeEditingActive:actualEditing];
}

- (void)setIsEditing:(BOOL)editing withFeedbackBehavior:(id)behavior {
    %orig;
    BOOL actualEditing = [self respondsToSelector:@selector(isEditing)] ? [self isEditing] : editing;
    [[CIHomeEditorManager sharedManager] setHomeEditingActive:actualEditing];
}

%end

%hook SBApplicationIcon

- (UIImage *)generateIconImage:(int)format {
    UIImage *orig = %orig;
    CIPreferences *prefs = [CIPreferences sharedPreferences];
    if (!prefs.enabled || !orig) {
        return orig;
    }

    // Always let SBCalendarApplicationIcon's own hook handle the final composited Calendar image
    // so [super generateIconImage:] doesn't alter its blank canvas before the date is drawn!
    Class calCls = NSClassFromString(@"SBCalendarApplicationIcon");
    if (calCls && [self isKindOfClass:calCls]) {
        return orig;
    }

    NSString *key = [NSString stringWithFormat:@"sb_gen_%@_%d", CIBundleIDForIcon(self), format];
    return [[CIconProcessor sharedProcessor] processedImageFromImage:orig
                                                            cacheKey:key
                                                         preferences:prefs
                                                  ensureSquircleMask:YES];
}

- (UIImage *)getUnmaskedIconImage:(int)format {
    UIImage *orig = %orig;
    CIPreferences *prefs = [CIPreferences sharedPreferences];
    if (!prefs.enabled || !orig) {
        return orig;
    }

    // Never alter SBCalendarApplicationIcon's raw unmasked base bitmap so SpringBoard's
    // live Calendar renderer & squircle masking never lose rounded corners!
    Class calCls = NSClassFromString(@"SBCalendarApplicationIcon");
    if (calCls && [self isKindOfClass:calCls]) {
        return orig;
    }

    NSString *key = [NSString stringWithFormat:@"sb_unm_%@_%d", CIBundleIDForIcon(self), format];
    return [[CIconProcessor sharedProcessor] processedImageFromImage:orig
                                                            cacheKey:key
                                                         preferences:prefs
                                                  ensureSquircleMask:NO];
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
    return [[CIconProcessor sharedProcessor] processedImageFromImage:orig
                                                            cacheKey:key
                                                         preferences:prefs
                                                  ensureSquircleMask:YES];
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
    return [[CIconProcessor sharedProcessor] processedImageFromImage:orig
                                                            cacheKey:key
                                                         preferences:prefs
                                                  ensureSquircleMask:YES];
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

    // Do not intercept raw unmasked format requests (format >= 10) for Calendar so its
    // live composited icon keeps its proper iOS squircle mask.
    if (format >= 10 && [bundleIdentifier isEqualToString:@"com.apple.mobilecal"]) {
        return orig;
    }

    NSString *key = [NSString stringWithFormat:@"ui_%@_%d_%.0f", bundleIdentifier, format, (double)scale];
    return [[CIconProcessor sharedProcessor] processedImageFromImage:orig
                                                            cacheKey:key
                                                         preferences:prefs
                                                  ensureSquircleMask:(format < 10)];
}

%end

%end

#pragma mark - Constructor

%ctor {
    @autoreleasepool {
        [CIPreferences sharedPreferences];
        [CIconProcessor sharedProcessor];

        if (NSClassFromString(@"SBIconController") != Nil) {
            CIHomeEditorManager *editor = [CIHomeEditorManager sharedManager];
            editor.onRefreshIcons = ^(BOOL visibleOnly) {
                CIRefreshIcons(visibleOnly);
            };
        }

        [[NSNotificationCenter defaultCenter] addObserverForName:kCIPrefsDidReloadLocalNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification *note) {
                                                          [[CIHomeEditorManager sharedManager] syncFromPreferences];
                                                          CIRefreshIcons(NO);
                                                      }];

        if (NSClassFromString(@"SBIconImageView") != Nil) {
            %init(SpringBoardHooks);
        }
        if ([UIImage respondsToSelector:@selector(_applicationIconImageForBundleIdentifier:format:scale:)]) {
            %init(UIKitIconHooks);
        }

        NSLog(@"[Paint] Initialized v1.1.0 (iOS %@, SB=%d, mode=%ld)",
              [[UIDevice currentDevice] systemVersion],
              NSClassFromString(@"SBIconImageView") != Nil,
              (long)[CIPreferences sharedPreferences].mode);
    }
}
