#import "CIconProcessor.h"
#import <objc/runtime.h>
#import <math.h>
#import <stdlib.h>
#import <string.h>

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
    float denom = edge1 - edge0;
    if (fabsf(denom) < 1e-6f) return (x >= edge1) ? 1.0f : 0.0f;
    float t = clampf01((x - edge0) / denom);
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

static inline void unpremultiplyPixel(const uint8_t *px, float *outR, float *outG, float *outB, uint8_t *outA) {
    uint8_t a = px[3];
    if (outA) *outA = a;
    if (a == 0) {
        *outR = *outG = *outB = 0.0f;
        return;
    }
    if (a == 255) {
        *outR = (float)px[0];
        *outG = (float)px[1];
        *outB = (float)px[2];
        return;
    }
    float invA = 255.0f / (float)a;
    *outR = fminf(255.0f, (float)px[0] * invA);
    *outG = fminf(255.0f, (float)px[1] * invA);
    *outB = fminf(255.0f, (float)px[2] * invA);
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

// Perceptual tonal function for Tinted mode: separates warm hues (red/orange/yellow)
// from cool hues (cyan/blue/purple) so overlapping petals (Photos) and red-on-blue
// needles (Safari) stay unmistakably distinct even in monochrome tint!
static inline float computeTintedTone(float r, float g, float b) {
    float lum = rgbLuma(r, g, b);
    float fh, fs, fv;
    rgbToHsv(r, g, b, &fh, &fs, &fv);
    float angle = fh * 6.2831853f;
    float hueShift = (0.185f * cosf(angle - 0.62f) + 0.060f * sinf(2.0f * angle)) * fs;
    return clampf01(lum * 0.80f + 0.10f + hueShift);
}

// 3-stop high-contrast tint ramp: deep tint shadow -> vivid tint -> luminous specular highlight
static inline void mapTintRamp(float nt, float tR, float tG, float tB,
                               float *outR, float *outG, float *outB) {
    nt = clampf01(nt);
    if (nt <= 0.56f) {
        float k = nt / 0.56f;
        float scale = lerpf(0.26f, 0.98f, k);
        *outR = clampf01(tR * scale);
        *outG = clampf01(tG * scale);
        *outB = clampf01(tB * scale);
    } else {
        float k = (nt - 0.56f) / 0.44f;
        float hi = k * k * 0.68f + k * 0.08f; // smooth luminous rise up to 0.76 white mix
        *outR = clampf01(lerpf(tR * 0.98f, 1.0f, hi));
        *outG = clampf01(lerpf(tG * 0.98f, 1.0f, hi));
        *outB = clampf01(lerpf(tB * 0.98f, 1.0f, hi));
    }
}

static void accumulateRegionHistogram(const uint8_t *rgba, int w, int h,
                                      int x0, int x1, int y0, int y1,
                                      uint16_t counts[4096], int *ioTotal) {
    if (x0 < 0) x0 = 0;
    if (y0 < 0) y0 = 0;
    if (x1 > w) x1 = w;
    if (y1 > h) y1 = h;

    for (int y = y0; y < y1; y++) {
        const uint8_t *row = rgba + (size_t)y * (size_t)w * 4;
        for (int x = x0; x < x1; x++) {
            uint8_t a = row[x * 4 + 3];
            if (a < 238) continue;
            float r, g, b;
            unpremultiplyPixel(row + x * 4, &r, &g, &b, NULL);
            int idx = (((int)r >> 4) << 8) | (((int)g >> 4) << 4) | ((int)b >> 4);
            if (counts[idx] < 65535) counts[idx]++;
            (*ioTotal)++;
        }
    }
}

static void findDominantColor(const uint8_t *rgba, int w, int h,
                              int x0, int x1, int y0, int y1,
                              float *outR, float *outG, float *outB,
                              int *outTotalOpaque) {
    uint16_t counts[4096];
    memset(counts, 0, sizeof(counts));
    int total = 0;
    accumulateRegionHistogram(rgba, w, h, x0, x1, y0, y1, counts, &total);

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

    double sumR = 0, sumG = 0, sumB = 0;
    int nearCount = 0;
    if (x0 < 0) x0 = 0;
    if (y0 < 0) y0 = 0;
    if (x1 > w) x1 = w;
    if (y1 > h) y1 = h;

    for (int y = y0; y < y1; y++) {
        const uint8_t *row = rgba + (size_t)y * (size_t)w * 4;
        for (int x = x0; x < x1; x++) {
            uint8_t a = row[x * 4 + 3];
            if (a < 238) continue;
            float r, g, b;
            unpremultiplyPixel(row + x * 4, &r, &g, &b, NULL);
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

static void findPerimeterDominantColor(const uint8_t *rgba, int w, int h,
                                       int xInset, int yTop0, int yTop1, int yBot0, int yBot1,
                                       int yInset, int xLeft0, int xLeft1, int xRight0, int xRight1,
                                       float *outR, float *outG, float *outB,
                                       int *outTotalOpaque) {
    uint16_t counts[4096];
    memset(counts, 0, sizeof(counts));
    int total = 0;

    accumulateRegionHistogram(rgba, w, h, xInset, w - xInset, yTop0, yTop1, counts, &total);
    accumulateRegionHistogram(rgba, w, h, xInset, w - xInset, yBot0, yBot1, counts, &total);
    accumulateRegionHistogram(rgba, w, h, xLeft0, xLeft1, yInset, h - yInset, counts, &total);
    accumulateRegionHistogram(rgba, w, h, xRight0, xRight1, yInset, h - yInset, counts, &total);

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

    double sumR = 0, sumG = 0, sumB = 0;
    int nearCount = 0;

    int rects[4][4] = {
        { xInset, w - xInset, yTop0, yTop1 },
        { xInset, w - xInset, yBot0, yBot1 },
        { xLeft0, xLeft1, yInset, h - yInset },
        { xRight0, xRight1, yInset, h - yInset }
    };

    for (int ri = 0; ri < 4; ri++) {
        int rx0 = rects[ri][0] < 0 ? 0 : rects[ri][0];
        int rx1 = rects[ri][1] > w ? w : rects[ri][1];
        int ry0 = rects[ri][2] < 0 ? 0 : rects[ri][2];
        int ry1 = rects[ri][3] > h ? h : rects[ri][3];
        for (int y = ry0; y < ry1; y++) {
            const uint8_t *row = rgba + (size_t)y * (size_t)w * 4;
            for (int x = rx0; x < rx1; x++) {
                uint8_t a = row[x * 4 + 3];
                if (a < 238) continue;
                float r, g, b;
                unpremultiplyPixel(row + x * 4, &r, &g, &b, NULL);
                if (perceptualDist255(r, g, b, estR, estG, estB) <= 28.0f) {
                    sumR += r;
                    sumG += g;
                    sumB += b;
                    nearCount++;
                }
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

static inline void evalBgModel(BOOL isVertGrad,
                               float topR, float topG, float topB,
                               float botR, float botG, float botB,
                               float flatR, float flatG, float flatB,
                               int y, int h,
                               float *outR, float *outG, float *outB) {
    if (isVertGrad) {
        float ty = (h > 1) ? ((float)y / (float)(h - 1)) : 0.0f;
        *outR = lerpf(topR, botR, ty);
        *outG = lerpf(topG, botG, ty);
        *outB = lerpf(topB, botB, ty);
    } else {
        *outR = flatR;
        *outG = flatG;
        *outB = flatB;
    }
}

static UIImage *CIApplyContinuousSquircleMask(UIImage *image) {
    if (!image) return nil;
    CGSize size = image.size;
    if (size.width <= 0.0f || size.height <= 0.0f) return image;

    UIGraphicsBeginImageContextWithOptions(size, NO, image.scale);
    CGRect rect = CGRectMake(0.0f, 0.0f, size.width, size.height);
    CGFloat radius = MIN(size.width, size.height) * 0.2237f;
    UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:rect cornerRadius:radius];
    [path addClip];
    [image drawInRect:rect];
    UIImage *masked = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return masked ?: image;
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
        _imageCache.countLimit = 200;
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
    return [self processedImageFromImage:image
                                cacheKey:cacheKey
                             preferences:prefs
                      ensureSquircleMask:NO];
}

- (UIImage *)processedImageFromImage:(UIImage *)image
                            cacheKey:(NSString *)cacheKey
                         preferences:(CIPreferences *)prefs
                  ensureSquircleMask:(BOOL)ensureSquircleMask {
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
        fullKey = [NSString stringWithFormat:@"%@|%dx%d@%.0f|m%d|%lu",
                   cacheKey, w, h, (double)image.scale, ensureSquircleMask ? 1 : 0, (unsigned long)rev];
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

    size_t pixelCount = (size_t)w * (size_t)h;
    size_t bytesPerRow = (size_t)w * 4;
    uint8_t *buf = (uint8_t *)calloc(pixelCount, 4);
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

    // Check whether the source bitmap has opaque corners (e.g. unmasked Calendar icon)
    uint8_t aTL = buf[3];
    uint8_t aTR = buf[(size_t)(w - 1) * 4 + 3];
    uint8_t aBL = buf[(size_t)(h - 1) * bytesPerRow + 3];
    uint8_t aBR = buf[((size_t)(h - 1) * (size_t)w + (size_t)(w - 1)) * 4 + 3];
    BOOL needsSquircleMask = ensureSquircleMask && (aTL >= 200 && aTR >= 200 && aBL >= 200 && aBR >= 200);

    // 1. Sample all 4 edge bands safely inside the squircle corner radius
    int xInset = (int)(w * 0.24f);
    int yInset = (int)(h * 0.24f);
    int bandH = (int)fmaxf(2.0f, h * 0.08f);
    int bandW = (int)fmaxf(2.0f, w * 0.08f);
    int padY = (int)fmaxf(1.0f, h * 0.03f);
    int padX = (int)fmaxf(1.0f, w * 0.03f);

    int yTop0 = padY, yTop1 = padY + bandH;
    int yBot0 = h - padY - bandH, yBot1 = h - padY;
    int xLeft0 = padX, xLeft1 = padX + bandW;
    int xRight0 = w - padX - bandW, xRight1 = w - padX;

    float topR = 0, topG = 0, topB = 0; int topCnt = 0;
    float botR = 0, botG = 0, botB = 0; int botCnt = 0;
    float leftR = 0, leftG = 0, leftB = 0; int leftCnt = 0;
    float rightR = 0, rightG = 0, rightB = 0; int rightCnt = 0;
    float periR = 0, periG = 0, periB = 0; int periCnt = 0;

    findDominantColor(buf, w, h, xInset, w - xInset, yTop0, yTop1, &topR, &topG, &topB, &topCnt);
    findDominantColor(buf, w, h, xInset, w - xInset, yBot0, yBot1, &botR, &botG, &botB, &botCnt);
    findDominantColor(buf, w, h, xLeft0, xLeft1, yInset, h - yInset, &leftR, &leftG, &leftB, &leftCnt);
    findDominantColor(buf, w, h, xRight0, xRight1, yInset, h - yInset, &rightR, &rightG, &rightB, &rightCnt);
    findPerimeterDominantColor(buf, w, h,
                               xInset, yTop0, yTop1, yBot0, yBot1,
                               yInset, xLeft0, xLeft1, xRight0, xRight1,
                               &periR, &periG, &periB, &periCnt);

    // Distinguish true smooth vertical gradient (App Store, Messages, Settings)
    // from split-header icons like Notes (yellow top + white sides & bottom)!
    float dTopBot = perceptualDist255(topR, topG, topB, botR, botG, botB);
    float dLeftRight = perceptualDist255(leftR, leftG, leftB, rightR, rightG, rightB);
    float midTBR = 0.5f * (topR + botR);
    float midTBG = 0.5f * (topG + botG);
    float midTBB = 0.5f * (topB + botB);
    float dLeftMid = perceptualDist255(leftR, leftG, leftB, midTBR, midTBG, midTBB);
    float dRightMid = perceptualDist255(rightR, rightG, rightB, midTBR, midTBG, midTBB);

    BOOL isVertGrad = (topCnt > 0 && botCnt > 0 && leftCnt > 0 && rightCnt > 0 &&
                       dTopBot >= 14.0f &&
                       dLeftRight <= 34.0f &&
                       dLeftMid <= 36.0f &&
                       dRightMid <= 36.0f);

    float flatR = periR, flatG = periG, flatB = periB;
    if (!isVertGrad && dTopBot < 14.0f && topCnt > 0 && botCnt > 0 &&
        perceptualDist255(topR, topG, topB, periR, periG, periB) < 20.0f) {
        flatR = periR;
        flatG = periG;
        flatB = periB;
    }

    // Measure how much of the 4-edge perimeter matches our background model
    int borderTotal = 0;
    int borderMatch = 0;
    int rects[4][4] = {
        { xInset, w - xInset, yTop0, yTop1 },
        { xInset, w - xInset, yBot0, yBot1 },
        { xLeft0, xLeft1, yInset, h - yInset },
        { xRight0, xRight1, yInset, h - yInset }
    };
    for (int ri = 0; ri < 4; ri++) {
        int rx0 = rects[ri][0] < 0 ? 0 : rects[ri][0];
        int rx1 = rects[ri][1] > w ? w : rects[ri][1];
        int ry0 = rects[ri][2] < 0 ? 0 : rects[ri][2];
        int ry1 = rects[ri][3] > h ? h : rects[ri][3];
        for (int y = ry0; y < ry1; y++) {
            float bgR, bgG, bgB;
            evalBgModel(isVertGrad, topR, topG, topB, botR, botG, botB, flatR, flatG, flatB, y, h, &bgR, &bgG, &bgB);
            const uint8_t *row = buf + (size_t)y * bytesPerRow;
            for (int x = rx0; x < rx1; x++) {
                uint8_t a = row[x * 4 + 3];
                if (a < 238) continue;
                float r, g, b;
                unpremultiplyPixel(row + x * 4, &r, &g, &b, NULL);
                borderTotal++;
                if (perceptualDist255(r, g, b, bgR, bgG, bgB) <= 38.0f) {
                    borderMatch++;
                }
            }
        }
    }

    float borderCoverage = (borderTotal > 0) ? ((float)borderMatch / (float)borderTotal) : 0.0f;
    BOOL hasUniformBG = (borderCoverage >= 0.50f && periCnt > 0);

    // 2. Connected-Component Flood-Fill Background Segmentation (seeded from outer icon perimeter)
    // Protects interior white details inside colored shapes (Google Docs lines, YouTube play button,
    // Safari compass needle) and protects Notes' yellow top bar while cleanly removing outer backgrounds!
    uint8_t *bgState = (uint8_t *)calloc(pixelCount, sizeof(uint8_t));
    float *fgMask = (float *)malloc(pixelCount * sizeof(float));
    if (!bgState || !fgMask) {
        if (bgState) free(bgState);
        if (fgMask) free(fgMask);
        CGContextRelease(ctx);
        CGColorSpaceRelease(cs);
        free(buf);
        return image;
    }

    for (size_t i = 0; i < pixelCount; i++) {
        fgMask[i] = 1.0f;
    }

    double bgSumR = 0.0, bgSumG = 0.0, bgSumB = 0.0;
    int bgPixelCount = 0;

    if (hasUniformBG) {
        int32_t *queue = (int32_t *)malloc(pixelCount * sizeof(int32_t));
        if (queue) {
            int qHead = 0, qTail = 0;
            float cxF = (float)(w - 1) * 0.5f;
            float cyF = (float)(h - 1) * 0.5f;

            // Identify outer boundary pixels (near image border or near squircle transparency)
            for (int y = 0; y < h; y++) {
                float bgR, bgG, bgB;
                evalBgModel(isVertGrad, topR, topG, topB, botR, botG, botB, flatR, flatG, flatB, y, h, &bgR, &bgG, &bgB);
                for (int x = 0; x < w; x++) {
                    size_t idx = (size_t)y * (size_t)w + (size_t)x;
                    uint8_t a = buf[idx * 4 + 3];
                    if (a < 16) continue;

                    BOOL isOuterEdge = (x <= 2 || x >= w - 3 || y <= 2 || y >= h - 3);
                    if (!isOuterEdge) {
                        // Check if within 2px of a transparent squircle pixel
                        if (buf[((size_t)(y - 2) * (size_t)w + (size_t)x) * 4 + 3] < 24 ||
                            buf[((size_t)(y + 2) * (size_t)w + (size_t)x) * 4 + 3] < 24 ||
                            buf[((size_t)y * (size_t)w + (size_t)(x - 2)) * 4 + 3] < 24 ||
                            buf[((size_t)y * (size_t)w + (size_t)(x + 2)) * 4 + 3] < 24) {
                            isOuterEdge = YES;
                        }
                    }
                    if (!isOuterEdge) continue;

                    float r, g, b;
                    unpremultiplyPixel(buf + idx * 4, &r, &g, &b, NULL);
                    float d = perceptualDist255(r, g, b, bgR, bgG, bgB);
                    BOOL seed = NO;

                    if (a >= 235) {
                        if (d <= 42.0f) {
                            seed = YES;
                        }
                    } else {
                        // Semi-transparent outer squircle edge: sample 3px inward toward center
                        // so we seed anti-aliased bg edges without touching colorful edge headers (Notes)
                        float dx = cxF - (float)x;
                        float dy = cyF - (float)y;
                        float len = sqrtf(dx * dx + dy * dy);
                        if (len > 1.0f) {
                            int ix = (int)roundf((float)x + (dx / len) * 3.0f);
                            int iy = (int)roundf((float)y + (dy / len) * 3.0f);
                            if (ix < 0) ix = 0; if (ix >= w) ix = w - 1;
                            if (iy < 0) iy = 0; if (iy >= h) iy = h - 1;
                            size_t iIdx = (size_t)iy * (size_t)w + (size_t)ix;
                            if (buf[iIdx * 4 + 3] >= 200) {
                                float ir, ig, ib, ibgR, ibgG, ibgB;
                                unpremultiplyPixel(buf + iIdx * 4, &ir, &ig, &ib, NULL);
                                evalBgModel(isVertGrad, topR, topG, topB, botR, botG, botB, flatR, flatG, flatB, iy, h, &ibgR, &ibgG, &ibgB);
                                if (perceptualDist255(ir, ig, ib, ibgR, ibgG, ibgB) <= 44.0f) {
                                    seed = YES;
                                }
                            }
                        }
                    }

                    if (seed && bgState[idx] == 0) {
                        bgState[idx] = 1;
                        queue[qTail++] = (int32_t)idx;
                    }
                }
            }

            // BFS flood-fill through contiguous background pixels (4-connected)
            const int dx4[4] = { -1, 1, 0, 0 };
            const int dy4[4] = { 0, 0, -1, 1 };

            while (qHead < qTail) {
                int32_t cIdx = queue[qHead++];
                int cx = cIdx % w;
                int cy = cIdx / w;
                float cr, cg, cb;
                uint8_t ca;
                unpremultiplyPixel(buf + (size_t)cIdx * 4, &cr, &cg, &cb, &ca);

                for (int dir = 0; dir < 4; dir++) {
                    int nx = cx + dx4[dir];
                    int ny = cy + dy4[dir];
                    if (nx < 0 || nx >= w || ny < 0 || ny >= h) continue;
                    int32_t nIdx = ny * w + nx;
                    if (bgState[nIdx] != 0) continue;

                    uint8_t na = buf[(size_t)nIdx * 4 + 3];
                    if (na < 16) continue;

                    float nr, ng, nb;
                    unpremultiplyPixel(buf + (size_t)nIdx * 4, &nr, &ng, &nb, NULL);
                    float bgR, bgG, bgB;
                    evalBgModel(isVertGrad, topR, topG, topB, botR, botG, botB, flatR, flatG, flatB, ny, h, &bgR, &bgG, &bgB);

                    float dModel = perceptualDist255(nr, ng, nb, bgR, bgG, bgB);
                    float dStep = (ca >= 230 && na >= 230) ? perceptualDist255(nr, ng, nb, cr, cg, cb) : 0.0f;

                    BOOL join = NO;
                    if (dModel <= 34.0f) {
                        join = YES;
                    } else if (dModel <= 58.0f && dStep <= 15.0f) {
                        join = YES;
                    } else if (na < 225 && dModel <= 76.0f) {
                        join = YES;
                    }

                    if (join) {
                        bgState[nIdx] = 1;
                        queue[qTail++] = nIdx;
                    }
                }
            }

            free(queue);

            // Outer-rim halo killer: remove 1-3px light/white fringes on squircle edges
            // when the inward pixel 3px closer to the center is confirmed background!
            for (int y = 0; y < h; y++) {
                float bgR, bgG, bgB;
                evalBgModel(isVertGrad, topR, topG, topB, botR, botG, botB, flatR, flatG, flatB, y, h, &bgR, &bgG, &bgB);
                for (int x = 0; x < w; x++) {
                    size_t idx = (size_t)y * (size_t)w + (size_t)x;
                    if (bgState[idx] == 1) continue;
                    uint8_t a = buf[idx * 4 + 3];
                    if (a < 16) continue;

                    BOOL nearOuter = (x <= 3 || x >= w - 4 || y <= 3 || y >= h - 4 || a < 245);
                    if (!nearOuter) {
                        int y3a = y - 3 < 0 ? 0 : y - 3;
                        int y3b = y + 3 >= h ? h - 1 : y + 3;
                        int x3a = x - 3 < 0 ? 0 : x - 3;
                        int x3b = x + 3 >= w ? w - 1 : x + 3;
                        if (buf[((size_t)y3a * (size_t)w + (size_t)x) * 4 + 3] < 24 ||
                            buf[((size_t)y3b * (size_t)w + (size_t)x) * 4 + 3] < 24 ||
                            buf[((size_t)y * (size_t)w + (size_t)x3a) * 4 + 3] < 24 ||
                            buf[((size_t)y * (size_t)w + (size_t)x3b) * 4 + 3] < 24) {
                            nearOuter = YES;
                        }
                    }
                    if (!nearOuter) continue;

                    float dx = cxF - (float)x;
                    float dy = cyF - (float)y;
                    float len = sqrtf(dx * dx + dy * dy);
                    if (len < 1.0f) continue;

                    int ix = (int)roundf((float)x + (dx / len) * 3.5f);
                    int iy = (int)roundf((float)y + (dy / len) * 3.5f);
                    if (ix < 0) ix = 0; if (ix >= w) ix = w - 1;
                    if (iy < 0) iy = 0; if (iy >= h) iy = h - 1;
                    size_t iIdx = (size_t)iy * (size_t)w + (size_t)ix;

                    if (bgState[iIdx] == 1) {
                        float r, g, b;
                        unpremultiplyPixel(buf + idx * 4, &r, &g, &b, NULL);
                        float sat = rgbSat(r / 255.0f, g / 255.0f, b / 255.0f);
                        float dModel = perceptualDist255(r, g, b, bgR, bgG, bgB);
                        // Erase any neutral/white rim, anti-aliased edge, or mild gradient fringe
                        if (a < 245 || sat < 0.34f || dModel <= 82.0f) {
                            bgState[idx] = 1;
                        }
                    }
                }
            }

            // Build smooth anti-aliased foreground mask ONLY along the 2px boundary touching background
            for (int y = 0; y < h; y++) {
                float bgR, bgG, bgB;
                evalBgModel(isVertGrad, topR, topG, topB, botR, botG, botB, flatR, flatG, flatB, y, h, &bgR, &bgG, &bgB);
                for (int x = 0; x < w; x++) {
                    size_t idx = (size_t)y * (size_t)w + (size_t)x;
                    uint8_t a = buf[idx * 4 + 3];
                    if (a == 0) {
                        fgMask[idx] = 0.0f;
                        continue;
                    }
                    if (bgState[idx] == 1) {
                        fgMask[idx] = 0.0f;
                        if (a >= 230) {
                            float r, g, b;
                            unpremultiplyPixel(buf + idx * 4, &r, &g, &b, NULL);
                            bgSumR += r;
                            bgSumG += g;
                            bgSumB += b;
                            bgPixelCount++;
                        }
                        continue;
                    }

                    // Check if within 2px of background -> apply soft anti-aliased transition
                    BOOL touchesBG = NO;
                    for (int oy = -2; oy <= 2 && !touchesBG; oy++) {
                        int ny = y + oy;
                        if (ny < 0 || ny >= h) continue;
                        for (int ox = -2; ox <= 2; ox++) {
                            if (ox == 0 && oy == 0) continue;
                            int nx = x + ox;
                            if (nx < 0 || nx >= w) continue;
                            if (bgState[(size_t)ny * (size_t)w + (size_t)nx] == 1) {
                                touchesBG = YES;
                                break;
                            }
                        }
                    }

                    if (touchesBG) {
                        float r, g, b;
                        unpremultiplyPixel(buf + idx * 4, &r, &g, &b, NULL);
                        float d = perceptualDist255(r, g, b, bgR, bgG, bgB);
                        fgMask[idx] = smoothstepf(14.0f, 50.0f, d);
                    } else {
                        // Deep interior pixel: 100% protected from background erasure!
                        fgMask[idx] = 1.0f;
                    }
                }
            }
        }
    }

    // 3. Classify icon & gather foreground / luminance / tinted-tone statistics
    CIIconMode mode = prefs.mode;
    float *toneBuf = NULL;
    if (mode == CIIconModeTinted) {
        toneBuf = (float *)malloc(pixelCount * sizeof(float));
    }

    int opaqueCount = 0;
    int fgCount = 0;
    int colorFgCount = 0;
    int interiorWhiteCount = 0;
    double fgSatSum = 0.0;
    double fgLumaSum = 0.0;

    int allToneHist[64];
    int fgToneHist[64];
    memset(allToneHist, 0, sizeof(allToneHist));
    memset(fgToneHist, 0, sizeof(fgToneHist));

    for (size_t i = 0; i < pixelCount; i++) {
        uint8_t a = buf[i * 4 + 3];
        if (a < 24) {
            if (toneBuf) toneBuf[i] = 0.0f;
            continue;
        }
        float r255, g255, b255;
        unpremultiplyPixel(buf + i * 4, &r255, &g255, &b255, NULL);
        float r = r255 / 255.0f;
        float g = g255 / 255.0f;
        float b = b255 / 255.0f;
        float lum = rgbLuma(r, g, b);
        float sat = rgbSat(r, g, b);
        opaqueCount++;

        float tone = (toneBuf != NULL) ? computeTintedTone(r, g, b) : lum;
        if (toneBuf) toneBuf[i] = tone;
        int bin = (int)(tone * 63.0f);
        if (bin < 0) bin = 0;
        if (bin > 63) bin = 63;
        allToneHist[bin]++;

        if (!hasUniformBG || bgState[i] == 0) {
            fgCount++;
            fgSatSum += sat;
            fgLumaSum += lum;
            if (sat >= 0.25f && lum >= 0.14f) {
                colorFgCount++;
            }
            if (sat < 0.16f && lum >= 0.72f) {
                interiorWhiteCount++;
            }
            fgToneHist[bin]++;
        }
    }

    float bgAreaFraction = (opaqueCount > 0) ? ((float)bgPixelCount / (float)opaqueCount) : 0.0f;
    if (bgAreaFraction < 0.12f) {
        hasUniformBG = NO;
    }

    float midBgR = (bgPixelCount > 0) ? (float)(bgSumR / bgPixelCount) / 255.0f : (flatR / 255.0f);
    float midBgG = (bgPixelCount > 0) ? (float)(bgSumG / bgPixelCount) / 255.0f : (flatG / 255.0f);
    float midBgB = (bgPixelCount > 0) ? (float)(bgSumB / bgPixelCount) / 255.0f : (flatB / 255.0f);
    float bgLuma = rgbLuma(midBgR, midBgG, midBgB);
    float bgSat = rgbSat(midBgR, midBgG, midBgB);

    // Lower light-BG luma threshold to 0.44 so silver/metallic icons (Settings, Camera) are properly themed!
    BOOL isLightBG = hasUniformBG && (bgSat < 0.24f && bgLuma >= 0.44f);
    BOOL isColorBG = hasUniformBG && !isLightBG && (bgSat >= 0.22f && bgLuma >= 0.16f);
    BOOL isDarkBG = hasUniformBG && !isLightBG && !isColorBG;

    float avgFgSat = (fgCount > 0) ? (float)(fgSatSum / fgCount) : 0.0f;
    float avgFgLuma = (fgCount > 0) ? (float)(fgLumaSum / fgCount) : 0.5f;
    float colorFgFraction = (fgCount > 0) ? ((float)colorFgCount / (float)fgCount) : 0.0f;
    float interiorWhiteFraction = (fgCount > 0) ? ((float)interiorWhiteCount / (float)fgCount) : 0.0f;

    // Achromatic foreground detection:
    // - On Light/Silver BG: Settings, Camera, Calendar (black digits + tiny red day), Uber
    //   (keeps Google Docs, Safari, YouTube, Photos, Notes in colorful-foreground mode so white details stay white!)
    // - On Color BG: App Store, Messages, Mail, Phone, Spotify (single white glyph -> vibrant brand glyph!)
    BOOL isAchromaticGlyph = NO;
    if (isLightBG) {
        isAchromaticGlyph = (fgCount > 0 && avgFgSat < 0.26f && colorFgFraction < 0.32f);
    } else if (isColorBG) {
        isAchromaticGlyph = (fgCount > 0 && avgFgSat < 0.24f && colorFgFraction < 0.20f);
    }

    // Special dark-frame + bright white circular dial detection (iOS Clock icon!)
    BOOL isDarkWithWhiteDial = (isDarkBG && interiorWhiteFraction >= 0.28f && avgFgSat < 0.20f);

    // Compute 5th-95th percentile tone span for Tinted mode dynamic range normalization
    float p05 = 0.08f, p95 = 0.92f;
    const int *activeHist = (hasUniformBG && fgCount > 16) ? fgToneHist : allToneHist;
    int activeTotal = (hasUniformBG && fgCount > 16) ? fgCount : opaqueCount;
    if (activeTotal > 0) {
        int acc = 0;
        int t05 = (int)(activeTotal * 0.05f);
        int t95 = (int)(activeTotal * 0.95f);
        BOOL got05 = NO;
        for (int i = 0; i < 64; i++) {
            acc += activeHist[i];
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
    float rawToneSpan = p95 - p05;
    float toneSpan = fmaxf(rawToneSpan, 0.22f);

    // Resolve preferences
    float darkness = (float)prefs.darknessIntensity;
    float tintStrength = (float)prefs.tintStrength;
    BOOL darkenComplex = prefs.darkenComplexIcons;
    BOOL subtleGlow = prefs.subtleBrandGlow;

    CGFloat trCG = 0.25f, tgCG = 0.61f, tbCG = 1.0f;
    [prefs resolvedTintRed:&trCG green:&tgCG blue:&tbCG];
    float tR = (float)trCG;
    float tG = (float)tgCG;
    float tB = (float)tbCG;

    // 4. Transform every pixel
    for (int y = 0; y < h; y++) {
        float ty = (h > 1) ? ((float)y / (float)(h - 1)) : 0.0f;
        float bgR255, bgG255, bgB255;
        evalBgModel(isVertGrad, topR, topG, topB, botR, botG, botB, flatR, flatG, flatB, y, h, &bgR255, &bgG255, &bgB255);
        float bgR = bgR255 / 255.0f;
        float bgG = bgG255 / 255.0f;
        float bgB = bgB255 / 255.0f;

        // iOS 18 obsidian dark tile gradient (top #2B2B30 -> bottom #121216)
        float darkScale = lerpf(1.26f, 0.92f, darkness);
        float tileR = clampf01(lerpf(0.172f, 0.072f, ty) * darkScale);
        float tileG = clampf01(lerpf(0.172f, 0.072f, ty) * darkScale);
        float tileB = clampf01(lerpf(0.188f, 0.084f, ty) * darkScale);
        float tileLuma = rgbLuma(tileR, tileG, tileB);

        if (mode == CIIconModeDark && isColorBG && subtleGlow) {
            tileR = clampf01(lerpf(tileR, bgR * 0.26f, 0.22f));
            tileG = clampf01(lerpf(tileG, bgG * 0.26f, 0.22f));
            tileB = clampf01(lerpf(tileB, bgB * 0.26f, 0.22f));
        }

        // Tinted dark tile gradient
        float tTileR = clampf01(lerpf(0.115f, 0.050f, ty) * 0.56f + tR * lerpf(0.14f, 0.065f, ty));
        float tTileG = clampf01(lerpf(0.115f, 0.050f, ty) * 0.56f + tG * lerpf(0.14f, 0.065f, ty));
        float tTileB = clampf01(lerpf(0.130f, 0.060f, ty) * 0.56f + tB * lerpf(0.14f, 0.065f, ty));

        // Vibrant brand color for Color-BG -> Dark-Tile glyph swap (App Store, Messages, Spotify)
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
            size_t idx = (size_t)y * (size_t)w + (size_t)x;
            uint8_t a = row[x * 4 + 3];
            if (a == 0) continue;

            float r255, g255, b255;
            unpremultiplyPixel(row + x * 4, &r255, &g255, &b255, NULL);
            float r = r255 / 255.0f;
            float g = g255 / 255.0f;
            float b = b255 / 255.0f;
            float lum = rgbLuma(r, g, b);
            float sat = rgbSat(r, g, b);
            float fgA = hasUniformBG ? fgMask[idx] : 1.0f;

            float outR = r, outG = g, outB = b;

            if (mode == CIIconModeDimmed) {
                float dim = 1.0f - 0.30f * darkness;
                outR = clampf01(r * dim);
                outG = clampf01(g * dim);
                outB = clampf01(b * dim);
            } else if (mode == CIIconModeDark) {
                if (isLightBG) {
                    float fgR = r, fgG = g, fgB = b;
                    if (isAchromaticGlyph) {
                        // Settings, Camera, Calendar, monochrome icons:
                        // Preserve small colored accents (Calendar red day, Camera yellow dot),
                        // smoothly invert neutral tones so dark gears/digits shine silver/white
                        // and inner light-gray/white recesses become deep dark gunmetal/obsidian!
                        if (sat >= 0.24f) {
                            float fh, fs, fv;
                            rgbToHsv(r, g, b, &fh, &fs, &fv);
                            fs = clampf01(fs * 1.08f);
                            fv = clampf01(fmaxf(fv, 0.48f) * 1.06f);
                            hsvToRgb(fh, fs, fv, &fgR, &fgG, &fgB);
                        } else {
                            float inv = clampf01(1.0f - lum);
                            float curved = inv * inv * (3.0f - 2.0f * inv);
                            float outLum = lerpf(tileLuma, 0.91f, curved);
                            fgR = outLum;
                            fgG = outLum;
                            fgB = clampf01(outLum + 0.012f * curved);
                        }
                    } else {
                        // Colorful foreground on light BG (Google Docs, Safari, Photos, YouTube, Notes):
                        // - Dark neutral ink/strokes invert to bright white/silver
                        // - Interior white/light neutral details (Google Docs lines, YouTube play triangle,
                        //   Safari white compass needle half) STAY CRISP WHITE!
                        // - Colorful elements stay vibrant with dark-glass pop!
                        if (sat < 0.18f && lum < 0.46f) {
                            float invLum = clampf01(0.90f - lum * 0.72f);
                            fgR = fgG = fgB = invLum;
                        } else if (sat < 0.18f) {
                            float crisp = clampf01(lum * 0.96f);
                            fgR = fgG = fgB = crisp;
                        } else {
                            float fh, fs, fv;
                            rgbToHsv(r, g, b, &fh, &fs, &fv);
                            fs = clampf01(fs * 1.08f);
                            fv = clampf01(fmaxf(fv, 0.46f) * 1.06f);
                            hsvToRgb(fh, fs, fv, &fgR, &fgG, &fgB);
                        }
                    }
                    outR = lerpf(tileR, fgR, fgA);
                    outG = lerpf(tileG, fgG, fgA);
                    outB = lerpf(tileB, fgB, fgA);
                } else if (isColorBG) {
                    float fgR = r, fgG = g, fgB = b;
                    if (isAchromaticGlyph) {
                        float shade = (avgFgLuma >= 0.45f)
                            ? clampf01(0.66f + 0.34f * lum)
                            : clampf01(0.66f + 0.34f * (1.0f - lum));
                        fgR = clampf01(brandR * shade);
                        fgG = clampf01(brandG * shade);
                        fgB = clampf01(brandB * shade);
                    } else {
                        if (sat < 0.18f && lum < 0.36f) {
                            float invLum = clampf01(0.90f - lum * 0.65f);
                            fgR = fgG = fgB = invLum;
                        } else if (sat < 0.18f) {
                            fgR = fgG = fgB = clampf01(lum * 0.96f);
                        } else {
                            float fh, fs, fv;
                            rgbToHsv(r, g, b, &fh, &fs, &fv);
                            fv = clampf01(fmaxf(fv, 0.48f) * 1.05f);
                            hsvToRgb(fh, fs, fv, &fgR, &fgG, &fgB);
                        }
                    }
                    outR = lerpf(tileR, fgR, fgA);
                    outG = lerpf(tileG, fgG, fgA);
                    outB = lerpf(tileB, fgB, fgA);
                } else if (isDarkWithWhiteDial) {
                    // iOS Clock icon: keep dark outer frame, turn white circular dial dark graphite
                    // and invert black hour numerals to crisp white!
                    if (fgA < 0.05f) {
                        outR = clampf01(r * 0.85f);
                        outG = clampf01(g * 0.85f);
                        outB = clampf01(b * 0.85f);
                    } else if (sat < 0.18f) {
                        float inv = clampf01(1.0f - lum);
                        float curved = inv * inv * (3.0f - 2.0f * inv);
                        float dialLum = lerpf(0.145f, 0.93f, curved);
                        outR = lerpf(r * 0.85f, dialLum, fgA);
                        outG = lerpf(g * 0.85f, dialLum, fgA);
                        outB = lerpf(b * 0.85f, clampf01(dialLum + 0.01f), fgA);
                    } else {
                        outR = r; outG = g; outB = b;
                    }
                } else if (isDarkBG) {
                    float dim = lerpf(1.0f, 0.94f, darkness);
                    outR = clampf01(r * dim);
                    outG = clampf01(g * dim);
                    outB = clampf01(b * dim);
                } else {
                    if (darkenComplex) {
                        float dim = 1.0f - 0.22f * darkness;
                        outR = clampf01(powf(r, 1.08f) * dim);
                        outG = clampf01(powf(g, 1.08f) * dim);
                        outB = clampf01(powf(b, 1.08f) * dim);
                    }
                }
            } else if (mode == CIIconModeTinted) {
                float tintedR = tTileR, tintedG = tTileG, tintedB = tTileB;

                if (isColorBG && isAchromaticGlyph) {
                    // Single white/gray glyph on colored BG -> vivid full tint color on dark tinted tile
                    float detail = clampf01(0.76f + 0.24f * lum);
                    float hi = smoothstepf(0.84f, 1.0f, detail) * 0.22f;
                    float fgR = clampf01(lerpf(tR * detail, 1.0f, hi));
                    float fgG = clampf01(lerpf(tG * detail, 1.0f, hi));
                    float fgB = clampf01(lerpf(tB * detail, 1.0f, hi));
                    tintedR = lerpf(tTileR, fgR, fgA);
                    tintedG = lerpf(tTileG, fgG, fgA);
                    tintedB = lerpf(tTileB, fgB, fgA);
                } else if ((isLightBG && isAchromaticGlyph) || isDarkWithWhiteDial) {
                    // Settings, Camera, Calendar, Clock -> crisp inverted tonal depth
                    float fgR, fgG, fgB;
                    if (sat >= 0.24f) {
                        // Small colored accent (e.g. Calendar red weekday) -> bright highlight tint
                        mapTintRamp(0.84f, tR, tG, tB, &fgR, &fgG, &fgB);
                    } else {
                        float inv = clampf01(1.0f - lum);
                        float curved = inv * inv * (3.0f - 2.0f * inv);
                        if (curved < 0.06f) {
                            fgR = tTileR;
                            fgG = tTileG;
                            fgB = tTileB;
                        } else {
                            mapTintRamp(clampf01(curved * 0.86f), tR, tG, tB, &fgR, &fgG, &fgB);
                        }
                    }
                    tintedR = lerpf(tTileR, fgR, fgA);
                    tintedG = lerpf(tTileG, fgG, fgA);
                    tintedB = lerpf(tTileB, fgB, fgA);
                } else {
                    // Multi-colored foregrounds (Photos, Safari, Google Docs, YouTube, Notes, Games):
                    // Hue-separated perceptual tone + local 2px layer-boundary contrast + 3-stop tint ramp!
                    float tone = toneBuf ? toneBuf[idx] : computeTintedTone(r, g, b);

                    // Local unsharp / petal & needle edge relief
                    float localBoost = 0.0f;
                    if (toneBuf && x >= 2 && x < w - 2 && y >= 2 && y < h - 2) {
                        float sumNb = 0.0f;
                        int cntNb = 0;
                        int nxArr[4] = { x - 2, x + 2, x, x };
                        int nyArr[4] = { y, y, y - 2, y + 2 };
                        for (int k = 0; k < 4; k++) {
                            size_t nIdx = (size_t)nyArr[k] * (size_t)w + (size_t)nxArr[k];
                            if (buf[nIdx * 4 + 3] >= 64 && (!hasUniformBG || bgState[nIdx] == 0)) {
                                sumNb += toneBuf[nIdx];
                                cntNb++;
                            }
                        }
                        if (cntNb > 0) {
                            float delta = tone - (sumNb / (float)cntNb);
                            localBoost = fmaxf(-0.11f, fminf(0.11f, delta * 0.65f));
                        }
                    }

                    float nt = clampf01((tone - p05) / toneSpan + localBoost);

                    // Guard against flat single-color foregrounds turning dark when rawToneSpan is tiny
                    if (hasUniformBG && rawToneSpan < 0.18f) {
                        float flatBlend = smoothstepf(0.05f, 0.18f, rawToneSpan);
                        nt = lerpf(0.62f, nt, flatBlend);
                    }

                    // Keep near-pure white interior symbols (Safari white needle half, Google Docs lines) luminous!
                    if (hasUniformBG && sat < 0.14f && lum >= 0.88f) {
                        nt = fmaxf(nt, 0.94f);
                    }

                    float fgR, fgG, fgB;
                    mapTintRamp(nt, tR, tG, tB, &fgR, &fgG, &fgB);

                    if (hasUniformBG) {
                        tintedR = lerpf(tTileR, fgR, fgA);
                        tintedG = lerpf(tTileG, fgG, fgA);
                        tintedB = lerpf(tTileB, fgB, fgA);
                    } else {
                        tintedR = lerpf(tTileR, fgR, smoothstepf(0.0f, 0.14f, nt) * 0.85f + 0.15f);
                        tintedG = lerpf(tTileG, fgG, smoothstepf(0.0f, 0.14f, nt) * 0.85f + 0.15f);
                        tintedB = lerpf(tTileB, fgB, smoothstepf(0.0f, 0.14f, nt) * 0.85f + 0.15f);
                    }
                }

                outR = lerpf(r * 0.82f, tintedR, tintStrength);
                outG = lerpf(g * 0.82f, tintedG, tintStrength);
                outB = lerpf(b * 0.82f, tintedB, tintStrength);
            }

            // Re-premultiply by original alpha so iOS squircle edges stay pixel-perfect
            float af = (float)a / 255.0f;
            row[x * 4 + 0] = (uint8_t)fminf(255.0f, outR * 255.0f * af + 0.5f);
            row[x * 4 + 1] = (uint8_t)fminf(255.0f, outG * 255.0f * af + 0.5f);
            row[x * 4 + 2] = (uint8_t)fminf(255.0f, outB * 255.0f * af + 0.5f);
            row[x * 4 + 3] = a;
        }
    }

    if (toneBuf) free(toneBuf);
    free(bgState);
    free(fgMask);

    CGImageRef outCG = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    CGColorSpaceRelease(cs);
    free(buf);

    if (!outCG) {
        return image;
    }

    UIImage *result = [UIImage imageWithCGImage:outCG scale:image.scale orientation:image.imageOrientation];
    CGImageRelease(outCG);

    if (needsSquircleMask) {
        result = CIApplyContinuousSquircleMask(result);
    }

    [self _markImageProcessed:result forRevision:rev];

    if (fullKey) {
        @synchronized (self) {
            [self.imageCache setObject:result forKey:fullKey];
        }
    }

    return result;
}

@end
