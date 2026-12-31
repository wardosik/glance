#import "Glance.h"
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
static LiveButton *liveButton, *copyButton;
static NSTimer *advance;
static uint64_t displayedIndex, seenAt;
static BOOL hasPhrase;
static CGFloat cameraInset;
static PanelMotion *panelMotion;
static NSTextField *original, *translation;
static CaptionStream *speechStream, *translationStream;
static NSTimer *previewStep;
static CaptionFlow *sourceFlow, *targetFlow;
static CGFloat primaryHeight, secondaryHeight;
static NSUInteger reviewState;
static uint64_t leftNotchAt;
static BOOL reading;
static NSTimeInterval pressed;
static NSView *body;
static CaptionSurface *surface;
static NSTimer *menuWatch;
static NSTimer *timeout;
static NSMutableArray<NSArray *> *events;
static NSData *payload;
static BOOL live, starting, finishing, bilingual, blockedShortcut;
static NSUInteger position, language, lineCount;
static NSScreen *screen;
static EventHotKeyRef hotKey, historyKey, recallKey;
static NSTimer *expiry, *copyFeedback;
static BOOL recallDown, quitAfterFlush;
static NSURLSessionDataTask *pendingCleanup;
BOOL recallAvailable(void) { return recallKey != NULL; }
bool gc_dual_input(void) { return bothInputs(); }
bool gc_rolling(void) { return historyMode()!=0; }

#define BYTES(x) const uint8_t *x, size_t x##Len
static NSString *string(const uint8_t *b, size_t n) {
    return [[NSString alloc] initWithBytes:b length:n encoding:NSUTF8StringEncoding] ?: @"";
}

void post(Action action, uint64_t arg, NSString *text) {
    NSCAssert(NSThread.isMainThread, @"Main thread required");
    if (action == Partial && [events.lastObject[1] unsignedLongLongValue] == arg && [events.lastObject.firstObject unsignedLongLongValue] == Partial)
        [events removeLastObject];
    [events addObject:@[@(action),@(arg),text ?: @""]];
    if (events.count == 1)
        [NSApp postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint
            modifierFlags:0 timestamp:0 windowNumber:0 context:nil subtype:0 data1:0 data2:0] atStart:NO];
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

@interface LiveAction : NSObject
@end
@implementation LiveAction
+ (void)copyRecent:(id)sender { post(CopyRecent,recallSeconds()*1000,nil); }
+ (void)jump:(id)sender { post(ReturnToLive,0,nil); }
@end

static void preparePanel(void) {
    panelMotion = PanelMotion.new;
    panelMotion.pointerOnly = YES;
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
    liveButton = [LiveButton buttonWithTitle:@"Live" target:LiveAction.class action:@selector(jump:)];
    liveButton.bordered = NO;
    liveButton.hidden = YES;
    liveButton.toolTip = @"Return to live captions";
    [liveButton setAccessibilityLabel:liveButton.toolTip];
    [surface addSubview:liveButton];
    copyButton = [LiveButton buttonWithTitle:@"" target:LiveAction.class action:@selector(copyRecent:)];
    copyButton.bordered = NO;
    copyButton.hidden = YES;
    copyButton.toolTip = @"Copy recent speech without AI cleanup";
    [copyButton setAccessibilityLabel:copyButton.toolTip];
    [surface addSubview:copyButton];
    original = label(19,NSColor.whiteColor);
    translation = label(17,[NSColor colorWithSRGBRed:0.76 green:0.74 blue:1.0 alpha:1]);
    primaryHeight = sampleHeight(original,@"A\nA");
    secondaryHeight = sampleHeight(translation,@"א\nא");
    speechStream = [[CaptionStream alloc] initWithField:original translation:NO];
    translationStream = [[CaptionStream alloc] initWithField:translation translation:YES];
    [body addSubview:viewport(original)];
    [body addSubview:viewport(translation)];
    sourceFlow = [[CaptionFlow alloc] initWithField:original];
    targetFlow = [[CaptionFlow alloc] initWithField:translation];
}

// Reuse the notch hover check. Redrawing the held translation must not
// restart the grace period. Pass the departure time on the recognition clock.
static void checkReviewExit(BOOL inside, uint64_t now) {
    if (inside || !reading || !(reviewState & ScrollReview)) {
        leftNotchAt = 0;
    } else if (!leftNotchAt) {
        leftNotchAt = now;
    } else if (now - leftNotchAt >= 2000) {
        post(ReviewExpired,leftNotchAt,nil);
        leftNotchAt = 0;
    }
}

// The notch handles the scroll locally. Option bypasses it so the underlying
// menu bar and the app below remain reachable without a global event monitor.
static void revealMenuAt(NSPoint cursor, NSEventModifierFlags flags) {
    BOOL inside = NSPointInRect(cursor,panel.frame);
    BOOL bypass = inside && (flags & NSEventModifierFlagOption) && !(flags & NSEventModifierFlagCommand);
    BOOL reveal = bypass && cameraInset > 0 && cursor.y >= NSMaxY(panel.frame)-cameraInset;
    if (surface.docked) panel.ignoresMouseEvents = !panel.scrollEnabled || bypass;
    liveButton.hidden = !surface.docked || !reading || reveal;
    BOOL hover = inside && !bypass && panel.scrollEnabled && !reading && surface.docked &&
        (NSWidth(surface.bounds)-surface.cameraWidth)/2 > shoulder + 128;
    copyButton.hidden = !hover;
    if (surface.actionsVisible != hover) {
        surface.actionsVisible = hover;
        surface.needsDisplay = YES;
    }
    BOOL hint = inside && !bypass && panel.scrollEnabled && !reading && (reviewState & CanRewind);
    if (surface.showHint != hint || surface.revealMenu != reveal) {
        if (surface.revealMenu != reveal) [panel invalidateShadow];
        surface.revealMenu = reveal;
        surface.showHint = hint;
        surface.needsDisplay = YES;
    }
    if (surface.docked && (reading || leftNotchAt)) {
        uint64_t now = NSProcessInfo.processInfo.systemUptime*1000;
        checkReviewExit(inside,now);
        if (!reading) return;
        uint64_t seconds = now > seenAt ? (now - seenAt)/1000 : 0;
        if (surface.secondsBehind != seconds) {
            surface.secondsBehind = seconds;
            surface.needsDisplay = YES;
        }
    }
}

static void watchMenu(BOOL enabled) {
    if (!enabled) {
        leftNotchAt = 0;
        [menuWatch invalidate];
        menuWatch = nil;
        surface.revealMenu = surface.showHint = NO;
        liveButton.hidden = copyButton.hidden = YES;
        surface.actionsVisible = NO;
    } else {
        revealMenuAt(NSEvent.mouseLocation,NSEvent.modifierFlags);
        if (!menuWatch) {
            menuWatch = [NSTimer scheduledTimerWithTimeInterval:0.1 repeats:YES
                block:^(NSTimer *timer) { revealMenuAt(NSEvent.mouseLocation,NSEvent.modifierFlags); }];
            menuWatch.tolerance = .015;
        }
    }
}

static void resetStreams(void) {
    [previewStep invalidate];
    previewStep = nil;
    [speechStream reset];
    [translationStream reset];
}

static void showIsland(void) {
    if (!compactPanel) {
        compactPanel = [[CaptionPanel alloc] initWithContentRect:NSZeroRect
            styleMask:NSWindowStyleMaskBorderless|NSWindowStyleMaskNonactivatingPanel
            backing:NSBackingStoreBuffered defer:NO];
        compactPanel.level = panel.level;
        compactPanel.collectionBehavior = panel.collectionBehavior;
        compactPanel.backgroundColor = NSColor.clearColor;
        compactPanel.opaque = NO;
        compactPanel.hidesOnDeactivate = NO;
        compactPanel.animationBehavior = NSWindowAnimationBehaviorNone;
        island = [[RestingNotch alloc] initWithFrame:NSZeroRect];
        island.action = ^(NSInteger index) {
            if (!index) showWorkspace();
            else if (index == 1) markChapter();
            else post(Toggle,0,nil);
            [island expand:NO animated:YES];
        };
        compactPanel.contentView = island;
    }
    CGFloat width = MAX(surface.cameraWidth,166)+2*shoulder+84;
    island.collapsed = NSMakeRect(round(NSMidX(panel.frame)-width/2), NSMaxY(panel.frame)-surface.menuHeight,
                                  width,surface.menuHeight);
    island.cameraWidth = MAX(surface.cameraWidth,166);
    island.menuHeight = surface.menuHeight;
    island.mode = inputName();
    island.languages = @"● LIVE";
    island.privacy = historyNotice();
    [island expand:NO animated:NO];
    [compactPanel orderFrontRegardless];
}

void gc_hide(void) {
    if (live && !finishing && !starting && surface.docked && position==0) showIsland();
    else [compactPanel orderOut:nil];
    reading = NO;
    [advance invalidate];
    advance = nil;
    hasPhrase = NO;
    panel.scrollEnabled = NO;
    [body.layer removeAnimationForKey:@"phrase"];
    resetStreams();
    watchMenu(NO);
    [timeout invalidate];
    timeout = nil;
    [panelMotion dismiss:surface completion:^{
        [panel orderOut:nil];
        [sourceFlow reset];
        [targetFlow reset];
        [panelMotion reset:surface];
    }];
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
    BOOL opening = compactPanel.visible;
    [compactPanel orderOut:nil];
    if (!stream) resetStreams();
    if (!screen || ![NSScreen.screens containsObject:screen]) screen = NSScreen.mainScreen;
    NSScreen *target = screen;
    if (layout == 0) {
        for (NSScreen *s in NSScreen.screens) if (s.safeAreaInsets.top > 0) { target = s; break; }
    }
    NSRect area = target.visibleFrame;
    BOOL dock = layout == 0;
    cameraInset = dock ? target.safeAreaInsets.top : 0;
    // External displays still get the same fixed controls, below the menu bar.
    CGFloat inset = dock ? MAX(cameraInset,30) : 0;
    CGFloat width = MIN(NSWidth(area)-32,dock ? 618 : 706);
    CGFloat pad = dock ? shoulder : 0;
    CGFloat inner = width - 48;
    BOOL rtl = rightToLeft(text);

    // Reserve independent, top-aligned line boxes for the entire speech turn.
    // The panel never measures its size from a draft, translation or history.
    CGFloat first = primaryHeight, second = dual ? secondaryHeight : 0;
    CGFloat insetY = 10;
    CGFloat h = first + second + 2*insetY + (dual ? 4 : 0);
    CGFloat center = cameraInset ? NSMidX(target.frame) : NSMidX(area);
    CGFloat x = round(center - width/2);
    CGFloat y = dock ? (cameraInset ? NSMaxY(target.frame) : NSMaxY(area)) - h - inset :
                layout == 1 ? NSMinY(area)+60 : NSMaxY(area)-h-26;
    if (layout == 3) {
        NSString *origin = [NSUserDefaults.standardUserDefaults stringForKey:@"FloatingOrigin"];
        NSPoint p = origin ? NSPointFromString(origin) : NSMakePoint(x, NSMinY(area)+118);
        x = MAX(NSMinX(area), MIN(p.x, NSMaxX(area)-width));
        y = MAX(NSMinY(area), MIN(p.y, NSMaxY(area)-h));
    }
    NSRect frame = NSMakeRect(x-pad,y,width+2*pad,h+inset);
    if (!NSEqualRects(panel.frame,frame)) [panel setFrame:frame display:NO];
    surface.docked = dock;
    surface.floating = layout == 3;
    surface.menuHeight = inset;
    surface.cameraWidth = cameraInset ? NSWidth(target.frame)-NSWidth(target.auxiliaryTopLeftArea)-NSWidth(target.auxiliaryTopRightArea) : 0;
    surface.reviewing = reading;
    panel.movableByWindowBackground = layout == 3;
    panel.scrollEnabled = dock && hasPhrase && live;
    panel.ignoresMouseEvents = layout != 3 && !panel.scrollEnabled;
    liveButton.frame = NSMakeRect(NSWidth(frame)-shoulder-24-64,h+floor((inset-30)/2),66,30);
    copyButton.frame = NSMakeRect(NSMaxX(liveButton.frame)-94,NSMinY(liveButton.frame),94,30);
    if (!copyFeedback) copyButton.title = [NSString stringWithFormat:@"Copy %lus",(unsigned long)recallSeconds()];
    surface.mode = reading ? @"Paused" : starting ? @"Glance" : !live ? @"Preview" : inputName();
    LanguageChoice *choice = LanguageChoice.current;
    NSString *from = [choice.source isEqual:@"auto"] ? (rtl ? @"HE" : @"EN") : speechBase(choice.source).uppercaseString;
    NSString *to = [choice.target componentsSeparatedByString:@"-"].firstObject.uppercaseString;
    surface.languages = dual && ![from isEqual:to] ? [NSString stringWithFormat:@"%@  →  %@",from,to] : from;
    if (starting || [text hasPrefix:@"Listening to "]) surface.languages = @"";
    watchMenu(inset > 0);
    surface.needsDisplay = YES;
    body.frame = NSMakeRect(pad,0,width,h);
    original.superview.frame = NSMakeRect(24,h-insetY-first,inner,first);
    translation.superview.frame = NSMakeRect(24,insetY,inner,second);
    original.frame = original.superview.bounds;
    translation.frame = translation.superview.bounds;
    BOOL changed = [sourceFlow show:text width:inner rtl:rtl];
    BOOL changedTarget = [targetFlow show:dual ? translated : @"" width:inner rtl:rightToLeft(translated)];
    // After a resume, prime the word clocks at full contrast. Otherwise
    // the next partial would animate all the existing words again.
    if (!stream || changed) [speechStream updateAnimated:stream];
    if (!stream || changedTarget) [translationStream updateAnimated:stream];
    if (!panel.visible || panelMotion.closing) {
        [panel orderFrontRegardless];
        if (opening && dock && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
            CABasicAnimation *unfold = [CABasicAnimation animationWithKeyPath:@"transform"];
            CGFloat sx = NSWidth(island.collapsed)/NSWidth(frame), sy = inset/NSHeight(frame);
            CATransform3D t = CATransform3DMakeScale(sx,sy,1);
            t.m42 = (NSHeight(frame)-inset)/2;
            unfold.fromValue = [NSValue valueWithCATransform3D:t];
            unfold.toValue = [NSValue valueWithCATransform3D:CATransform3DIdentity];
            unfold.duration = .24;
            unfold.timingFunction = [CAMediaTimingFunction functionWithControlPoints:.2 :1 :.3 :1];
            [surface.layer addAnimation:unfold forKey:@"unfold"];
        }
        [panelMotion show:surface from:NSMakePoint(NSMidX(surface.bounds),dock ? NSHeight(surface.bounds) : NSMidY(surface.bounds))];
    }
    panel.ignoresMouseEvents = layout != 3 && (!panel.scrollEnabled || surface.revealMenu);
    if (dock) revealMenuAt(NSEvent.mouseLocation,NSEvent.modifierFlags);
    [timeout invalidate];
    if (reading || starting || advance) { timeout = nil; return; }
    timeout = [NSTimer scheduledTimerWithTimeInterval:live ? 6 : 4 repeats:NO block:^(NSTimer *t){ post(Hide,0,nil); }];
}

// A late punctuation pass can change "station" to "station." without
// changing the speech. A corrected word or number must invalidate the match.
static NSString *spokenKey(NSString *text) {
    static NSRegularExpression *marks;
    if (!marks) marks = [NSRegularExpression regularExpressionWithPattern:@"[.,!?…:;]+(?=\\s|$)" options:0 error:nil];
    return [marks stringByReplacingMatchesInString:text.lowercaseString options:0
        range:NSMakeRange(0,text.length) withTemplate:@""];
}

void gc_show(BYTES(text),BYTES(translated),uint64_t layout,bool dual,uint64_t index,uint64_t stamp,bool paused,uint64_t delay) {
    @autoreleasepool {
        [advance invalidate];
        advance = nil;
        if (delay && !paused) {
            advance = [NSTimer scheduledTimerWithTimeInterval:delay/1000.0 repeats:NO
                block:^(NSTimer *timer) { post(AdvancePhrase,0,nil); }];
        }
        BOOL transition = hasPhrase && index != displayedIndex && !reading && !paused && panel.visible;
        BOOL manual = paused || reading;
        BOOL append = !manual && !transition;
        NSString *source = string(text,textLen), *target = string(translated,translatedLen);
        // Only carry ink within this exact phrase. Never take a translation
        // from a different page, even if the speaker repeats the same words.
        if (hasPhrase && index == displayedIndex && dual && !target.length && translation.stringValue.length) {
            NSString *before = spokenKey(original.stringValue), *after = spokenKey(source);
            if ([after isEqual:before] || [after hasPrefix:[before stringByAppendingString:@" "]])
                target = translation.stringValue;
        }
        displayedIndex = index;
        seenAt = stamp;
        hasPhrase = YES;
        reading = paused;
        if (manual) [body.layer removeAnimationForKey:@"phrase"];
        if (transition && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
            CATransition *swap = CATransition.animation;
            swap.type = kCATransitionFade;
            swap.timingFunction = [CAMediaTimingFunction functionWithControlPoints:.23 :1 :.32 :1];
            swap.duration = .12;
            [body.layer addAnimation:swap forKey:@"phrase"];
        }
        render(source,target,append,layout,dual);
    }
}

// Preview runs only on explicit request. Changing a setting shows the complete
// sample immediately, and starting a session cancels every remaining step.
void gc_preview(uint64_t layout,uint64_t lang,bool translate,bool play) {
    @autoreleasepool {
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
            render([prefix componentsJoinedByString:@" "],second,animate,layout,reserve);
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

static OSStatus keyHandler(EventHandlerCallRef next, EventRef event, void *user) {
    EventHotKeyID key;
    if (GetEventParameter(event,kEventParamDirectObject,typeEventHotKeyID,NULL,sizeof(key),NULL,&key)
        || key.signature != 'Glnc') return eventNotHandledErr;
    BOOL down = GetEventKind(event) == kEventHotKeyPressed;
    if (key.id == 3) {
        if (down && !recallDown) post(Recall,recallSeconds()*1000,selectedModel());
        recallDown = down;
    } else if (key.id == 2) {
        // Tap to latch a pause. A long press is a temporary peek.
        if (down && pressed == 0) {
            pressed = reading ? -1 : NSProcessInfo.processInfo.systemUptime;
            post(reading ? ReturnToLive : LookBack,0,nil);
        } else if (!down) {
            if (pressed > 0 && NSProcessInfo.processInfo.systemUptime - pressed >= .35)
                post(ReturnToLive,0,nil);
            pressed = 0;
        }
    }
    else if (down) post(Toggle,0,nil);
    return noErr;
}

@interface GlanceDelegate : NSObject <NSApplicationDelegate, NSWindowDelegate>
@end
static GlanceDelegate *host;

@implementation GlanceDelegate
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender {
    if (!live && !starting && !finishing) { flushHistory(); return NSTerminateNow; }
    quitAfterFlush = YES;
    gc_stop();
    return NSTerminateLater;
}
- (void)openControls:(NSButton *)sender {
    screen = item.button.window.screen ?: NSScreen.mainScreen;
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
            alert.informativeText = @"Use the captions icon in the menu bar. To switch versions, save any transcript you need and quit the running copy first.";
            [NSApp activate];
            [alert runModal];
            exit(0);
        }
        events = NSMutableArray.array;
        maintainHistory();
        NSTimer *maintenance = [NSTimer scheduledTimerWithTimeInterval:600 repeats:YES block:^(NSTimer *timer) {
            maintainHistory();
            historyChanged();
        }];
        maintenance.tolerance = 30;
        for (NSString *name in @[NSWorkspaceWillSleepNotification, NSWorkspaceSessionDidResignActiveNotification])
            [NSWorkspace.sharedWorkspace.notificationCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue
                usingBlock:^(NSNotification *note) { if ((live || starting) && !finishing) gc_stop(); }];
        host = GlanceDelegate.new;
        NSApp.delegate = host;
        [NSApp finishLaunching];
        item = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
        prepareControls();
        item.button.target = host;
        item.button.action = @selector(openControls:);
        item.button.toolTip = @"Glance · Live captions";
        item.button.image = [NSImage imageWithSystemSymbolName:@"captions.bubble" accessibilityDescription:@"Glance"];
        EventTypeSpec keys[] = {{kEventClassKeyboard,kEventHotKeyPressed},{kEventClassKeyboard,kEventHotKeyReleased}};
        InstallApplicationEventHandler(keyHandler,2,keys,NULL,NULL);
        blockedShortcut = RegisterEventHotKey(kVK_ANSI_G,optionKey|cmdKey,(EventHotKeyID){'Glnc',1},
                                             GetApplicationEventTarget(),0,&hotKey) != noErr;
        preparePanel();
        panel.delegate = host;
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        NSUInteger saved = [defaults integerForKey:@"Options"] % 10 + 10 * [speechCodes() indexOfObject:LanguageChoice.current.source];
        if (![defaults boolForKey:@"Seen"]) {
            [defaults setBool:YES forKey:@"Seen"];
            render(@"Choose your languages in the Glance menu.",@"",NO,saved%10,NO);
            surface.mode = @"Glance";
            surface.languages = @"";
        }
        return saved;
    }
}

uint64_t gc_now(void) { return NSProcessInfo.processInfo.systemUptime*1000; }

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
            item.button.image = [NSImage imageWithSystemSymbolName:recording ? @"waveform.circle.fill" : @"captions.bubble" accessibilityDescription:@"Glance"];
            item.button.contentTintColor = recording ? NSColor.systemIndigoColor : nil;
            item.button.toolTip = preparing ? @"Glance · Starting…" : recording ? ([@"Glance · " stringByAppendingString:inputName()]) : @"Glance · Live captions";
            if (preparing || recording) render(preparing ? @"Starting…" : ([@"Listening to " stringByAppendingString:inputName()]), @"",NO,layout,showTranslation);
            if (recording) {
                beginHistory();
                if (RegisterEventHotKey(kVK_ANSI_V,optionKey|shiftKey,(EventHotKeyID){'Glnc',3},
                                        GetApplicationEventTarget(),0,&recallKey) != noErr) recallKey = NULL;
                if (gc_rolling()) {
                    expiry = [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) {
                        post(ExpireHistory,historyMode()==2 ? 120000 : recallSeconds()*1000,nil);
                    }];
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
            [pendingCleanup cancel];
            pendingCleanup = nil;
        }
        if (!recording || stopping || layout != 0) [compactPanel orderOut:nil];
        if (finishing != stopping && stopping) { finishing = YES; gc_hide(); }
        if (position != layout || language != lang || bilingual != showTranslation) {
            LanguageChoice.current.enabled = showTranslation;
            [LanguageChoice.current save];
            [NSUserDefaults.standardUserDefaults setInteger:layout forKey:@"Options"];
        }
        finishing = stopping;
        bilingual = showTranslation;
        position = layout;
        language = lang;
        lineCount = count;
        updateControls(live, starting, finishing, !blockedShortcut, historyKey != NULL, position, language, bilingual, lineCount, reviewState);
    }
}

Event gc_next(void) {
    for (;;) {
        @autoreleasepool {
            if (events.count) {
                NSArray *event = events.firstObject;
                [events removeObjectAtIndex:0];
                Action action = [event[0] unsignedLongLongValue];
                if (action == Toggle && !live && !starting && !languagesReady()) {
                    downloadLanguages(item.button);
                    continue;
                }
                NSString *value = event[2];
                if (action == Final && live) recordWords(value,useMicrophone() && (!bothInputs() || [event[1] unsignedIntegerValue]>=1000));
                if (action == Clear) forgetSession();
                if (action == Stopped || action == Failed) {
                    noteActivity(action == Stopped ? @"Capture stopped" : @"Capture failed");
                    if (quitAfterFlush) { flushHistory(); [NSApp replyToApplicationShouldTerminate:YES]; }
                    historyChanged();
                }
                if (action == Partial || action == Final) value = captionPhrases(value);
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
            [NSPasteboard.generalPasteboard clearContents];
            if ([NSPasteboard.generalPasteboard setString:text forType:NSPasteboardTypeString]) {
                noteActivity(@"Speech copied to clipboard");
                confirmCopy();
                if (!copyButton.hidden) {
                    [copyFeedback invalidate];
                    copyButton.title = @"Copied";
                    copyFeedback = [NSTimer scheduledTimerWithTimeInterval:1.2 repeats:NO block:^(NSTimer *timer) {
                        copyFeedback = nil;
                        copyButton.title = [NSString stringWithFormat:@"Copy %lus",(unsigned long)recallSeconds()];
                    }];
                }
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

// Write selected text directly. No synthetic submit key or clipboard history.
static id attribute(AXUIElementRef element, CFStringRef name) {
    CFTypeRef value = NULL;
    if (element) AXUIElementCopyAttributeValue(element,name,&value);
    return CFBridgingRelease(value);
}

static id insertionTarget(void) {
    NSRunningApplication *app = NSWorkspace.sharedWorkspace.frontmostApplication;
    if (!app || app.processIdentifier == getpid() || !AXIsProcessTrusted()) return nil;
    AXUIElementRef owner = AXUIElementCreateApplication(app.processIdentifier);
    id field = attribute(owner,kAXFocusedUIElementAttribute);
    CFRelease(owner);
    AXUIElementRef ref = (__bridge AXUIElementRef)field;
    Boolean writable = false;
    if (!ref || [attribute(ref,kAXSubroleAttribute) isEqual:@"AXSecureTextField"] ||
        AXUIElementIsAttributeSettable(ref,kAXSelectedTextAttribute,&writable) || !writable) return nil;
    return field;
}

static void offerCopy(NSString *text, NSString *reason) {
    NSAlert *a = NSAlert.new;
    a.messageText = @"Couldn’t insert recent speech";
    a.informativeText = reason;
    [a addButtonWithTitle:@"Cancel"];
    [a addButtonWithTitle:@"Copy"];
    [NSApp activate];
    if ([a runModal] == NSAlertSecondButtonReturn) {
        [NSPasteboard.generalPasteboard clearContents];
        [NSPasteboard.generalPasteboard setString:text forType:NSPasteboardTypeString];
    }
}

static void insertWords(id field, NSString *text) {
    noteActivity(@"Requested insertion into focused field");
    if (AXUIElementSetAttributeValue((__bridge AXUIElementRef)field,kAXSelectedTextAttribute,
                                    (__bridge CFStringRef)text) != kAXErrorSuccess)
        offerCopy(text,@"This field doesn’t support direct insertion.");
}

void gc_insert(BYTES(bytes),BYTES(request)) {
    @autoreleasepool {
        if (!bytesLen || pendingCleanup) { NSBeep(); return; }
        NSString *text = string(bytes,bytesLen);
        id field = insertionTarget();
        if (!field) {
            offerCopy(text,AXIsProcessTrusted() ? @"Choose an editable text field, or copy the original words instead." :
                @"Allow Glance under Privacy & Security → Accessibility for direct insertion, or copy the original words instead.");
            return;
        }
        if (!requestLen) { insertWords(field,text); return; }
        id selection = attribute((__bridge AXUIElementRef)field,kAXSelectedTextRangeAttribute);
        __block __weak NSURLSessionDataTask *task;
        noteActivity(@"Dictation sent to local Ollama");
        task = cleanSpeech([NSData dataWithBytes:request length:requestLen],^(NSString *result) {
            if (!pendingCleanup || task != pendingCleanup) return;
            pendingCleanup = nil;
            if (!result.length) offerCopy(text,@"Ollama couldn’t clean up this text. Copy the original words instead.");
            else if (![field isEqual:insertionTarget()] ||
                     ![selection isEqual:attribute((__bridge AXUIElementRef)field,kAXSelectedTextRangeAttribute)])
                offerCopy(result,@"The cursor moved while Ollama was working. Copy the result instead.");
            else insertWords(field,result);
        });
        pendingCleanup = task;
    }
}
