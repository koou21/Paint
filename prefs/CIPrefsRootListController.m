#import "CIPrefsRootListController.h"
#import <Preferences/PSSpecifier.h>
#import <CoreFoundation/CoreFoundation.h>
#import <QuartzCore/QuartzCore.h>
#import <spawn.h>
#import "CIPreferences.h"
#import "CIconProcessor.h"

#pragma mark - Sample Icon Generator for Live Settings Preview

static UIImage *CIMakeSampleIcon(NSInteger kind) {
    CGFloat s = 120.0f;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(s, s), NO, 1.0f);
    CGContextRef ctx = UIGraphicsGetCurrentContext();

    // iOS squircle-like rounded rect clip
    UIBezierPath *clip = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, s, s) cornerRadius:26.0f];
    [clip addClip];

    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();

    if (kind == 0) {
        // Light BG + Colorful Glyph (like Safari)
        [[UIColor whiteColor] setFill];
        CGContextFillRect(ctx, CGRectMake(0, 0, s, s));
        [[UIColor colorWithRed:0.12f green:0.56f blue:0.98f alpha:1.0f] setFill];
        CGContextFillEllipseInRect(ctx, CGRectMake(14, 14, s - 28, s - 28));
        // Red/White compass needle
        [[UIColor colorWithRed:0.98f green:0.25f blue:0.22f alpha:1.0f] setFill];
        UIBezierPath *topNeedle = [UIBezierPath bezierPath];
        [topNeedle moveToPoint:CGPointMake(84, 36)];
        [topNeedle addLineToPoint:CGPointMake(66, 66)];
        [topNeedle addLineToPoint:CGPointMake(54, 54)];
        [topNeedle closePath];
        [topNeedle fill];
        [[UIColor whiteColor] setFill];
        UIBezierPath *botNeedle = [UIBezierPath bezierPath];
        [botNeedle moveToPoint:CGPointMake(36, 84)];
        [botNeedle addLineToPoint:CGPointMake(66, 66)];
        [botNeedle addLineToPoint:CGPointMake(54, 54)];
        [botNeedle closePath];
        [botNeedle fill];
    } else if (kind == 1) {
        // Blue Gradient BG + White Glyph (like App Store)
        NSArray *colors = @[
            (id)[UIColor colorWithRed:0.15f green:0.74f blue:1.00f alpha:1.0f].CGColor,
            (id)[UIColor colorWithRed:0.09f green:0.42f blue:0.94f alpha:1.0f].CGColor
        ];
        CGGradientRef grad = CGGradientCreateWithColors(cs, (__bridge CFArrayRef)colors, NULL);
        CGContextDrawLinearGradient(ctx, grad, CGPointMake(0, 0), CGPointMake(0, s), 0);
        CGGradientRelease(grad);

        [[UIColor whiteColor] setStroke];
        UIBezierPath *aPath = [UIBezierPath bezierPath];
        aPath.lineWidth = 10.0f;
        aPath.lineCapStyle = kCGLineCapRound;
        [aPath moveToPoint:CGPointMake(32, 92)];
        [aPath addLineToPoint:CGPointMake(60, 26)];
        [aPath addLineToPoint:CGPointMake(88, 92)];
        [aPath moveToPoint:CGPointMake(28, 72)];
        [aPath addLineToPoint:CGPointMake(92, 72)];
        [aPath stroke];
    } else if (kind == 2) {
        // Green Gradient BG + White Speech Bubble (like Messages)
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
    } else {
        // White Calendar with Red Weekday + Black Number
        [[UIColor whiteColor] setFill];
        CGContextFillRect(ctx, CGRectMake(0, 0, s, s));
        NSDictionary *redAttrs = @{
            NSFontAttributeName: [UIFont boldSystemFontOfSize:20.0f],
            NSForegroundColorAttributeName: [UIColor colorWithRed:0.95f green:0.22f blue:0.20f alpha:1.0f]
        };
        NSString *day = @"FRI";
        CGSize ds = [day sizeWithAttributes:redAttrs];
        [day drawAtPoint:CGPointMake((s - ds.width) * 0.5f, 16.0f) withAttributes:redAttrs];

        NSDictionary *numAttrs = @{
            NSFontAttributeName: [UIFont systemFontOfSize:56.0f],
            NSForegroundColorAttributeName: [UIColor colorWithWhite:0.08f alpha:1.0f]
        };
        NSString *num = @"18";
        CGSize ns = [num sizeWithAttributes:numAttrs];
        [num drawAtPoint:CGPointMake((s - ns.width) * 0.5f, 40.0f) withAttributes:numAttrs];
    }

    CGColorSpaceRelease(cs);
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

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

    [self _setupPreviewHeader];
    [self _updatePreview];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    CFPreferencesAppSynchronize((__bridge CFStringRef)kCIPrefsDomain);
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         (__bridge CFStringRef)kCIPrefsChangedNotification,
                                         NULL, NULL, TRUE);
    [[CIPreferences sharedPreferences] reload];
    [[CIconProcessor sharedProcessor] clearCache];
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
        self.headerContainer.captionLabel.text = [self _loc:@"PREVIEW_TINTED" fallback:@"Live Preview — Tinted Mode (iOS 18)"];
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

        // If user moves any RGB slider, automatically switch preset to Custom so their slider color takes effect immediately
        if ([key isEqualToString:@"tintRed"] || [key isEqualToString:@"tintGreen"] || [key isEqualToString:@"tintBlue"]) {
            CFPreferencesSetAppValue(CFSTR("tintPreset"),
                                     (__bridge CFPropertyListRef)@(CITintPresetCustom),
                                     (__bridge CFStringRef)kCIPrefsDomain);
        }

        CFPreferencesAppSynchronize((__bridge CFStringRef)kCIPrefsDomain);
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             (__bridge CFStringRef)kCIPrefsChangedNotification,
                                             NULL, NULL, TRUE);
    }

    [[CIPreferences sharedPreferences] reload];
    [[CIconProcessor sharedProcessor] clearCache];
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
