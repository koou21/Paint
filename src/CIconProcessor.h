#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "CIPreferences.h"

@interface CIconProcessor : NSObject

+ (instancetype)sharedProcessor;

- (void)clearCache;

- (BOOL)isImageAlreadyProcessed:(UIImage *)image forRevision:(NSUInteger)revision;

- (UIImage *)processedImageFromImage:(UIImage *)image
                            cacheKey:(NSString *)cacheKey
                         preferences:(CIPreferences *)prefs;

- (UIImage *)processedImageFromImage:(UIImage *)image
                            cacheKey:(NSString *)cacheKey
                         preferences:(CIPreferences *)prefs
                  ensureSquircleMask:(BOOL)ensureSquircleMask;

@end
