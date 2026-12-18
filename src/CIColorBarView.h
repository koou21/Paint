#import <UIKit/UIKit.h>

@interface CIGradientSlider : UISlider
@property (nonatomic, strong) NSArray *gradientCGColors;
@property (nonatomic, strong) UIColor *thumbFillColor;
@property (nonatomic, assign) CGFloat trackHeight;
@property (nonatomic, assign) CGFloat thumbDiameter;
@end

typedef void (^CIColorBarChangeBlock)(CGFloat r, CGFloat g, CGFloat b, BOOL finished);

@interface CIColorBarView : UIView

@property (nonatomic, assign) BOOL showsPreviewBanner;
@property (nonatomic, assign) BOOL darkAppearance;
@property (nonatomic, copy) NSString *hueTitle;
@property (nonatomic, copy) NSString *saturationTitle;
@property (nonatomic, copy) CIColorBarChangeBlock onColorChanged;

- (void)setColorRed:(CGFloat)r green:(CGFloat)g blue:(CGFloat)b;
- (void)currentRed:(CGFloat *)outR green:(CGFloat *)outG blue:(CGFloat *)outB;

@end
