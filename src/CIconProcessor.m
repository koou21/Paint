#import "CIconProcessor.h"
#import <objc/runtime.h>
#import <math.h>

static const void *kCIProcessedRevisionKey = &kCIProcessedRevisionKey;

static inline float clampf01(float v) {
    if (v < 0.0f) return 0.0f;
    if (v > 1.0f) return 1.0f;
    return v;
}

static inline float lerpf(float a, float b, float t) {
    return a + (b - a) * t;
}

static inline float smoothstepf(float edge0, float edge1, float x) {
    float t = clampf01((x - edge0) / (edge1 - edge0));
    return t * t * (3.0f - 2.0f * t);
}

static inline float rgbLuma(float r, float g, float b) {
    return 0.2126f * r + 0.7152f * g + 0.0722f * b;
}

static inline float rgbSat(float r, float g, float b) {
    float mx = fmaxf(r, fmaxf(g, b));
    float mn = fminf(r, fminf(g, b));
    return (mx > 1e-4f) ? ((mx - mn) / mx) : 0.0f;
}

static inline float perceptualDist255(float r1, float g1, float b1, float r2, float g2, float b2) {
    float dr = r1 - r2;
    float dg = g1 - g2;
    float db = b1 - b2;
    return sqrtf(0.299f * dr * dr + 0.587f * dg * dg + 0.114f * db * db) * 1.45f;
}

static void rgbToHsv(float r, float g, float b, float *h, float *s, float *v) {
    float mx = fmaxf(r, fmaxf(g, b));
    float mn = fminf(r, fminf(g, b));
    float d = mx - mn;
    *v = mx;
    *s = (mx > 1e-5f) ? (d / mx) : 0.0f;
    if (d < 1e-5f) {
        *h = 0.0f;
        return;
    }
    if (mx == r) {
        *h = fmodf(((g - b) / d), 6.0f);
        if (*h < 0.0f) *h += 6.0f;
    } else if (mx == g) {
        *h = ((b - r) / d) + 2.0f;
    } else {
        *h = ((r - g) / d) + 4.0f;
    }
    *h /= 6.0f;
}

static void hsvToRgb(float h, float s, float v, float *r, float *g, float *b) {
    float c = v * s;
    float hp = fmodf(h * 6.0f, 6.0f);
    if (hp < 0.0f) hp += 6.0f;
    float x = c * (1.0f - fabsf(fmodf(hp, 2.0f) - 1.0f));
    float m = v - c;
    float r1 = 0, g1 = 0, b1 = 0;
    if (hp < 1.0f)      { r1 = c; g1 = x; b1 = 0; }
    else if (hp < 2.0f) { r1 = x; g1 = c; b1 = 0; }
    else if (hp < 3.0f) { r1 = 0; g1 = c; b1 = x; }
    else if (hp < 4.0f) { r1 = 0; g1 = x; b1 = c; }
    else if (hp < 5.0f) { r1 = x; g1 = 0; b1 = c; }
    else                { r1 = c; g1 = 0; b1 = x; }
    *r = clampf01(r1 + m);
    *g = clampf01(g1 + m);
    *b = clampf01(b1 + m);
}

typedef struct {
    float r, g, b;
    int count;
} CIRGBBucket;

static void findDominantColor(const uint8_t *rgba, int w, int h,
                              int x0, int x1, int y0, int y1,
                              float *outR, float *outG, float *outB,
                              int *outTotalOpaque) {
    // 16x16x16 color histogram = 4096 bins
    uint16_t counts[4096];
    memset(counts, 0, sizeof(counts));
    int total = 0;

    if (x0 < 0) x0 = 0;
    if (y0 < 0) y0 = 0;
    if (x1 > w) x1 = w;
    if (y1 > h) y1 = h;

    for (int y = y0; y < y1; y++) {
        const uint8_t *row = rgba + (size_t)y * (size_t)w * 4;
        for (int x = x0; x < x1; x++) {
            uint8_t a = row[x * 4 + 3];
            if (a < 230) continue;
            float invA = 255.0f / (float)a;
            int r = (int)fminf(255.0f, row[x * 4 + 0] * invA);
            int g = (int)fminf(255.0f, row[x * 4 + 1] * invA);
            int b = (int)fminf(255.0f, row[x * 4 + 2] * invA);
            int idx = ((r >> 4) << 8) | ((g >> 4) << 4) | (b >> 4);
            if (counts[idx] < 65535) counts[idx]++;
            total++;
        }
    }

    *outTotalOpaque = total;
    if (total == 0) {
        *outR = *outG = *outB = 0.0f;
        return;
    }

    int bestIdx = 0;
    int bestCount = 0;
    for (int i = 0; i < 4096; i++) {
        if (counts[i] > bestCount) {
            bestCount = counts[i];
            bestIdx = i;
        }
    }

    float estR = (float)(((bestIdx >> 8) & 0xF) * 16 + 8);
    float estG = (float)(((bestIdx >> 4) & 0xF) * 16 + 8);
    float estB = (float)((bestIdx & 0xF) * 16 + 8);

    // Refine dominant color by averaging nearby samples within distance 28
    double sumR = 0, sumG = 0, sumB = 0;
    int nearCount = 0;
    for (int y = y0; y < y1; y++) {
        const uint8_t *row = rgba + (size_t)y * (size_t)w * 4;
        for (int x = x0; x < x1; x++) {
            uint8_t a = row[x * 4 + 3];
            if (a < 230) continue;
            float invA = 255.0f / (float)a;
            float r = fminf(255.0f, row[x * 4 + 0] * invA);
            float g = fminf(255.0f, row[x * 4 + 1] * invA);
            float b = fminf(255.0f, row[x * 4 + 2] * invA);
            if (perceptualDist255(r, g, b, estR, estG, estB) <= 28.0f) {
                sumR += r;
                sumG += g;
                sumB += b;
                nearCount++;
            }
        }
    }

    if (nearCount > 0) {
        *outR = (float)(sumR / nearCount);
        *outG = (float)(sumG / nearCount);
        *outB = (float)(sumB / nearCount);
    } else {
        *outR = estR;
        *outG = estG;
        *outB = estB;
    }
}

@interface CIconProcessor ()
@property (nonatomic, strong) NSCache *imageCache;
@property (nonatomic, assign) NSUInteger cachedRevision;
@end

@implementation CIconProcessor

+ (instancetype)sharedProcessor {
    static CIconProcessor *shared = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        shared = [[self alloc] init];
    });
    return shared;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _imageCache = [[NSCache alloc] init];
        _imageCache.countLimit = 180;
        _cachedRevision = NSUIntegerMax;
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(clearCache)
                                                     name:UIApplicationDidReceiveMemoryWarningNotification
                                                   object:nil];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)clearCache {
    @synchronized (self) {
        [self.imageCache removeAllObjects];
        self.cachedRevision = NSUIntegerMax;
    }
}

- (BOOL)isImageAlreadyProcessed:(UIImage *)image forRevision:(NSUInteger)revision {
    if (!image) {
        return NO;
    }
    NSNumber *rev = objc_getAssociatedObject(image, kCIProcessedRevisionKey);
    return (rev != nil && rev.unsignedIntegerValue == revision);
}

- (void)_markImageProcessed:(UIImage *)image forRevision:(NSUInteger)revision {
    if (image) {
        objc_setAssociatedObject(image, kCIProcessedRevisionKey, @(revision), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

- (UIImage *)processedImageFromImage:(UIImage *)image
                            cacheKey:(NSString *)cacheKey
                         preferences:(CIPreferences *)prefs {
    if (!image || !image.CGImage) {
        return image;
    }
    if (!prefs) {
        prefs = [CIPreferences sharedPreferences];
    }
    if (!prefs.enabled) {
        return image;
    }

    NSUInteger rev = prefs.revision;
    if ([self isImageAlreadyProcessed:image forRevision:rev]) {
        return image;
    }

    CGImageRef cgImg = image.CGImage;
    int w = (int)CGImageGetWidth(cgImg);
    int h = (int)CGImageGetHeight(cgImg);
    if (w < 8 || h < 8 || w > 1024 || h > 1024) {
        return image;
    }

    NSString *fullKey = nil;
    if (cacheKey.length > 0) {
        fullKey = [NSString stringWithFormat:@"%@|%dx%d@%.0f|%lu",
                   cacheKey, w, h, (double)image.scale, (unsigned long)rev];
        @synchronized (self) {
            if (self.cachedRevision != rev) {
                [self.imageCache removeAllObjects];
                self.cachedRevision = rev;
            }
            UIImage *hit = [self.imageCache objectForKey:fullKey];
            if (hit) {
                return hit;
            }
        }
    }

    size_t bytesPerRow = (size_t)w * 4;
    uint8_t *buf = (uint8_t *)calloc((size_t)h, bytesPerRow);
    if (!buf) {
        return image;
    }

    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(buf, (size_t)w, (size_t)h, 8, bytesPerRow, cs,
                                             kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    if (!ctx) {
        free(buf);
        CGColorSpaceRelease(cs);
        return image;
    }

    CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), cgImg);

    // 1. Sample top and bottom opaque edge bands (inset safely inside iOS squircle)
    float topR = 0, topG = 0, topB = 0;
    float botR = 0, botG = 0, botB = 0;
    int topCnt = 0, botCnt = 0;

    int xInset = (int)(w * 0.22f);
    int yTop0 = (int)(h * 0.03f);
    int yTop1 = (int)(h * 0.11f);
    if (yTop1 <= yTop0) yTop1 = yTop0 + 1;
    int yBot0 = (int)(h * 0.89f);
    int yBot1 = (int)(h * 0.97f);
    if (yBot1 <= yBot0) yBot0 = yBot1 - 1;

    findDominantColor(buf, w, h, xInset, w - xInset, yTop0, yTop1, &topR, &topG, &topB, &topCnt);
    findDominantColor(buf, w, h, xInset, w - xInset, yBot0, yBot1, &botR, &botG, &botB, &botCnt);

    // If top and bottom colors are nearly equal, snap to flat background
    if (perceptualDist255(topR, topG, topB, botR, botG, botB) < 12.0f) {
        float mr = 0.5f * (topR + botR);
        float mg = 0.5f * (topG + botG);
        float mb = 0.5f * (topB + botB);
        topR = botR = mr;
        topG = botG = mg;
        topB = botB = mb;
    }

    // Measure how consistently all 4 edges match the vertical background model bg(y)
    int borderTotal = 0;
    int borderMatch = 0;
    int sideInsetY = (int)(h * 0.20f);
    int sideBandW = (int)fmaxf(2.0f, w * 0.08f);

    for (int y = 0; y < h; y++) {
        float ty = (h > 1) ? ((float)y / (float)(h - 1)) : 0.0f;
        float bgR = lerpf(topR, botR, ty);
        float bgG = lerpf(topG, botG, ty);
        float bgB = lerpf(topB, botB, ty);
        const uint8_t *row = buf + (size_t)y * bytesPerRow;

        BOOL inTopOrBot = (y >= yTop0 && y < yTop1) || (y >= yBot0 && y < yBot1);
        BOOL inSideY = (y >= sideInsetY && y < h - sideInsetY);
        if (!inTopOrBot && !inSideY) continue;

        for (int x = 0; x < w; x++) {
            BOOL sample = NO;
            if (inTopOrBot && x >= xInset && x < w - xInset) sample = YES;
            else if (inSideY && (x < sideBandW || x >= w - sideBandW)) sample = YES;
            if (!sample) continue;

            uint8_t a = row[x * 4 + 3];
            if (a < 230) continue;
            float invA = 255.0f / (float)a;
            float r = fminf(255.0f, row[x * 4 + 0] * invA);
            float g = fminf(255.0f, row[x * 4 + 1] * invA);
            float b = fminf(255.0f, row[x * 4 + 2] * invA);
            borderTotal++;
            if (perceptualDist255(r, g, b, bgR, bgG, bgB) <= 36.0f) {
                borderMatch++;
            }
        }
    }

    float borderCoverage = (borderTotal > 0) ? ((float)borderMatch / (float)borderTotal) : 0.0f;
    BOOL hasUniformBG = (borderCoverage >= 0.56f && topCnt > 0 && botCnt > 0);

    float midBgR = 0.5f * (topR + botR) / 255.0f;
    float midBgG = 0.5f * (topG + botG) / 255.0f;
    float midBgB = 0.5f * (topB + botB) / 255.0f;
    float bgLuma = rgbLuma(midBgR, midBgG, midBgB);
    float bgSat = rgbSat(midBgR, midBgG, midBgB);

    BOOL isLightBG = hasUniformBG && (bgLuma >= 0.68f && bgSat < 0.25f);
    BOOL isColorBG = hasUniformBG && !isLightBG && (bgSat >= 0.22f && bgLuma >= 0.16f);
    BOOL isDarkBG = hasUniformBG && !isLightBG && !isColorBG;

    // 2. Analyze foreground pixels & build luminance histogram (for tinted duotone & color-swap)
    double fgSatSum = 0.0;
    double fgLumaSum = 0.0;
    int fgCount = 0;
    int lumHist[64];
    memset(lumHist, 0, sizeof(lumHist));
    int opaqueCount = 0;

    for (int y = 0; y < h; y++) {
        float ty = (h > 1) ? ((float)y / (float)(h - 1)) : 0.0f;
        float bgR = lerpf(topR, botR, ty);
        float bgG = lerpf(topG, botG, ty);
        float bgB = lerpf(topB, botB, ty);
        const uint8_t *row = buf + (size_t)y * bytesPerRow;

        for (int x = 0; x < w; x++) {
            uint8_t a = row[x * 4 + 3];
            if (a < 24) continue;
            float invA = 255.0f / (float)a;
            float r255 = fminf(255.0f, row[x * 4 + 0] * invA);
            float g255 = fminf(255.0f, row[x * 4 + 1] * invA);
            float b255 = fminf(255.0f, row[x * 4 + 2] * invA);
            float r = r255 / 255.0f;
            float g = g255 / 255.0f;
            float b = b255 / 255.0f;
            float lum = rgbLuma(r, g, b);

            int bin = (int)(lum * 63.0f);
            if (bin < 0) bin = 0;
            if (bin > 63) bin = 63;
            lumHist[bin]++;
            opaqueCount++;

            if (hasUniformBG) {
                float d = perceptualDist255(r255, g255, b255, bgR, bgG, bgB);
                if (d > 48.0f) {
                    fgSatSum += rgbSat(r, g, b);
                    fgLumaSum += lum;
                    fgCount++;
                }
            }
        }
    }

    float avgFgSat = (fgCount > 0) ? (float)(fgSatSum / fgCount) : 0.0f;
    float avgFgLuma = (fgCount > 0) ? (float)(fgLumaSum / fgCount) : 0.5f;
    BOOL isAchromaticGlyph = (fgCount > 0 && avgFgSat < 0.24f);

    // 5th and 95th percentile luminance for dynamic range normalization in Tinted mode
    float p05 = 0.05f, p95 = 0.95f;
    if (opaqueCount > 0) {
        int acc = 0;
        int t05 = (int)(opaqueCount * 0.05f);
        int t95 = (int)(opaqueCount * 0.95f);
        BOOL got05 = NO;
        for (int i = 0; i < 64; i++) {
            acc += lumHist[i];
            if (!got05 && acc >= t05) {
                p05 = (float)i / 63.0f;
                got05 = YES;
            }
            if (acc >= t95) {
                p95 = (float)i / 63.0f;
                break;
            }
        }
    }
    float lumSpan = fmaxf(p95 - p05, 0.20f);

    // Resolve preferences
    CIIconMode mode = prefs.mode;
    float darkness = (float)prefs.darknessIntensity;
    float tintStrength = (float)prefs.tintStrength;
    BOOL darkenComplex = prefs.darkenComplexIcons;
    BOOL subtleGlow = prefs.subtleBrandGlow;

    CGFloat trCG = 0.25f, tgCG = 0.61f, tbCG = 1.0f;
    [prefs resolvedTintRed:&trCG green:&tgCG blue:&tbCG];
    float tR = (float)trCG;
    float tG = (float)tgCG;
    float tB = (float)tbCG;

    // 3. Transform every pixel
    for (int y = 0; y < h; y++) {
        float ty = (h > 1) ? ((float)y / (float)(h - 1)) : 0.0f;
        float bgR255 = lerpf(topR, botR, ty);
        float bgG255 = lerpf(topG, botG, ty);
        float bgB255 = lerpf(topB, botB, ty);
        float bgR = bgR255 / 255.0f;
        float bgG = bgG255 / 255.0f;
        float bgB = bgB255 / 255.0f;

        // iOS 18 obsidian dark tile gradient (top #2C2C30 -> bottom #131316)
        float darkScale = lerpf(1.28f, 0.92f, darkness);
        float tileR = clampf01(lerpf(0.173f, 0.075f, ty) * darkScale);
        float tileG = clampf01(lerpf(0.173f, 0.075f, ty) * darkScale);
        float tileB = clampf01(lerpf(0.188f, 0.086f, ty) * darkScale);

        if (mode == CIIconModeDark && isColorBG && subtleGlow) {
            tileR = clampf01(lerpf(tileR, bgR * 0.26f, 0.22f));
            tileG = clampf01(lerpf(tileG, bgG * 0.26f, 0.22f));
            tileB = clampf01(lerpf(tileB, bgB * 0.26f, 0.22f));
        }

        // Tinted dark tile gradient
        float tTileR = clampf01(lerpf(0.125f, 0.055f, ty) * 0.58f + tR * lerpf(0.15f, 0.07f, ty));
        float tTileG = clampf01(lerpf(0.125f, 0.055f, ty) * 0.58f + tG * lerpf(0.15f, 0.07f, ty));
        float tTileB = clampf01(lerpf(0.140f, 0.065f, ty) * 0.58f + tB * lerpf(0.15f, 0.07f, ty));

        // Vibrant brand color for Color-BG -> Dark-Tile glyph swap (e.g. App Store, Messages, Spotify)
        float brandR = bgR, brandG = bgG, brandB = bgB;
        if (isColorBG) {
            float bh, bs, bv;
            rgbToHsv(bgR, bgG, bgB, &bh, &bs, &bv);
            bs = clampf01(fmaxf(bs * 1.06f, 0.48f));
            bv = clampf01(fmaxf(bv * 1.12f, 0.90f));
            hsvToRgb(bh, bs, bv, &brandR, &brandG, &brandB);
        }

        uint8_t *row = buf + (size_t)y * bytesPerRow;
        for (int x = 0; x < w; x++) {
            uint8_t a = row[x * 4 + 3];
            if (a == 0) continue;

            float invA = 255.0f / (float)a;
            float r255 = fminf(255.0f, row[x * 4 + 0] * invA);
            float g255 = fminf(255.0f, row[x * 4 + 1] * invA);
            float b255 = fminf(255.0f, row[x * 4 + 2] * invA);
            float r = r255 / 255.0f;
            float g = g255 / 255.0f;
            float b = b255 / 255.0f;

            float outR = r, outG = g, outB = b;

            if (mode == CIIconModeDimmed) {
                float dim = 1.0f - 0.30f * darkness;
                outR = clampf01(r * dim);
                outG = clampf01(g * dim);
                outB = clampf01(b * dim);
            } else if (mode == CIIconModeDark) {
                if (isLightBG) {
                    float d = perceptualDist255(r255, g255, b255, bgR255, bgG255, bgB255);
                    float fgAlpha = smoothstepf(15.0f, 52.0f, d);
                    float fgR = r, fgG = g, fgB = b;
                    float sat = rgbSat(r, g, b);
                    float lum = rgbLuma(r, g, b);

                    if (sat < 0.18f && lum < 0.52f) {
                        // Neutral dark strokes (Calendar numbers, Notes lines, black logos) -> luminous light gray/white
                        float invLum = clampf01(0.93f - lum * 0.72f);
                        fgR = fgG = fgB = invLum;
                    } else if (sat < 0.16f) {
                        // Light neutral foreground accents (e.g. subtle gray rings)
                        float adj = clampf01(lum * 0.85f);
                        fgR = fgG = fgB = adj;
                    } else {
                        // Vibrant colorful glyph -> keep brand color & pop slightly on dark glass
                        float fh, fs, fv;
                        rgbToHsv(r, g, b, &fh, &fs, &fv);
                        fs = clampf01(fs * 1.08f);
                        fv = clampf01(fmaxf(fv, 0.45f) * 1.06f);
                        hsvToRgb(fh, fs, fv, &fgR, &fgG, &fgB);
                    }

                    outR = lerpf(tileR, fgR, fgAlpha);
                    outG = lerpf(tileG, fgG, fgAlpha);
                    outB = lerpf(tileB, fgB, fgAlpha);
                } else if (isColorBG) {
                    float d = perceptualDist255(r255, g255, b255, bgR255, bgG255, bgB255);
                    float fgAlpha = smoothstepf(18.0f, 56.0f, d);

                    float fgR = r, fgG = g, fgB = b;
                    if (isAchromaticGlyph) {
                        // iOS 18 Color-BG swap: dark tile + vibrant original brand-colored glyph!
                        float lum = rgbLuma(r, g, b);
                        float shade = (avgFgLuma >= 0.45f)
                            ? clampf01(0.65f + 0.35f * lum)
                            : clampf01(0.65f + 0.35f * (1.0f - lum));
                        fgR = clampf01(brandR * shade);
                        fgG = clampf01(brandG * shade);
                        fgB = clampf01(brandB * shade);
                    } else {
                        // Multi-colored foreground on colored background
                        float sat = rgbSat(r, g, b);
                        float lum = rgbLuma(r, g, b);
                        if (sat < 0.18f && lum < 0.35f) {
                            float invLum = clampf01(0.90f - lum * 0.65f);
                            fgR = fgG = fgB = invLum;
                        } else {
                            float fh, fs, fv;
                            rgbToHsv(r, g, b, &fh, &fs, &fv);
                            fv = clampf01(fmaxf(fv, 0.50f) * 1.05f);
                            hsvToRgb(fh, fs, fv, &fgR, &fgG, &fgB);
                        }
                    }

                    outR = lerpf(tileR, fgR, fgAlpha);
                    outG = lerpf(tileG, fgG, fgAlpha);
                    outB = lerpf(tileB, fgB, fgAlpha);
                } else if (isDarkBG) {
                    // Already dark icon -> preserve with gentle polish
                    float dim = lerpf(1.0f, 0.94f, darkness);
                    outR = clampf01(r * dim);
                    outG = clampf01(g * dim);
                    outB = clampf01(b * dim);
                } else {
                    // Complex artwork / games -> tasteful iOS 18 adaptive dim
                    if (darkenComplex) {
                        float dim = 1.0f - 0.22f * darkness;
                        outR = clampf01(powf(r, 1.08f) * dim);
                        outG = clampf01(powf(g, 1.08f) * dim);
                        outB = clampf01(powf(b, 1.08f) * dim);
                    }
                }
            } else if (mode == CIIconModeTinted) {
                float lum = rgbLuma(r, g, b);
                if (isLightBG || isColorBG) {
                    float d = perceptualDist255(r255, g255, b255, bgR255, bgG255, bgB255);
                    float fgAlpha = smoothstepf(16.0f, 54.0f, d);

                    // Preserve internal shading/highlights of the glyph
                    float detail = isLightBG
                        ? clampf01(0.70f + 0.30f * (1.0f - fabsf(lum - 0.45f)))
                        : clampf01(0.68f + 0.32f * lum);
                    float hi = smoothstepf(0.75f, 1.0f, detail) * 0.22f;
                    float fgR = clampf01(lerpf(tR * detail, 1.0f, hi));
                    float fgG = clampf01(lerpf(tG * detail, 1.0f, hi));
                    float fgB = clampf01(lerpf(tB * detail, 1.0f, hi));

                    float tintedR = lerpf(tTileR, fgR, fgAlpha);
                    float tintedG = lerpf(tTileG, fgG, fgAlpha);
                    float tintedB = lerpf(tTileB, fgB, fgAlpha);

                    outR = lerpf(r * 0.80f, tintedR, tintStrength);
                    outG = lerpf(g * 0.80f, tintedG, tintStrength);
                    outB = lerpf(b * 0.80f, tintedB, tintStrength);
                } else {
                    // Dark BG or complex artwork -> iOS 18 3-stop luminosity duotone tint
                    float nl = clampf01((lum - p05) / lumSpan);
                    float tintedR, tintedG, tintedB;
                    if (nl <= 0.72f) {
                        float k = nl / 0.72f;
                        tintedR = lerpf(tTileR, tR, k);
                        tintedG = lerpf(tTileG, tG, k);
                        tintedB = lerpf(tTileB, tB, k);
                    } else {
                        float k = (nl - 0.72f) / 0.28f;
                        tintedR = lerpf(tR, lerpf(tR, 1.0f, 0.32f), k);
                        tintedG = lerpf(tG, lerpf(tG, 1.0f, 0.32f), k);
                        tintedB = lerpf(tB, lerpf(tB, 1.0f, 0.32f), k);
                    }
                    outR = lerpf(r, tintedR, tintStrength);
                    outG = lerpf(g, tintedG, tintStrength);
                    outB = lerpf(b, tintedB, tintStrength);
                }
            }

            // Re-premultiply by original alpha so iOS squircle edges stay pixel-perfect
            float af = (float)a / 255.0f;
            row[x * 4 + 0] = (uint8_t)fminf(255.0f, outR * 255.0f * af + 0.5f);
            row[x * 4 + 1] = (uint8_t)fminf(255.0f, outG * 255.0f * af + 0.5f);
            row[x * 4 + 2] = (uint8_t)fminf(255.0f, outB * 255.0f * af + 0.5f);
            row[x * 4 + 3] = a;
        }
    }

    CGImageRef outCG = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    CGColorSpaceRelease(cs);
    free(buf);

    if (!outCG) {
        return image;
    }

    UIImage *result = [UIImage imageWithCGImage:outCG scale:image.scale orientation:image.imageOrientation];
    CGImageRelease(outCG);

    [self _markImageProcessed:result forRevision:rev];

    if (fullKey) {
        @synchronized (self) {
            [self.imageCache setObject:result forKey:fullKey];
        }
    }

    return result;
}

@end
