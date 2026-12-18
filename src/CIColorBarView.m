#import "CIColorBarView.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>

static UIImage *CITransparentPixelImage(void) {
    static UIImage *img = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        UIGraphicsBeginImageContextWithOptions(CGSizeMake(1.0f, 1.0f), NO, 1.0f);
        img = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
    });
    return img;
}

static UIImage *CIMakeThumbImage(CGFloat diameter, UIColor *fillColor) {
    CGFloat pad = 3.0f;
    CGFloat canvas = diameter + pad * 2.0f;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(canvas, canvas), NO, 0.0f);
    CGContextRef ctx = UIGraphicsGetCurrentContext();

    CGRect circleRect = CGRectMake(pad, pad, diameter, diameter);

    CGContextSaveGState(ctx);
    CGContextSetShadowWithColor(ctx, CGSizeMake(0.0f, 1.5f), 3.0f,
                                [UIColor colorWithWhite:0.0f alpha:0.35f].CGColor);
    [[UIColor whiteColor] setFill];
    CGContextFillEllipseInRect(ctx, circleRect);
    CGContextRestoreGState(ctx);

    CGRect innerRect = CGRectInset(circleRect, 3.0f, 3.0f);
    [(fillColor ?: [UIColor colorWithRed:0.25f green:0.61f blue:1.0f alpha:1.0f]) setFill];
    CGContextFillEllipseInRect(ctx, innerRect);

    [[UIColor colorWithWhite:0.0f alpha:0.14f] setStroke];
    CGContextSetLineWidth(ctx, 0.75f);
    CGContextStrokeEllipseInRect(ctx, CGRectInset(innerRect, 0.4f, 0.4f));

    UIImage *thumb = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return thumb;
}

static void CIRgbToHsb(CGFloat r, CGFloat g, CGFloat b, CGFloat *h, CGFloat *s, CGFloat *v) {
    CGFloat mx = MAX(r, MAX(g, b));
    CGFloat mn = MIN(r, MIN(g, b));
    CGFloat d = mx - mn;
    *v = mx;
    *s = (mx > 1e-5f) ? (d / mx) : 0.0f;
    if (d < 1e-5f) {
        *h = 0.0f;
        return;
    }
    CGFloat hh = 0.0f;
    if (mx == r) {
        hh = fmod((g - b) / d, 6.0);
        if (hh < 0.0f) hh += 6.0f;
    } else if (mx == g) {
        hh = ((b - r) / d) + 2.0f;
    } else {
        hh = ((r - g) / d) + 4.0f;
    }
    *h = hh / 6.0f;
}

static void CIHsbToRgb(CGFloat h, CGFloat s, CGFloat v, CGFloat *r, CGFloat *g, CGFloat *b) {
    CGFloat c = v * s;
    CGFloat hp = fmod(h * 6.0, 6.0);
    if (hp < 0.0f) hp += 6.0f;
    CGFloat x = c * (1.0f - fabs(fmod(hp, 2.0) - 1.0));
    CGFloat m = v - c;
    CGFloat r1 = 0, g1 = 0, b1 = 0;
    if (hp < 1.0f)      { r1 = c; g1 = x; b1 = 0; }
    else if (hp < 2.0f) { r1 = x; g1 = c; b1 = 0; }
    else if (hp < 3.0f) { r1 = 0; g1 = c; b1 = x; }
    else if (hp < 4.0f) { r1 = 0; g1 = x; b1 = c; }
    else if (hp < 5.0f) { r1 = x; g1 = 0; b1 = c; }
    else                { r1 = c; g1 = 0; b1 = x; }
    *r = MIN(1.0f, MAX(0.0f, r1 + m));
    *g = MIN(1.0f, MAX(0.0f, g1 + m));
    *b = MIN(1.0f, MAX(0.0f, b1 + m));
}

#pragma mark - CIGradientSlider

@interface CIGradientSlider ()
@property (nonatomic, strong) UIView *trackView;
@property (nonatomic, strong) CAGradientLayer *gradientLayer;
@end

@implementation CIGradientSlider

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _trackHeight = 20.0f;
        _thumbDiameter = 26.0f;
        self.minimumValue = 0.0f;
        self.maximumValue = 1.0f;
        self.continuous = YES;

        UIImage *clear = CITransparentPixelImage();
        [self setMinimumTrackImage:clear forState:UIControlStateNormal];
        [self setMaximumTrackImage:clear forState:UIControlStateNormal];

        _trackView = [[UIView alloc] initWithFrame:CGRectZero];
        _trackView.userInteractionEnabled = NO;
        _trackView.layer.masksToBounds = YES;
        _trackView.layer.borderWidth = 0.75f;
        _trackView.layer.borderColor = [UIColor colorWithWhite:1.0f alpha:0.22f].CGColor;
        [self insertSubview:_trackView atIndex:0];

        _gradientLayer = [CAGradientLayer layer];
        _gradientLayer.startPoint = CGPointMake(0.0f, 0.5f);
        _gradientLayer.endPoint = CGPointMake(1.0f, 0.5f);
        [_trackView.layer addSublayer:_gradientLayer];

        self.thumbFillColor = [UIColor colorWithRed:0.25f green:0.61f blue:1.0f alpha:1.0f];

        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(_handleTrackTap:)];
        tap.cancelsTouchesInView = NO;
        [self addGestureRecognizer:tap];
    }
    return self;
}

- (void)setGradientCGColors:(NSArray *)gradientCGColors {
    _gradientCGColors = [gradientCGColors copy];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.gradientLayer.colors = _gradientCGColors;
    [CATransaction commit];
}

- (void)setThumbFillColor:(UIColor *)thumbFillColor {
    _thumbFillColor = thumbFillColor;
    UIImage *thumb = CIMakeThumbImage(self.thumbDiameter, thumbFillColor);
    [self setThumbImage:thumb forState:UIControlStateNormal];
    [self setThumbImage:thumb forState:UIControlStateHighlighted];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = CGRectGetWidth(self.bounds);
    CGFloat h = CGRectGetHeight(self.bounds);
    if (w <= 0.0f || h <= 0.0f) return;

    CGFloat inset = self.thumbDiameter * 0.35f;
    CGFloat trackW = MAX(20.0f, w - inset * 2.0f);
    CGFloat trackY = floorf((h - self.trackHeight) * 0.5f);
    self.trackView.frame = CGRectMake(inset, trackY, trackW, self.trackHeight);
    self.trackView.layer.cornerRadius = self.trackHeight * 0.5f;

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.gradientLayer.frame = self.trackView.bounds;
    [CATransaction commit];

    [self sendSubviewToBack:self.trackView];
}

- (void)_handleTrackTap:(UITapGestureRecognizer *)gr {
    if (gr.state != UIGestureRecognizerStateEnded) return;
    CGPoint pt = [gr locationInView:self.trackView];
    CGFloat tw = CGRectGetWidth(self.trackView.bounds);
    if (tw <= 1.0f) return;
    CGFloat frac = MIN(1.0f, MAX(0.0f, pt.x / tw));
    float newVal = self.minimumValue + (float)frac * (self.maximumValue - self.minimumValue);
    [self setValue:newVal animated:NO];
    [self sendActionsForControlEvents:UIControlEventValueChanged];
    [self sendActionsForControlEvents:UIControlEventTouchUpInside];
}

@end

#pragma mark - CIColorBarView

@interface CIColorBarView ()
@property (nonatomic, strong) UIView *bannerView;
@property (nonatomic, strong) UILabel *hexLabel;
@property (nonatomic, strong) UILabel *hueLabel;
@property (nonatomic, strong) UILabel *satLabel;
@property (nonatomic, strong) CIGradientSlider *hueSlider;
@property (nonatomic, strong) CIGradientSlider *satSlider;
@property (nonatomic, assign) CGFloat hue;
@property (nonatomic, assign) CGFloat saturation;
@end

@implementation CIColorBarView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _showsPreviewBanner = YES;
        _darkAppearance = NO;
        _hue = 0.585f;
        _saturation = 0.75f;
        _hueTitle = @"Color";
        _saturationTitle = @"Vividness";

        self.backgroundColor = [UIColor clearColor];

        _bannerView = [[UIView alloc] initWithFrame:CGRectZero];
        _bannerView.layer.cornerRadius = 10.0f;
        _bannerView.layer.masksToBounds = YES;
        _bannerView.layer.borderWidth = 0.75f;
        _bannerView.layer.borderColor = [UIColor colorWithWhite:0.0f alpha:0.15f].CGColor;
        [self addSubview:_bannerView];

        _hexLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _hexLabel.font = [UIFont boldSystemFontOfSize:13.0f];
        _hexLabel.textAlignment = NSTextAlignmentCenter;
        [_bannerView addSubview:_hexLabel];

        _hueLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _hueLabel.font = [UIFont systemFontOfSize:12.0f];
        [self addSubview:_hueLabel];

        _satLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _satLabel.font = [UIFont systemFontOfSize:12.0f];
        [self addSubview:_satLabel];

        _hueSlider = [[CIGradientSlider alloc] initWithFrame:CGRectZero];
        _hueSlider.trackHeight = 22.0f;
        _hueSlider.thumbDiameter = 26.0f;
        _hueSlider.gradientCGColors = @[
            (id)[UIColor colorWithHue:0.00f saturation:0.92f brightness:1.0f alpha:1.0f].CGColor,
            (id)[UIColor colorWithHue:0.16f saturation:0.92f brightness:1.0f alpha:1.0f].CGColor,
            (id)[UIColor colorWithHue:0.33f saturation:0.92f brightness:1.0f alpha:1.0f].CGColor,
            (id)[UIColor colorWithHue:0.50f saturation:0.92f brightness:1.0f alpha:1.0f].CGColor,
            (id)[UIColor colorWithHue:0.66f saturation:0.92f brightness:1.0f alpha:1.0f].CGColor,
            (id)[UIColor colorWithHue:0.83f saturation:0.92f brightness:1.0f alpha:1.0f].CGColor,
            (id)[UIColor colorWithHue:1.00f saturation:0.92f brightness:1.0f alpha:1.0f].CGColor
        ];
        [_hueSlider addTarget:self action:@selector(_sliderMoved:) forControlEvents:UIControlEventValueChanged];
        [_hueSlider addTarget:self action:@selector(_sliderFinished:) forControlEvents:(UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel)];
        [self addSubview:_hueSlider];

        _satSlider = [[CIGradientSlider alloc] initWithFrame:CGRectZero];
        _satSlider.trackHeight = 18.0f;
        _satSlider.thumbDiameter = 24.0f;
        [_satSlider addTarget:self action:@selector(_sliderMoved:) forControlEvents:UIControlEventValueChanged];
        [_satSlider addTarget:self action:@selector(_sliderFinished:) forControlEvents:(UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel)];
        [self addSubview:_satSlider];

        [self _refreshVisuals];
    }
    return self;
}

- (void)setShowsPreviewBanner:(BOOL)showsPreviewBanner {
    _showsPreviewBanner = showsPreviewBanner;
    self.bannerView.hidden = !showsPreviewBanner;
    [self setNeedsLayout];
}

- (void)setDarkAppearance:(BOOL)darkAppearance {
    _darkAppearance = darkAppearance;
    [self _refreshVisuals];
}

- (void)setHueTitle:(NSString *)hueTitle {
    _hueTitle = [hueTitle copy];
    self.hueLabel.text = _hueTitle;
}

- (void)setSaturationTitle:(NSString *)saturationTitle {
    _saturationTitle = [saturationTitle copy];
    self.satLabel.text = _saturationTitle;
}

- (void)setColorRed:(CGFloat)r green:(CGFloat)g blue:(CGFloat)b {
    CGFloat h = 0.0f, s = 0.0f, v = 1.0f;
    CIRgbToHsb(r, g, b, &h, &s, &v);
    if (s > 0.04f) {
        self.hue = h;
    }
    self.saturation = MIN(1.0f, MAX(0.0f, s));
    self.hueSlider.value = (float)self.hue;
    self.satSlider.value = (float)self.saturation;
    [self _refreshVisuals];
}

- (void)currentRed:(CGFloat *)outR green:(CGFloat *)outG blue:(CGFloat *)outB {
    // Keep brightness luminous (0.94..1.0) so tinted icons always glow vibrantly on dark tiles
    CGFloat brightness = 0.94f + 0.06f * self.saturation;
    CGFloat r = 0, g = 0, b = 0;
    CIHsbToRgb(self.hue, self.saturation, brightness, &r, &g, &b);
    if (outR) *outR = r;
    if (outG) *outG = g;
    if (outB) *outB = b;
}

- (void)_refreshVisuals {
    CGFloat r = 0, g = 0, b = 0;
    [self currentRed:&r green:&g blue:&b];
    UIColor *activeColor = [UIColor colorWithRed:r green:g blue:b alpha:1.0f];

    CGFloat hr = 0, hg = 0, hb = 0;
    CIHsbToRgb(self.hue, 1.0f, 1.0f, &hr, &hg, &hb);
    UIColor *pureHueColor = [UIColor colorWithRed:hr green:hg blue:hb alpha:1.0f];
    UIColor *silverColor = [UIColor colorWithRed:0.90f green:0.92f blue:0.95f alpha:1.0f];

    self.hueSlider.thumbFillColor = pureHueColor;
    self.satSlider.gradientCGColors = @[ (id)silverColor.CGColor, (id)pureHueColor.CGColor ];
    self.satSlider.thumbFillColor = activeColor;

    self.bannerView.backgroundColor = activeColor;
    int ri = (int)round(r * 255.0);
    int gi = (int)round(g * 255.0);
    int bi = (int)round(b * 255.0);
    self.hexLabel.text = [NSString stringWithFormat:@"#%02X%02X%02X", ri, gi, bi];

    CGFloat lum = 0.2126f * r + 0.7152f * g + 0.0722f * b;
    self.hexLabel.textColor = (lum > 0.60f) ? [UIColor colorWithWhite:0.08f alpha:0.92f] : [UIColor whiteColor];

    UIColor *labelColor = self.darkAppearance
        ? [UIColor colorWithWhite:0.88f alpha:0.85f]
        : [UIColor colorWithRed:0.42f green:0.42f blue:0.46f alpha:1.0f];
    self.hueLabel.textColor = labelColor;
    self.satLabel.textColor = labelColor;
    self.hueLabel.text = self.hueTitle;
    self.satLabel.text = self.saturationTitle;
}

- (void)_sliderMoved:(CIGradientSlider *)sender {
    self.hue = (CGFloat)self.hueSlider.value;
    self.saturation = (CGFloat)self.satSlider.value;
    [self _refreshVisuals];

    if (self.onColorChanged) {
        CGFloat r = 0, g = 0, b = 0;
        [self currentRed:&r green:&g blue:&b];
        self.onColorChanged(r, g, b, NO);
    }
}

- (void)_sliderFinished:(CIGradientSlider *)sender {
    self.hue = (CGFloat)self.hueSlider.value;
    self.saturation = (CGFloat)self.satSlider.value;
    [self _refreshVisuals];

    if (self.onColorChanged) {
        CGFloat r = 0, g = 0, b = 0;
        [self currentRed:&r green:&g blue:&b];
        self.onColorChanged(r, g, b, YES);
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = CGRectGetWidth(self.bounds);
    if (w <= 0.0f) return;

    CGFloat y = 0.0f;
    if (self.showsPreviewBanner) {
        self.bannerView.hidden = NO;
        self.bannerView.frame = CGRectMake(0.0f, y, w, 28.0f);
        self.hexLabel.frame = self.bannerView.bounds;
        y += 36.0f;
    } else {
        self.bannerView.hidden = YES;
    }

    self.hueLabel.frame = CGRectMake(2.0f, y, w - 4.0f, 15.0f);
    y += 16.0f;
    self.hueSlider.frame = CGRectMake(0.0f, y, w, 30.0f);
    y += 34.0f;

    self.satLabel.frame = CGRectMake(2.0f, y, w - 4.0f, 15.0f);
    y += 16.0f;
    self.satSlider.frame = CGRectMake(0.0f, y, w, 28.0f);
}

@end
