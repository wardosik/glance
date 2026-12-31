#import <QuartzCore/QuartzCore.h>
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
                                                         xRadius:14 yRadius:14];
        CGFloat opacity = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceTransparency ? 1 : 0.96;
        [[NSColor colorWithSRGBRed:0.05 green:0.05 blue:0.065 alpha:opacity] setFill];
        [tile fill];
        [[NSColor colorWithWhite:1 alpha:0.17] setStroke];
        [tile stroke];
        BOOL mic = [_mode isEqual:@"Mic"];
        NSString *symbol = _reviewing ? @"pause.fill" : mic ? @"mic.fill" : @"speaker.wave.2.fill";
        NSColor *tint = mic ? NSColor.systemMintColor : [NSColor colorWithSRGBRed:.75 green:.71 blue:1 alpha:1];
        NSImage *icon = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:_mode];
        [[icon imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPaletteColors:@[tint]]]
            drawInRect:NSMakeRect(13,NSMidY(rect)-8,16,16)];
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

// A fixed two-row viewport. Only turn boundaries move the text vertically.
// Draft revisions stay on their baseline and never grow the panel.
@interface DashboardButton : NSButton
@end
@implementation DashboardButton
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (void)drawRect:(NSRect)dirty {
    NSColor *ink = self.contentTintColor ?: NSColor.whiteColor;
    [[ink colorWithAlphaComponent:self.highlighted ? .28 : .115] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:10 yRadius:10] fill];
    NSDictionary *a = @{NSForegroundColorAttributeName:ink, NSFontAttributeName:[NSFont systemFontOfSize:12 weight:NSFontWeightSemibold]};
    CGFloat width = self.title.length ? [self.title sizeWithAttributes:a].width+6 : 0;
    CGFloat x = round((NSWidth(self.bounds)-width-15)/2);
    NSImage *icon = [self.image imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPaletteColors:@[ink]]];
    [icon drawInRect:NSMakeRect(x,8,15,15)];
    [self.title drawAtPoint:NSMakePoint(x+21,8) withAttributes:a];
}
@end

@implementation RestingNotch {
    NSTrackingArea *_tracking;
    NSArray<NSButton *> *_buttons;
    NSTextField *_recent, *_incoming;
    NSString *_last;
    BOOL _lastMic, _pinned;
    NSTimer *_expiry;
}
- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.docked = YES;
    self.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    self.wantsLayer = YES;
    NSMutableArray *items = NSMutableArray.array;
    NSArray *titles = @[@"Topics",@"Add live captions",@"",@"Start"];
    NSArray *icons = @[@"square.grid.2x2",@"captions.bubble",@"bookmark",@"play.fill"];
    for (NSInteger i=0;i<4;i++) {
        DashboardButton *b = [DashboardButton new];
        b.target = self;
        b.action = @selector(choose:);
        b.title = titles[i];
        b.tag = i;
        b.image = [NSImage imageWithSystemSymbolName:icons[i] accessibilityDescription:nil];
        b.bordered = NO;
        b.contentTintColor = i==0 ? NSColor.systemMintColor : NSColor.whiteColor;
        b.hidden = YES;
        if (i==2) { b.toolTip = @"Start a new chapter"; [b setAccessibilityLabel:b.toolTip]; }
        [self addSubview:b];
        [items addObject:b];
    }
    _buttons = items;
    _recent = [NSTextField labelWithString:@""];
    _incoming = [NSTextField labelWithString:@""];
    for (NSTextField *field in @[_recent,_incoming]) {
        field.font = [NSFont systemFontOfSize:13 weight:NSFontWeightMedium];
        field.lineBreakMode = NSLineBreakByTruncatingHead;
        field.wantsLayer = YES;
        [self addSubview:field];
    }
    return self;
}
- (void)refresh {
    _buttons[1].title = _captions ? @"Hide live captions" : @"Add live captions";
    _buttons[1].contentTintColor = _captions ? NSColor.systemMintColor : [NSColor colorWithSRGBRed:.78 green:.75 blue:1 alpha:1];
    _buttons[2].enabled = _listening && !_busy;
    _buttons[2].contentTintColor = _buttons[2].enabled ? NSColor.whiteColor : NSColor.disabledControlTextColor;
    _buttons[3].enabled = !_busy;
    _buttons[3].title = _busy ? @"Wait" : _listening ? @"Stop" : @"Start";
    _buttons[3].contentTintColor = _listening ? NSColor.systemRedColor : NSColor.systemMintColor;
    _buttons[3].image = [NSImage imageWithSystemSymbolName:_listening ? @"stop.fill" : @"play.fill" accessibilityDescription:nil];
    if (!_listening || !_last.length) {
        [_expiry invalidate];
        _expiry = nil;
        _last = nil;
        _recent.alphaValue = .92;
        _recent.stringValue = _privacy ?: @"";
        _incoming.stringValue = _listening ? @"Listening for speech…" : @"Ready to transcribe";
        _incoming.textColor = NSColor.whiteColor;
        _recent.textColor = NSColor.secondaryLabelColor;
    }
    self.needsDisplay = YES;
    for (NSButton *b in _buttons) b.needsDisplay = YES;
}
- (void)clearText {
    _last = nil;
    [self refresh];
}
- (void)updateText:(NSString *)words microphone:(BOOL)mic {
    if (!words.length || ([_last isEqual:words] && mic==_lastMic)) return;
    if (_expiry) {
        _expiry.fireDate = [NSDate dateWithTimeIntervalSinceNow:6];
    } else {
        __weak RestingNotch *weak = self;
        _expiry = [NSTimer scheduledTimerWithTimeInterval:6 repeats:NO block:^(NSTimer *timer) {
            RestingNotch *view = weak;
            if (!view) return;
            if (view.expanded && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
                CATransition *exit = CATransition.animation;
                exit.type = kCATransitionPush;
                exit.subtype = kCATransitionFromBottom;
                exit.duration = .45;
                [view->_incoming.layer addAnimation:exit forKey:@"settle"];
                [view->_recent.layer addAnimation:exit forKey:@"settle"];
            }
            [view clearText];
        }];
        _expiry.tolerance = .25;
    }
    BOOL move = _last.length && (_lastMic!=mic || (![words hasPrefix:_last] && ![_last hasPrefix:words] &&
        ![[words componentsSeparatedByString:@" "].firstObject isEqual:[_last componentsSeparatedByString:@" "].firstObject]));
    if (move) {
        _recent.attributedStringValue = _incoming.attributedStringValue;
        if (_expanded && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
            for (NSTextField *field in @[_recent,_incoming]) {
                CABasicAnimation *up = [CABasicAnimation animationWithKeyPath:@"transform.translation.y"];
                up.fromValue = @(-17); up.toValue = @0;
                up.duration = .34;
                up.timingFunction = [CAMediaTimingFunction functionWithControlPoints:.18 :.8 :.3 :1];
                [field.layer addAnimation:up forKey:@"roll"];
                CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
                fade.fromValue = field==_recent ? @1 : @0;
                fade.toValue = field==_recent ? @.52 : @1;
                fade.duration = .34;
                [field.layer addAnimation:fade forKey:@"fade"];
            }
        }
    } else if (!_last.length) _recent.stringValue = @"";
    _recent.alphaValue = .52;
    _last = words;
    _lastMic = mic;
    NSString *label = mic ? @"MIC   " : @"MAC   ";
    NSMutableAttributedString *line = [[NSMutableAttributedString alloc] initWithString:label attributes:@{
        NSForegroundColorAttributeName:mic ? NSColor.systemMintColor : [NSColor colorWithSRGBRed:.75 green:.71 blue:1 alpha:1],
        NSFontAttributeName:[NSFont monospacedSystemFontOfSize:10 weight:NSFontWeightBold]}];
    // Keep the source badge even when a long phrase fills the available width.
    NSFont *font = [NSFont systemFontOfSize:13 weight:NSFontWeightMedium];
    CGFloat room = MAX(460,self.cameraWidth+310)-2*shoulder-90;
    if ([words sizeWithAttributes:@{NSFontAttributeName:font}].width>room) {
        NSUInteger lo=0, hi=words.length;
        while (lo<hi) {
            NSUInteger mid=(lo+hi)/2;
            NSUInteger start = [words rangeOfComposedCharacterSequenceAtIndex:mid].location;
            if ([[words substringFromIndex:start] sizeWithAttributes:@{NSFontAttributeName:font}].width>room) lo=mid+1;
            else hi=mid;
        }
        if (lo<words.length) words = [@"…" stringByAppendingString:[words substringFromIndex:[words rangeOfComposedCharacterSequenceAtIndex:lo].location]];
    }
    [line appendAttributedString:[[NSAttributedString alloc] initWithString:words attributes:@{
        NSForegroundColorAttributeName:NSColor.whiteColor,NSFontAttributeName:[NSFont systemFontOfSize:13 weight:NSFontWeightMedium]}]];
    _incoming.attributedStringValue = line;
}
- (void)choose:(NSButton *)button { if (_action) _action(button.tag); }
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_tracking) [self removeTrackingArea:_tracking];
    _tracking = [[NSTrackingArea alloc] initWithRect:NSZeroRect options:NSTrackingMouseEnteredAndExited |
        NSTrackingActiveAlways | NSTrackingInVisibleRect owner:self userInfo:nil];
    [self addTrackingArea:_tracking];
}
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (void)mouseDown:(NSEvent *)event {
    _pinned = !_pinned;
    [self expand:_pinned animated:YES];
}
- (void)mouseEntered:(NSEvent *)event { if (!_expanded) [self expand:YES animated:YES]; }
- (void)mouseExited:(NSEvent *)event {
    if (_expanded && !_pinned && !NSPointInRect(NSEvent.mouseLocation,self.window.frame)) [self expand:NO animated:YES];
}
- (void)expand:(BOOL)open animated:(BOOL)animated {
    if (!open) _pinned = NO;
    _expanded = open;
    NSRect target = _collapsed;
    if (open) {
        target.size = NSMakeSize(MAX(460,self.cameraWidth+310),NSHeight(_collapsed)+94);
        target.origin = NSMakePoint(round(NSMidX(_collapsed)-NSWidth(target)/2),NSMaxY(_collapsed)-NSHeight(target));
    }
    if (!animated || NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        [self.window setFrame:target display:YES];
    } else {
        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *ctx) {
            ctx.duration = open ? .26 : .18;
            ctx.timingFunction = [CAMediaTimingFunction functionWithControlPoints:.2 :1 :.3 :1];
            [[self.window animator] setFrame:target display:YES];
        }];
    }
    self.needsLayout = self.needsDisplay = YES;
}
- (void)layout {
    [super layout];
    CGFloat width = NSWidth(self.bounds)-2*shoulder-32, x = shoulder+16;
    BOOL hidden = !_expanded || NSHeight(self.bounds)<self.menuHeight+86;
    _recent.hidden = _incoming.hidden = hidden;
    _recent.frame = NSMakeRect(x+4,69,MAX(1,width-8),17);
    _recent.alphaValue = _last ? .52 : .92;
    _incoming.frame = NSMakeRect(x+4,49,MAX(1,width-8),18);
    CGFloat widths[] = {94,MAX(1,width-94-36-84-18),36,84};
    for (NSButton *b in _buttons) {
        b.hidden = hidden;
        b.frame = NSMakeRect(x,11,widths[b.tag],31);
        x += widths[b.tag]+6;
    }
}
- (void)drawRect:(NSRect)dirty {
    [super drawRect:dirty];
    NSRect r = self.bounds;
    CGFloat mid = NSMaxY(r)-self.menuHeight/2;
    if ((NSWidth(r)-self.cameraWidth)/2 - shoulder - 24 < 108) {
        [(_listening ? NSColor.systemMintColor : NSColor.lightGrayColor) setFill];
        int heights[] = {5,10,16,8,4};
        for (int i=0;i<5;i++)
            [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(shoulder+12+i*4,mid-heights[i]*.5,2,heights[i]) xRadius:1 yRadius:1] fill];
        [(_listening ? NSColor.systemOrangeColor : NSColor.secondaryLabelColor) setFill];
        [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(NSMaxX(r)-shoulder-24,mid-4,8,8)] fill];
    }
}
@end
