#import "Notch.h"

@implementation CaptionScroll {
    CGFloat _movement;
    NSTimeInterval _last;
    BOOL _tracking, _stepped;
}
- (void)reset {
    _movement = _last = 0;
    _tracking = _stepped = NO;
}
- (NSInteger)stepX:(CGFloat)x y:(CGFloat)y precise:(BOOL)precise phase:(NSEventPhase)phase
          momentum:(NSEventPhase)momentum at:(NSTimeInterval)time {
    if (momentum != NSEventPhaseNone) return 0;
    if (phase & (NSEventPhaseCancelled|NSEventPhaseEnded)) {
        [self reset];
        return 0;
    }
    if (!precise && phase == NSEventPhaseNone)
        return fabs(y) > fabs(x) ? (y > 0 ? -1 : 1) : 0;
    if (phase & (NSEventPhaseMayBegin|NSEventPhaseBegan) ||
        (phase == NSEventPhaseNone && time - _last > .17)) {
        [self reset];
        _tracking = YES;
    }
    _last = time;
    if (!_tracking || _stepped || fabs(x) >= fabs(y)) return 0;
    _movement += y;
    if (fabs(_movement) < (precise ? 9 : 1)) return 0;
    _stepped = YES;
    return _movement > 0 ? -1 : 1;
}
@end

@implementation CaptionPanel {
    CaptionScroll *_gesture;
}
- (void)setScrollEnabled:(BOOL)enabled {
    if (!_gesture && enabled) _gesture = CaptionScroll.new;
    if (!enabled) [_gesture reset];
    _scrollEnabled = enabled;
}
- (void)sendEvent:(NSEvent *)event {
    if (event.type == NSEventTypeScrollWheel && _scrollEnabled && !self.ignoresMouseEvents &&
        !(event.modifierFlags & (NSEventModifierFlagControl|NSEventModifierFlagOption|NSEventModifierFlagCommand))) {
        NSInteger step = [_gesture stepX:event.scrollingDeltaX y:event.scrollingDeltaY
                                  precise:event.hasPreciseScrollingDeltas phase:event.phase
                                 momentum:event.momentumPhase at:event.timestamp];
        if (step && self.navigate) self.navigate(step);
        return;
    }
    [super sendEvent:event];
}
@end

@implementation LiveButton {
    NSTrackingArea *_tracking;
    BOOL _hover;
}
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_tracking) [self removeTrackingArea:_tracking];
    _tracking = [[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited|NSTrackingActiveAlways|NSTrackingInVisibleRect
        owner:self userInfo:nil];
    [self addTrackingArea:_tracking];
}
- (void)mouseEntered:(NSEvent *)event { _hover = YES; self.needsDisplay = YES; }
- (void)mouseExited:(NSEvent *)event { _hover = NO; self.needsDisplay = YES; }
- (void)drawRect:(NSRect)dirty {
    NSRect r = NSInsetRect(self.bounds,3,4);
    NSColor *accent = [NSColor colorWithSRGBRed:.77 green:.75 blue:1 alpha:1];
    [[accent colorWithAlphaComponent:self.highlighted ? .34 : _hover ? .25 : .16] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:r xRadius:9 yRadius:9] fill];
    [accent setFill];
    CGFloat x = NSMinX(r)+10, y = NSMidY(r);
    if (self.action == @selector(copyRecent:)) {
        NSImage *image = [NSImage imageWithSystemSymbolName:@"doc.on.doc" accessibilityDescription:nil];
        image = [image imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPaletteColors:@[accent]]];
        [image drawInRect:NSMakeRect(x,y-6,11,12)];
        [self.title drawAtPoint:NSMakePoint(x+16,y-7)
            withAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:11 weight:NSFontWeightSemibold],
                             NSForegroundColorAttributeName:accent}];
        return;
    }
    NSBezierPath *arrow = NSBezierPath.bezierPath;
    [arrow moveToPoint:NSMakePoint(x,y-3.5)];
    [arrow lineToPoint:NSMakePoint(x+5,y)];
    [arrow lineToPoint:NSMakePoint(x,y+3.5)];
    [arrow closePath];
    [arrow fill];
    [NSBezierPath fillRect:NSMakeRect(x+6,y-3.5,1.5,7)];
    [self.title drawAtPoint:NSMakePoint(x+12,y-7)
        withAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:11 weight:NSFontWeightSemibold],
                         NSForegroundColorAttributeName:accent}];
}
@end
