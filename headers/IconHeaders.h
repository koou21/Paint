#ifndef CI_ICON_HEADERS_H
#define CI_ICON_HEADERS_H

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

@interface SBIcon : NSObject
- (NSString *)applicationBundleID;
- (NSString *)leafIdentifier;
- (UIImage *)generateIconImage:(int)format;
- (UIImage *)getUnmaskedIconImage:(int)format;
- (UIImage *)getIconImage:(int)format;
- (void)reloadIconImage;
- (void)reloadIconImagePurgingImageCache:(BOOL)purge;
- (void)purgeCachedImages;
@end

@interface SBLeafIcon : SBIcon
@end

@interface SBApplicationIcon : SBLeafIcon
@end

@interface SBCalendarApplicationIcon : SBApplicationIcon
@end

@interface SBIconModel : NSObject
- (NSArray *)leafIcons;
- (NSSet *)visibleIconIdentifiers;
- (SBIcon *)expectedIconForDisplayIdentifier:(NSString *)identifier;
@end

@interface SBIconController : UIViewController
+ (instancetype)sharedInstance;
- (SBIconModel *)model;
- (BOOL)isEditing;
- (void)setIsEditing:(BOOL)editing;
- (void)setIsEditing:(BOOL)editing animated:(BOOL)animated;
@end

@interface SBIconImageView : UIView
@property (nonatomic, retain) SBIcon *icon;
- (UIImage *)contentsImage;
- (UIImage *)squareContentsImage;
- (void)_clearCachedImages;
- (void)updateImageAnimated:(BOOL)animated;
@end

@interface SBLiveIconImageView : SBIconImageView
@end

@interface SBClockApplicationIconImageView : SBLiveIconImageView
@end

@interface SBFolderIconImageView : SBIconImageView
@end

@interface UIImage (PaintPrivate)
+ (UIImage *)_applicationIconImageForBundleIdentifier:(NSString *)bundleIdentifier
                                               format:(int)format
                                                scale:(CGFloat)scale;
@end

#endif /* CI_ICON_HEADERS_H */
