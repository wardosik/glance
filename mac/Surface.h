#import <AppKit/AppKit.h>

static const CGFloat shoulder = 12;
@interface CaptionSurface : NSView
@property BOOL docked, revealMenu, floating;
@property BOOL reviewing, showHint, actionsVisible;
@property uint64_t secondsBehind;
@property CGFloat menuHeight, cameraWidth;
@property(copy) NSString *mode, *languages;
@end

// Between phrases, show only the two camera wings. The control row is
// revealed by pointer tracking, without a repeating timer.
@interface RestingNotch : CaptionSurface
@property NSRect collapsed;
@property BOOL expanded;
@property(copy) NSString *privacy;
@property(copy) void (^action)(NSInteger);
- (void)expand:(BOOL)open animated:(BOOL)animated;
@end
