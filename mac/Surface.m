// Paint the camera housing and the caption background in one pass. Coordinates
// are AppKit points with y increasing from the bottom edge of the caption.
#import "Surface.h"

static NSBezierPath *notchPath(NSRect bounds) {
    CGFloat left = NSMinX(bounds) + shoulder, right = NSMaxX(bounds) - shoulder;
    CGFloat top = NSMaxY(bounds), bottom = NSMinY(bounds);
    CGFloat r = MIN(24, NSHeight(bounds) * 0.45);
    CGFloat c = 0.55228475; // Control distance of a quarter circle.
    NSBezierPath *p = NSBezierPath.bezierPath;
    [p moveToPoint:NSMakePoint(left-shoulder,top)];
    [p curveToPoint:NSMakePoint(left,top-shoulder)
      controlPoint1:NSMakePoint(left-shoulder+c*shoulder,top)
      controlPoint2:NSMakePoint(left,top-shoulder+c*shoulder)];
    [p lineToPoint:NSMakePoint(left,bottom+r)];
    [p curveToPoint:NSMakePoint(left+r,bottom)
      controlPoint1:NSMakePoint(left,bottom+r-c*r)
      controlPoint2:NSMakePoint(left+r-c*r,bottom)];
    [p lineToPoint:NSMakePoint(right-r,bottom)];
    [p curveToPoint:NSMakePoint(right,bottom+r)
      controlPoint1:NSMakePoint(right-r+c*r,bottom)
      controlPoint2:NSMakePoint(right,bottom+r-c*r)];
    [p lineToPoint:NSMakePoint(right,top-shoulder)];
    [p curveToPoint:NSMakePoint(right+shoulder,top)
      controlPoint1:NSMakePoint(right,top-shoulder+c*shoulder)
      controlPoint2:NSMakePoint(right+shoulder-c*shoulder,top)];
    [p closePath];
    return p;
}

@implementation CaptionSurface
- (BOOL)mouseDownCanMoveWindow { return YES; }
- (void)drawRect:(NSRect)dirty {
    NSRect rect = self.bounds;
    if (!_docked) {
        NSBezierPath *tile = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(rect,0.5,0.5)
                                                         xRadius:19 yRadius:19];
        CGFloat opacity = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceTransparency ? 1 : 0.96;
        [[NSColor colorWithSRGBRed:0.05 green:0.05 blue:0.065 alpha:opacity] setFill];
        [tile fill];
        [[NSColor colorWithWhite:1 alpha:0.17] setStroke];
        [tile stroke];
        if (_floating) {
            [[NSColor colorWithWhite:1 alpha:0.32] setFill];
            [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(NSMidX(rect)-14,NSHeight(rect)-8,28,3)
                                             xRadius:1.5 yRadius:1.5] fill];
        }
        return;
    }
    if (_revealMenu) rect.size.height -= _menuHeight;
    [NSColor.blackColor setFill];
    NSBezierPath *shell = notchPath(rect);
    [shell fill];
    [NSGraphicsContext saveGraphicsState];
    [shell addClip];
    [[NSColor colorWithSRGBRed:.62 green:.59 blue:1 alpha:.24] setStroke];
    shell.lineWidth = 1;
    [shell stroke];
    [NSGraphicsContext restoreGraphicsState];
    // Keep all controls outside the camera housing.
    CGFloat margin = shoulder + 24;
    CGFloat room = (NSWidth(rect)-_cameraWidth)/2 - margin;
    if (_revealMenu || _menuHeight < 22 || room < 108 || !_mode.length) return;
    CGFloat mid = round(NSHeight(rect) - _menuHeight/2);
    NSColor *accent = [NSColor colorWithSRGBRed:.74 green:.71 blue:1 alpha:1];
    [accent setFill];
    if (_reviewing) {
        for (NSInteger i=0; i<2; i++)
            [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(margin+6*i,mid-5,3,10)
                                             xRadius:1 yRadius:1] fill];
        unsigned long long sec = _secondsBehind;
        NSString *offset = sec < 60 ? [NSString stringWithFormat:@"−%llus",sec] :
                                      [NSString stringWithFormat:@"−%llu:%02llu",sec/60,sec%60];
        [offset drawAtPoint:NSMakePoint(margin+17,mid-7) withAttributes:@{
            NSFontAttributeName:[NSFont monospacedDigitSystemFontOfSize:11 weight:NSFontWeightSemibold],
            NSForegroundColorAttributeName:accent}];
        return;
    }
    // Event-driven ink only. No display link or animated fake audio meter.
    NSColor *mint = [NSColor colorWithSRGBRed:.40 green:.94 blue:.77 alpha:1];
    NSColor *tint = [_mode isEqual:@"Preview"] ? accent : mint;
    int bars[] = {4,8,13,6,17,11,5,9,4};
    for (NSInteger i=0; i<9; i++) {
        [[tint blendedColorWithFraction:i/8.0 ofColor:accent] setFill];
        NSRect b = NSMakeRect(margin+3*i,mid-bars[i]*.5,2,bars[i]);
        [[NSBezierPath bezierPathWithRoundedRect:b xRadius:1 yRadius:1] fill];
    }
    NSDictionary *info = @{NSFontAttributeName:[NSFont systemFontOfSize:11 weight:NSFontWeightSemibold],
                           NSForegroundColorAttributeName:tint};
    NSString *title = _showHint ? @"↑ Scroll back" : _mode;
    [title drawAtPoint:NSMakePoint(margin+34,mid-7) withAttributes:info];
    if (_actionsVisible || !_languages.length) return;

    // A compact language chip on the opposite side of the camera cutout.
    NSDictionary *lang = @{NSFontAttributeName:[NSFont monospacedSystemFontOfSize:11 weight:NSFontWeightSemibold],
                           NSForegroundColorAttributeName:accent};
    CGFloat width = ceil([_languages sizeWithAttributes:lang].width);
    if (width+20 > room) return;
    CGFloat x = NSWidth(rect)-margin-width-10;
    [[accent colorWithAlphaComponent:.14] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(x-10,mid-10,width+20,20) xRadius:10 yRadius:10] fill];
    [_languages drawAtPoint:NSMakePoint(x,mid-7) withAttributes:lang];
}
@end
