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
    if (!line.length) return;
    NSColor *accent=[tag isEqual:@"MIC"] ? NSColor.systemMintColor : [NSColor colorWithSRGBRed:.77 green:.74 blue:1 alpha:1];
    NSNumber *outline=_tileAlpha<.5 ? @(-3) : @0;
    NSDictionary *label=@{NSFontAttributeName:[NSFont monospacedSystemFontOfSize:9 weight:NSFontWeightBold],
        NSForegroundColorAttributeName:accent, NSStrokeWidthAttributeName:outline,NSStrokeColorAttributeName:NSColor.blackColor};
    [tag drawAtPoint:NSMakePoint(9,y+1) withAttributes:label];
    NSDictionary *attrs=@{NSFontAttributeName:[NSFont systemFontOfSize:11 weight:NSFontWeightBold],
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
    [icon drawInRect:NSMakeRect(round(NSMidX(self.bounds)-7),round(NSMidY(self.bounds)-7),14,14)];
}
@end

@implementation RestingNotch {
    NSArray<NSButton *> *_buttons;
    NSTextField *_labels[2], *_lines[2];
    NSString *_words[2];
    BOOL _mic[2];
    NSTimer *_expiry[2];
}
- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self=[super initWithFrame:frame])) return nil;
    self.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    self.wantsLayer = YES;
    NSMutableArray *items=NSMutableArray.array;
    NSArray *icons=@[@"rectangle.split.2x1",@"captions.bubble",@"play.fill",@"chevron.up"];
    NSArray *titles=@[@"Open workspace · Topics and transcript",@"Show live captions",@"Start listening",@"Collapse strip"];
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
    for (int i=0;i<2;i++) {
        _labels[i]=[NSTextField labelWithString:@""];
        _labels[i].font=[NSFont monospacedSystemFontOfSize:9 weight:NSFontWeightBold];
        _lines[i]=[NSTextField labelWithString:@""];
        _lines[i].font=[NSFont systemFontOfSize:11 weight:NSFontWeightMedium];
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
    self.needsLayout=YES;
}
- (void)refresh {
    BOOL show=_listening && !_expanded && _hasCutout && !_showingRibbon;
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
- (void)clearText {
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
            if (!view.dual) { [view clearText]; return; }
            view->_words[i]=nil; view->_expiry[i]=nil;
            [view renderLine:i];
        }];
        _expiry[i].tolerance=.2;
    }
    if (!_expanded) return;
    if (!_dual) [self renderLine:0];
    [self renderLine:i];
    if (!NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        CABasicAnimation *fade=[CABasicAnimation animationWithKeyPath:@"opacity"];
        fade.fromValue=@.78; fade.toValue=@1; fade.duration=.09;
        [_lines[i].layer addAnimation:fade forKey:@"update"];
    }
}
- (void)choose:(NSButton *)button {
    if (button.tag==3) [self expand:NO animated:NO];
    else if (_action) _action(button.tag);
}
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (void)mouseDown:(NSEvent *)event {}
- (void)expand:(BOOL)open animated:(BOOL)animated {
    _expanded=open;
    [self refresh];
    NSWindow *window=self.window;
    window.ignoresMouseEvents=!open;
    NSRect frame=_collapsed;
    if (open) {
        CGFloat h=MIN(self.menuHeight,38);
        frame=NSMakeRect(round(NSMidX(_collapsed)-self.cameraWidth/2-198),_topEdge-h,self.cameraWidth+266,h);
    } else {
        if (window.keyWindow || (!_listening && !_busy)) [window orderOut:nil];
        for (int i=0;i<2;i++) _lines[i].stringValue=@"";
    }
    [window setFrame:frame display:NO];
    self.needsLayout=self.needsDisplay=YES;
    [self layoutSubtreeIfNeeded];
    if (open || _listening || _busy) [window orderFrontRegardless];
    if (animated && open && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        CABasicAnimation *fade=[CABasicAnimation animationWithKeyPath:@"opacity"];
        fade.fromValue=@.7; fade.toValue=@1; fade.duration=.12;
        [self.layer addAnimation:fade forKey:@"open"];
    }
}
- (void)layout {
    [super layout];
    CGFloat h=NSHeight(self.bounds), size=MAX(1,MIN(26,h-4));
    for (int i=0;i<2;i++) {
        BOOL label=_labels[i].stringValue.length>0;
        CGFloat y=floor(h/2)+(i ? -14 : 0);
        _labels[i].frame=NSMakeRect(10,y+1,24,12);
        _lines[i].frame=NSMakeRect(label ? 36 : 11,y,label ? 92 : 117,14);
        _labels[i].hidden=_lines[i].hidden=!_expanded;
    }
    for (NSButton *b in _buttons) {
        b.hidden=!_expanded;
        b.frame=NSMakeRect((b.tag<2 ? 134 : NSWidth(self.bounds)-60)+30*(b.tag%2),round((h-size)/2),26,size);
    }
}
- (void)drawRect:(NSRect)dirty {
    if (_expanded) {
        [NSColor.blackColor setFill];
        [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(0,0,NSWidth(self.bounds),NSHeight(self.bounds)+10) xRadius:10 yRadius:10] fill];
    } else {
        [(_busy ? NSColor.systemOrangeColor : NSColor.systemMintColor) setFill];
        [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:1 yRadius:1] fill];
    }
}
@end
