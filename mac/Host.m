#import "Glance.h"
#import "Insertion.h"
#import "History.h"
#import "Languages.h"
#import "CaptionStream.h"
#import "CaptionFlow.h"
#import "PanelMotion.h"
#import "Surface.h"
#import "Phrases.h"
#import "Notch.h"
#import <Carbon/Carbon.h>
#import <ApplicationServices/ApplicationServices.h>
#import <QuartzCore/QuartzCore.h>

typedef struct { uint64_t kind, arg; } Event;
static NSStatusItem *item;
static CaptionPanel *panel, *compactPanel;
static RestingNotch *island;
static NSPanel *notchHandle;
static BOOL captions, micLine;
static uint64_t lastSpeech;
static uint64_t inputActivity[2];
static uint64_t displayedIndex;
static BOOL hasPhrase;

static PanelMotion *panelMotion;
static NSTextField *original, *translation;
static CaptionStream *speechStream, *translationStream;
static NSTimer *previewStep;
static CaptionFlow *sourceFlow, *targetFlow;
static CGFloat primaryHeight, secondaryHeight;
static NSUInteger reviewState;

static BOOL reading;
static NSTimeInterval pressed;
static NSView *body;
static CaptionSurface *surface;

static NSTimer *timeout;
static NSMutableArray<NSArray *> *events;
static NSData *payload;
static BOOL live, starting, finishing, bilingual, blockedShortcut;
static NSUInteger position, language, lineCount;
static NSScreen *screen;
static EventHotKeyRef hotKey, historyKey, recallKey;
static NSTimer *expiry;
static BOOL recallDown, toggleDown, quitting;
static NSProgress *pendingCleanup;
static NSUInteger insertGeneration;
static pid_t menuSourcePID, insertPID;
static BOOL popoverSourcePending, insertFromPopover;
static void cancelInsertion(void);

BOOL recallAvailable(void) { return recallKey != NULL; }
bool gc_dual_input(void) { return bothInputs(); }
bool gc_rolling(void) { return historyMode()!=0; }

#define BYTES(x) const uint8_t *x, size_t x##Len
static NSString *string(const uint8_t *b, size_t n) {
    return [[NSString alloc] initWithBytes:b length:n encoding:NSUTF8StringEncoding] ?: @"";
}

static BOOL recentInput(uint64_t signal, uint64_t now) {
    return signal && now >= signal && now-signal < 1800;
}

static void enqueue(Action action, uint64_t arg, NSString *text, uint64_t activity, uint64_t turn) {
    if (quitting) return;
    NSCAssert(NSThread.isMainThread, @"Main thread required");
    if (action == Partial && [events.lastObject[1] unsignedLongLongValue] == arg && [events.lastObject.firstObject unsignedLongLongValue] == Partial)
        [events removeLastObject];
    pid_t destination=0;
    if (action==Recall) {
        destination=NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier;
        if (popoverSourcePending) destination=menuSourcePID;
    }
    NSArray *event = @[@(action),@(arg),text ?: @"",@(activity),@(destination),@(turn),@(popoverSourcePending)];
    if (action == Toggle && (live || starting)) {
        if (finishing || [events.firstObject[0] integerValue] == Toggle) return;
        [events insertObject:event atIndex:0];
    } else [events addObject:event];
    if (events.count == 1)
        [NSApp postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint
            modifierFlags:0 timestamp:0 windowNumber:0 context:nil subtype:0 data1:0 data2:0] atStart:NO];
}

void post(Action action, uint64_t arg, NSString *text) {
    enqueue(action,arg,text,0,0);
}

void postRecognition(Action action, uint64_t channel, NSString *text, uint64_t activity) {
    postUtterance(action,channel,text,activity,0);
}
void postUtterance(Action action,uint64_t channel,NSString *text,uint64_t activity,uint64_t turn) {
    if (!activity || (!live && !starting)) return;
    enqueue(action,channel,text,activity,turn);
}

static NSTextField *label(CGFloat size, NSColor *color) {
    NSTextField *t = [NSTextField wrappingLabelWithString:@""];
    t.font = [NSFont systemFontOfSize:size weight:NSFontWeightMedium];
    t.textColor = color;
    t.alignment = NSTextAlignmentLeft;
    t.maximumNumberOfLines = 0;
    t.lineBreakMode = NSLineBreakByWordWrapping;
    t.cell.truncatesLastVisibleLine = YES;
    t.selectable = NO;
    return t;
}

static CGFloat sampleHeight(NSTextField *field, NSString *sample) {
    field.stringValue = sample;
    CGFloat height = ceil([field.cell cellSizeForBounds:NSMakeRect(0,0,400,100)].height);
    field.stringValue = @"";
    return height;
}

static NSView *viewport(NSTextField *field) {
    NSView *clip = NSView.new;
    clip.clipsToBounds = YES;
    [clip addSubview:field];
    return clip;
}

static NSPanel *tools;
static NSTimer *hover;
static NSString *rawLine, *rawTarget;
static BOOL lastDual;
static NSUInteger lastLayout;
static NSArray<NSButton *> *buttons;
static NSTextField *sizeValue;
static void render(NSString *, NSString *, BOOL, NSUInteger, BOOL);
static void hideCaptionWindow(void);

static void setType(NSInteger points) {
    [speechStream reset];
    [translationStream reset];
    original.font = [NSFont systemFontOfSize:points weight:NSFontWeightMedium];
    translation.font = [NSFont systemFontOfSize:MAX(12,points-1) weight:NSFontWeightMedium];
    primaryHeight = sampleHeight(original,@"A\nA");
    secondaryHeight = sampleHeight(translation,@"א\nא");
    sourceFlow = [[CaptionFlow alloc] initWithField:original];
    targetFlow = [[CaptionFlow alloc] initWithField:translation];
    sourceFlow.outlined = targetFlow.outlined = surface.tileAlpha<.5 && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceTransparency;
    sizeValue.stringValue = @(points).stringValue;
    buttons[0].enabled = points > 12;
    buttons[1].enabled = points < 24;
}

// A separate non-activating strip keeps pinned captions click-through.
// No event monitor or Accessibility permission is needed for hover.
@interface CaptionTools : NSView
@end
@implementation CaptionTools
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (void)choose:(NSButton *)button {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    switch (button.tag) {
        case 0: case 1: {
            NSInteger points = original.font.pointSize + (button.tag ? 1 : -1);
            setType(MAX(12,MIN(24,points)));
            [prefs setInteger:original.font.pointSize forKey:@"CaptionSize"];
            render(rawLine,rawTarget,NO,lastLayout,lastDual);
            break;
        }
        case 2:
            surface.tileAlpha = surface.tileAlpha > .8 ? .70 : surface.tileAlpha > .50 ? .40 : surface.tileAlpha > .1 ? 0 : .94;
            setCaptionOpacity(surface.tileAlpha);
            break;
        case 3: post(reading ? ReturnToLive : LookBack,0,nil); break;
        case 4:
            hideCaptionWindow();
            post(Toggle,0,nil);
            break;
        case 5:
            if (live && captions) toggleCaptions();
            else { hideCaptionWindow(); post(Hide,0,nil); }
            break;
    }
}
@end

static void applyBackground(double value) {
    surface.tileAlpha = MAX(0,MIN(1,value));
    BOOL clear = surface.tileAlpha < .5 && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceTransparency;
    panel.hasShadow = !clear && !surface.ribbon;
    NSShadow *shadow = nil;
    if (clear) {
        shadow = NSShadow.new;
        shadow.shadowColor = NSColor.blackColor;
        shadow.shadowBlurRadius = 3;
        shadow.shadowOffset = NSMakeSize(0,-1);
    }
    original.shadow = translation.shadow = shadow;
    surface.needsDisplay = YES;
    sourceFlow.outlined = targetFlow.outlined = clear;
    if (panel.visible && rawLine.length) render(rawLine,rawTarget,NO,lastLayout,lastDual);
}
static void prepareTools(void) {
    tools = [[NSPanel alloc] initWithContentRect:NSMakeRect(0,0,220,34)
        styleMask:NSWindowStyleMaskBorderless|NSWindowStyleMaskNonactivatingPanel
        backing:NSBackingStoreBuffered defer:NO];
    tools.level = panel.level+1;
    tools.collectionBehavior = panel.collectionBehavior;
    tools.backgroundColor = NSColor.clearColor;
    tools.animationBehavior = NSWindowAnimationBehaviorNone;
    tools.hidesOnDeactivate = tools.opaque = NO;
    CaptionTools *bar = [[CaptionTools alloc] initWithFrame:tools.contentView.bounds];
    tools.contentView = bar;
    bar.wantsLayer = YES;
    bar.layer.backgroundColor = [NSColor colorWithSRGBRed:.079 green:.079 blue:.106 alpha:.98].CGColor;
    bar.layer.borderColor = [NSColor colorWithWhite:1 alpha:.2].CGColor;
    bar.layer.borderWidth = .75;
    bar.layer.cornerRadius = 14;
    NSArray *icons = @[@"textformat.size.smaller",@"textformat.size.larger",@"circle.lefthalf.filled",
                       @"pause.fill",@"stop.fill",@"xmark"];
    NSArray *names = @[@"Smaller text",@"Larger text",@"Change background opacity",@"Pause captions",
                       @"Stop listening (⌥⌘G)",@"Close captions"];
    CGFloat left[] = {4,57,91,123,155,187};
    NSMutableArray *items = NSMutableArray.array;
    for (NSInteger i=0;i<6;i++) {
        NSImage *icon = [NSImage imageWithSystemSymbolName:icons[i] accessibilityDescription:names[i]];
        NSButton *b = [NSButton buttonWithImage:icon target:bar action:@selector(choose:)];
        b.bordered = NO;
        b.frame = NSMakeRect(left[i],2,29,30);
        b.contentTintColor = i==4 ? NSColor.systemRedColor : i==2 ? NSColor.systemMintColor : NSColor.whiteColor;
        b.tag = i;
        b.toolTip = names[i];
        [b setAccessibilityLabel:b.toolTip];
        [bar addSubview:b];
        [items addObject:b];
    }
    buttons = items;
    sizeValue = [NSTextField labelWithString:@""];
    sizeValue.frame = NSMakeRect(32,9,26,16);
    sizeValue.alignment = NSTextAlignmentCenter;
    sizeValue.font = [NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightMedium];
    sizeValue.textColor = [NSColor colorWithWhite:.86 alpha:1];
    [bar addSubview:sizeValue];
    NSInteger size = [NSUserDefaults.standardUserDefaults integerForKey:@"CaptionSize"];
    setType(size>=12 && size<=24 ? size : 15);
    applyBackground(captionOpacity());
}

double captionOpacity(void) {
    NSNumber *alpha = [NSUserDefaults.standardUserDefaults objectForKey:@"CaptionOpacity"];
    return alpha && alpha.doubleValue>=0 && alpha.doubleValue<=1 ? alpha.doubleValue : .94;
}
void setCaptionOpacity(double value) {
    applyBackground(value);
    [NSUserDefaults.standardUserDefaults setDouble:surface.tileAlpha forKey:@"CaptionOpacity"];
    syncCaptions();
}
static void updateHover(NSPoint mouse) {
    NSRect tile = panel.frame, area = panel.screen.visibleFrame;
    BOOL inside = NSPointInRect(mouse,tile) ||
        (tools.visible && NSPointInRect(mouse,NSInsetRect(tools.frame,-4,-6)));
    if (!inside) { if (tools.visible) [tools orderOut:nil]; return; }
    CGFloat y = NSMaxY(tile)+4;
    if (y+NSHeight(tools.frame)>NSMaxY(area)) y = NSMinY(tile)-4-NSHeight(tools.frame);
    NSPoint origin = NSMakePoint(NSMidX(tile)-NSWidth(tools.frame)/2,y);
    if (!NSEqualPoints(tools.frame.origin,origin)) [tools setFrameOrigin:origin];
    if (!tools.visible) [tools orderFrontRegardless];
}

static void watchCaption(void) {
    static BOOL lastReading;
    if (hover && buttons[3].enabled == (live && hasPhrase) && lastReading == reading &&
        buttons[4].enabled == (live && !finishing)) return;
    lastReading = reading;
    buttons[3].enabled = live && hasPhrase;
    buttons[4].enabled = live && !finishing;
    buttons[3].toolTip = reading ? @"Return to live" : @"Pause captions";
    [buttons[3] setAccessibilityLabel:buttons[3].toolTip];
    buttons[3].image = [NSImage imageWithSystemSymbolName:reading ? @"forward.end.fill" : @"pause.fill"
                                   accessibilityDescription:buttons[3].toolTip];
    buttons[2].enabled = !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceTransparency;
    if (hover) return;
    hover = [NSTimer timerWithTimeInterval:.1 repeats:YES block:^(NSTimer *timer) {
        updateHover(NSEvent.mouseLocation);
    }];
    hover.tolerance = .025;
    [NSRunLoop.mainRunLoop addTimer:hover forMode:NSRunLoopCommonModes];
}

static void preparePanel(void) {
    panelMotion = PanelMotion.new;
    panelMotion.pointerOnly = NO;
    panel = [[CaptionPanel alloc] initWithContentRect:NSZeroRect
        styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
        backing:NSBackingStoreBuffered defer:NO];
    panel.backgroundColor = NSColor.clearColor;
    panel.opaque = NO;
    panel.hasShadow = YES;
    panel.animationBehavior = NSWindowAnimationBehaviorNone;
    panel.hidesOnDeactivate = NO;
    panel.level = NSStatusWindowLevel + 1;
    panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces |
        NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorIgnoresCycle;
    panel.navigate = ^(NSInteger step) {
        if (step < 0 && (reviewState & CanRewind)) post(PreviousCaption,1,nil);
        if (step > 0 && reading) post(NextCaption,1,nil);
    };
    surface = CaptionSurface.new;
    surface.wantsLayer = YES;
    panel.contentView = surface;
    body = NSView.new;
    body.wantsLayer = YES;
    [surface addSubview:body];
    original = label(15,NSColor.whiteColor);
    translation = label(14,[NSColor colorWithSRGBRed:0.76 green:0.74 blue:1.0 alpha:1]);
    speechStream = [[CaptionStream alloc] initWithField:original translation:NO];
    translationStream = [[CaptionStream alloc] initWithField:translation translation:YES];
    [body addSubview:viewport(original)];
    [body addSubview:viewport(translation)];
    prepareTools();
}

static void resetStreams(void) {
    [previewStep invalidate];
    previewStep = nil;
    [speechStream reset];
    [translationStream reset];
}

// Only a deliberately opened dashboard may take keyboard focus. The indicator
// never receives clicks, scrolls or focus, even when recording starts.
@interface DashboardPanel : CaptionPanel
@end
@implementation DashboardPanel
- (BOOL)canBecomeKeyWindow { return island.expanded; }
- (void)cancelOperation:(id)sender { [island expand:NO animated:NO]; }
- (void)openNotch:(id)sender { toggleDashboard(); }
@end

static void measureMenu(void);
void showPreferencesPopover(void) { menuSourcePID=getpid(); showControls(item.button); }

void toggleDashboard(void) {
    if (island.menuHeight<28) { showWorkspace(); return; }
    [island expand:!island.expanded animated:YES];
    if (island.expanded) { [compactPanel makeKeyWindow]; measureMenu(); }
}

// Read only the frames of top-level menu headings. Never enumerate menu
// contents or take screenshots. Measure on activation, not on each word.
static NSUInteger measurement;
static CGFloat menuEnd(pid_t pid,CGFloat boundary) {
    if (pid<=0 || !AXIsProcessTrusted()) return 0;
    AXUIElementRef owner=AXUIElementCreateApplication(pid);
    AXUIElementSetMessagingTimeout(owner,.10);
    CFTypeRef bar=NULL,children=NULL;
    CGFloat end=0;
    if (!AXUIElementCopyAttributeValue(owner,kAXMenuBarAttribute,&bar) && bar &&
        !AXUIElementCopyAttributeValue((AXUIElementRef)bar,kAXChildrenAttribute,&children) && children) {
        for (id child in [(__bridge NSArray *)children reverseObjectEnumerator]) {
            AXUIElementRef entry=(__bridge AXUIElementRef)child;
            CFTypeRef pos=NULL,size=NULL;
            CGPoint point; CGSize extent;
            if (!AXUIElementCopyAttributeValue(entry,kAXPositionAttribute,&pos) && pos &&
                !AXUIElementCopyAttributeValue(entry,kAXSizeAttribute,&size) && size &&
                CFGetTypeID(pos)==AXValueGetTypeID() && CFGetTypeID(size)==AXValueGetTypeID() &&
                AXValueGetValue(pos,kAXValueCGPointType,&point) && AXValueGetValue(size,kAXValueCGSizeType,&extent) &&
                point.x>=0 && point.x<boundary && extent.width>0) end=point.x+extent.width;
            if (pos) CFRelease(pos);
            if (size) CFRelease(size);
            if (end) break;
        }
    }
    if (children) CFRelease(children);
    if (bar) CFRelease(bar);
    CFRelease(owner);
    return end;
}
static void reflowStrip(CGFloat room,CGFloat right) {
    [island fitLeft:room right:right];
    if (surface.ribbon && panel.visible && rawLine.length)
        render(rawLine,rawTarget,NO,lastLayout,lastDual);
}
static void measureMenu(void) {
    if (!island.hasCutout) return;
    NSUInteger token=++measurement;
    NSScreen *display=compactPanel.screen ?: NSScreen.mainScreen;
    for (NSScreen *d in NSScreen.screens) if (d.safeAreaInsets.top>=28) { display=d; break; }
    CGFloat edge=NSMaxX(display.auxiliaryTopLeftArea);
    CGFloat start=NSMinX(display.auxiliaryTopRightArea);
    CGFloat right=item.button.window.screen==display ? NSMinX(item.button.window.frame)-start-3 : 68;
    pid_t pid=NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier;
    if (island.expanded || island.showingRibbon || position==4) reflowStrip(135,right);
    else { island.rightRoom=MAX(0,MIN(68,right)); return; }
    if (!AXIsProcessTrusted() || display!=NSScreen.screens.firstObject) return;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        CGFloat end=menuEnd(pid,edge);
        dispatch_async(dispatch_get_main_queue(),^{
            if (quitting || token!=measurement || !end || NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier!=pid) return;
            reflowStrip(edge-end-7,right);
        });
    });
}
static void showIsland(void) {
    if (!compactPanel) {
        compactPanel = [[DashboardPanel alloc] initWithContentRect:NSZeroRect
            styleMask:NSWindowStyleMaskBorderless|NSWindowStyleMaskNonactivatingPanel
            backing:NSBackingStoreBuffered defer:NO];
        compactPanel.level = panel.level;
        compactPanel.collectionBehavior = panel.collectionBehavior;
        compactPanel.backgroundColor = NSColor.clearColor;
        compactPanel.opaque = NO;
        compactPanel.hasShadow = NO;
        compactPanel.ignoresMouseEvents = YES;
        compactPanel.hidesOnDeactivate = NO;
        compactPanel.animationBehavior = NSWindowAnimationBehaviorNone;
        island = [[RestingNotch alloc] initWithFrame:NSZeroRect];
        island.action = ^(NSInteger index) {
            if (index == 0) showWorkspace();
            if (index == 1) toggleCaptions();
            if (index == 2 && !finishing) post(Toggle,0,nil);
        };
        compactPanel.contentView = island;
        notchHandle = [[NSPanel alloc] initWithContentRect:NSMakeRect(0,0,23,20)
            styleMask:NSWindowStyleMaskBorderless|NSWindowStyleMaskNonactivatingPanel
            backing:NSBackingStoreBuffered defer:NO];
        notchHandle.level = compactPanel.level;
        notchHandle.collectionBehavior = compactPanel.collectionBehavior;
        notchHandle.backgroundColor = NSColor.clearColor;
        notchHandle.hidesOnDeactivate = notchHandle.hasShadow = notchHandle.opaque = NO;
        notchHandle.animationBehavior = NSWindowAnimationBehaviorNone;
        NSButton *button = [NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:@"chevron.down.circle.fill"
            accessibilityDescription:@"Open live transcript"] target:compactPanel action:@selector(openNotch:)];
        button.bordered = NO;
        button.contentTintColor = NSColor.systemMintColor;
        button.toolTip = @"Glance · Recent speech and controls";
        button.frame = notchHandle.contentView.bounds;
        [notchHandle.contentView addSubview:button];
        island.handle = notchHandle;
    }
    NSScreen *display = NSScreen.mainScreen;
    for (NSScreen *d in NSScreen.screens) if (d.safeAreaInsets.top>0) { display=d; break; }
    CGFloat top = display.safeAreaInsets.top;
    CGFloat camera = top ? NSWidth(display.frame)-NSWidth(display.auxiliaryTopLeftArea)-NSWidth(display.auxiliaryTopRightArea) : 0;
    island.hasCutout = top >= 28 && camera > 0;
    if (island.hasCutout) [notchHandle setFrameOrigin:NSMakePoint(NSMinX(display.auxiliaryTopRightArea)+1,
        round(NSMaxY(display.frame)-top/2-10))];
    island.maximumLeft = MAX(135,NSWidth(display.auxiliaryTopLeftArea)-96);
    island.cameraWidth = island.hasCutout ? camera : 166;
    island.menuHeight = top ?: MIN(29,NSMaxY(display.frame)-NSMaxY(display.visibleFrame));
    island.topEdge = NSMaxY(display.frame);
    // Keep the listening indicator inside the menu bar.
    island.collapsed = NSMakeRect(round(NSMidX(display.frame)-24),island.topEdge-MAX(top,2),48,2);
    [island expand:island.expanded animated:NO];
    measureMenu();
    refreshDashboard();
}
BOOL captionsEnabled(void) { return captions; }
void refreshDashboard(void) {
    island.listening = live && !finishing;
    island.busy = starting || finishing;
    island.captions = captions;
    island.mode = inputName();
    island.languages = starting ? @"STARTING" : finishing ? @"ENDING" : live ? @"● LIVE" : @"IDLE";
    island.dual = bothInputs();
    [island refresh];
    if (!island.expanded) {
        if (island.listening || island.busy) [compactPanel orderFrontRegardless];
        else [compactPanel orderOut:nil];
    }
}
static void hideCaptionWindow(void) {
    [timeout invalidate];
    timeout = nil;
    [hover invalidate];
    hover = nil;
    [tools orderOut:nil];
    [body.layer removeAnimationForKey:@"phrase"];
    resetStreams();
    panel.scrollEnabled = NO;
    [panel orderOut:nil];
    [panelMotion reset:surface];
    [sourceFlow reset];
    [targetFlow reset];
    rawLine = rawTarget = nil;
    surface.ribbonText=surface.ribbonTranslation=nil;
    if (island.showingRibbon) {
        island.showingRibbon=NO;
        if (!quitting) [island refresh];
    }
}
void enablePlacementCaptions(void) {
    captions=YES;
    if (island.expanded) [island expand:NO animated:NO];
    refreshDashboard();
    syncCaptions();
}
void toggleCaptions(void) {
    captions = !captions;
    if (!captions) {
        hideCaptionWindow();
        if (reading) post(ReturnToLive,0,nil);
    } else if (live) post(Position,position,nil);
    refreshDashboard();
    updateControls(live,starting,finishing,!blockedShortcut,historyKey!=NULL,position,language,bilingual,lineCount,reviewState);
}
void gc_hide(void) {
    reading = NO;
    lastSpeech = 0;
    hasPhrase = NO;
    [timeout invalidate];
    timeout = nil;
    hideCaptionWindow();
}

static BOOL rightToLeft(NSString *text) {
    NSCharacterSet *letters = NSCharacterSet.letterCharacterSet;
    for (NSUInteger i=0; i<text.length; i++) {
        unichar c = [text characterAtIndex:i];
        if ([letters characterIsMember:c])
            return (c >= 0x590 && c <= 0x8ff) || (c >= 0xfb1d && c <= 0xfdff) || (c >= 0xfe70 && c <= 0xfeff);
    }
    return NO;
}

static void render(NSString *text, NSString *translated, BOOL stream, NSUInteger layout, BOOL dual) {
    rawLine = text;
    rawTarget = translated;
    lastLayout = layout;
    lastDual = dual;
    if (!stream) resetStreams();
    if (!screen || ![NSScreen.screens containsObject:screen]) screen = NSScreen.mainScreen;
    NSScreen *notched=nil;
    if (layout==4) for (NSScreen *d in NSScreen.screens) if (d.safeAreaInsets.top>=28) { notched=d; break; }
    surface.ribbon=notched!=nil && island.stripWidth>=55;
    body.hidden=surface.ribbon;
    panel.hasShadow=!surface.ribbon && !sourceFlow.outlined;
    if (surface.ribbon) {
        [hover invalidate]; hover=nil; [tools orderOut:nil];
        panel.movableByWindowBackground=NO;
        panel.scrollEnabled=NO;
        NSRect left=notched.auxiliaryTopLeftArea, right=notched.auxiliaryTopRightArea;
        CGFloat h=MIN(notched.safeAreaInsets.top,38);
        surface.leftRoom=MIN(island.stripWidth,NSWidth(left));
        surface.rightRoom=island.rightRoom;
        NSRect frame=NSMakeRect(NSMaxX(left)-surface.leftRoom,NSMaxY(notched.frame)-h,
            surface.leftRoom+NSMinX(right)-NSMaxX(left)+surface.rightRoom,h);
        if (!NSEqualRects(panel.frame,frame)) [panel setFrame:frame display:NO];
        surface.ribbonText=text;
        surface.ribbonTranslation=dual ? translated : nil;
        surface.ribbonTag=!live ? @"TRY" : micLine ? @"MIC" : @"MAC";
        surface.needsDisplay=YES;
        if (!panel.visible || panelMotion.closing) [panelMotion reset:surface];
        panel.ignoresMouseEvents=YES;
        if (!panel.visible) [panel orderFrontRegardless];
        island.showingRibbon=YES;
        if (island.expanded) [compactPanel orderFrontRegardless];
        else if (notchHandle.visible) [notchHandle orderOut:nil];
        if (!live) {
            [timeout invalidate];
            timeout=[NSTimer scheduledTimerWithTimeInterval:4 repeats:NO block:^(NSTimer *t){ post(Hide,0,nil); }];
        }
        return;
    }
    if (island.showingRibbon) {
        island.showingRibbon=NO;
        [island refresh];
    }
    NSRect area = screen.visibleFrame;
    CGFloat width = MIN(NSWidth(area)-32,464);
    CGFloat inner = width-46;
    BOOL rtl = rightToLeft(text);
    CGFloat first = primaryHeight, second = dual ? secondaryHeight : 0;
    CGFloat insetY = layout==3 ? 9 : 5;
    CGFloat h = first + second + 2*insetY + (dual ? 3 : 0);
    CGFloat x = round(NSMidX(area) - width/2);
    CGFloat y = layout==2 ? NSMaxY(area)-h-100 : NSMinY(area)+48;
    if (layout == 3) {
        NSString *origin = [NSUserDefaults.standardUserDefaults stringForKey:@"FloatingOrigin"];
        NSPoint p = origin ? NSPointFromString(origin) : NSMakePoint(x, NSMinY(area)+118);
        x = MAX(NSMinX(area), MIN(p.x, NSMaxX(area)-width));
        y = MAX(NSMinY(area), MIN(p.y, NSMaxY(area)-h-100));
    }
    NSRect frame = NSMakeRect(x,y,width,h);
    if (!NSEqualRects(panel.frame,frame)) [panel setFrame:frame display:NO];
    surface.floating = layout == 3;
    surface.reviewing = reading;
    panel.movableByWindowBackground = layout == 3;
    panel.scrollEnabled = layout==3 && hasPhrase && live && reading;
    panel.ignoresMouseEvents = layout!=3;
    surface.mode = !live ? @"Preview" : micLine ? @"Mic" : @"Mac";
    LanguageChoice *choice = LanguageChoice.current;
    NSString *from = [choice.source isEqual:@"auto"] ? (rtl ? @"HE" : @"EN") : speechBase(choice.source).uppercaseString;
    NSString *to = [choice.target componentsSeparatedByString:@"-"].firstObject.uppercaseString;
    surface.languages = dual && ![from isEqual:to] ? [NSString stringWithFormat:@"%@  →  %@",from,to] : from;
    if (starting || [text hasPrefix:@"Listening to "]) surface.languages = @"";

    surface.needsDisplay = YES;
    body.frame = NSMakeRect(0,0,width,h);
    original.superview.frame = NSMakeRect(34,h-insetY-first,inner,first);
    translation.superview.frame = NSMakeRect(34,insetY,inner,second);
    original.frame = original.superview.bounds;
    translation.frame = translation.superview.bounds;
    BOOL changed = [sourceFlow show:text width:inner rtl:rtl];
    BOOL changedTarget = [targetFlow show:dual ? translated : @"" width:inner rtl:rightToLeft(translated)];
    // Center short lines in each lane and keep translated lines close together.
    CGFloat used = ceil([original.cell cellSizeForBounds:NSMakeRect(0,0,inner,CGFLOAT_MAX)].height);
    CGFloat shift = MAX(0,first-used);
    original.frame = NSMakeRect(0, -(floor(shift/2)),inner,first);
    // After a resume, prime the word clocks at full contrast. Otherwise
    // the next partial would animate all the existing words again.
    if (!stream || changed) [speechStream updateAnimated:stream];
    if (!stream || changedTarget) [translationStream updateAnimated:stream];
    if (!panel.visible || panelMotion.closing) {
        [panel orderFrontRegardless];
        [panelMotion reset:surface];
    }
    panel.ignoresMouseEvents = layout!=3;
    watchCaption();
    if (!live) {
        [timeout invalidate];
        timeout = [NSTimer scheduledTimerWithTimeInterval:4 repeats:NO block:^(NSTimer *t){ post(Hide,0,nil); }];
    }
}

// Only changed speech resets the silence clock. Translations, layout changes
// and repeated partials must not extend a paused video's captions.
static void scheduleSilence(uint64_t speech, BOOL paused) {
    if (!paused && timeout.valid && lastSpeech == speech) return;
    [timeout invalidate];
    timeout = nil;
    lastSpeech = speech;
    if (paused) return;
    timeout = [NSTimer scheduledTimerWithTimeInterval:2.4 repeats:NO block:^(NSTimer *t){
        if (timeout == t) post(Hide,speech,nil);
    }];
}

// A late punctuation pass can change "station" to "station." without
// changing the speech. A corrected word or number must invalidate the match.
static NSString *spokenKey(NSString *text) {
    static NSRegularExpression *marks;
    if (!marks) marks = [NSRegularExpression regularExpressionWithPattern:@"[.,!?…:;]+(?=\\s|$)" options:0 error:nil];
    return [marks stringByReplacingMatchesInString:text.lowercaseString options:0
        range:NSMakeRange(0,text.length) withTemplate:@""];
}

void gc_show(BYTES(text),BYTES(translated),uint64_t layout,bool dual,uint64_t index,uint64_t stamp,bool paused,uint64_t speech,bool microphone) {
    @autoreleasepool {
        if (!live || finishing || quitting) return;
        static NSString *shownTarget;
        if (![shownTarget isEqual:LanguageChoice.current.target]) {
            rawTarget = nil;
            shownTarget = LanguageChoice.current.target;
        }
        // Review is intentional. A translation, setting change or late final
        // must not re-open the overlay after this input has gone quiet.
        if (!paused && !recentInput(inputActivity[microphone],gc_now())) {
            if (reading) gc_hide();
            return;
        }
        scheduleSilence(speech,paused);
        BOOL transition = hasPhrase && index != displayedIndex && !reading && !paused && panel.visible;
        BOOL manual = paused || reading;
        BOOL append = !manual && !transition;
        if (!captions) {
            reading = paused;
            hasPhrase = YES;
            displayedIndex = index;
            return;
        }
        NSString *source = string(text,textLen), *target = string(translated,translatedLen);
        // Only carry ink within this exact phrase. Never take a translation
        // from a different page, even if the speaker repeats the same words.
        if (hasPhrase && index == displayedIndex && micLine == (microphone || (useMicrophone() && !bothInputs())) && dual && !target.length && rawTarget.length) {
            NSString *before = spokenKey(rawLine), *after = spokenKey(source);
            if ([after isEqual:before] || [after hasPrefix:[before stringByAppendingString:@" "]])
                target = rawTarget;
        }
        displayedIndex = index;
        micLine = microphone || (useMicrophone() && !bothInputs());
        hasPhrase = YES;
        reading = paused;
        if (manual) [body.layer removeAnimationForKey:@"phrase"];
        if (transition && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
            CATransition *swap = CATransition.animation;
            swap.type = kCATransitionFade;
            swap.timingFunction = [CAMediaTimingFunction functionWithControlPoints:.23 :1 :.32 :1];
            swap.duration = .085;
            [body.layer addAnimation:swap forKey:@"phrase"];
        }
        render(source,target,append,layout,dual);
    }
}

// Preview runs only on explicit request. Changing a setting shows the complete
// sample immediately, and starting a session cancels every remaining step.
void gc_preview(uint64_t layout,uint64_t lang,bool translate,bool play) {
    @autoreleasepool {
        if (live || starting || finishing || quitting) return;
        resetStreams();
        NSDictionary *samples = @{
            @"en": @[@"Could we move", @"the meeting", @"to Thursday?"],
            @"es": @[@"¿Podemos pasar", @"la reunión", @"al jueves?"],
            @"he": @[@"נוכל להעביר", @"את הפגישה", @"ליום חמישי?"],
            @"fr": @[@"On peut décaler", @"la réunion", @"à jeudi ?"],
            @"de": @[@"Können wir", @"das Treffen auf", @"Donnerstag verschieben?"],
            @"it": @[@"Possiamo spostare", @"la riunione", @"a giovedì?"],
            @"pt": @[@"Podemos passar", @"a reunião", @"para quinta-feira?"],
            @"ar": @[@"هل يمكننا", @"نقل الاجتماع", @"إلى يوم الخميس؟"]
        };
        NSString *target = LanguageChoice.current.target;
        NSString *source = lang == 2 ? ([target isEqual:@"en"] ? @"he" : @"en") : speechBase(speechCodes()[lang]);
        BOOL reserve = translate && ![source isEqual:target];
        NSArray *phrases = samples[source], *translated = samples[target];
        if (!phrases || (reserve && !translated)) {
            // A consistent localized date is also available before a pack downloads.
            NSDateFormatter *formatter = NSDateFormatter.new;
            formatter.dateStyle = NSDateFormatterFullStyle;
            NSDate *day = NSDate.date;
            formatter.locale = [NSLocale localeWithLocaleIdentifier:source];
            phrases = @[[formatter stringFromDate:day]];
            formatter.locale = [NSLocale localeWithLocaleIdentifier:target];
            translated = @[[formatter stringFromDate:day]];
        }
        NSUInteger count = phrases.count + (reserve ? 1 : 0);
        BOOL animate = play && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
        void (^show)(NSUInteger) = ^(NSUInteger step) {
            NSArray *prefix = [phrases subarrayWithRange:NSMakeRange(0, MIN(step,phrases.count))];
            NSString *second = reserve && step == count ? [translated componentsJoinedByString:@" "] : @"";
            NSString *sample = [prefix componentsJoinedByString:@" "];
            render([sample stringByAppendingString:@"  ·  Preview"],second,animate,layout,reserve);
        };
        show(animate ? 1 : count);
        if (!animate) return;
        __block NSUInteger step = 1;
        previewStep = [NSTimer scheduledTimerWithTimeInterval:.48 repeats:YES block:^(NSTimer *timer) {
            step = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion ? count : step + 1;
            show(step);
            if (step == count) {
                [timer invalidate];
                previewStep = nil;
            }
        }];
    }
}

static NSDictionary *recallBinding(void) {
    return [NSUserDefaults.standardUserDefaults dictionaryForKey:@"InsertShortcut"] ?:
        @{@"code":@(kVK_ANSI_V),@"flags":@(optionKey|shiftKey),@"label":@"⌥⇧V"};
}
NSString *recallShortcut(void) { return recallBinding()[@"label"]; }
static BOOL registerRecall(NSDictionary *binding,EventHotKeyRef *ref) {
    return RegisterEventHotKey([binding[@"code"] unsignedIntValue],[binding[@"flags"] unsignedIntValue],
        (EventHotKeyID){'Glnc',3},GetApplicationEventTarget(),0,ref)==noErr;
}
BOOL changeShortcut(NSEvent *event) {
    NSUInteger mods=event.modifierFlags;
    UInt32 flags=0;
    NSMutableString *label=NSMutableString.string;
    if (mods & NSEventModifierFlagControl) { flags|=controlKey; [label appendString:@"⌃"]; }
    if (mods & NSEventModifierFlagOption) { flags|=optionKey; [label appendString:@"⌥"]; }
    if (mods & NSEventModifierFlagShift) { flags|=shiftKey; [label appendString:@"⇧"]; }
    if (mods & NSEventModifierFlagCommand) { flags|=cmdKey; [label appendString:@"⌘"]; }
    NSString *key=event.charactersIgnoringModifiers.uppercaseString;
    if (!key.length) return NO;
    unichar c=[key characterAtIndex:0];
    if (c>=NSF1FunctionKey && c<=NSF20FunctionKey) key=[NSString stringWithFormat:@"F%d",c-NSF1FunctionKey+1];
    else {
        if (!(flags & (cmdKey|optionKey|controlKey))) return NO;
        key=@{@32:@"Space",@13:@"↩",@9:@"Tab",@127:@"⌫",@(NSLeftArrowFunctionKey):@"←",@(NSRightArrowFunctionKey):@"→",
            @(NSUpArrowFunctionKey):@"↑",@(NSDownArrowFunctionKey):@"↓"}[@(c)] ?: key;
    }
    [label appendString:key];
    NSDictionary *candidate=@{@"code":@(event.keyCode),@"flags":@(flags),@"label":label};
    if (recallKey && [candidate isEqual:recallBinding()]) return YES;
    EventHotKeyRef next=NULL;
    if (!registerRecall(candidate,&next)) return NO;
    if (recallKey) UnregisterEventHotKey(recallKey);
    recallKey=NULL; recallDown=NO;
    if (live && !finishing) recallKey=next;
    else UnregisterEventHotKey(next);
    [NSUserDefaults.standardUserDefaults setObject:candidate forKey:@"InsertShortcut"];
    return YES;
}
static OSStatus keyHandler(EventHandlerCallRef next, EventRef event, void *user) {
    EventHotKeyID key;
    if (GetEventParameter(event,kEventParamDirectObject,typeEventHotKeyID,NULL,sizeof(key),NULL,&key)
        || key.signature != 'Glnc') return eventNotHandledErr;
    BOOL down = GetEventKind(event) == kEventHotKeyPressed;
    if (key.id == 3) {
        if (down && !recallDown) {
            noteActivity(@"Insert shortcut received");
            if (controlsVisible()) recallFromMenu();
            else post(Recall,recallSeconds()*1000,selectedModel());
        }
        recallDown = down;
    } else if (key.id == 2) {
        // Tap to latch a pause. A long press is a temporary peek.
        if (down && pressed == 0) {
            if (!captions) return noErr;
            pressed = reading ? -1 : NSProcessInfo.processInfo.systemUptime;
            post(reading ? ReturnToLive : LookBack,0,nil);
        } else if (!down) {
            if (pressed > 0 && NSProcessInfo.processInfo.systemUptime - pressed >= .35)
                post(ReturnToLive,0,nil);
            pressed = 0;
        }
    }
    else {
        if (down && !toggleDown) post(Toggle,0,nil);
        toggleDown = down;
    }
    return noErr;
}

@interface GlanceDelegate : NSObject <NSApplicationDelegate, NSWindowDelegate>
@end
static GlanceDelegate *host;

@implementation GlanceDelegate
- (BOOL)applicationShouldHandleReopen:(NSApplication *)sender hasVisibleWindows:(BOOL)flag {
    showWorkspace();
    return NO;
}
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender {
    // AppKit can enter a nested run loop during termination. Never wait for
    // a Stopped event in the outer Blood loop in order to leave that loop.
    quitting = YES;
    disconnectForQuit();
    configureWhisper(NO,NO,0);
    cancelInsertion();
    [expiry invalidate];
    gc_hide();
    [compactPanel orderOut:nil];
    [notchHandle orderOut:nil];
    [events removeAllObjects];
    payload = nil;
    flushHistory();
    return NSTerminateNow;
}
- (void)stopFromMenu:(id)sender {
    if ((live || starting) && !finishing) post(Toggle,0,nil);
}
- (void)copyRecent:(id)sender { post(CopyRecent,recallSeconds()*1000,nil); }
- (void)openWorkspace:(id)sender { showWorkspace(); }
- (void)openDashboard:(id)sender { toggleDashboard(); }
- (void)toggleEcho:(id)sender {
    [NSUserDefaults.standardUserDefaults setBool:reducePlaybackEcho() forKey:@"UnprocessedBoth"];
    noteActivity(reducePlaybackEcho() ? @"Echo cancellation enabled for next session" : @"Raw microphone for next session");
}
- (NSMenu *)quickMenu {
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"Glance"];
    BOOL capturing = (live || starting) && !finishing;
    NSString *status = !capturing ? @"Listening off" : starting ? @"Starting…" :
        [@"Listening · " stringByAppendingString:inputName()];
    [menu addItemWithTitle:status action:nil keyEquivalent:@""];
    if (capturing) {
        NSMenuItem *stop = [menu addItemWithTitle:starting ? @"Cancel Start" : @"Stop Listening"
                                           action:@selector(stopFromMenu:) keyEquivalent:@""];
        stop.target = self;
        if (live) {
            NSString *title=[NSString stringWithFormat:@"Copy last %lu seconds%@",(unsigned long)recallSeconds(),bothInputs() ? @" · Mic" : @""];
            [menu addItemWithTitle:title action:@selector(copyRecent:) keyEquivalent:@""].target=self;
        }
    }
    if (bothInputs()) {
        NSMenuItem *echo=[menu addItemWithTitle:capturing ? @"Reduce speaker echo · Next session" : @"Reduce speaker echo"
                                         action:@selector(toggleEcho:) keyEquivalent:@""];
        echo.target=self;
        echo.state=reducePlaybackEcho() ? NSControlStateValueOn : NSControlStateValueOff;
        echo.toolTip=@"Use the system track to reduce speaker bleed without routing playback. Turn off for raw sound with headphones.";
    }
    [menu addItemWithTitle:@"Transcript library…" action:@selector(openWorkspace:) keyEquivalent:@""].target = self;
    [menu addItemWithTitle:@"Notch controls" action:@selector(openDashboard:) keyEquivalent:@""].target = self;
    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *quit = [menu addItemWithTitle:capturing ? @"Stop & Quit Glance" : @"Quit Glance"
                                      action:@selector(terminate:) keyEquivalent:@"q"];
    quit.target = NSApp;
    return menu;
}
- (void)applicationDidChangeScreenParameters:(NSNotification *)note { if (panel) showIsland(); }
- (void)openControls:(NSButton *)sender {
    screen = item.button.window.screen ?: NSScreen.mainScreen;
    NSEvent *event = NSApp.currentEvent;
    if (event.type == NSEventTypeRightMouseUp || (event.modifierFlags & NSEventModifierFlagControl)) {
        NSMenu *menu = [self quickMenu];
        [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0,NSMinY(sender.bounds)) inView:sender];
        return;
    }
    menuSourcePID=NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier;
    updateControls(live,starting,finishing,!blockedShortcut,historyKey!=NULL,position,language,bilingual,lineCount,reviewState);
    showControls(sender);
}
- (void)windowDidMove:(NSNotification *)notification {
    if (position == 3 && panel.visible && NSEvent.pressedMouseButtons)
        [NSUserDefaults.standardUserDefaults setObject:NSStringFromPoint(NSMakePoint(NSMinX(panel.frame),NSMinY(panel.frame))) forKey:@"FloatingOrigin"];
}

@end

// Launch Services can run builds from different folders at once. Keep the
// earlier session, including its in-memory transcript and global shortcuts.
static BOOL otherCopyRunning(NSRunningApplication *current) {
    if (!current.bundleIdentifier.length) return NO;
    for (NSRunningApplication *app in [NSRunningApplication runningApplicationsWithBundleIdentifier:current.bundleIdentifier]) {
        if (app.terminated || app.processIdentifier == current.processIdentifier) continue;
        NSComparisonResult order = app.launchDate && current.launchDate ?
            [app.launchDate compare:current.launchDate] : NSOrderedSame;
        if (order == NSOrderedAscending ||
            (order == NSOrderedSame && app.processIdentifier < current.processIdentifier)) return YES;
    }
    return NO;
}

uint64_t gc_target(void) {
    // Only Auto can emit the same language as its target. The two legacy
    // IDs correspond to its English and Hebrew recognizers.
    return [speechCodes() indexOfObject:LanguageChoice.current.target];
}
bool gc_translating(void) { return LanguageChoice.current.enabled; }

uint64_t gc_open(void) {
    @autoreleasepool {
        NSArray *args = NSProcessInfo.processInfo.arguments;
        if (args.count >= 3 && ([args[1] isEqual:@"--smoke"] || [args[1] isEqual:@"--download"])) {
            BOOL fetch = [args[1] isEqual:@"--download"];
            NSUInteger index = fetch ? 2 : 3;
            NSString *code = args.count > index ? args[index] : @"en";
            if ([@[@"0",@"1",@"2"] containsObject:code]) code = speechCodes()[code.integerValue];
            if (![speechCodes() containsObject:code]) exit(2);
            LanguageChoice *choice = LanguageChoice.current;
            [choice chooseSource:code];
            choice.enabled = args.count > index + 1;
            if (choice.enabled) {
                choice.target = args[index+1];
                if (![choice.targets containsObject:choice.target]) exit(2);
            }
            if (!fetch && NSProcessInfo.processInfo.environment[@"GLANCE_TEST_THREADS"])
                [NSUserDefaults.standardUserDefaults setVolatileDomain:@{@"DecoderMode":
                    [NSProcessInfo.processInfo.environment[@"GLANCE_TEST_THREADS"] isEqual:@"1"] ? @2 : @1}
                    forName:NSArgumentDomain];
            if (!fetch) exit(smokeTest(args[2],[speechCodes() indexOfObject:code]));
            [LanguageDownload.new start:choice.packs completion:^(NSString *error) {
                if (error) fprintf(stderr,"%s\n",error.UTF8String);
                exit(error ? 1 : 0);
            }];
            [NSRunLoop.mainRunLoop run];
            exit(1);
        }
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        if (otherCopyRunning(NSRunningApplication.currentApplication)) {
            NSAlert *alert = NSAlert.new;
            alert.messageText = @"Glance is already running";
            alert.informativeText = @"Use the waveform icon in the menu bar. To switch versions, save any transcript you need and quit the running copy first.";
            [NSApp activate];
            [alert runModal];
            exit(0);
        }
        events = NSMutableArray.array;
        for (NSString *name in @[NSWorkspaceWillSleepNotification, NSWorkspaceSessionDidResignActiveNotification])
            [NSWorkspace.sharedWorkspace.notificationCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue
                usingBlock:^(NSNotification *note) { if ((live || starting) && !finishing) gc_stop(); }];
        host = GlanceDelegate.new;
        NSApp.delegate = host;
        [NSApp finishLaunching];
        item = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
        quietKeychain();
        loadDictionary();
        prepareControls();
        NSLog(@"Insert at cursor · Accessibility %@",AXIsProcessTrusted() ? @"available" : @"permission required");
        item.button.target = host;
        item.button.action = @selector(openControls:);
        [item.button sendActionOn:NSEventMaskLeftMouseUp|NSEventMaskRightMouseUp];
        item.button.toolTip = @"Glance · Listening off · Right-click to quit";
        item.button.image = [NSImage imageWithSystemSymbolName:@"waveform" accessibilityDescription:@"Glance"];
        EventTypeSpec keys[] = {{kEventClassKeyboard,kEventHotKeyPressed},{kEventClassKeyboard,kEventHotKeyReleased}};
        InstallApplicationEventHandler(keyHandler,2,keys,NULL,NULL);
        blockedShortcut = RegisterEventHotKey(kVK_ANSI_G,optionKey|cmdKey,(EventHotKeyID){'Glnc',1},
                                             GetApplicationEventTarget(),0,&hotKey) != noErr;
        preparePanel();
        panel.delegate = host;
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        NSUInteger saved = [defaults integerForKey:@"Options"] % 10 + 10 * [speechCodes() indexOfObject:LanguageChoice.current.source];
        if (saved%10==0) saved++;
        showIsland();
        [NSWorkspace.sharedWorkspace.notificationCenter addObserverForName:NSWorkspaceDidActivateApplicationNotification
            object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                if (!quitting && (island.expanded || island.showingRibbon || position==4)) measureMenu();
            }];
        if (item.button.window) [NSNotificationCenter.defaultCenter addObserverForName:NSWindowDidMoveNotification object:item.button.window
            queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note){ if (!quitting) measureMenu(); }];
        if ([NSBundle.mainBundle.bundlePath.pathExtension isEqual:@"app"] && ![args containsObject:@"--background"])
            dispatch_async(dispatch_get_main_queue(),^{ if (!quitting) showWorkspace(); });
        return saved;
    }
}

uint64_t gc_now(void) { return NSProcessInfo.processInfo.systemUptime*1000; }

void refreshWhisper(void) {
    BOOL enabled=live && !finishing && [LanguageChoice.current.source isEqual:@"en"] &&
        [NSUserDefaults.standardUserDefaults boolForKey:@"UseWhisper"] && whisperInstalled();
    configureWhisper(enabled,bothInputs(),recallSeconds());
}
void gc_status(bool recording, bool preparing, bool stopping, uint64_t layout, uint64_t lang, bool showTranslation, uint64_t count, uint64_t review) {
    @autoreleasepool {
        BOOL changed = starting != preparing || live != recording;
        static BOOL initialized;
        if (initialized && !changed && finishing == stopping && position == layout &&
            language == lang && bilingual == showTranslation && lineCount == count && reviewState == review) return;
        initialized = YES;
        reviewState = review;
        starting = preparing;
        if ((live && !recording) || (bilingual && !showTranslation)) releaseTranslations();
        live = recording;
        if (changed) {
            refreshWhisper();
            item.button.image = [NSImage imageWithSystemSymbolName:recording ? @"waveform.circle.fill" : @"waveform" accessibilityDescription:@"Glance"];
            item.button.contentTintColor = recording ? NSColor.systemIndigoColor : nil;
            item.button.toolTip = preparing ? @"Glance · Starting…" : recording ? ([@"Glance · " stringByAppendingString:inputName()]) : @"Glance · Listening off · Right-click to quit";
            if (preparing) {
                inputActivity[0] = inputActivity[1] = 0;
                gc_hide();
            }
            if (recording) {
                [island clearText]; resetDrafts();
                resetSuggestions();
                beginHistory();
                if (!registerRecall(recallBinding(),&recallKey)) recallKey=NULL;
                if (gc_rolling()) {
                    expiry = [NSTimer scheduledTimerWithTimeInterval:historyMode()==2 ? 15 : 1 repeats:YES block:^(NSTimer *timer) {
                        post(ExpireHistory,historyMode()==2 ? 120000 : recallSeconds()*1000,nil);
                    }];
                    expiry.tolerance=historyMode()==2 ? 2 : .2;
                }
                if (RegisterEventHotKey(kVK_ANSI_B,optionKey|cmdKey,(EventHotKeyID){'Glnc',2},
                                        GetApplicationEventTarget(),0,&historyKey) != noErr) historyKey = NULL;
            } else {
                [expiry invalidate];
                expiry = nil;
                if (recallKey) UnregisterEventHotKey(recallKey);
                recallKey = NULL;
                recallDown = NO;
                pressed = 0;
                if (historyKey) UnregisterEventHotKey(historyKey);
                historyKey = NULL;
            }
        }
        if (stopping || !recording) {
            cancelInsertion();
        }

        if (finishing != stopping && stopping) {
            finishing = YES;
            configureWhisper(NO,NO,0);
            item.button.toolTip = @"Glance · Listening off · Finishing text";
            item.button.contentTintColor = nil;
            gc_hide();
        }
        if (position != layout || language != lang || bilingual != showTranslation) {
            LanguageChoice.current.enabled = showTranslation;
            [LanguageChoice.current save];
            [NSUserDefaults.standardUserDefaults setInteger:layout forKey:@"Options"];
        }
        finishing = stopping;
        bilingual = showTranslation;
        BOOL entering=layout==4 && position!=layout;
        position = layout;
        if (entering) measureMenu();
        language = lang;
        lineCount = count;
        if (changed || stopping) refreshDashboard();
        if (changed || stopping || !live || controlsVisible())
            updateControls(live, starting, finishing, !blockedShortcut, historyKey != NULL, position, language, bilingual, lineCount, reviewState);
    }
}

Event gc_next(void) {
    for (;;) {
        @autoreleasepool {
            // Keep click and keyboard cancellation responsive during bursts of
            // asynchronous recognition and translation results.
            if (events.count > 1 && [events.firstObject[0] integerValue] != Toggle) {
                NSEvent *pending = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:NSDate.distantPast
                                                          inMode:NSDefaultRunLoopMode dequeue:YES];
                if (pending) [NSApp sendEvent:pending];
            }
            if (events.count) {
                NSArray *event = events.firstObject;
                [events removeObjectAtIndex:0];
                Action action = [event[0] unsignedLongLongValue];
                if (action == Toggle && !live && !starting && !languagesReady()) {
                    downloadLanguages(item.button);
                    continue;
                }
                if (action == Hide && [event[1] unsignedLongLongValue] &&
                    [event[1] unsignedLongLongValue] != lastSpeech) continue;
                if (action == Toggle && (live || starting)) gc_hide();
                if (action == Partial || action == Final) {
                    if (!live) continue;
                    uint64_t signal = [event[3] unsignedLongLongValue];
                    if (!signal || (action == Partial && (finishing || !recentInput(signal,gc_now())))) continue;
                    inputActivity[[event[1] unsignedIntegerValue]>=1000] = signal;
                }
                NSString *value = event[2];
                if (action == Final || action == Partial) value = applyTerms(value);
                if (action == Final && !finishing) observeTerms(value);
                if ((action==Partial || action==Final) && live) {
                    BOOL mic=useMicrophone() && (!bothInputs() || [event[1] unsignedIntegerValue]>=1000);
                    if (action==Partial) displayDraft(value,mic);
                    if (action==Final) {
                        recordWords(value,mic,[event[5] unsignedLongLongValue]);
                        if (!finishing && historyMode()!=1) [island commitText:[captionPhrases(value) stringByReplacingOccurrencesOfString:@"\n" withString:@" "] microphone:mic];
                    }
                }
                if (action == Recall) { insertPID=[event[4] intValue]; insertFromPopover=[event[6] boolValue]; }
                if (action == Clear) { cancelInsertion(); refreshWhisper(); forgetSession(); resetSuggestions(); [island clearText]; resetDrafts(); }
                if (action == Stopped || action == Failed) {
                    finishHistory();
                    noteActivity(action == Stopped ? @"Capture stopped" : @"Capture failed");
                    resetSuggestions();
                    captions = NO;
                    inputActivity[0] = inputActivity[1] = 0;
                    [island clearText]; resetDrafts();

                    gc_hide();
                    historyChanged();
                }
                if (action == Partial || action == Final) {
                    value = captionPhrases(value);
                    // Feed the dashboard at recognition time even during caption review.
                    if (live && !finishing && recentInput([event[3] unsignedLongLongValue],gc_now())) {
                        BOOL mic = useMicrophone() && (!bothInputs() || [event[1] unsignedIntegerValue]>=1000);
                        [island updateText:[value stringByReplacingOccurrencesOfString:@"\n" withString:@" "] microphone:mic];
                    }
                }
                if (action == Final && [event[1] isEqual:events.firstObject[1]] && [events.firstObject.firstObject unsignedLongLongValue] == Partial)
                    action = FinalWithTail;
                payload = [value dataUsingEncoding:NSUTF8StringEncoding];
                return (Event){action,[event[1] unsignedLongLongValue]};
            }
            NSEvent *event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:NSDate.distantFuture
                                                  inMode:NSDefaultRunLoopMode dequeue:YES];
            if (event) [NSApp sendEvent:event];
            [NSApp updateWindows];
        }
    }
}

uint64_t gc_payload_size(void) { return payload.length; }

uint64_t gc_read(uint8_t *bytes, size_t capacity) {
    size_t n = MIN(payload.length,capacity);
    if (n) memcpy(bytes,payload.bytes,n);
    payload = nil;
    return n;
}

static void alert(NSString *text) {
    NSAlert *a = NSAlert.new;
    a.messageText = @"Glance";
    a.informativeText = text;
    [NSApp activate];
    [a runModal];
}

void gc_alert(BYTES(text)) { @autoreleasepool { alert(string(text,textLen)); } }

void gc_export(BYTES(bytes),bool save) {
    @autoreleasepool {
        NSString *text = string(bytes,bytesLen);
        if (!save) {
            [NSPasteboard.generalPasteboard prepareForNewContentsWithOptions:NSPasteboardContentsCurrentHostOnly];
            if ([NSPasteboard.generalPasteboard setString:text forType:NSPasteboardTypeString]) {
                noteActivity(@"Speech copied to clipboard");
                confirmCopy();
            }
            else alert(@"Couldn’t copy the transcript. Try Save instead.");
            return;
        }
        NSSavePanel *dialog = NSSavePanel.savePanel;
        dialog.nameFieldStringValue = @"Glance.txt";
        [NSApp activate];
        if ([dialog runModal] == NSModalResponseOK) {
            NSError *error = nil;
            if (![text writeToURL:dialog.URL atomically:YES encoding:NSUTF8StringEncoding error:&error])
                alert(error.localizedDescription);
            else noteActivity(@"Transcript saved to chosen file");
        }
    }
}

void openInsertSettings(void) {
    if (!AXIsProcessTrusted()) {
        NSAlert *a=NSAlert.new;
        a.messageText=@"Authorize this copy of Glance";
        a.informativeText=[NSString stringWithFormat:@"If Glance is already on, the entry may belong to an older build. Remove Glance with −, then use + to add this copy and reopen it.\n\n%@\n\nUntil then, %@ copies recent speech for ⌘V.",NSBundle.mainBundle.bundlePath,recallShortcut()];
        [a addButtonWithTitle:@"Open Settings"]; [a addButtonWithTitle:@"Cancel"];
        if ([a runModal]!=NSAlertFirstButtonReturn) return;
    }
    [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"]];
}
void recallFromMenu(void) {
    dismissControls();
    noteActivity(@"Insert requested");
    popoverSourcePending=YES;
    post(Recall,recallSeconds()*1000,selectedModel());
    popoverSourcePending=NO;
}

// Fallback stays local, takes no focus and never blocks Stop or Quit.
@interface InsertNotice : NSObject
@property NSPanel *panel;
@property NSTimer *timer;
@property(copy) NSString *words;
@end
@implementation InsertNotice
- (void)close:(id)sender {
    [_timer invalidate]; _timer=nil;
    [_panel orderOut:nil]; _panel=nil; _words=nil;
}
- (void)copyText:(id)sender {
    if (!_words.length) return;
    [NSPasteboard.generalPasteboard prepareForNewContentsWithOptions:NSPasteboardContentsCurrentHostOnly];
    if ([NSPasteboard.generalPasteboard setString:_words forType:NSPasteboardTypeString]) {
        noteActivity(@"Recent text copied"); [self close:nil];
    }
}
- (void)access:(id)sender {
    openInsertSettings();
}
- (void)show:(NSString *)text reason:(NSString *)reason {
    [self close:nil]; _words=text;
    NSRect area=NSScreen.mainScreen.visibleFrame;
    BOOL settings=text.length && !AXIsProcessTrusted();
    CGFloat width=settings ? 475 : 404;
    NSRect frame=NSMakeRect(round(NSMidX(area)-width/2),NSMaxY(area)-110,width,46);
    _panel=[[NSPanel alloc] initWithContentRect:frame styleMask:NSWindowStyleMaskBorderless|NSWindowStyleMaskNonactivatingPanel backing:NSBackingStoreBuffered defer:NO];
    _panel.hidesOnDeactivate=NO;
    _panel.level=NSStatusWindowLevel;
    _panel.collectionBehavior=NSWindowCollectionBehaviorCanJoinAllSpaces|NSWindowCollectionBehaviorFullScreenAuxiliary|NSWindowCollectionBehaviorTransient;
    _panel.backgroundColor=NSColor.clearColor;
    NSView *v=_panel.contentView;
    v.wantsLayer=YES; v.layer.cornerRadius=13;
    v.layer.backgroundColor=[NSColor colorWithWhite:.08 alpha:.98].CGColor;
    v.appearance=[NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    NSTextField *label=[NSTextField labelWithString:reason];
    label.frame=NSMakeRect(14,14,294,18); label.font=[NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
    label.textColor=NSColor.whiteColor; [v addSubview:label];
    if (settings) {
        NSButton *b=[NSButton buttonWithTitle:@"Settings" target:self action:@selector(access:)];
        b.frame=NSMakeRect(295,8,80,29); [v addSubview:b];
    }
    if (text.length) {
        NSButton *copy=[NSButton buttonWithTitle:@"Copy" target:self action:@selector(copyText:)];
        copy.frame=NSMakeRect(width-98,8,66,29); [v addSubview:copy];
    }
    NSButton *close=[NSButton buttonWithTitle:@"×" target:self action:@selector(close:)];
    close.bordered=NO; close.frame=NSMakeRect(width-31,9,24,28);
    [close setAccessibilityLabel:@"Dismiss"]; [v addSubview:close];
    [_panel orderFrontRegardless];
    _timer=[NSTimer scheduledTimerWithTimeInterval:text.length ? 12 : 3 repeats:NO block:^(NSTimer *t){ [self close:nil]; }];
}
@end
static InsertNotice *notice;
static void cancelInsertion(void) {
    insertGeneration++;
    [pendingCleanup cancel]; pendingCleanup=nil;
    [notice close:nil];
}
static void offerCopy(NSString *text,NSString *why) {
    if (!notice) notice=InsertNotice.new;
    noteActivity(why);
    [notice show:text reason:why];
}
static void deliver(Insertion *target,NSString *text) {
    if ([target write:text]) offerCopy(nil,@"Sent to the focused editor.");
    else offerCopy(text,@"Field changed or unavailable. Copy instead.");
}
static void copyForPaste(NSPasteboard *pb, NSInteger before, NSString *words) {
    if (pb.changeCount!=before) { offerCopy(words,@"Clipboard changed. Copy recent text?"); return; }
    [pb prepareForNewContentsWithOptions:NSPasteboardContentsCurrentHostOnly];
    if ([pb setString:words forType:NSPasteboardTypeString]) offerCopy(nil,@"Copied. Press ⌘V to paste. Auto-insert is off.");
    else offerCopy(words,@"Couldn’t copy recent speech.");
}
void gc_insert(BYTES(bytes),BYTES(request)) {
    @autoreleasepool {
        if (!live || finishing || quitting) return;
        cancelInsertion();
        if (!bytesLen) {
            offerCopy(nil,bothInputs() ? @"No recent microphone speech." : @"No recent speech.");
            return;
        }
        NSString *text=string(bytes,bytesLen);
        NSData *body=requestLen ? [NSData dataWithBytes:request length:requestLen] : nil;
        NSUInteger generation=insertGeneration;
        NSData *wav=snapshotWhisper();
        pid_t pid=insertPID;
        BOOL (^valid)(void)=^BOOL{ return live && !finishing && !quitting && generation==insertGeneration; };
        void (^resolve)(void)=^{
            [Insertion resolve:pid valid:valid done:^(Insertion *target) {
                if (!valid()) return;
                BOOL copyOnly=!target && !AXIsProcessTrusted();
                if (!copyOnly && !target) {
                    offerCopy(text,@"No editable cursor found. Copy recent text.");
                    return;
                }
                NSInteger before=copyOnly ? NSPasteboard.generalPasteboard.changeCount : 0;
                void (^finish)(NSString *)=^(NSString *words) {
                    if (!valid()) return;
                    pendingCleanup=nil;
                    if (!copyOnly) { deliver(target,words); return; }
                    copyForPaste(NSPasteboard.generalPasteboard,before,words);
                };
                if (wav) {
                    offerCopy(nil,@"Rechecking English on this Mac…");
                    pendingCleanup=transcribeEnglish(wav,^(NSString *result) {
                        if (!valid()) return;
                        if (!result.length) noteActivity(@"Whisper unavailable. Used live transcript");
                        finish(result.length ? applyTerms(result) : text);
                    });
                } else if (body) {
                    offerCopy(nil,@"Formatting inserted text on this Mac…");
                    pendingCleanup=cleanSpeech(body,^(NSString *result) {
                        if (!valid()) return;
                        NSString *safe=checkedCleanup(text,result);
                        if (safe==text) noteActivity(@"Used original speech to preserve the words");
                        finish(safe);
                    });
                } else finish(text);
            }];
        };
        if (insertFromPopover && pid>0 && pid!=getpid()) {
            // Closing a transient popover can briefly leave the original
            // app frontmost with no key window. Let AppKit restore focus
            // before resolving AX, and never switch away from a third app.
            NSRunningApplication *owner=[NSRunningApplication runningApplicationWithProcessIdentifier:pid];
            if (owner && NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier==getpid()) {
                [NSApp yieldActivationToApplication:owner];
                [owner activateWithOptions:0];
            }
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,160*NSEC_PER_MSEC),dispatch_get_main_queue(),resolve);
        } else resolve();
    }
}
