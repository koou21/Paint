#import "CIPreferences.h"
#import <CoreFoundation/CoreFoundation.h>
#import <math.h>

NSString * const kCIPrefsDomain = @"com.koou21.paint";
NSString * const kCIPrefsChangedNotification = @"com.koou21.paint/prefsChanged";
NSString * const kCIPrefsDidReloadLocalNotification = @"CIPrefsDidReloadLocalNotification";

static NSString * const kCIPrefsPlistPath = @"/var/mobile/Library/Preferences/com.koou21.paint.plist";

static void CIPreferencesDarwinCallback(CFNotificationCenterRef center,
                                        void *observer,
                                        CFStringRef name,
                                        const void *object,
                                        CFDictionaryRef userInfo) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[CIPreferences sharedPreferences] reload];
        [[NSNotificationCenter defaultCenter] postNotificationName:kCIPrefsDidReloadLocalNotification object:nil];
    });
}

@interface CIPreferences ()
@property (nonatomic, assign, readwrite) BOOL enabled;
@property (nonatomic, assign, readwrite) CIIconMode mode;
@property (nonatomic, assign, readwrite) CITintPreset tintPreset;
@property (nonatomic, assign, readwrite) CGFloat tintRed;
@property (nonatomic, assign, readwrite) CGFloat tintGreen;
@property (nonatomic, assign, readwrite) CGFloat tintBlue;
@property (nonatomic, assign, readwrite) CGFloat tintStrength;
@property (nonatomic, assign, readwrite) BOOL darkenComplexIcons;
@property (nonatomic, assign, readwrite) BOOL subtleBrandGlow;
@property (nonatomic, assign, readwrite) CGFloat darknessIntensity;
@property (nonatomic, assign, readwrite) BOOL themeLiveIcons;
@property (nonatomic, assign, readwrite) BOOL themeSystemSurfaces;
@property (nonatomic, assign, readwrite) BOOL showHomeEditor;
@property (nonatomic, assign, readwrite) NSUInteger revision;
@end

@implementation CIPreferences

+ (instancetype)sharedPreferences {
    static CIPreferences *shared = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        shared = [[self alloc] init];
    });
    return shared;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        [self reload];
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                        NULL,
                                        CIPreferencesDarwinCallback,
                                        (__bridge CFStringRef)kCIPrefsChangedNotification,
                                        NULL,
                                        CFNotificationSuspensionBehaviorDeliverImmediately);
    }
    return self;
}

- (id)_objectForKey:(NSString *)key fallbackDict:(NSDictionary *)fallbackDict {
    CFPropertyListRef value = CFPreferencesCopyAppValue((__bridge CFStringRef)key,
                                                        (__bridge CFStringRef)kCIPrefsDomain);
    if (value != NULL) {
        return CFBridgingRelease(value);
    }
    return fallbackDict[key];
}

- (BOOL)_boolForKey:(NSString *)key defaultValue:(BOOL)def fallbackDict:(NSDictionary *)fallback {
    id val = [self _objectForKey:key fallbackDict:fallback];
    return [val respondsToSelector:@selector(boolValue)] ? [val boolValue] : def;
}

- (NSInteger)_intForKey:(NSString *)key defaultValue:(NSInteger)def fallbackDict:(NSDictionary *)fallback {
    id val = [self _objectForKey:key fallbackDict:fallback];
    return [val respondsToSelector:@selector(integerValue)] ? [val integerValue] : def;
}

- (CGFloat)_floatForKey:(NSString *)key defaultValue:(CGFloat)def fallbackDict:(NSDictionary *)fallback {
    id val = [self _objectForKey:key fallbackDict:fallback];
    return [val respondsToSelector:@selector(doubleValue)] ? (CGFloat)[val doubleValue] : def;
}

static CGFloat CIClamp(CGFloat v, CGFloat lo, CGFloat hi) {
    if (v < lo) return lo;
    if (v > hi) return hi;
    return v;
}

- (void)reload {
    @synchronized (self) {
        CFPreferencesAppSynchronize((__bridge CFStringRef)kCIPrefsDomain);
        NSDictionary *fallback = [NSDictionary dictionaryWithContentsOfFile:kCIPrefsPlistPath];

        self.enabled = [self _boolForKey:@"enabled" defaultValue:YES fallbackDict:fallback];

        NSInteger modeRaw = [self _intForKey:@"mode" defaultValue:CIIconModeDark fallbackDict:fallback];
        if (modeRaw < CIIconModeDark || modeRaw > CIIconModeDimmed) {
            modeRaw = CIIconModeDark;
        }
        self.mode = (CIIconMode)modeRaw;

        NSInteger presetRaw = [self _intForKey:@"tintPreset" defaultValue:CITintPresetIOSBlue fallbackDict:fallback];
        if (presetRaw < CITintPresetCustom || presetRaw > CITintPresetSilver) {
            presetRaw = CITintPresetIOSBlue;
        }
        self.tintPreset = (CITintPreset)presetRaw;

        CGFloat r = [self _floatForKey:@"tintRed" defaultValue:64.0f fallbackDict:fallback];
        CGFloat g = [self _floatForKey:@"tintGreen" defaultValue:156.0f fallbackDict:fallback];
        CGFloat b = [self _floatForKey:@"tintBlue" defaultValue:255.0f fallbackDict:fallback];
        self.tintRed = CIClamp(r / 255.0f, 0.0f, 1.0f);
        self.tintGreen = CIClamp(g / 255.0f, 0.0f, 1.0f);
        self.tintBlue = CIClamp(b / 255.0f, 0.0f, 1.0f);

        self.tintStrength = CIClamp([self _floatForKey:@"tintStrength" defaultValue:0.92f fallbackDict:fallback], 0.40f, 1.0f);
        self.darkenComplexIcons = [self _boolForKey:@"darkenComplexIcons" defaultValue:YES fallbackDict:fallback];
        self.subtleBrandGlow = [self _boolForKey:@"subtleBrandGlow" defaultValue:YES fallbackDict:fallback];
        self.darknessIntensity = CIClamp([self _floatForKey:@"darknessIntensity" defaultValue:0.90f fallbackDict:fallback], 0.50f, 1.0f);

        self.themeLiveIcons = [self _boolForKey:@"themeLiveIcons" defaultValue:YES fallbackDict:fallback];
        self.themeSystemSurfaces = [self _boolForKey:@"themeSystemSurfaces" defaultValue:YES fallbackDict:fallback];
        self.showHomeEditor = [self _boolForKey:@"showHomeEditor" defaultValue:YES fallbackDict:fallback];
        self.revision += 1;
    }
}

- (void)applyLiveEnabled:(BOOL)enabled mode:(CIIconMode)mode persist:(BOOL)persist {
    @synchronized (self) {
        self.enabled = enabled;
        self.mode = mode;
        self.revision += 1;
    }
    if (persist) {
        [self persistCurrentPreferencesAndNotify:NO];
    }
}

- (void)applyLiveTintRed:(CGFloat)r green:(CGFloat)g blue:(CGFloat)b preset:(CITintPreset)preset persist:(BOOL)persist {
    @synchronized (self) {
        self.tintPreset = preset;
        if (preset == CITintPresetCustom) {
            self.tintRed = CIClamp(r, 0.0f, 1.0f);
            self.tintGreen = CIClamp(g, 0.0f, 1.0f);
            self.tintBlue = CIClamp(b, 0.0f, 1.0f);
        } else {
            CGFloat pr = 0.25f, pg = 0.61f, pb = 1.0f;
            [CIPreferences presetColor:preset red:&pr green:&pg blue:&pb];
            self.tintRed = pr;
            self.tintGreen = pg;
            self.tintBlue = pb;
        }
        self.revision += 1;
    }
    if (persist) {
        [self persistCurrentPreferencesAndNotify:NO];
    }
}

- (void)applyLiveTintStrength:(CGFloat)strength persist:(BOOL)persist {
    @synchronized (self) {
        self.tintStrength = CIClamp(strength, 0.40f, 1.0f);
        self.revision += 1;
    }
    if (persist) {
        [self persistCurrentPreferencesAndNotify:NO];
    }
}

- (void)applyLiveDarknessIntensity:(CGFloat)intensity persist:(BOOL)persist {
    @synchronized (self) {
        self.darknessIntensity = CIClamp(intensity, 0.50f, 1.0f);
        self.revision += 1;
    }
    if (persist) {
        [self persistCurrentPreferencesAndNotify:NO];
    }
}

- (void)persistCurrentPreferencesAndNotify:(BOOL)postDarwin {
    CFStringRef domain = (__bridge CFStringRef)kCIPrefsDomain;
    @synchronized (self) {
        CFPreferencesSetAppValue(CFSTR("enabled"), (__bridge CFPropertyListRef)@(self.enabled), domain);
        CFPreferencesSetAppValue(CFSTR("mode"), (__bridge CFPropertyListRef)@(self.mode), domain);
        CFPreferencesSetAppValue(CFSTR("tintPreset"), (__bridge CFPropertyListRef)@(self.tintPreset), domain);
        CFPreferencesSetAppValue(CFSTR("tintRed"), (__bridge CFPropertyListRef)@(round(self.tintRed * 255.0)), domain);
        CFPreferencesSetAppValue(CFSTR("tintGreen"), (__bridge CFPropertyListRef)@(round(self.tintGreen * 255.0)), domain);
        CFPreferencesSetAppValue(CFSTR("tintBlue"), (__bridge CFPropertyListRef)@(round(self.tintBlue * 255.0)), domain);
        CFPreferencesSetAppValue(CFSTR("tintStrength"), (__bridge CFPropertyListRef)@(self.tintStrength), domain);
        CFPreferencesSetAppValue(CFSTR("darknessIntensity"), (__bridge CFPropertyListRef)@(self.darknessIntensity), domain);
        CFPreferencesSetAppValue(CFSTR("showHomeEditor"), (__bridge CFPropertyListRef)@(self.showHomeEditor), domain);
        CFPreferencesAppSynchronize(domain);
    }
    if (postDarwin) {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             (__bridge CFStringRef)kCIPrefsChangedNotification,
                                             NULL, NULL, TRUE);
    }
}

- (void)resetToDefaults {
    CFStringRef domain = (__bridge CFStringRef)kCIPrefsDomain;
    NSArray *keys = @[
        @"enabled", @"mode", @"tintPreset",
        @"tintRed", @"tintGreen", @"tintBlue", @"tintStrength",
        @"darkenComplexIcons", @"subtleBrandGlow", @"darknessIntensity",
        @"themeLiveIcons", @"themeSystemSurfaces", @"showHomeEditor"
    ];
    for (NSString *key in keys) {
        CFPreferencesSetAppValue((__bridge CFStringRef)key, NULL, domain);
    }
    CFPreferencesAppSynchronize(domain);
    [[NSFileManager defaultManager] removeItemAtPath:kCIPrefsPlistPath error:nil];

    [self reload];
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         (__bridge CFStringRef)kCIPrefsChangedNotification,
                                         NULL, NULL, TRUE);
}

+ (void)presetColor:(CITintPreset)preset red:(CGFloat *)outR green:(CGFloat *)outG blue:(CGFloat *)outB {
    CGFloat r = 0.25f, g = 0.61f, b = 1.00f;
    switch (preset) {
        case CITintPresetIOSBlue:  r = 0.25f; g = 0.61f; b = 1.00f; break; // #409CFF
        case CITintPresetSkyCyan:  r = 0.35f; g = 0.84f; b = 0.98f; break; // #5AD6FA
        case CITintPresetMint:     r = 0.39f; g = 0.90f; b = 0.78f; break; // #63E6C7
        case CITintPresetEmerald:  r = 0.28f; g = 0.85f; b = 0.45f; break; // #47D973
        case CITintPresetPurple:   r = 0.72f; g = 0.52f; b = 1.00f; break; // #B885FF
        case CITintPresetRosePink: r = 1.00f; g = 0.44f; b = 0.68f; break; // #FF70AD
        case CITintPresetCrimson:  r = 1.00f; g = 0.36f; b = 0.36f; break; // #FF5C5C
        case CITintPresetAmber:    r = 1.00f; g = 0.64f; b = 0.22f; break; // #FFA338
        case CITintPresetGold:     r = 1.00f; g = 0.84f; b = 0.32f; break; // #FFD652
        case CITintPresetSilver:   r = 0.86f; g = 0.88f; b = 0.92f; break; // #DBE0EB
        case CITintPresetCustom:
        default:
            break;
    }
    if (outR) *outR = r;
    if (outG) *outG = g;
    if (outB) *outB = b;
}

- (void)resolvedTintRed:(CGFloat *)outR green:(CGFloat *)outG blue:(CGFloat *)outB {
    CGFloat r = self.tintRed;
    CGFloat g = self.tintGreen;
    CGFloat b = self.tintBlue;

    if (self.tintPreset != CITintPresetCustom) {
        [CIPreferences presetColor:self.tintPreset red:&r green:&g blue:&b];
    }

    if (outR) *outR = r;
    if (outG) *outG = g;
    if (outB) *outB = b;
}

- (UIColor *)resolvedTintColor {
    CGFloat r = 0, g = 0, b = 0;
    [self resolvedTintRed:&r green:&g blue:&b];
    return [UIColor colorWithRed:r green:g blue:b alpha:1.0f];
}

- (NSString *)resolvedTintHexString {
    CGFloat r = 0, g = 0, b = 0;
    [self resolvedTintRed:&r green:&g blue:&b];
    int ri = (int)round(CIClamp(r, 0.0f, 1.0f) * 255.0);
    int gi = (int)round(CIClamp(g, 0.0f, 1.0f) * 255.0);
    int bi = (int)round(CIClamp(b, 0.0f, 1.0f) * 255.0);
    return [NSString stringWithFormat:@"#%02X%02X%02X", ri, gi, bi];
}

@end
