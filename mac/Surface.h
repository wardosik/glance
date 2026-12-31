#import <AppKit/AppKit.h>

static const CGFloat shoulder = 12;
@interface CaptionSurface : NSView
@property BOOL docked, revealMenu, floating;
@property BOOL reviewing, showHint, actionsVisible;
@property uint64_t secondsBehind;
@property CGFloat tileAlpha;
@property CGFloat menuHeight, cameraWidth;
@property(copy) NSString *mode, *languages;
@end

// A passive listening indicator. Only explicit controls reveal the dashboard.
@interface RestingNotch : CaptionSurface
@property NSRect collapsed;
@property CGFloat topEdge;
@property BOOL expanded, listening, busy, captions, hasCutout;
@property(weak) NSPanel *handle;
@property(readonly) BOOL showingRecent;
- (void)commitLine:(NSString *)text microphone:(BOOL)mic;
- (void)forgetRecent;
- (void)updateText:(NSString *)words microphone:(BOOL)mic;
- (void)refresh;
- (void)clearText;
@property(copy) NSString *privacy;
@property(copy) void (^action)(NSInteger);
- (void)expand:(BOOL)open animated:(BOOL)animated;
@end
