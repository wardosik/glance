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
        CGFloat opacity = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceTransparency ? 1 : _tileAlpha;
        [[NSColor colorWithSRGBRed:0.05 green:0.05 blue:0.065 alpha:opacity] setFill];
        [tile fill];
        [[NSColor colorWithWhite:1 alpha:MIN(0.17,opacity)] setStroke];
        [tile stroke];
        BOOL mic = [_mode isEqual:@"Mic"];
        NSString *symbol = _reviewing ? @"pause.fill" : mic ? @"mic.fill" : @"speaker.wave.2.fill";
        NSColor *tint = mic ? NSColor.systemMintColor : [NSColor colorWithSRGBRed:.75 green:.71 blue:1 alpha:1];
        NSImage *icon = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:_mode];
        [[icon imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPaletteColors:@[tint]]]
            drawInRect:NSMakeRect(13,NSMidY(rect)-8,16,16)];
        if (_floating && opacity>0) {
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
    NSArray<NSButton *> *_buttons;
    NSTextField *_recent, *_incoming;
    NSString *_last, *_previous;
    BOOL _lastMic, _previousMic, _showingRecent;
    NSMutableArray<NSAttributedString *> *_log;
    NSArray<NSTextField *> *_rows;
    NSDateFormatter *_clock;
    NSTimer *_expiry;
}
- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.docked = YES;
    self.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    self.wantsLayer = YES;
    NSMutableArray *items = NSMutableArray.array;
    NSArray *titles = @[@"Topics",@"Captions",@"",@"Start",@"Recent",@""];
    NSArray *icons = @[@"square.grid.2x2",@"captions.bubble",@"bookmark",@"play.fill",@"list.bullet",@"chevron.up"];
    for (NSInteger i=0;i<6;i++) {
        DashboardButton *b = [DashboardButton new];
        b.target = self;
        b.action = @selector(choose:);
        b.title = titles[i];
        b.tag = i;
        b.image = [NSImage imageWithSystemSymbolName:icons[i] accessibilityDescription:nil];
        b.bordered = NO;
        b.contentTintColor = i==0 ? NSColor.systemMintColor : NSColor.whiteColor;
        b.hidden = YES;
        if (i==5) { b.toolTip = @"Collapse dashboard"; [b setAccessibilityLabel:b.toolTip]; }
        if (i==2) { b.toolTip = @"Start a new chapter"; [b setAccessibilityLabel:b.toolTip]; }
        [self addSubview:b];
        [items addObject:b];
    }
    _buttons = items;
    _log = NSMutableArray.array;
    NSMutableArray *lines = NSMutableArray.array;
    for (NSInteger i=0;i<5;i++) {
        NSTextField *line = [NSTextField labelWithString:@""];
        line.lineBreakMode = NSLineBreakByTruncatingTail;
        line.font = [NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
        line.textColor = NSColor.secondaryLabelColor;
        line.wantsLayer = YES;
        line.hidden = YES;
        [lines addObject:line];
        [self addSubview:line];
    }
    _rows = lines;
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
- (BOOL)showingRecent { return _showingRecent; }
- (void)renderRows {
    for (NSUInteger i=0;i<_rows.count;i++) {
        NSTextField *row = _rows[i];
        if (i<_log.count) row.attributedStringValue = _log[_log.count-i-1];
        else row.stringValue = !i ? @"Finalized phrases will appear here" : @"";
    }
}
- (void)forgetRecent {
    [_log removeAllObjects];
    [self renderRows];
}
- (void)commitLine:(NSString *)text microphone:(BOOL)mic {
    if (!text.length) return;
    if (!_clock) { _clock = NSDateFormatter.new; _clock.dateFormat = @"HH:mm:ss"; }
    NSString *stamp = [_clock stringFromDate:NSDate.date];
    NSString *tag = [NSString stringWithFormat:@"%@   %@   ",stamp,mic ? @"MIC" : @"MAC"];
    NSMutableAttributedString *line = [[NSMutableAttributedString alloc] initWithString:tag attributes:@{
        NSForegroundColorAttributeName:mic ? NSColor.systemMintColor : [NSColor colorWithSRGBRed:.75 green:.71 blue:1 alpha:1],
        NSFontAttributeName:[NSFont monospacedSystemFontOfSize:10 weight:NSFontWeightMedium]}];
    [line appendAttributedString:[[NSAttributedString alloc] initWithString:text attributes:@{
        NSFontAttributeName:[NSFont systemFontOfSize:12 weight:NSFontWeightMedium],
        NSForegroundColorAttributeName:[NSColor colorWithWhite:.91 alpha:1]}]];
    if (_log.count==5) [_log removeObjectAtIndex:0];
    [_log addObject:line];
    if (_expanded && _showingRecent) {
        [self renderRows];
        if (!NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
            CABasicAnimation *slide = [CABasicAnimation animationWithKeyPath:@"transform.translation.y"];
            slide.fromValue = @7;
            slide.toValue = @0;
            slide.duration = .13;
            for (NSTextField *v in _rows) [v.layer addAnimation:slide forKey:@"recent"];
        }
    }
}
- (void)refresh {
    if (_listening && !_expanded && _hasCutout) [_handle orderFrontRegardless];
    else [_handle orderOut:nil];
    _buttons[4].contentTintColor = _showingRecent ? NSColor.systemMintColor : NSColor.whiteColor;
    _buttons[1].title = _captions ? @"Hide CC" : @"Captions";
    _buttons[1].toolTip = _captions ? @"Hide live captions" : @"Open live captions";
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
        _last = _previous = nil;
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
        _previous = _last;
        _previousMic = _lastMic;
        if (_expanded) _recent.attributedStringValue = _incoming.attributedStringValue;
        if (_expanded && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
            for (NSTextField *field in @[_recent,_incoming]) {
                CABasicAnimation *up = [CABasicAnimation animationWithKeyPath:@"transform.translation.y"];
                up.fromValue = @(-17); up.toValue = @0;
                up.duration = .14;
                up.timingFunction = [CAMediaTimingFunction functionWithControlPoints:.18 :.8 :.3 :1];
                [field.layer addAnimation:up forKey:@"roll"];
                CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
                fade.fromValue = field==_recent ? @1 : @0;
                fade.toValue = field==_recent ? @.52 : @1;
                fade.duration = .14;
                [field.layer addAnimation:fade forKey:@"fade"];
            }
        }
    } else if (!_last.length && _expanded) _recent.stringValue = @"";
    _last = words;
    _lastMic = mic;
    // Keep only the two strings while folded. Avoid text measurement and
    // attributed-string layout on every recognition callback.
    if (!_expanded) return;
    _recent.alphaValue = .52;
    _incoming.attributedStringValue = [self formattedLine:words microphone:mic];
}
- (NSAttributedString *)formattedLine:(NSString *)words microphone:(BOOL)mic {
    NSString *label = mic ? @"MIC   " : @"MAC   ";
    NSMutableAttributedString *line = [[NSMutableAttributedString alloc] initWithString:label attributes:@{
        NSForegroundColorAttributeName:mic ? NSColor.systemMintColor : [NSColor colorWithSRGBRed:.75 green:.71 blue:1 alpha:1],
        NSFontAttributeName:[NSFont monospacedSystemFontOfSize:10 weight:NSFontWeightBold]}];
    // Keep the source badge even when a long phrase fills the available width.
    NSFont *font = [NSFont systemFontOfSize:13 weight:NSFontWeightMedium];
    CGFloat room = MAX(474,self.cameraWidth+310)-2*shoulder-90;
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
    return line;
}
- (void)choose:(NSButton *)button {
    if (button.tag == 5) { [self expand:NO animated:NO]; return; }
    if (button.tag == 4) {
        _showingRecent = !_showingRecent;
        if (_showingRecent) [self renderRows];
        [self refresh];
        [self expand:YES animated:YES];
        return;
    }
    if (_action) _action(button.tag);
}
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (void)mouseDown:(NSEvent *)event { /* Only the chevron and Escape collapse the panel. */ }
- (void)expand:(BOOL)open animated:(BOOL)animated {
    if (open && !_expanded && _last.length) {
        if (_previous.length) _recent.attributedStringValue = [self formattedLine:_previous microphone:_previousMic];
        else _recent.stringValue = @"";
        _incoming.attributedStringValue = [self formattedLine:_last microphone:_lastMic];
    }
    _expanded = open;
    if (!open) {
        _showingRecent = NO;
        _recent.stringValue = _incoming.stringValue = @"";
    }
    [self refresh];
    NSWindow *window = self.window;
    window.ignoresMouseEvents = !open;
    [self.layer removeAnimationForKey:@"dashboard"];
    NSRect frame = _collapsed;
    if (open) {
        frame.size = NSMakeSize(MAX(474,self.cameraWidth+310),self.menuHeight+86+(_showingRecent ? 112 : 0));
        frame.origin = NSMakePoint(round(NSMidX(_collapsed)-NSWidth(frame)/2),_topEdge-NSHeight(frame));
    } else {
        // Release the full hit area immediately, even during a rapid open/close.
        if (window.keyWindow || (!_listening && !_busy)) [window orderOut:nil];
    }
    [window setFrame:frame display:NO];
    self.needsLayout = self.needsDisplay = YES;
    [self layoutSubtreeIfNeeded];
    if (!open) {
        if ((_listening || _busy) && !window.visible) [window orderFrontRegardless];
        return;
    }
    [window orderFrontRegardless];
    if (animated && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        // Animate content only so no stale window animation can re-cover the tabs.
        CABasicAnimation *slide = [CABasicAnimation animationWithKeyPath:@"transform.translation.y"];
        slide.fromValue = @12;
        slide.toValue = @0;
        slide.duration = .16;
        slide.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
        [self.layer addAnimation:slide forKey:@"dashboard"];
    }
}
- (void)layout {
    [super layout];
    CGFloat width = NSWidth(self.bounds)-2*shoulder-32, x = shoulder+16;
    BOOL hidden = !_expanded || NSHeight(self.bounds)<self.menuHeight+86;
    _recent.hidden = _incoming.hidden = hidden;
    CGFloat lift = _showingRecent ? 112 : 0;
    _recent.frame = NSMakeRect(x+4,64+lift,MAX(1,width-8),17);
    _recent.alphaValue = _last ? .52 : .92;
    _incoming.frame = NSMakeRect(x+4,45+lift,MAX(1,width-8),18);
    for (NSUInteger i=0;i<_rows.count;i++) {
        _rows[i].hidden = hidden || !_showingRecent;
        _rows[i].frame = NSMakeRect(x+4,132-21*i,MAX(1,width-8),17);
    }
    CGFloat widths[] = {78,MAX(1,width-78-31-68-80-31-20),31,68,80,31};
    for (NSNumber *tag in @[@4,@0,@1,@2,@3,@5]) {
        NSButton *b = _buttons[tag.integerValue];
        b.hidden = hidden;
        b.frame = NSMakeRect(x,9,widths[b.tag],31);
        x += widths[b.tag]+4;
    }
}
- (void)drawRect:(NSRect)dirty {
    if (_expanded) { [super drawRect:dirty]; return; }
    [(_busy ? NSColor.systemOrangeColor : [NSColor colorWithSRGBRed:.32 green:.91 blue:.75 alpha:1]) setFill];
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:1 yRadius:1] fill];
}
@end
