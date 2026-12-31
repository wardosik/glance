#import <AppKit/AppKit.h>

static const CGFloat shoulder = 12;
@interface CaptionSurface : NSView
@property BOOL docked, revealMenu, floating;
@property BOOL reviewing, showHint, actionsVisible;
@property uint64_t secondsBehind;
@property CGFloat menuHeight, cameraWidth;
@property(copy) NSString *mode, *languages;
@end

// The dashboard owns the camera wings independently of caption placement. It is
// revealed by pointer tracking, without a repeating timer.
@interface RestingNotch : CaptionSurface
@property NSRect collapsed;
@property BOOL expanded, listening, busy, captions;
- (void)updateText:(NSString *)words microphone:(BOOL)mic;
- (void)refresh;
- (void)clearText;
@property(copy) NSString *privacy;
@property(copy) void (^action)(NSInteger);
- (void)expand:(BOOL)open animated:(BOOL)animated;
@end
