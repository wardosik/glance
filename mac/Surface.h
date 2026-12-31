#import <AppKit/AppKit.h>

static const CGFloat shoulder = 12;
@interface CaptionSurface : NSView
@property BOOL docked, revealMenu, floating;
@property BOOL reviewing, showHint, actionsVisible;
@property uint64_t secondsBehind;
@property CGFloat menuHeight, cameraWidth;
@property(copy) NSString *mode, *languages;
@end
