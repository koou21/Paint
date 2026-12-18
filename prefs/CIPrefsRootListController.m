#import "CIPrefsRootListController.h"
#import <Preferences/PSSpecifier.h>
#import <Preferences/PSTableCell.h>
#import <CoreFoundation/CoreFoundation.h>
#import <QuartzCore/QuartzCore.h>
#import <spawn.h>
#import <math.h>
#import "CIPreferences.h"
#import "CIconProcessor.h"
#import "CIColorBarView.h"

static NSString * const kCIColorBarChangedNotification = @"CIColorBarChangedNotification";
static NSString * const kCIColorBarSyncNotification = @"CIColorBarSyncNotification";

#pragma mark - Sample Icon Generator for Live Settings Preview

static UIImage *CIMakeSampleIcon(NSInteger kind) {
    CGFloat s = 120.0f;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(s, s), NO, 1.0f);
    CGContextRef ctx = UIGraphicsGetCurrentContext();

    UIBezierPath *clip = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, s, s) cornerRadius:s * 0.2237f];
    [clip addClip];

    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();

    if (kind == 0) {
        // Safari-style: White BG + Blue Compass Dial + Red/White Needle + White Ticks
        [[UIColor whiteColor] setFill];
        CGContextFillRect(ctx, CGRectMake(0, 0, s, s));

        CGContextSaveGState(ctx);
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(12, 12, s - 24, s - 24)] addClip];
        NSArray *dialColors = @[
            (id)[UIColor colorWithRed:0.15f green:0.70f blue:1.00f alpha:1.0f].CGColor,
            (id)[UIColor colorWithRed:0.08f green:0.44f blue:0.95f alpha:1.0f].CGColor
        ];
        CGGradientRef dialGrad = CGGradientCreateWithColors(cs, (__bridge CFArrayRef)dialColors, NULL);
        CGContextDrawLinearGradient(ctx, dialGrad, CGPointMake(0, 12), CGPointMake(0, s - 12), 0);
        CGGradientRelease(dialGrad);
        CGContextRestoreGState(ctx);

        // White compass ticks
        [[UIColor colorWithWhite:1.0f alpha:0.88f] setStroke];
        CGContextSetLineWidth(ctx, 2.0f);
        for (int i = 0; i < 16; i++) {
            CGFloat ang = (CGFloat)i * (CGFloat)(M_PI * 2.0 / 16.0);
            CGFloat r1 = (i % 2 == 0) ? 38.0f : 42.0f;
            CGFloat r2 = 45.0f;
            CGContextMoveToPoint(ctx, 60.0f + cosf((float)ang) * r1, 60.0f + sinf((float)ang) * r1);
            CGContextAddLineToPoint(ctx, 60.0f + cosf((float)ang) * r2, 60.0f + sinf((float)ang) * r2);
        }
        CGContextStrokePath(ctx);

        // Red + White compass needle
        [[UIColor colorWithRed:0.98f green:0.24f blue:0.20f alpha:1.0f] setFill];
        UIBezierPath *topNeedle = [UIBezierPath bezierPath];
        [topNeedle moveToPoint:CGPointMake(86, 34)];
        [topNeedle addLineToPoint:CGPointMake(67, 67)];
        [topNeedle addLineToPoint:CGPointMake(53, 53)];
        [topNeedle closePath];
        [topNeedle fill];

        [[UIColor whiteColor] setFill];
        UIBezierPath *botNeedle = [UIBezierPath bezierPath];
        [botNeedle moveToPoint:CGPointMake(34, 86)];
        [botNeedle addLineToPoint:CGPointMake(67, 67)];
        [botNeedle addLineToPoint:CGPointMake(53, 53)];
        [botNeedle closePath];
        [botNeedle fill];
    } else if (kind == 1) {
        // Photos-style: White BG + 8 Overlapping Translucent Rainbow Petals
        [[UIColor whiteColor] setFill];
        CGContextFillRect(ctx, CGRectMake(0, 0, s, s));

        NSArray *petalColors = @[
            [UIColor colorWithRed:1.00f green:0.60f blue:0.15f alpha:0.82f],
            [UIColor colorWithRed:1.00f green:0.86f blue:0.10f alpha:0.84f],
            [UIColor colorWithRed:0.46f green:0.84f blue:0.24f alpha:0.82f],
            [UIColor colorWithRed:0.16f green:0.78f blue:0.74f alpha:0.82f],
            [UIColor colorWithRed:0.18f green:0.52f blue:0.98f alpha:0.82f],
            [UIColor colorWithRed:0.56f green:0.34f blue:0.92f alpha:0.82f],
            [UIColor colorWithRed:0.94f green:0.28f blue:0.68f alpha:0.82f],
            [UIColor colorWithRed:0.98f green:0.28f blue:0.24f alpha:0.82f]
        ];
        CGContextSetBlendMode(ctx, kCGBlendModeMultiply);
        for (int i = 0; i < 8; i++) {
            CGContextSaveGState(ctx);
            CGContextTranslateCTM(ctx, 60.0f, 60.0f);
            CGContextRotateCTM(ctx, (CGFloat)i * (CGFloat)(M_PI / 4.0));
            [(UIColor *)petalColors[i] setFill];
            UIBezierPath *petal = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(-12.5f, -46.0f, 25.0f, 40.0f) cornerRadius:12.5f];
            [petal fill];
            CGContextRestoreGState(ctx);
        }
        CGContextSetBlendMode(ctx, kCGBlendModeNormal);
    } else if (kind == 2) {
        // Notes-style: Yellow Header Bar + White Ruled Notepad
        [[UIColor colorWithWhite:0.98f alpha:1.0f] setFill];
        CGContextFillRect(ctx, CGRectMake(0, 0, s, s));

        NSArray *headerColors = @[
            (id)[UIColor colorWithRed:1.00f green:0.85f blue:0.18f alpha:1.0f].CGColor,
            (id)[UIColor colorWithRed:0.96f green:0.74f blue:0.06f alpha:1.0f].CGColor
        ];
        CGGradientRef hGrad = CGGradientCreateWithColors(cs, (__bridge CFArrayRef)headerColors, NULL);
        CGContextSaveGState(ctx);
        CGContextClipToRect(ctx, CGRectMake(0, 0, s, 32.0f));
        CGContextDrawLinearGradient(ctx, hGrad, CGPointMake(0, 0), CGPointMake(0, 32.0f), 0);
        CGContextRestoreGState(ctx);
        CGGradientRelease(hGrad);

        [[UIColor colorWithWhite:0.78f alpha:1.0f] setFill];
        CGContextFillRect(ctx, CGRectMake(0, 32.0f, s, 2.0f));
        [[UIColor colorWithWhite:0.82f alpha:1.0f] setFill];
        CGContextFillRect(ctx, CGRectMake(0, 62.0f, s, 2.0f));
        CGContextFillRect(ctx, CGRectMake(0, 90.0f, s, 2.0f));
    } else {
        // Messages-style: Green Gradient BG + White Speech Bubble
        NSArray *colors = @[
            (id)[UIColor colorWithRed:0.40f green:0.96f blue:0.46f alpha:1.0f].CGColor,
            (id)[UIColor colorWithRed:0.08f green:0.78f blue:0.20f alpha:1.0f].CGColor
        ];
        CGGradientRef grad = CGGradientCreateWithColors(cs, (__bridge CFArrayRef)colors, NULL);
        CGContextDrawLinearGradient(ctx, grad, CGPointMake(0, 0), CGPointMake(0, s), 0);
        CGGradientRelease(grad);

        [[UIColor whiteColor] setFill];
        CGContextFillEllipseInRect(ctx, CGRectMake(20, 26, 80, 62));
        UIBezierPath *tail = [UIBezierPath bezierPath];
        [tail moveToPoint:CGPointMake(34, 76)];
        [tail addLineToPoint:CGPointMake(22, 98)];
        [tail addLineToPoint:CGPointMake(52, 84)];
        [tail closePath];
        [tail fill];
    }

    CGColorSpaceRelease(cs);
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

#pragma mark - Interactive Visual Color Bar Cell for Settings

@interface CIColorBarCell : PSTableCell
@property (nonatomic, strong) CIColorBarView *colorBar;
@end

@implementation CIColorBarCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style
              reuseIdentifier:(NSString *)reuseIdentifier
                    specifier:(PSSpecifier *)specifier {
    self = [super initWithStyle:UITableViewCellStyleDefault reuseIdentifier:reuseIdentifier specifier:specifier];
    if (self) {
        self.selectionStyle = UITableViewCellSelectionStyleNone;

        NSBundle *bundle = [NSBundle bundleForClass:[self class]];
        _colorBar = [[CIColorBarView alloc] initWithFrame:CGRectZero];
        _colorBar.showsPreviewBanner = YES;
        _colorBar.darkAppearance = NO;
        _colorBar.hueTitle = [bundle localizedStringForKey:@"COLOR_BAR_HUE" value:@"Color Spectrum" table:@"Root"];
        _colorBar.saturationTitle = [bundle localizedStringForKey:@"COLOR_BAR_SATURATION" value:@"Vividness" table:@"Root"];
        [self.contentView addSubview:_colorBar];

        __weak typeof(self) weakSelf = self;
        _colorBar.onColorChanged = ^(CGFloat r, CGFloat g, CGFloat b, BOOL finished) {
            CIPreferences *prefs = [CIPreferences sharedPreferences];
            [prefs applyLiveTintRed:r green:g blue:b preset:CITintPresetCustom persist:NO];
            if (finished) {
                [prefs persistCurrentPreferencesAndNotify:YES];
            }
            [[NSNotificationCenter defaultCenter] postNotificationName:kCIColorBarChangedNotification
                                                                object:weakSelf
                                                              userInfo:@{ @"finished": @(finished) }];
        };

        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(_syncFromPrefs)
                                                     name:kCIColorBarSyncNotification
                                                   object:nil];
        [self _syncFromPrefs];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)_syncFromPrefs {
    CIPreferences *prefs = [CIPreferences sharedPreferences];
    CGFloat r = 0.25f, g = 0.61f, b = 1.0f;
    [prefs resolvedTintRed:&r green:&g blue:&b];
    [self.colorBar setColorRed:r green:g blue:b];
}

- (void)refreshCellContentsWithSpecifier:(PSSpecifier *)specifier {
    [super refreshCellContentsWithSpecifier:specifier];
    [self _syncFromPrefs];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.contentView.bounds;
    self.colorBar.frame = CGRectInset(b, 16.0f, 12.0f);
}

@end

#pragma mark - Responsive 4-Icon Preview Header

@interface CIPreviewHeaderView : UIView
@property (nonatomic, strong) UIView *cardView;
@property (nonatomic, strong) NSArray *iconViews;
@property (nonatomic, strong) UIView *swatchDot;
@property (nonatomic, strong) UILabel *captionLabel;
@end

@implementation CIPreviewHeaderView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.clipsToBounds = YES;

        _cardView = [[UIView alloc] initWithFrame:CGRectZero];
        _cardView.backgroundColor = [UIColor colorWithRed:0.08f green:0.09f blue:0.12f alpha:1.0f];
        _cardView.layer.cornerRadius = 16.0f;
        _cardView.layer.masksToBounds = YES;
        [self addSubview:_cardView];

        NSMutableArray *views = [NSMutableArray arrayWithCapacity:4];
        for (int i = 0; i < 4; i++) {
            UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectZero];
            iv.contentMode = UIViewContentModeScaleAspectFit;
            iv.layer.cornerRadius = 12.0f;
            iv.layer.masksToBounds = YES;
            [_cardView addSubview:iv];
            [views addObject:iv];
        }
        _iconViews = [views copy];

        _swatchDot = [[UIView alloc] initWithFrame:CGRectZero];
        _swatchDot.layer.cornerRadius = 6.0f;
        _swatchDot.layer.borderColor = [UIColor colorWithWhite:1.0f alpha:0.35f].CGColor;
        _swatchDot.layer.borderWidth = 1.0f;
        [self addSubview:_swatchDot];

        _captionLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _captionLabel.textColor = [UIColor colorWithRed:0.46f green:0.46f blue:0.50f alpha:1.0f];
        _captionLabel.font = [UIFont systemFontOfSize:12.0f];
        _captionLabel.textAlignment = NSTextAlignmentCenter;
        _captionLabel.numberOfLines = 1;
        [self addSubview:_captionLabel];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = CGRectGetWidth(self.bounds);
    if (w <= 0.0f) return;

    CGFloat sideMargin = 16.0f;
    if ([self respondsToSelector:@selector(layoutMargins)]) {
        CGFloat lm = MAX(self.layoutMargins.left, self.layoutMargins.right);
        if (lm > sideMargin && (w - 2.0f * lm) >= 240.0f) {
            sideMargin = lm;
        }
    }

    CGFloat cardW = MAX(200.0f, w - 2.0f * sideMargin);
    CGFloat cardH = 88.0f;
    self.cardView.frame = CGRectMake(sideMargin, 14.0f, cardW, cardH);

    CGFloat iconSize = MIN(56.0f, floorf((cardW - 50.0f) / 4.0f));
    CGFloat totalIconsW = iconSize * 4.0f;
    CGFloat spacing = MIN(22.0f, MAX(8.0f, (cardW - totalIconsW - 24.0f) / 3.0f));
    CGFloat groupW = totalIconsW + spacing * 3.0f;
    CGFloat startX = floorf((cardW - groupW) * 0.5f);
    CGFloat iconY = floorf((cardH - iconSize) * 0.5f);

    for (NSUInteger i = 0; i < self.iconViews.count; i++) {
        UIImageView *iv = self.iconViews[i];
        iv.frame = CGRectMake(startX + i * (iconSize + spacing), iconY, iconSize, iconSize);
        iv.layer.cornerRadius = floorf(iconSize * 0.225f);
    }

    self.captionLabel.frame = CGRectMake(sideMargin + 16.0f, 108.0f, cardW - 32.0f, 20.0f);
    self.swatchDot.frame = CGRectMake(sideMargin, 112.0f, 12.0f, 12.0f);
}

@end

#pragma mark - Root List Controller

@interface CIPrefsRootListController ()
@property (nonatomic, strong) CIPreviewHeaderView *headerContainer;
@property (nonatomic, strong) NSArray *sampleIcons;
@end

@implementation CIPrefsRootListController

- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
    }
    return _specifiers;
}

- (UITableView *)_activeTableView {
    if ([self respondsToSelector:@selector(table)] && self.table) {
        return self.table;
    }
    if ([self respondsToSelector:@selector(tableView)] && self.tableView) {
        return self.tableView;
    }
    return nil;
}

- (NSString *)_loc:(NSString *)key fallback:(NSString *)fallback {
    NSBundle *bundle = [NSBundle bundleForClass:[self class]];
    return [bundle localizedStringForKey:key value:fallback table:@"Root"];
}

- (void)viewDidLoad {
    [super viewDidLoad];

    NSString *respringTitle = [self _loc:@"RESPRING_SHORT" fallback:@"Respring"];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:respringTitle
                                                                              style:UIBarButtonItemStylePlain
                                                                             target:self
                                                                             action:@selector(respringDevice)];

    self.sampleIcons = @[
        CIMakeSampleIcon(0),
        CIMakeSampleIcon(1),
        CIMakeSampleIcon(2),
        CIMakeSampleIcon(3)
    ];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(_handleColorBarChanged:)
                                                 name:kCIColorBarChangedNotification
                                               object:nil];

    [self _setupPreviewHeader];
    [self _updatePreview];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    CFPreferencesAppSynchronize((__bridge CFStringRef)kCIPrefsDomain);
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         (__bridge CFStringRef)kCIPrefsChangedNotification,
                                         NULL, NULL, TRUE);
    [[CIPreferences sharedPreferences] reload];
    [[CIconProcessor sharedProcessor] clearCache];
    [[NSNotificationCenter defaultCenter] postNotificationName:kCIColorBarSyncNotification object:nil];
    [self _updatePreview];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UITableView *tv = [self _activeTableView];
    if (tv && self.headerContainer) {
        CGFloat tableW = CGRectGetWidth(tv.bounds);
        if (tableW > 0.0f && fabs(CGRectGetWidth(self.headerContainer.frame) - tableW) > 0.5f) {
            CGRect f = self.headerContainer.frame;
            f.size.width = tableW;
            self.headerContainer.frame = f;
            tv.tableHeaderView = self.headerContainer;
        }
        [self.headerContainer setNeedsLayout];
        [self.headerContainer layoutIfNeeded];
    }
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    PSSpecifier *spec = [self specifierAtIndex:[self indexForIndexPath:indexPath]];
    NSNumber *customHeight = [spec propertyForKey:@"height"];
    if (customHeight != nil && customHeight.doubleValue > 0.0) {
        return (CGFloat)customHeight.doubleValue;
    }
    return [super tableView:tableView heightForRowAtIndexPath:indexPath];
}

- (void)_setupPreviewHeader {
    UITableView *tv = [self _activeTableView];
    CGFloat width = tv ? CGRectGetWidth(tv.bounds) : CGRectGetWidth(self.view.bounds);
    if (width <= 0.0f) width = 320.0f;

    CIPreviewHeaderView *container = [[CIPreviewHeaderView alloc] initWithFrame:CGRectMake(0.0f, 0.0f, width, 136.0f)];
    container.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.headerContainer = container;
    if (tv) {
        tv.tableHeaderView = container;
    }
}

- (void)_handleColorBarChanged:(NSNotification *)note {
    [[CIconProcessor sharedProcessor] clearCache];
    [self _updatePreview];

    BOOL finished = [note.userInfo[@"finished"] boolValue];
    if (finished) {
        NSArray *keysToReload = @[ @"tintPreset", @"tintRed", @"tintGreen", @"tintBlue" ];
        for (NSString *k in keysToReload) {
            PSSpecifier *sp = [self specifierForID:k];
            if (sp) {
                [self reloadSpecifier:sp animated:NO];
            }
        }
    }
}

- (void)_updatePreview {
    CIPreferences *prefs = [CIPreferences sharedPreferences];
    CIconProcessor *proc = [CIconProcessor sharedProcessor];

    for (NSUInteger i = 0; i < self.sampleIcons.count && i < self.headerContainer.iconViews.count; i++) {
        UIImageView *iv = self.headerContainer.iconViews[i];
        UIImage *raw = self.sampleIcons[i];
        if (prefs.enabled) {
            NSString *k = [NSString stringWithFormat:@"preview_%lu", (unsigned long)i];
            iv.image = [proc processedImageFromImage:raw cacheKey:k preferences:prefs];
        } else {
            iv.image = raw;
        }
    }

    if (!prefs.enabled) {
        self.headerContainer.captionLabel.text = [self _loc:@"PREVIEW_DISABLED" fallback:@"Paint Disabled (Original)"];
        self.headerContainer.swatchDot.hidden = YES;
    } else if (prefs.mode == CIIconModeDark) {
        self.headerContainer.captionLabel.text = [self _loc:@"PREVIEW_DARK" fallback:@"Live Preview — Dark Mode (iOS 18)"];
        self.headerContainer.swatchDot.hidden = YES;
    } else if (prefs.mode == CIIconModeTinted) {
        self.headerContainer.captionLabel.text = [NSString stringWithFormat:@"%@  %@",
                                                  [self _loc:@"PREVIEW_TINTED" fallback:@"Live Preview — Tinted Mode"],
                                                  [prefs resolvedTintHexString]];
        self.headerContainer.swatchDot.hidden = NO;
        self.headerContainer.swatchDot.backgroundColor = [prefs resolvedTintColor];
    } else {
        self.headerContainer.captionLabel.text = [self _loc:@"PREVIEW_DIMMED" fallback:@"Live Preview — Dimmed Icons"];
        self.headerContainer.swatchDot.hidden = YES;
    }
}

#pragma mark - Preferences Read / Write

- (id)readPreferenceValue:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    if (key.length > 0) {
        CFPropertyListRef value = CFPreferencesCopyAppValue((__bridge CFStringRef)key,
                                                            (__bridge CFStringRef)kCIPrefsDomain);
        if (value != NULL) {
            return CFBridgingRelease(value);
        }
    }
    return [specifier propertyForKey:@"default"];
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    if (key.length > 0) {
        CFPreferencesSetAppValue((__bridge CFStringRef)key,
                                 (__bridge CFPropertyListRef)value,
                                 (__bridge CFStringRef)kCIPrefsDomain);

        if ([key isEqualToString:@"tintRed"] || [key isEqualToString:@"tintGreen"] || [key isEqualToString:@"tintBlue"]) {
            CFPreferencesSetAppValue(CFSTR("tintPreset"),
                                     (__bridge CFPropertyListRef)@(CITintPresetCustom),
                                     (__bridge CFStringRef)kCIPrefsDomain);
        } else if ([key isEqualToString:@"tintPreset"]) {
            NSInteger presetVal = [value respondsToSelector:@selector(integerValue)] ? [value integerValue] : CITintPresetIOSBlue;
            if (presetVal != CITintPresetCustom) {
                CGFloat pr = 0.25f, pg = 0.61f, pb = 1.0f;
                [CIPreferences presetColor:(CITintPreset)presetVal red:&pr green:&pg blue:&pb];
                CFPreferencesSetAppValue(CFSTR("tintRed"), (__bridge CFPropertyListRef)@(round(pr * 255.0)), (__bridge CFStringRef)kCIPrefsDomain);
                CFPreferencesSetAppValue(CFSTR("tintGreen"), (__bridge CFPropertyListRef)@(round(pg * 255.0)), (__bridge CFStringRef)kCIPrefsDomain);
                CFPreferencesSetAppValue(CFSTR("tintBlue"), (__bridge CFPropertyListRef)@(round(pb * 255.0)), (__bridge CFStringRef)kCIPrefsDomain);
            }
        }

        CFPreferencesAppSynchronize((__bridge CFStringRef)kCIPrefsDomain);
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             (__bridge CFStringRef)kCIPrefsChangedNotification,
                                             NULL, NULL, TRUE);
    }

    [[CIPreferences sharedPreferences] reload];
    [[CIconProcessor sharedProcessor] clearCache];
    [[NSNotificationCenter defaultCenter] postNotificationName:kCIColorBarSyncNotification object:nil];
    [self _updatePreview];
}

#pragma mark - Actions

- (void)applyChangesLive {
    CFPreferencesAppSynchronize((__bridge CFStringRef)kCIPrefsDomain);
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         (__bridge CFStringRef)kCIPrefsChangedNotification,
                                         NULL, NULL, TRUE);
    [[CIPreferences sharedPreferences] reload];
    [[CIconProcessor sharedProcessor] clearCache];
    [[NSNotificationCenter defaultCenter] postNotificationName:kCIColorBarSyncNotification object:nil];
    [self _updatePreview];
}

- (void)respringDevice {
    pid_t pid = 0;
    if ([[NSFileManager defaultManager] isExecutableFileAtPath:@"/usr/bin/sbreload"]) {
        const char *args[] = { "sbreload", NULL };
        posix_spawn(&pid, "/usr/bin/sbreload", NULL, NULL, (char *const *)args, NULL);
    } else {
        const char *args[] = { "killall", "-9", "SpringBoard", NULL };
        posix_spawn(&pid, "/usr/bin/killall", NULL, NULL, (char *const *)args, NULL);
    }
}

- (void)_performReset {
    [[CIPreferences sharedPreferences] resetToDefaults];
    [[CIconProcessor sharedProcessor] clearCache];
    [self reloadSpecifiers];
    [[NSNotificationCenter defaultCenter] postNotificationName:kCIColorBarSyncNotification object:nil];
    [self _updatePreview];
}

- (void)resetPreferences {
    NSString *title = [self _loc:@"RESET_CONFIRM_TITLE" fallback:@"Reset Settings"];
    NSString *message = [self _loc:@"RESET_CONFIRM_MSG" fallback:@"Restore all Paint settings to their defaults?"];
    NSString *cancelTitle = [self _loc:@"CANCEL" fallback:@"Cancel"];
    NSString *confirmTitle = [self _loc:@"RESET_ACTION" fallback:@"Reset"];

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wpartial-availability"
    if (NSClassFromString(@"UIAlertController") != Nil) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                       message:message
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:cancelTitle style:UIAlertActionStyleCancel handler:nil]];
        [alert addAction:[UIAlertAction actionWithTitle:confirmTitle
                                                  style:UIAlertActionStyleDestructive
                                                handler:^(UIAlertAction *action) {
                                                    [self _performReset];
                                                }]];
        [self presentViewController:alert animated:YES completion:nil];
    } else {
        [self _performReset];
    }
#pragma clang diagnostic pop
}

@end
