#import "CIHomeEditor.h"
#import <QuartzCore/QuartzCore.h>
#import "CIPreferences.h"
#import "CIconProcessor.h"
#import "CIColorBarView.h"

#pragma mark - Lightweight Localization (EN / PT / ES)

static NSString *CIHomeLang(void) {
    NSArray *langs = [NSLocale preferredLanguages];
    NSString *first = (langs.count > 0) ? [langs[0] lowercaseString] : @"en";
    if ([first hasPrefix:@"pt"]) return @"pt";
    if ([first hasPrefix:@"es"]) return @"es";
    return @"en";
}

static NSString *CIHomeLoc(NSString *en, NSString *pt, NSString *es) {
    NSString *lang = CIHomeLang();
    if ([lang isEqualToString:@"pt"]) return pt;
    if ([lang isEqualToString:@"es"]) return es;
    return en;
}

#pragma mark - Crisp Vector Paintbrush Icon

static UIImage *CIDrawPaintbrushIcon(CGFloat size, UIColor *color) {
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, 0.0f);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextScaleCTM(ctx, size / 24.0f, size / 24.0f);

    [(color ?: [UIColor whiteColor]) setFill];
    [(color ?: [UIColor whiteColor]) setStroke];

    // Brush handle (top-right diagonal shaft)
    UIBezierPath *handle = [UIBezierPath bezierPath];
    [handle moveToPoint:CGPointMake(18.8f, 2.4f)];
    [handle addCurveToPoint:CGPointMake(21.6f, 5.2f)
              controlPoint1:CGPointMake(20.4f, 1.8f)
              controlPoint2:CGPointMake(22.2f, 3.6f)];
    [handle addLineToPoint:CGPointMake(12.2f, 14.6f)];
    [handle addLineToPoint:CGPointMake(9.4f, 11.8f)];
    [handle closePath];
    [handle fill];

    // Brush bristle drop (bottom-left expressive tip)
    UIBezierPath *tip = [UIBezierPath bezierPath];
    [tip moveToPoint:CGPointMake(8.6f, 12.8f)];
    [tip addLineToPoint:CGPointMake(11.2f, 15.4f)];
    [tip addCurveToPoint:CGPointMake(7.2f, 20.6f)
           controlPoint1:CGPointMake(10.8f, 18.2f)
           controlPoint2:CGPointMake(9.3f, 20.4f)];
    [tip addCurveToPoint:CGPointMake(2.4f, 21.0f)
           controlPoint1:CGPointMake(5.2f, 20.9f)
           controlPoint2:CGPointMake(3.4f, 21.3f)];
    [tip addCurveToPoint:CGPointMake(4.8f, 15.6f)
           controlPoint1:CGPointMake(3.6f, 19.6f)
           controlPoint2:CGPointMake(3.7f, 17.3f)];
    [tip addCurveToPoint:CGPointMake(8.6f, 12.8f)
           controlPoint1:CGPointMake(5.8f, 14.0f)
           controlPoint2:CGPointMake(7.2f, 13.0f)];
    [tip closePath];
    [tip fill];

    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

#pragma mark - Pass-Through Overlay Window & Rotating View Controller

@interface CIPaintOverlayWindow : UIWindow
@property (nonatomic, weak) UIView *paintbrushButtonRef;
@property (nonatomic, weak) UIView *sheetCardRef;
@property (nonatomic, weak) UIView *dismissBackdropRef;
@property (nonatomic, assign) BOOL sheetOpen;
@end

@implementation CIPaintOverlayWindow

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (self.hidden || self.alpha < 0.01f) {
        return nil;
    }

    if (self.sheetOpen) {
        if (self.sheetCardRef && !self.sheetCardRef.hidden) {
            CGPoint p = [self convertPoint:point toView:self.sheetCardRef];
            if ([self.sheetCardRef pointInside:p withEvent:event]) {
                return [self.sheetCardRef hitTest:p withEvent:event];
            }
        }
        if (self.dismissBackdropRef && !self.dismissBackdropRef.hidden) {
            return self.dismissBackdropRef;
        }
        return nil;
    }

    if (self.paintbrushButtonRef && !self.paintbrushButtonRef.hidden && self.paintbrushButtonRef.alpha > 0.05f) {
        CGPoint p = [self convertPoint:point toView:self.paintbrushButtonRef];
        // Slightly generous hit area (+6pt) so tapping the paintbrush pill is effortless
        CGRect hitRect = CGRectInset(self.paintbrushButtonRef.bounds, -6.0f, -6.0f);
        if (CGRectContainsPoint(hitRect, p)) {
            return self.paintbrushButtonRef;
        }
    }

    return nil;
}

@end

@interface CIPaintOverlayViewController : UIViewController
@property (nonatomic, copy) void (^onLayoutCallback)(void);
@end

@implementation CIPaintOverlayViewController

- (BOOL)shouldAutorotate {
    return YES;
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    return UIInterfaceOrientationMaskAll;
}

- (BOOL)prefersStatusBarHidden {
    return NO;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (self.onLayoutCallback) {
        self.onLayoutCallback();
    }
}

@end

#pragma mark - CIHomeEditorManager

@interface CIHomeEditorManager ()
@property (nonatomic, strong) CIPaintOverlayWindow *overlayWindow;
@property (nonatomic, strong) CIPaintOverlayViewController *overlayVC;
@property (nonatomic, strong) UIControl *dismissBackdrop;
@property (nonatomic, strong) UIButton *paintbrushButton;
@property (nonatomic, strong) UIView *paintbrushBlurHost;

@property (nonatomic, strong) UIView *sheetCard;
@property (nonatomic, strong) UIView *sheetGrabber;
@property (nonatomic, strong) UIImageView *sheetTitleIcon;
@property (nonatomic, strong) UILabel *sheetTitleLabel;
@property (nonatomic, strong) UIView *sheetHexPill;
@property (nonatomic, strong) UILabel *sheetHexLabel;
@property (nonatomic, strong) UIButton *doneButton;

@property (nonatomic, strong) NSArray *modeButtons; // 0:Light, 1:Dark, 2:Tinted, 3:Dimmed
@property (nonatomic, strong) UIView *swatchRowView;
@property (nonatomic, strong) NSArray *swatchButtons;
@property (nonatomic, strong) CIColorBarView *colorBarView;

@property (nonatomic, strong) UIView *intensityContainer;
@property (nonatomic, strong) UILabel *intensityLabel;
@property (nonatomic, strong) UISlider *intensitySlider;
@property (nonatomic, strong) UILabel *originalHintLabel;

@property (nonatomic, assign) BOOL editingActive;
@property (nonatomic, assign) BOOL sheetPresented;
@property (nonatomic, assign) BOOL liveRefreshPending;
@property (nonatomic, assign) CFTimeInterval lastLiveRefreshTime;
@end

@implementation CIHomeEditorManager

+ (instancetype)sharedManager {
    static CIHomeEditorManager *shared = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        shared = [[self alloc] init];
    });
    return shared;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(_handleAppBackgroundOrLock)
                                                     name:UIApplicationWillResignActiveNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(_handleOrientationChanged)
                                                     name:UIApplicationDidChangeStatusBarOrientationNotification
                                                   object:nil];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)_handleAppBackgroundOrLock {
    if (self.sheetPresented) {
        [self dismissSheetAnimated:NO];
    }
}

- (void)_handleOrientationChanged {
    if (!self.overlayWindow || self.overlayWindow.hidden) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        self.overlayWindow.frame = [UIScreen mainScreen].bounds;
        [self _layoutOverlayViews];
    });
}

- (void)_ensureOverlayBuilt {
    if (self.overlayWindow) return;

    CGRect bounds = [UIScreen mainScreen].bounds;
    CIPaintOverlayWindow *win = [[CIPaintOverlayWindow alloc] initWithFrame:bounds];
    win.windowLevel = 100.0f; // Above SpringBoard Home Screen & Dock, below StatusBar/CC/Alerts
    win.backgroundColor = [UIColor clearColor];
    win.opaque = NO;
    win.hidden = YES;

    CIPaintOverlayViewController *vc = [[CIPaintOverlayViewController alloc] init];
    vc.view.backgroundColor = [UIColor clearColor];
    __weak typeof(self) weakSelf = self;
    vc.onLayoutCallback = ^{
        [weakSelf _layoutOverlayViews];
    };
    win.rootViewController = vc;

    // 1. Transparent dismiss backdrop (active only when sheet is open)
    UIControl *backdrop = [[UIControl alloc] initWithFrame:vc.view.bounds];
    backdrop.backgroundColor = [UIColor colorWithWhite:0.0f alpha:0.01f];
    backdrop.hidden = YES;
    [backdrop addTarget:self action:@selector(_backdropTapped) forControlEvents:UIControlEventTouchUpInside];
    [vc.view addSubview:backdrop];

    // 2. Floating Paintbrush Button (iOS 18 style, top-left in wiggle mode)
    UIButton *brushBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    brushBtn.backgroundColor = [UIColor colorWithRed:0.11f green:0.12f blue:0.15f alpha:0.84f];
    brushBtn.layer.cornerRadius = 22.0f;
    brushBtn.layer.borderWidth = 1.0f;
    brushBtn.layer.borderColor = [UIColor colorWithWhite:1.0f alpha:0.26f].CGColor;
    brushBtn.layer.shadowColor = [UIColor blackColor].CGColor;
    brushBtn.layer.shadowOffset = CGSizeMake(0.0f, 3.0f);
    brushBtn.layer.shadowRadius = 8.0f;
    brushBtn.layer.shadowOpacity = 0.40f;
    brushBtn.alpha = 0.0f;
    brushBtn.hidden = YES;
    [brushBtn setImage:CIDrawPaintbrushIcon(22.0f, [UIColor whiteColor]) forState:UIControlStateNormal];
    [brushBtn addTarget:self action:@selector(_paintbrushTapped) forControlEvents:UIControlEventTouchUpInside];
    [vc.view addSubview:brushBtn];

    // 3. Translucent Frosted Customization Bottom Sheet
    UIView *card = [[UIView alloc] initWithFrame:CGRectZero];
    card.backgroundColor = [UIColor colorWithRed:0.10f green:0.11f blue:0.14f alpha:0.86f];
    card.layer.cornerRadius = 24.0f;
    card.layer.borderWidth = 0.75f;
    card.layer.borderColor = [UIColor colorWithWhite:1.0f alpha:0.18f].CGColor;
    card.layer.shadowColor = [UIColor blackColor].CGColor;
    card.layer.shadowOffset = CGSizeMake(0.0f, 6.0f);
    card.layer.shadowRadius = 18.0f;
    card.layer.shadowOpacity = 0.45f;
    card.hidden = YES;
    [vc.view addSubview:card];

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wpartial-availability"
    if (NSClassFromString(@"UIVisualEffectView") != Nil) {
        UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleDark];
        UIVisualEffectView *blurView = [[UIVisualEffectView alloc] initWithEffect:blur];
        blurView.frame = card.bounds;
        blurView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        blurView.layer.cornerRadius = 24.0f;
        blurView.layer.masksToBounds = YES;
        blurView.userInteractionEnabled = NO;
        card.backgroundColor = [UIColor colorWithRed:0.08f green:0.09f blue:0.11f alpha:0.42f];
        [card insertSubview:blurView atIndex:0];
    }
#pragma clang diagnostic pop

    UIView *grabber = [[UIView alloc] initWithFrame:CGRectZero];
    grabber.backgroundColor = [UIColor colorWithWhite:1.0f alpha:0.28f];
    grabber.layer.cornerRadius = 2.0f;
    [card addSubview:grabber];

    UIImageView *titleIcon = [[UIImageView alloc] initWithImage:CIDrawPaintbrushIcon(18.0f, [UIColor whiteColor])];
    titleIcon.contentMode = UIViewContentModeScaleAspectFit;
    [card addSubview:titleIcon];

    UILabel *titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    titleLabel.text = @"Paint";
    titleLabel.font = [UIFont boldSystemFontOfSize:17.0f];
    titleLabel.textColor = [UIColor whiteColor];
    [card addSubview:titleLabel];

    UIView *hexPill = [[UIView alloc] initWithFrame:CGRectZero];
    hexPill.layer.cornerRadius = 10.0f;
    hexPill.layer.borderWidth = 0.75f;
    hexPill.layer.borderColor = [UIColor colorWithWhite:1.0f alpha:0.28f].CGColor;
    [card addSubview:hexPill];

    UILabel *hexLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    hexLabel.font = [UIFont boldSystemFontOfSize:11.0f];
    hexLabel.textAlignment = NSTextAlignmentCenter;
    [hexPill addSubview:hexLabel];

    UIButton *doneBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [doneBtn setTitle:CIHomeLoc(@"Done", @"OK", @"Listo") forState:UIControlStateNormal];
    [doneBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    doneBtn.titleLabel.font = [UIFont boldSystemFontOfSize:14.0f];
    doneBtn.backgroundColor = [UIColor colorWithRed:0.20f green:0.52f blue:1.0f alpha:0.95f];
    doneBtn.layer.cornerRadius = 14.0f;
    [doneBtn addTarget:self action:@selector(_doneTapped) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:doneBtn];

    // 4 Mode buttons: Light (Original), Dark, Tinted, Dimmed
    NSArray *modeTitles = @[
        CIHomeLoc(@"Light", @"Original", @"Original"),
        CIHomeLoc(@"Dark", @"Escuro", @"Oscuro"),
        CIHomeLoc(@"Tinted", @"Tingido", @"Teñido"),
        CIHomeLoc(@"Dimmed", @"Suave", @"Atenuado")
    ];
    NSMutableArray *modeBtns = [NSMutableArray arrayWithCapacity:4];
    for (NSInteger i = 0; i < 4; i++) {
        UIButton *mb = [UIButton buttonWithType:UIButtonTypeCustom];
        mb.tag = i;
        [mb setTitle:modeTitles[i] forState:UIControlStateNormal];
        mb.titleLabel.font = [UIFont boldSystemFontOfSize:12.5f];
        mb.titleLabel.adjustsFontSizeToFitWidth = YES;
        mb.titleLabel.minimumScaleFactor = 0.8f;
        mb.layer.cornerRadius = 12.0f;
        mb.layer.borderWidth = 1.25f;
        [mb addTarget:self action:@selector(_modeButtonTapped:) forControlEvents:UIControlEventTouchUpInside];
        [card addSubview:mb];
        [modeBtns addObject:mb];
    }

    // Quick color swatch row (8 vibrant presets for 1-tap switching in Tinted mode)
    UIView *swatchRow = [[UIView alloc] initWithFrame:CGRectZero];
    [card addSubview:swatchRow];

    CITintPreset quickPresets[8] = {
        CITintPresetIOSBlue, CITintPresetSkyCyan, CITintPresetMint, CITintPresetEmerald,
        CITintPresetPurple, CITintPresetRosePink, CITintPresetCrimson, CITintPresetGold
    };
    NSMutableArray *swatchBtns = [NSMutableArray arrayWithCapacity:8];
    for (int i = 0; i < 8; i++) {
        CGFloat sr = 0, sg = 0, sb = 0;
        [CIPreferences presetColor:quickPresets[i] red:&sr green:&sg blue:&sb];
        UIButton *sbBtn = [UIButton buttonWithType:UIButtonTypeCustom];
        sbBtn.tag = (NSInteger)quickPresets[i];
        sbBtn.backgroundColor = [UIColor colorWithRed:sr green:sg blue:sb alpha:1.0f];
        sbBtn.layer.cornerRadius = 13.0f;
        sbBtn.layer.borderWidth = 1.5f;
        sbBtn.layer.borderColor = [UIColor colorWithWhite:1.0f alpha:0.30f].CGColor;
        [sbBtn addTarget:self action:@selector(_swatchTapped:) forControlEvents:UIControlEventTouchUpInside];
        [swatchRow addSubview:sbBtn];
        [swatchBtns addObject:sbBtn];
    }

    // Interactive Rainbow Hue + Saturation Color Bar (shared with Settings!)
    CIColorBarView *colorBar = [[CIColorBarView alloc] initWithFrame:CGRectZero];
    colorBar.showsPreviewBanner = NO;
    colorBar.darkAppearance = YES;
    colorBar.hueTitle = CIHomeLoc(@"Color Spectrum", @"Espectro de Cor", @"Espectro de Color");
    colorBar.saturationTitle = CIHomeLoc(@"Vividness", @"Vividez", @"Saturación");
    colorBar.onColorChanged = ^(CGFloat r, CGFloat g, CGFloat b, BOOL finished) {
        [weakSelf _handleLiveColorBarR:r g:g b:b finished:finished];
    };
    [card addSubview:colorBar];

    // Darkness / Dimmed intensity slider
    UIView *intBox = [[UIView alloc] initWithFrame:CGRectZero];
    [card addSubview:intBox];

    UILabel *intLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    intLabel.text = CIHomeLoc(@"Darkness Intensity", @"Intensidade do Escuro", @"Intensidad de Oscuridad");
    intLabel.font = [UIFont systemFontOfSize:12.0f];
    intLabel.textColor = [UIColor colorWithWhite:0.88f alpha:0.88f];
    [intBox addSubview:intLabel];

    UISlider *intSlider = [[UISlider alloc] initWithFrame:CGRectZero];
    intSlider.minimumValue = 0.50f;
    intSlider.maximumValue = 1.00f;
    intSlider.continuous = YES;
    intSlider.minimumTrackTintColor = [UIColor colorWithRed:0.28f green:0.62f blue:1.0f alpha:1.0f];
    intSlider.maximumTrackTintColor = [UIColor colorWithWhite:1.0f alpha:0.22f];
    [intSlider addTarget:self action:@selector(_intensitySliderMoved:) forControlEvents:UIControlEventValueChanged];
    [intSlider addTarget:self action:@selector(_intensitySliderFinished:) forControlEvents:(UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel)];
    [intBox addSubview:intSlider];

    UILabel *origHint = [[UILabel alloc] initWithFrame:CGRectZero];
    origHint.text = CIHomeLoc(@"Original iOS icons active. Tap Dark, Tinted, or Dimmed to customize live.",
                              @"Ícones originais ativos. Toque em Escuro, Tingido ou Suave para personalizar ao vivo.",
                              @"Iconos originales activos. Toca Oscuro, Teñido o Atenuado para personalizar.");
    origHint.font = [UIFont systemFontOfSize:12.5f];
    origHint.textColor = [UIColor colorWithWhite:0.84f alpha:0.85f];
    origHint.textAlignment = NSTextAlignmentCenter;
    origHint.numberOfLines = 2;
    [card addSubview:origHint];

    // Wire references
    win.paintbrushButtonRef = brushBtn;
    win.sheetCardRef = card;
    win.dismissBackdropRef = backdrop;

    self.overlayWindow = win;
    self.overlayVC = vc;
    self.dismissBackdrop = backdrop;
    self.paintbrushButton = brushBtn;
    self.sheetCard = card;
    self.sheetGrabber = grabber;
    self.sheetTitleIcon = titleIcon;
    self.sheetTitleLabel = titleLabel;
    self.sheetHexPill = hexPill;
    self.sheetHexLabel = hexLabel;
    self.doneButton = doneBtn;
    self.modeButtons = [modeBtns copy];
    self.swatchRowView = swatchRow;
    self.swatchButtons = [swatchBtns copy];
    self.colorBarView = colorBar;
    self.intensityContainer = intBox;
    self.intensityLabel = intLabel;
    self.intensitySlider = intSlider;
    self.originalHintLabel = origHint;

    [self syncFromPreferences];
    [self _layoutOverlayViews];
}

#pragma mark - Layout

- (CGFloat)_topSafeInset {
    CGFloat top = 22.0f;
    CGRect sbFrame = [UIApplication sharedApplication].statusBarFrame;
    CGFloat sbH = MIN(sbFrame.size.width, sbFrame.size.height);
    if (sbH > top && sbH < 64.0f) {
        top = sbH;
    }
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wpartial-availability"
    if ([self.overlayVC.view respondsToSelector:@selector(safeAreaInsets)]) {
        CGFloat saTop = self.overlayVC.view.safeAreaInsets.top;
        if (saTop > top) top = saTop;
    }
#pragma clang diagnostic pop
    return top;
}

- (CGFloat)_bottomSafeInset {
    CGFloat bot = 12.0f;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wpartial-availability"
    if ([self.overlayVC.view respondsToSelector:@selector(safeAreaInsets)]) {
        CGFloat saBot = self.overlayVC.view.safeAreaInsets.bottom;
        if (saBot > 0.0f) bot = saBot + 8.0f;
    }
#pragma clang diagnostic pop
    return bot;
}

- (CGFloat)_desiredSheetHeight {
    CIPreferences *prefs = [CIPreferences sharedPreferences];
    if (prefs.enabled && prefs.mode == CIIconModeTinted) {
        return 254.0f;
    }
    return 174.0f;
}

- (void)_layoutOverlayViews {
    if (!self.overlayVC) return;
    CGRect bounds = self.overlayVC.view.bounds;
    CGFloat w = CGRectGetWidth(bounds);
    CGFloat h = CGRectGetHeight(bounds);
    if (w <= 0.0f || h <= 0.0f) return;

    self.dismissBackdrop.frame = bounds;

    CGFloat topInset = [self _topSafeInset];
    self.paintbrushButton.frame = CGRectMake(18.0f, topInset + 10.0f, 44.0f, 44.0f);

    CGFloat bottomInset = [self _bottomSafeInset];
    CGFloat maxSheetW = (w > 500.0f) ? 440.0f : (w - 20.0f);
    CGFloat sheetW = MIN(maxSheetW, w - 20.0f);
    CGFloat sheetH = [self _desiredSheetHeight];
    CGFloat sheetX = floorf((w - sheetW) * 0.5f);
    CGFloat visibleY = h - sheetH - bottomInset;
    CGFloat hiddenY = h + 20.0f;

    self.sheetCard.frame = CGRectMake(sheetX, self.sheetPresented ? visibleY : hiddenY, sheetW, sheetH);

    // Subviews inside sheetCard
    self.sheetGrabber.frame = CGRectMake(floorf((sheetW - 38.0f) * 0.5f), 8.0f, 38.0f, 4.0f);

    CGFloat pad = 16.0f;
    self.sheetTitleIcon.frame = CGRectMake(pad, 22.0f, 20.0f, 20.0f);
    self.sheetTitleLabel.frame = CGRectMake(pad + 26.0f, 20.0f, 70.0f, 24.0f);
    self.sheetHexPill.frame = CGRectMake(pad + 86.0f, 22.0f, 76.0f, 20.0f);
    self.sheetHexLabel.frame = self.sheetHexPill.bounds;

    self.doneButton.frame = CGRectMake(sheetW - pad - 64.0f, 18.0f, 64.0f, 28.0f);

    // 4 Mode buttons row
    CGFloat btnSpacing = 8.0f;
    CGFloat btnW = floorf((sheetW - pad * 2.0f - btnSpacing * 3.0f) / 4.0f);
    CGFloat modeY = 56.0f;
    for (NSUInteger i = 0; i < self.modeButtons.count; i++) {
        UIButton *mb = self.modeButtons[i];
        mb.frame = CGRectMake(pad + i * (btnW + btnSpacing), modeY, btnW, 38.0f);
    }

    // Dynamic body section
    CGFloat bodyY = 106.0f;
    CGFloat bodyW = sheetW - pad * 2.0f;

    self.swatchRowView.frame = CGRectMake(pad, bodyY, bodyW, 30.0f);
    CGFloat dotSize = 26.0f;
    CGFloat dotSpacing = (self.swatchButtons.count > 1)
        ? floorf((bodyW - dotSize * (CGFloat)self.swatchButtons.count) / (CGFloat)(self.swatchButtons.count - 1))
        : 0.0f;
    CGFloat totalDotsW = dotSize * (CGFloat)self.swatchButtons.count + dotSpacing * (CGFloat)(self.swatchButtons.count - 1);
    CGFloat dotStartX = floorf((bodyW - totalDotsW) * 0.5f);
    for (NSUInteger i = 0; i < self.swatchButtons.count; i++) {
        UIButton *sb = self.swatchButtons[i];
        sb.frame = CGRectMake(dotStartX + i * (dotSize + dotSpacing), 2.0f, dotSize, dotSize);
    }

    self.colorBarView.frame = CGRectMake(pad, bodyY + 38.0f, bodyW, 96.0f);

    self.intensityContainer.frame = CGRectMake(pad, bodyY + 4.0f, bodyW, 54.0f);
    self.intensityLabel.frame = CGRectMake(2.0f, 0.0f, bodyW - 4.0f, 18.0f);
    self.intensitySlider.frame = CGRectMake(0.0f, 20.0f, bodyW, 30.0f);

    self.originalHintLabel.frame = CGRectMake(pad + 6.0f, bodyY + 8.0f, bodyW - 12.0f, 44.0f);
}

#pragma mark - Visibility & Presentation

- (void)setHomeEditingActive:(BOOL)editing {
    dispatch_async(dispatch_get_main_queue(), ^{
        CIPreferences *prefs = [CIPreferences sharedPreferences];
        if (editing && !prefs.showHomeEditor) {
            return;
        }

        if (self.editingActive == editing) {
            return;
        }
        self.editingActive = editing;

        if (editing) {
            [self _ensureOverlayBuilt];
            [self syncFromPreferences];
            self.overlayWindow.hidden = NO;
            self.paintbrushButton.hidden = NO;
            self.paintbrushButton.transform = CGAffineTransformMakeScale(0.65f, 0.65f);
            self.paintbrushButton.alpha = 0.0f;
            [self _layoutOverlayViews];

            [UIView animateWithDuration:0.32
                                  delay:0.0
                 usingSpringWithDamping:0.72
                  initialSpringVelocity:0.6
                                options:UIViewAnimationOptionAllowUserInteraction
                             animations:^{
                                 self.paintbrushButton.transform = CGAffineTransformIdentity;
                                 self.paintbrushButton.alpha = 1.0f;
                             }
                             completion:nil];
        } else {
            if (self.sheetPresented) {
                [self dismissSheetAnimated:YES];
            }
            if (!self.overlayWindow) return;

            [UIView animateWithDuration:0.20 animations:^{
                self.paintbrushButton.alpha = 0.0f;
                self.paintbrushButton.transform = CGAffineTransformMakeScale(0.75f, 0.75f);
            } completion:^(BOOL finished) {
                if (!self.editingActive && !self.sheetPresented) {
                    self.paintbrushButton.hidden = YES;
                    self.overlayWindow.hidden = YES;
                }
            }];
        }
    });
}

- (void)_presentSheet {
    [self _ensureOverlayBuilt];
    [self syncFromPreferences];

    self.sheetPresented = YES;
    self.overlayWindow.hidden = NO;
    self.overlayWindow.sheetOpen = YES;
    self.dismissBackdrop.hidden = NO;
    self.sheetCard.hidden = NO;

    // Position sheet just off-screen at bottom before sliding in
    CGRect bounds = self.overlayVC.view.bounds;
    CGFloat h = CGRectGetHeight(bounds);
    CGRect startFrame = self.sheetCard.frame;
    startFrame.origin.y = h + 20.0f;
    self.sheetCard.frame = startFrame;

    [UIView animateWithDuration:0.34
                          delay:0.0
         usingSpringWithDamping:0.84
          initialSpringVelocity:0.5
                        options:UIViewAnimationOptionAllowUserInteraction
                     animations:^{
                         self.paintbrushButton.alpha = 0.0f;
                         [self _layoutOverlayViews];
                     }
                     completion:nil];
}

- (void)dismissSheetAnimated:(BOOL)animated {
    if (!self.sheetPresented) return;
    self.sheetPresented = NO;
    self.overlayWindow.sheetOpen = NO;
    self.dismissBackdrop.hidden = YES;

    void (^hideBlock)(void) = ^{
        [self _layoutOverlayViews];
        if (self.editingActive) {
            self.paintbrushButton.alpha = 1.0f;
        }
    };
    void (^doneBlock)(BOOL) = ^(BOOL finished) {
        if (!self.sheetPresented) {
            self.sheetCard.hidden = YES;
            if (!self.editingActive) {
                self.paintbrushButton.hidden = YES;
                self.overlayWindow.hidden = YES;
            }
        }
    };

    if (animated) {
        [UIView animateWithDuration:0.24 animations:hideBlock completion:doneBlock];
    } else {
        hideBlock();
        doneBlock(YES);
    }
}

#pragma mark - State Sync

- (void)syncFromPreferences {
    if (!self.overlayWindow) return;

    CIPreferences *prefs = [CIPreferences sharedPreferences];
    NSInteger activeIdx = 0; // Light / Original
    if (prefs.enabled) {
        if (prefs.mode == CIIconModeDark) activeIdx = 1;
        else if (prefs.mode == CIIconModeTinted) activeIdx = 2;
        else activeIdx = 3;
    }

    UIColor *tintCol = [prefs resolvedTintColor];
    CGFloat tr = 0, tg = 0, tb = 0;
    [prefs resolvedTintRed:&tr green:&tg blue:&tb];

    // Subtle tinted ring on paintbrush button when Tinted mode is active
    if (prefs.enabled && prefs.mode == CIIconModeTinted) {
        self.paintbrushButton.layer.borderColor = [tintCol colorWithAlphaComponent:0.90f].CGColor;
        self.paintbrushButton.layer.borderWidth = 1.8f;
    } else {
        self.paintbrushButton.layer.borderColor = [UIColor colorWithWhite:1.0f alpha:0.28f].CGColor;
        self.paintbrushButton.layer.borderWidth = 1.0f;
    }

    for (UIButton *mb in self.modeButtons) {
        BOOL sel = (mb.tag == activeIdx);
        if (sel) {
            UIColor *accent = (activeIdx == 2) ? tintCol : [UIColor whiteColor];
            mb.backgroundColor = [accent colorWithAlphaComponent:0.24f];
            mb.layer.borderColor = accent.CGColor;
            [mb setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        } else {
            mb.backgroundColor = [UIColor colorWithWhite:1.0f alpha:0.08f];
            mb.layer.borderColor = [UIColor colorWithWhite:1.0f alpha:0.14f].CGColor;
            [mb setTitleColor:[UIColor colorWithWhite:0.84f alpha:0.90f] forState:UIControlStateNormal];
        }
    }

    BOOL isTinted = (activeIdx == 2);
    BOOL isDarkOrDim = (activeIdx == 1 || activeIdx == 3);
    BOOL isOriginal = (activeIdx == 0);

    self.sheetHexPill.hidden = !isTinted;
    if (isTinted) {
        self.sheetHexPill.backgroundColor = tintCol;
        self.sheetHexLabel.text = [prefs resolvedTintHexString];
        CGFloat lum = 0.2126f * tr + 0.7152f * tg + 0.0722f * tb;
        self.sheetHexLabel.textColor = (lum > 0.60f) ? [UIColor colorWithWhite:0.08f alpha:0.92f] : [UIColor whiteColor];
    }

    self.swatchRowView.hidden = !isTinted;
    self.colorBarView.hidden = !isTinted;
    self.intensityContainer.hidden = !isDarkOrDim;
    self.originalHintLabel.hidden = !isOriginal;

    [self.colorBarView setColorRed:tr green:tg blue:tb];
    self.intensitySlider.value = (float)prefs.darknessIntensity;

    for (UIButton *sb in self.swatchButtons) {
        BOOL match = (prefs.tintPreset != CITintPresetCustom && sb.tag == (NSInteger)prefs.tintPreset);
        sb.layer.borderColor = match ? [UIColor whiteColor].CGColor : [UIColor colorWithWhite:1.0f alpha:0.28f].CGColor;
        sb.layer.borderWidth = match ? 2.5f : 1.25f;
    }

    if (self.sheetPresented) {
        [UIView animateWithDuration:0.22 animations:^{
            [self _layoutOverlayViews];
        }];
    }
}

#pragma mark - Throttled Real-Time Icon Refresh

- (void)_scheduleLiveVisibleRefresh {
    CFTimeInterval now = CACurrentMediaTime();
    CFTimeInterval elapsed = now - self.lastLiveRefreshTime;
    const CFTimeInterval minInterval = 0.13;

    if (elapsed >= minInterval) {
        self.lastLiveRefreshTime = now;
        if (self.onRefreshIcons) {
            self.onRefreshIcons(YES);
        }
        return;
    }

    if (self.liveRefreshPending) return;
    self.liveRefreshPending = YES;
    double delay = minInterval - elapsed;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        self.liveRefreshPending = NO;
        self.lastLiveRefreshTime = CACurrentMediaTime();
        if (self.onRefreshIcons) {
            self.onRefreshIcons(YES);
        }
    });
}

- (void)_triggerFullPersistAndRefresh {
    [[CIPreferences sharedPreferences] persistCurrentPreferencesAndNotify:NO];
    self.lastLiveRefreshTime = CACurrentMediaTime();
    if (self.onRefreshIcons) {
        self.onRefreshIcons(NO);
    }
}

#pragma mark - Control Actions

- (void)_paintbrushTapped {
    if (self.sheetPresented) {
        [self dismissSheetAnimated:YES];
    } else {
        [self _presentSheet];
    }
}

- (void)_backdropTapped {
    [self dismissSheetAnimated:YES];
}

- (void)_doneTapped {
    [self dismissSheetAnimated:YES];
}

- (void)_modeButtonTapped:(UIButton *)sender {
    CIPreferences *prefs = [CIPreferences sharedPreferences];
    if (sender.tag == 0) {
        [prefs applyLiveEnabled:NO mode:prefs.mode persist:NO];
    } else if (sender.tag == 1) {
        [prefs applyLiveEnabled:YES mode:CIIconModeDark persist:NO];
    } else if (sender.tag == 2) {
        [prefs applyLiveEnabled:YES mode:CIIconModeTinted persist:NO];
    } else {
        [prefs applyLiveEnabled:YES mode:CIIconModeDimmed persist:NO];
    }
    [self syncFromPreferences];
    [self _triggerFullPersistAndRefresh];
}

- (void)_swatchTapped:(UIButton *)sender {
    CITintPreset preset = (CITintPreset)sender.tag;
    CIPreferences *prefs = [CIPreferences sharedPreferences];
    if (!prefs.enabled || prefs.mode != CIIconModeTinted) {
        [prefs applyLiveEnabled:YES mode:CIIconModeTinted persist:NO];
    }
    [prefs applyLiveTintRed:0 green:0 blue:0 preset:preset persist:NO];
    [self syncFromPreferences];
    [self _triggerFullPersistAndRefresh];
}

- (void)_handleLiveColorBarR:(CGFloat)r g:(CGFloat)g b:(CGFloat)b finished:(BOOL)finished {
    CIPreferences *prefs = [CIPreferences sharedPreferences];
    if (!prefs.enabled || prefs.mode != CIIconModeTinted) {
        [prefs applyLiveEnabled:YES mode:CIIconModeTinted persist:NO];
    }
    [prefs applyLiveTintRed:r green:g blue:b preset:CITintPresetCustom persist:NO];

    UIColor *col = [UIColor colorWithRed:r green:g blue:b alpha:1.0f];
    self.sheetHexPill.backgroundColor = col;
    self.sheetHexLabel.text = [prefs resolvedTintHexString];
    CGFloat lum = 0.2126f * r + 0.7152f * g + 0.0722f * b;
    self.sheetHexLabel.textColor = (lum > 0.60f) ? [UIColor colorWithWhite:0.08f alpha:0.92f] : [UIColor whiteColor];

    for (UIButton *sb in self.swatchButtons) {
        sb.layer.borderColor = [UIColor colorWithWhite:1.0f alpha:0.28f].CGColor;
        sb.layer.borderWidth = 1.25f;
    }

    if (finished) {
        [self syncFromPreferences];
        [self _triggerFullPersistAndRefresh];
    } else {
        [self _scheduleLiveVisibleRefresh];
    }
}

- (void)_intensitySliderMoved:(UISlider *)slider {
    [[CIPreferences sharedPreferences] applyLiveDarknessIntensity:(CGFloat)slider.value persist:NO];
    [self _scheduleLiveVisibleRefresh];
}

- (void)_intensitySliderFinished:(UISlider *)slider {
    [[CIPreferences sharedPreferences] applyLiveDarknessIntensity:(CGFloat)slider.value persist:NO];
    [self _triggerFullPersistAndRefresh];
}

@end
