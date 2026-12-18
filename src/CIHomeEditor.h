#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

typedef void (^CIHomeEditorRefreshBlock)(BOOL visibleOnly);

@interface CIHomeEditorManager : NSObject

@property (nonatomic, copy) CIHomeEditorRefreshBlock onRefreshIcons;

+ (instancetype)sharedManager;

- (void)setHomeEditingActive:(BOOL)editing;
- (void)syncFromPreferences;
- (void)dismissSheetAnimated:(BOOL)animated;

@end
