#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

FOUNDATION_EXPORT NSString * const kCIPrefsDomain;
FOUNDATION_EXPORT NSString * const kCIPrefsChangedNotification;
FOUNDATION_EXPORT NSString * const kCIPrefsDidReloadLocalNotification;

typedef NS_ENUM(NSInteger, CIIconMode) {
    CIIconModeDark = 0,    // iOS 18 Automatic Dark Icons
    CIIconModeTinted = 1,  // iOS 18 Monochrome / Colored Tinted Icons
    CIIconModeDimmed = 2   // Gentle Darkening keeping original colors
};

typedef NS_ENUM(NSInteger, CITintPreset) {
    CITintPresetCustom = 0,
    CITintPresetIOSBlue = 1,
    CITintPresetSkyCyan = 2,
    CITintPresetMint = 3,
    CITintPresetEmerald = 4,
    CITintPresetPurple = 5,
    CITintPresetRosePink = 6,
    CITintPresetCrimson = 7,
    CITintPresetAmber = 8,
    CITintPresetGold = 9,
    CITintPresetSilver = 10
};

@interface CIPreferences : NSObject

@property (nonatomic, assign, readonly) BOOL enabled;
@property (nonatomic, assign, readonly) CIIconMode mode;

// Tint color settings (used in Tinted mode)
@property (nonatomic, assign, readonly) CITintPreset tintPreset;
@property (nonatomic, assign, readonly) CGFloat tintRed;       // 0.0 - 1.0
@property (nonatomic, assign, readonly) CGFloat tintGreen;     // 0.0 - 1.0
@property (nonatomic, assign, readonly) CGFloat tintBlue;      // 0.0 - 1.0
@property (nonatomic, assign, readonly) CGFloat tintStrength;  // 0.4 - 1.0

// Dark mode tuning
@property (nonatomic, assign, readonly) BOOL darkenComplexIcons;
@property (nonatomic, assign, readonly) BOOL subtleBrandGlow;
@property (nonatomic, assign, readonly) CGFloat darknessIntensity; // 0.5 - 1.0

// Scope
@property (nonatomic, assign, readonly) BOOL themeLiveIcons;
@property (nonatomic, assign, readonly) BOOL themeSystemSurfaces;

@property (nonatomic, assign, readonly) NSUInteger revision;

+ (instancetype)sharedPreferences;

- (void)reload;
- (void)resetToDefaults;

- (void)resolvedTintRed:(CGFloat *)outR green:(CGFloat *)outG blue:(CGFloat *)outB;
- (UIColor *)resolvedTintColor;

@end
