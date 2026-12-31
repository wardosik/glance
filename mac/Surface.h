#import <AppKit/AppKit.h>

static const CGFloat shoulder = 12;
@interface CaptionSurface : NSView
@property BOOL ribbon;
@property CGFloat leftRoom, rightRoom;
@property(copy) NSString *ribbonText, *ribbonTranslation, *ribbonTag;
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
@property CGFloat topEdge, availableLeft, widthLimit, maximumLeft;
- (CGFloat)stripWidth;
- (void)fitLeft:(CGFloat)space right:(CGFloat)right;
@property BOOL expanded, listening, busy, captions, hasCutout, dual, showingRibbon;
@property(weak) NSPanel *handle;
- (void)updateText:(NSString *)words microphone:(BOOL)mic;
- (void)commitText:(NSString *)words microphone:(BOOL)mic;
- (void)refresh;
- (void)clearText;
@property(copy) void (^action)(NSInteger);
- (void)expand:(BOOL)open animated:(BOOL)animated;
@end
