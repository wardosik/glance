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
// Lay out one continuous text run in the two safe regions. Never draw
// characters into the camera gap or grab clicks from menus underneath it.
- (void)drawRibbonLine:(NSString *)line tag:(NSString *)tag y:(CGFloat)y {
    if (!line.length || _leftRoom<55) return;
    NSColor *accent=[tag isEqual:@"MIC"] ? NSColor.systemMintColor : [NSColor colorWithSRGBRed:.77 green:.74 blue:1 alpha:1];
    NSNumber *outline=_tileAlpha<.5 ? @(-3) : @0;
    NSDictionary *label=@{NSFontAttributeName:[NSFont monospacedSystemFontOfSize:9 weight:NSFontWeightBold],
        NSForegroundColorAttributeName:accent, NSStrokeWidthAttributeName:outline,NSStrokeColorAttributeName:NSColor.blackColor};
    [tag drawAtPoint:NSMakePoint(9,y+1) withAttributes:label];
    NSDictionary *attrs=@{NSFontAttributeName:[NSFont systemFontOfSize:10 weight:NSFontWeightSemibold],
        NSForegroundColorAttributeName:NSColor.whiteColor,NSStrokeWidthAttributeName:outline,NSStrokeColorAttributeName:NSColor.blackColor};
    CGFloat space=_leftRoom-40;
    NSString *a=line, *b=@"";
    if ([a sizeWithAttributes:attrs].width>space && _rightRoom>34) {
        // Fit trailing words together when possible. Long tokens use the left lane.
        NSUInteger start=line.length;
        while (start>0) {
            NSRange r=[line rangeOfCharacterFromSet:NSCharacterSet.whitespaceCharacterSet options:NSBackwardsSearch range:NSMakeRange(0,start)];
            if (r.location==NSNotFound) break;
            NSString *suffix=[line substringFromIndex:NSMaxRange(r)];
            if ([suffix sizeWithAttributes:attrs].width>_rightRoom-12) break;
            start=r.location; b=suffix;
        }
        a=[line substringToIndex:start];
    }
    NSMutableParagraphStyle *style=NSMutableParagraphStyle.new;
    style.lineBreakMode=NSLineBreakByTruncatingHead;
    NSMutableDictionary *left=attrs.mutableCopy;
    left[NSParagraphStyleAttributeName]=style;
    [a drawInRect:NSMakeRect(34,y,space,15) withAttributes:left];
    [b drawAtPoint:NSMakePoint(NSWidth(self.bounds)-_rightRoom+4,y) withAttributes:attrs];
}
- (void)drawRibbon {
    NSRect bounds=self.bounds;
    CGFloat alpha=NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceTransparency ? 1 : _tileAlpha;
    [[NSColor colorWithWhite:.025 alpha:alpha] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(0,0,_leftRoom,NSHeight(bounds)) xRadius:8 yRadius:8] fill];
    if (_rightRoom>34) [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(NSWidth(bounds)-_rightRoom,0,_rightRoom,NSHeight(bounds)) xRadius:8 yRadius:8] fill];
    CGFloat mid=floor(NSHeight(bounds)/2);
    BOOL pair=_ribbonTranslation.length && NSHeight(bounds)>=28;
    [self drawRibbonLine:_ribbonText tag:_ribbonTag y:mid-(pair ? 0 : 7)];
    if (pair) [self drawRibbonLine:_ribbonTranslation tag:@"TR" y:mid-14];
}
- (void)drawRect:(NSRect)dirty {
    if (_ribbon) { [self drawRibbon]; return; }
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

// The open strip fits inside the menu bar. The camera gap contains no controls.
@interface DashboardButton : NSButton
@end
@implementation DashboardButton
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (void)drawRect:(NSRect)dirty {
    NSColor *ink=self.contentTintColor ?: NSColor.whiteColor;
    [[ink colorWithAlphaComponent:self.highlighted ? .32 : .14] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:7 yRadius:7] fill];
    NSImage *icon = [self.image imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPaletteColors:@[ink]]];
    CGFloat scale=14/MAX(1,MAX(icon.size.width,icon.size.height));
    CGFloat w=icon.size.width*scale,h=icon.size.height*scale;
    [icon drawInRect:NSMakeRect(NSMidX(self.bounds)-w/2,NSMidY(self.bounds)-h/2,w,h)];
}
@end

@implementation RestingNotch {
    NSArray<NSButton *> *_buttons;
    NSTextField *_labels[2], *_lines[2];
    NSString *_words[2];
    BOOL _mic[2];
    NSTimer *_expiry[2];
    BOOL _resizing;
    CGFloat _anchor;
    BOOL _hovering, _pinned;
    NSTimer *_dwell;
    NSPoint _entry;
    NSTrackingArea *_tracking;
    NSMutableArray *_recent;
    NSScrollView *_scroll;
    NSTextView *_history;
    DashboardButton *_more;
}
- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self=[super initWithFrame:frame])) return nil;
    _availableLeft=140;
    _widthLimit=[NSUserDefaults.standardUserDefaults doubleForKey:@"NotchWidthLimit"];
    self.rightRoom=68;
    self.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    self.wantsLayer = YES;
    NSMutableArray *items=NSMutableArray.array;
    NSArray *icons=@[@"rectangle.split.2x1",@"captions.bubble",@"play.fill",@"minus"];
    NSArray *titles=@[@"Settings and timeline",@"Show live captions",@"Start listening",@"Minimize strip"];
    for (NSInteger i=0;i<4;i++) {
        DashboardButton *b=DashboardButton.new;
        b.tag=i; b.target=self; b.action=@selector(choose:);
        b.image=[NSImage imageWithSystemSymbolName:icons[i] accessibilityDescription:nil];
        b.toolTip=titles[i]; [b setAccessibilityLabel:b.toolTip];
        b.bordered=NO; b.hidden=YES;
        b.contentTintColor=i==0 ? NSColor.systemMintColor : NSColor.whiteColor;
        [self addSubview:b]; [items addObject:b];
    }
    _buttons=items;
    _recent=NSMutableArray.array;
    _scroll=[NSTextView scrollableTextView];
    _scroll.drawsBackground=NO;
    _scroll.hasVerticalScroller=NO;
    _scroll.hidden=YES;
    _history=_scroll.documentView;
    _history.drawsBackground=NO;
    _history.editable=_history.selectable=NO;
    _history.textContainerInset=NSZeroSize;
    _history.textContainer.lineFragmentPadding=0;
    _history.textContainer.widthTracksTextView=YES;
    _history.autoresizingMask=NSViewWidthSizable;
    [self addSubview:_scroll];
    _more=DashboardButton.new;
    _more.bordered=NO;
    _more.target=self;
    _more.action=@selector(toggleHistory);
    _more.hidden=YES;
    [self addSubview:_more];
    for (int i=0;i<2;i++) {
        _labels[i]=[NSTextField labelWithString:@""];
        _labels[i].font=[NSFont monospacedSystemFontOfSize:9 weight:NSFontWeightBold];
        _lines[i]=[NSTextField labelWithString:@""];
        _lines[i].font=[NSFont systemFontOfSize:10 weight:NSFontWeightMedium];
        _lines[i].lineBreakMode=NSLineBreakByTruncatingHead;
        for (NSTextField *v in @[_labels[i],_lines[i]]) {
            v.hidden=YES; v.wantsLayer=YES; [self addSubview:v];
        }
    }
    return self;
}
- (void)renderLine:(int)i {
    if (!_expanded) return;
    BOOL mic = _dual ? i==1 : _mic[i];
    NSColor *tint=mic ? NSColor.systemMintColor : [NSColor colorWithSRGBRed:.76 green:.72 blue:1 alpha:1];
    _labels[i].textColor=tint;
    _labels[i].stringValue=_listening && (_dual || _words[i]) ? (mic ? @"MIC" : @"MAC") : @"";
    _lines[i].textColor=_words[i] || i==0 ? NSColor.whiteColor : NSColor.lightGrayColor;
    _lines[i].stringValue=_words[i] ?: (_listening ? (_dual ? @"···" : i==0 ? @"Listening…" : self.mode) :
        (i==0 ? (_busy ? @"One moment…" : @"Listening off") : self.mode));
    _lines[i].alphaValue=(!_dual && _words[0] && i==0 && _words[1]) ? .64 : 1;
    if (_listening && (_hovering || _pinned)) {
        _lines[i].stringValue=(_dual || i==0) ? (_words[i] ? @"Speaking" : @"Listening") : @"Recent speech";
        if (!_dual) _labels[i].stringValue=i==0 ? (_mic[1] ? @"MIC" : @"MAC") : @"";
        _lines[i].textColor=_words[i] ? tint : NSColor.secondaryLabelColor;
    }
    self.needsLayout=YES;
}
- (void)refresh {
    BOOL show=_listening && !_expanded && _hasCutout && !_showingRibbon && self.rightRoom>=24;
    if (show && !_handle.visible) [_handle orderFrontRegardless];
    if (!show && _handle.visible) [_handle orderOut:nil];
    self.needsDisplay=YES;
    if (!_expanded) return;
    _buttons[1].contentTintColor=_captions ? NSColor.systemMintColor : NSColor.whiteColor;
    _buttons[1].toolTip=_captions ? @"Hide live captions" : @"Show live captions";
    _buttons[2].enabled=!_busy;
    _buttons[2].contentTintColor=_busy ? NSColor.grayColor : _listening ? NSColor.systemRedColor : NSColor.systemMintColor;
    _buttons[2].image=[NSImage imageWithSystemSymbolName:_listening ? @"stop.fill" : @"play.fill" accessibilityDescription:nil];
    _buttons[2].toolTip=_busy ? @"Changing listening state" : _listening ? @"Stop listening" : @"Start listening";
    for (NSButton *b in _buttons) { [b setAccessibilityLabel:b.toolTip]; b.needsDisplay=YES; }
    for (int i=0;i<2;i++) [self renderLine:i];
}
- (void)commitText:(NSString *)words microphone:(BOOL)mic {
    if (!words.length) return;
    if (_recent.count>=40) [_recent removeObjectAtIndex:0];
    [_recent addObject:@{@"mic":@(mic),@"text":words}];
}
- (void)renderHistory:(BOOL)reset {
    if (_scroll.hidden) return;
    CGFloat y=NSMinY(_scroll.contentView.bounds);
    BOOL bottom=reset || NSMaxY(_scroll.contentView.bounds)+3>=NSHeight(_history.frame);
    NSMutableParagraphStyle *style=NSMutableParagraphStyle.new;
    style.minimumLineHeight=style.maximumLineHeight=15;
    style.headIndent=26;
    NSMutableAttributedString *text=NSMutableAttributedString.new;
    NSMutableArray *items=_recent.mutableCopy;
    for (int i=_dual ? 0 : 1;i<2;i++) {
        if (!_words[i].length) continue;
        NSDictionary *last=nil;
        for (NSDictionary *row in _recent.reverseObjectEnumerator) {
            if ([row[@"mic"] boolValue]==_mic[i]) { last=row; break; }
        }
        if (![last[@"text"] isEqual:_words[i]])
            [items addObject:@{@"mic":@(_mic[i]),@"text":_words[i]}];
    }
    for (NSDictionary *row in items) {
        BOOL mic=[row[@"mic"] boolValue];
        NSString *tag=mic ? @"MIC  " : @"MAC  ";
        if (text.length) tag=[@"\n" stringByAppendingString:tag];
        [text appendAttributedString:[[NSAttributedString alloc] initWithString:tag attributes:@{
            NSParagraphStyleAttributeName:style, NSFontAttributeName:[NSFont monospacedSystemFontOfSize:9 weight:NSFontWeightBold],
            NSForegroundColorAttributeName:mic ? NSColor.systemMintColor : [NSColor colorWithSRGBRed:.76 green:.72 blue:1 alpha:1]}]];
        [text appendAttributedString:[[NSAttributedString alloc] initWithString:row[@"text"] attributes:@{
            NSParagraphStyleAttributeName:style, NSFontAttributeName:[NSFont systemFontOfSize:11 weight:NSFontWeightMedium],
            NSForegroundColorAttributeName:NSColor.whiteColor}]];
    }
    if (![_history.textStorage isEqualToAttributedString:text])
        [_history.textStorage setAttributedString:text];
    [_history.layoutManager ensureLayoutForTextContainer:_history.textContainer];
    CGFloat limit=MAX(0,NSHeight(_history.frame)-NSHeight(_scroll.contentView.bounds));
    [_scroll.contentView scrollToPoint:NSMakePoint(0,bottom ? limit : MIN(limit,y))];
    [_scroll reflectScrolledClipView:_scroll.contentView];
}
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_tracking && !_expanded) { [self removeTrackingArea:_tracking]; _tracking=nil; }
    if (!_tracking && _expanded) {
        _tracking=[[NSTrackingArea alloc] initWithRect:NSZeroRect options:NSTrackingMouseEnteredAndExited|
            NSTrackingActiveAlways|NSTrackingInVisibleRect owner:self userInfo:nil];
        [self addTrackingArea:_tracking];
    }
}
- (NSView *)hitTest:(NSPoint)point {
    NSView *hit=[super hitTest:point];
    if (hit && (_expanded && point.x<=12)) return self;
    for (int i=0;i<2;i++) if (hit==_lines[i] || hit==_labels[i]) return self;
    return hit;
}
- (BOOL)mouseDownCanMoveWindow { return NO; }
- (NSPoint)pointerLocation {
#ifdef GLANCE_TEST
    return testNotchPointer;
#else
    return NSEvent.mouseLocation;
#endif
}
- (void)mouseEntered:(NSEvent *)event {
    if (!_expanded || !_listening || _hovering || _resizing) return;
    if (_pinned) { _hovering=YES; return; }
    [_dwell invalidate];
    _entry=[self pointerLocation];
    __weak RestingNotch *weak=self;
    _dwell=[NSTimer scheduledTimerWithTimeInterval:.085 repeats:NO block:^(NSTimer *timer){
        RestingNotch *view=weak;
        if (!view || timer!=view->_dwell) return;
        view->_dwell=nil;
        if (!view.expanded || !view.listening || view->_resizing || view->_pinned) return;
        NSPoint p=[view pointerLocation];
        if (!NSPointInRect(p,view.window.frame)) return;
        if (hypot(p.x-view->_entry.x,p.y-view->_entry.y)>9) { [view mouseEntered:event]; return; }
        view->_hovering=YES;
        [view expand:YES animated:NO];
    }];
}
- (void)mouseExited:(NSEvent *)event {
    [_dwell invalidate]; _dwell=nil;
    if (!_hovering) return;
    _hovering=NO;
    if (!_pinned && _expanded) [self expand:YES animated:NO];
}
- (void)toggleHistory {
    if (!_expanded || !_listening) return;
    [_dwell invalidate]; _dwell=nil;
    _pinned=!_pinned;
    [self expand:YES animated:YES];
}
- (void)scrollWheel:(NSEvent *)event {
    if (_scroll.hidden) [super scrollWheel:event];
    else [_scroll scrollWheel:event];
}
- (void)clearText {
    [_dwell invalidate]; _dwell=nil;
    [_recent removeAllObjects];
    _history.string=@"";
    _hovering=_pinned=NO;
    [self clearLines];
    if (_expanded) [self expand:YES animated:NO];
}
- (void)clearLines {
    for (int i=0;i<2;i++) {
        [_expiry[i] invalidate]; _expiry[i]=nil;
        _words[i]=nil; _lines[i].stringValue=@"";
    }
    [self refresh];
}
- (void)updateText:(NSString *)words microphone:(BOOL)mic {
    int i=_dual ? (int)mic : 1;
    if (!words.length || [_words[i] isEqual:words]) return;
    if (!_dual && _words[1] && ![words hasPrefix:_words[1]] && ![_words[1] hasPrefix:words] &&
            ![[words componentsSeparatedByString:@" "].firstObject isEqual:[_words[1] componentsSeparatedByString:@" "].firstObject]) {
        _words[0]=_words[1]; _mic[0]=_mic[1];
    }
    _words[i]=words; _mic[i]=mic;
    if (_expiry[i]) _expiry[i].fireDate=[NSDate dateWithTimeIntervalSinceNow:4];
    else {
        __weak RestingNotch *weak=self;
        _expiry[i]=[NSTimer scheduledTimerWithTimeInterval:4 repeats:NO block:^(NSTimer *timer) {
            RestingNotch *view=weak;
            if (!view) return;
            if (!view.dual) { [view clearLines]; [view renderHistory:NO]; return; }
            view->_words[i]=nil; view->_expiry[i]=nil;
            [view renderLine:i]; [view renderHistory:NO];
        }];
        _expiry[i].tolerance=.2;
    }
    if (!_expanded) return;
    if (!_dual) [self renderLine:0];
    [self renderLine:i];
    [self renderHistory:NO];

}
- (void)choose:(NSButton *)button {
    if (button.tag==3) [self expand:NO animated:NO];
    else if (_action) _action(button.tag);
}
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (CGFloat)stripWidth {
    return _widthLimit>0 ? MIN(MAX(_maximumLeft,_availableLeft),_widthLimit) : _availableLeft;
}
- (void)fitLeft:(CGFloat)space right:(CGFloat)right {
    _availableLeft=MAX(0,floor(space));
    self.rightRoom=MAX(0,MIN(68,floor(right)));
    if (_expanded) [self expand:YES animated:NO];
    else [self refresh];
}
- (void)resetCursorRects {
    [super resetCursorRects];
    if (_expanded && [self stripWidth]>70)
        [self addCursorRect:NSMakeRect(0,0,12,NSHeight(self.bounds)) cursor:NSCursor.resizeLeftRightCursor];
}
- (void)mouseDown:(NSEvent *)event {
    if (!_expanded) return;
    [_dwell invalidate]; _dwell=nil;
    if (event.locationInWindow.x>12) { [self toggleHistory]; return; }
    if (event.clickCount==2) {
        _widthLimit=0;
        [NSUserDefaults.standardUserDefaults removeObjectForKey:@"NotchWidthLimit"];
        [self expand:YES animated:NO];
        return;
    }
    _resizing=YES;
    _anchor=NSMinX(self.window.frame)+event.locationInWindow.x+[self stripWidth];
}
- (void)mouseDragged:(NSEvent *)event {
    if (!_resizing) return;
    CGFloat proposed=_anchor-[self.window convertPointToScreen:event.locationInWindow].x;
    _widthLimit=MIN(MAX(_maximumLeft,_availableLeft),MAX(96,round(proposed)));
    [self expand:YES animated:NO];
}
- (void)mouseUp:(NSEvent *)event {
    if (_resizing) [NSUserDefaults.standardUserDefaults setDouble:_widthLimit forKey:@"NotchWidthLimit"];
    _resizing=NO;
}
- (void)expand:(BOOL)open animated:(BOOL)animated {
    _expanded=open;
    if (!open) { [_dwell invalidate]; _dwell=nil; _hovering=_pinned=NO; _history.string=@""; }
    [self updateTrackingAreas];
    [self refresh];
    NSWindow *window=self.window;
    window.ignoresMouseEvents=!open;
    NSRect frame=_collapsed;
    if (open) {
        CGFloat h=MIN(self.menuHeight,38)+(_pinned ? 126 : _hovering ? 66 : 0);
        CGFloat left=[self stripWidth];
        frame=NSMakeRect(round(NSMidX(_collapsed)-self.cameraWidth/2-left),_topEdge-h,left+self.cameraWidth+self.rightRoom,h);
    } else {
        if (window.keyWindow || (!_listening && !_busy)) [window orderOut:nil];
        for (int i=0;i<2;i++) _lines[i].stringValue=@"";
    }
    [window setFrame:frame display:NO];
    self.needsLayout=self.needsDisplay=YES;
    [self layoutSubtreeIfNeeded];
    if (_scroll.hidden) _history.string=@"";
    else [self renderHistory:animated];
    if (open || _listening || _busy) [window orderFrontRegardless];
    if (animated && open && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        CABasicAnimation *fade=[CABasicAnimation animationWithKeyPath:@"opacity"];
        fade.fromValue=@.7; fade.toValue=@1; fade.duration=.12;
        [self.layer addAnimation:fade forKey:@"open"];
    }
}
- (void)layout {
    [super layout];
    CGFloat h=NSHeight(self.bounds), bar=MIN(self.menuHeight,38), size=MAX(1,MIN(23,bar-3));
    CGFloat extra=h-bar;
    _more.hidden=_scroll.hidden=!_expanded || extra<30;
    if (!_scroll.hidden) {
        _scroll.frame=NSMakeRect(13,4,MAX(10,NSWidth(self.bounds)-51),extra-6);
        _more.frame=NSMakeRect(NSWidth(self.bounds)-28,6,23,23);
        _more.toolTip=_pinned ? @"Unpin recent speech" : @"Pin eight lines of recent speech";
        [_more setAccessibilityLabel:_more.toolTip];
        _more.image=[NSImage imageWithSystemSymbolName:_pinned ? @"chevron.up" : @"chevron.down" accessibilityDescription:nil];
    }
    CGFloat left=[self stripWidth];
    BOOL room=self.rightRoom>=56;
    BOOL extras=left>=(room ? 222 : 270);
    CGFloat reserved=(room ? 0 : 51)+(extras ? 51 : 0);
    for (int i=0;i<2;i++) {
        BOOL label=_labels[i].stringValue.length>0;
        CGFloat y=extra+floor(bar/2)+(i ? -14 : 0);
        CGFloat x=label ? 39 : 14;
        _labels[i].frame=NSMakeRect(13,y+1,24,12);
        _lines[i].frame=NSMakeRect(x,y,MAX(0,left-x-reserved-6),14);
        _labels[i].hidden=_lines[i].hidden=!_expanded || left<reserved+58;
    }
    for (NSButton *b in _buttons) {
        BOOL primary=b.tag>=2;
        b.hidden=!_expanded || (primary ? (!room && left<54) : !extras);
        CGFloat origin=primary ? (room ? NSWidth(self.bounds)-53 : left-53) : left-reserved;
        b.frame=NSMakeRect(origin+25*(b.tag%2),extra+round((bar-size)/2),23,size);
        if (b.tag==3 && !_more.hidden && !b.hidden && room)
            _more.frame=NSMakeRect(NSMinX(b.frame),6,23,23);
    }
}
- (void)drawRect:(NSRect)dirty {
    if (_expanded) {
        [NSColor.blackColor setFill];
        [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(0,0,NSWidth(self.bounds),NSHeight(self.bounds)+10) xRadius:10 yRadius:10] fill];
        if ([self stripWidth]>70) {
            [[NSColor colorWithWhite:1 alpha:.34] setFill];
            [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(6,NSHeight(self.bounds)-MIN(self.menuHeight,38)/2-6,2,12) xRadius:1 yRadius:1] fill];
        }
    } else {
        [(_busy ? NSColor.systemOrangeColor : NSColor.systemMintColor) setFill];
        [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:1 yRadius:1] fill];
    }
}
@end
