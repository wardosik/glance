#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#import <QuartzCore/QuartzCore.h>

// Test the real layouts and state transitions without ever ordering sample
// subtitles, hover controls or the notch onto the user's desktop.
@interface OffscreenPanel : NSPanel
@property BOOL simulatedVisible, simulatedKey;
@end
@implementation OffscreenPanel
- (void)orderFrontRegardless { self.simulatedVisible = YES; }
- (void)orderWindow:(NSWindowOrderingMode)place relativeTo:(NSInteger)other {
    self.simulatedVisible = place != NSWindowOut;
}
- (void)orderOut:(id)sender { self.simulatedVisible = self.simulatedKey = NO; }
- (void)makeKeyWindow { self.simulatedKey = self.canBecomeKeyWindow; }
- (BOOL)isVisible { return self.simulatedVisible; }
- (BOOL)isKeyWindow { return self.simulatedKey; }
- (NSScreen *)screen { return NSScreen.mainScreen; }
@end

#define NSPanel OffscreenPanel
static NSPoint testNotchPointer;
#import "Surface.m"
#import "CaptionWords.h"
#import "CaptionStream.m"
#import "CaptionFlow.m"
#import "PanelMotion.m"
#import "Notch.m"
#import "Phrases.m"
#import "Host.m"
#import "Controls.m"
#undef NSPanel
static BOOL disconnected;
void disconnectForQuit(void) { disconnected = YES; }
void releaseTranslations(void) {}
void gc_stop(void) {}
int smokeTest(NSString *path,NSUInteger n){return 1;}
static CGFloat opacityAt(NSTextField *field, NSString *word) {
    NSRange range = [field.stringValue rangeOfString:word];
    NSCAssert(range.location != NSNotFound,@"Missing word %@",word);
    NSColor *color = [field.attributedStringValue attribute:NSForegroundColorAttributeName
                                                   atIndex:range.location effectiveRange:nil];
    return (color ?: field.textColor).alphaComponent;
}

static void testStreaming(void) {
    BOOL reduced = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    LanguageChoice *choice = LanguageChoice.current;
    [choice chooseSource:@"en"];
    choice.target = @"he";
    gc_preview(0,0,true,true);
    if (!reduced) {
        NSCAssert([original.stringValue isEqual:@"Could we move  ·  Preview"],@"First preview phrase");
        [previewStep fire];
        NSCAssert([original.stringValue isEqual:@"Could we move the meeting  ·  Preview"],@"Second preview phrase");
        [previewStep fire];
        [previewStep fire];
        NSCAssert(!previewStep,@"No lingering preview timer");
    }
    NSCAssert([translation.stringValue containsString:@"חמישי"],@"Preview translation");
    [choice chooseSource:@"he"];
    choice.target = @"en";
    gc_preview(0,1,false,true);
    NSCAssert(original.alignment == NSTextAlignmentRight && !translation.stringValue.length,@"RTL preview");
    gc_hide();
    NSCAssert(!previewStep && !timeout,@"No pending preview after hide");

    render(@"Wait",@"",YES,0,YES);
    render(@"Wait",@"רגע",YES,0,YES);
    render(@"Wait for us",@"רגע",YES,0,YES);
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.28]];
    NSCAssert(opacityAt(original,@"Wait") == 1 && opacityAt(translation,@"רגע") == 1,
              @"Overlapping updates settle to full contrast");
    gc_hide();
    render(@"We need 5 more chairs",@"",YES,0,YES);
    NSCAssert([original.stringValue isEqual:@"We need 5 more chairs"],@"All words available immediately");
    if (!reduced) {
        NSCAssert(opacityAt(original,@"We") >= .77 && opacityAt(original,@"We") < .88,@"New word visible");
        [speechStream paintAt:CACurrentMediaTime()+.035];
        NSCAssert(opacityAt(original,@"We") > opacityAt(original,@"chairs"),@"Short stagger");
    }
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.28]];
    NSCAssert(opacityAt(original,@"chairs") == 1,@"Words settled");
    NSRect before = original.frame;
    render(@"We need 50 more chairs.",@"צריך עוד 50 כיסאות",YES,0,YES);
    NSCAssert(opacityAt(original,@"need") == 1 && opacityAt(original,@"chairs") == 1,@"Stable prefix and suffix");
    NSCAssert(opacityAt(original,@"50") == 1,@"Corrected number never blinks");
    NSCAssert(opacityAt(translation,@"צריך") == opacityAt(translation,@"כיסאות"),@"Translation arrives together");
    NSCAssert(NSEqualRects(before,original.frame),@"Translation leaves the English baseline fixed");
    render(@"We need 50 more chairs.",@"צריך עוד 50 כסאות",YES,0,YES);
    NSCAssert(opacityAt(original,@"We") == 1,@"Translation does not restart English");
    render(@"We need another plan",@"",YES,0,YES);
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.28]];
    NSCAssert(!translation.stringValue.length && [original.stringValue isEqual:@"We need another plan"],
              @"Older frames never restore a stale caption");
    render(@"שלחנו היום הודעה",@"",YES,0,NO);
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.28]];
    render(@"שלחנו אתמול הודעה",@"",YES,0,NO);
    NSCAssert(original.alignment == NSTextAlignmentRight && opacityAt(original,@"הודעה") == 1,@"Hebrew suffix");
    NSCAssert(opacityAt(original,@"אתמול") == 1,@"Hebrew corrections never blink");
    gc_hide();
}

static void snap(NSView *view,NSString *file){
    [view displayIfNeeded];
    [CATransaction flush];
    NSBitmapImageRep *rep=[view bitmapImageRepForCachingDisplayInRect:view.bounds];
    [view cacheDisplayInRect:view.bounds toBitmapImageRep:rep];
    [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:file atomically:YES];
}
#define UTF8(s) (const uint8_t *)s.UTF8String, [s lengthOfBytesUsingEncoding:NSUTF8StringEncoding]
static void testWordIntervals(void) {
    NSCAssert([captionPhrases(@"明天去北京。下午三点见！") isEqual:@"明天去北京。\n下午三点见！"],@"Preserve Chinese spacing");
    double end = 0;
    NSDictionary *one = @{@"text":@"Wait", @"start":@0.1, @"end":@0.4};
    NSDictionary *two = @{@"text":@"wait", @"start":@0.5, @"end":@0.8};
    NSDictionary *draft = @{@"open":@[one], @"tail":@[one,two]};
    NSCAssert([captionWords(draft,NO,&end) isEqual:@"Wait wait"] && !end, @"Overlapping draft ranges appear once");
    NSDictionary *commit = @{@"words":@[one]};
    NSCAssert([captionWords(commit,YES,&end) isEqual:@"Wait"],@"First commit");
    NSCAssert(!captionWords(commit,YES,&end).length,@"Replayed commit");
    NSCAssert([captionWords(draft,NO,&end) isEqual:@"wait"],@"The next spoken repetition survives");
    NSCAssert([captionWords(@{@"words":@[two]},YES,&end) isEqual:@"wait"],@"Repeated speech is saved twice");
}

static void testPhrases(void) {
    NSString *launch = @"We originally planned to launch on Monday, but the client asked us to postpone it until Thursday.";
    NSCAssert([captionPhrases(launch) isEqual:@"We originally planned to launch on Monday,\nbut the client asked us to postpone it until Thursday."],@"Break at the clause");
    NSCAssert([captionPhrases(@"Dr. Jones agreed. We waited.") isEqual:@"Dr. Jones agreed.\nWe waited."],@"Abbreviation");
    NSCAssert([captionPhrases(@"תכננו להשיק ביום שני, אבל הלקוח ביקש לדחות.") isEqual:@"תכננו להשיק ביום שני,\nאבל הלקוח ביקש לדחות."],@"Hebrew clause");
    NSCAssert([captionPhrases(@"Yo quería salir esta mañana pero no pude.") containsString:@"\npero"],@"Spanish clause");
    double end = 0;
    NSDictionary *breath = @{@"words":@[@{@"text":@"We can wait",@"start":@0.0,@"end":@1.0},
                                        @{@"text":@"just a minute",@"start":@1.5,@"end":@2.0}]};
    NSCAssert([captionPhrases(captionWords(breath,YES,&end)) isEqual:@"We can wait\njust a minute"],@"Speech gap");
    NSString *run = [@"this is very very important " stringByPaddingToLength:523 withString:@"very very important " startingAtIndex:0];
    NSString *parts = captionPhrases(run);
    NSCAssert([parts containsString:@"\n"] && [[parts stringByReplacingOccurrencesOfString:@"\n" withString:@" "]
        isEqual:[run stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]],@"Every spoken token exactly once");
    for (NSString *part in [parts componentsSeparatedByString:@"\n"]) {
        NSCAssert([part componentsSeparatedByString:@" "].count <= 15,@"Bound uninterrupted speech");
    }
}

static void testScroll(void) {
    CaptionScroll *g = CaptionScroll.new;
    NSCAssert(![g stepX:0 y:4 precise:YES phase:NSEventPhaseBegan momentum:0 at:1],@"Ignore jitter");
    NSCAssert([g stepX:0 y:6 precise:YES phase:NSEventPhaseChanged momentum:0 at:1.01] == -1,@"Back");
    NSCAssert(![g stepX:0 y:90 precise:YES phase:NSEventPhaseChanged momentum:0 at:1.3],@"Only one step");
    NSCAssert(![g stepX:0 y:3 precise:YES phase:NSEventPhaseEnded momentum:0 at:1.4],@"End");
    NSCAssert(![g stepX:0 y:34 precise:YES phase:0 momentum:NSEventPhaseBegan at:1.5],@"Ignore momentum");
    NSCAssert([g stepX:0 y:-25 precise:YES phase:NSEventPhaseBegan momentum:0 at:2] == 1,@"Forward");
    NSCAssert(![g stepX:0 y:10 precise:YES phase:NSEventPhaseCancelled momentum:0 at:2.1],@"Cancel");
    NSCAssert(![g stepX:48 y:15 precise:YES phase:NSEventPhaseBegan momentum:0 at:3],@"Horizontal");
    NSCAssert([g stepX:0 y:19 precise:YES phase:0 momentum:0 at:4] == -1,@"Precision mouse");
    NSCAssert(![g stepX:0 y:19 precise:YES phase:0 momentum:0 at:4.1],@"One per burst");
    NSCAssert([g stepX:0 y:-19 precise:YES phase:0 momentum:0 at:4.4] == 1,@"New burst");
    NSCAssert([g stepX:0 y:1 precise:NO phase:0 momentum:0 at:5] == -1,@"Wheel");
    NSCAssert([g stepX:0 y:-1 precise:NO phase:0 momentum:0 at:5.01] == 1,@"Next wheel tick");
}

static void sendTick(int delta) {
    CGEventRef cg = CGEventCreateScrollWheelEvent(NULL,kCGScrollEventUnitLine,1,delta);
    CGEventSetFlags(cg,0);
    [panel sendEvent:[NSEvent eventWithCGEvent:cg]];
    CFRelease(cg);
}

static void testFastSpeech(void) {
    testPhrases();
    testScroll();
    gc_show(UTF8(@"Budget of 5"),UTF8(@"תקציב של 5"),0,true,0,gc_now(),false,0,false);
    gc_show(UTF8(@"Budget of 5."),UTF8(@""),0,true,0,gc_now(),false,0,false);
    NSCAssert([translation.stringValue containsString:@"5"],@"Punctuation alone must not blink the translation");
    gc_show(UTF8(@"Budget of 50."),UTF8(@""),0,true,0,gc_now(),false,0,false);
    NSCAssert(!translation.stringValue.length,@"A changed number cannot leave stale Hebrew");
    gc_show(UTF8(@"Hello."),UTF8(@"שלום."),0,true,1,gc_now(),false,0,false);
    gc_show(UTF8(@"Hello."),UTF8(@""),0,true,2,gc_now(),false,0,false);
    NSCAssert(!translation.stringValue.length,@"New phrases never inherit a translation");
    gc_hide();
    NSString *a = @"We originally planned to launch on Monday,";
    NSString *he = @"במקור תכננו להשיק ביום שני,";
    NSString *b = @"but the client asked us to postpone it until Thursday.";
    uint64_t stamp = gc_now() - 6500;
    [events removeAllObjects];
    reviewState = CanPause|CanRewind;
    for (NSUInteger layout = 0; layout < 4; layout++) {
        gc_show(UTF8(a),UTF8(@""),layout,true,0,stamp,false,300,false);
        NSRect frame = panel.frame, first = original.superview.frame, second = translation.superview.frame;
        NSCAssert(timeout.valid,@"Only silence can dismiss the newest result");
        NSTimer *deadline = timeout;
        gc_show(UTF8(a),UTF8(he),layout,true,0,stamp,false,300,false);
        NSCAssert(timeout == deadline,@"Translation does not extend silence");
        NSCAssert(NSEqualRects(panel.frame,frame) && NSEqualRects(original.superview.frame,first),@"No translation reflow");
        gc_show(UTF8(b),UTF8(@""),layout,true,1,stamp+3500,false,0,false);
        NSCAssert([original.stringValue isEqual:b] && !translation.stringValue.length,@"A fresh pair");
        NSCAssert(NSEqualRects(panel.frame,frame) && NSEqualRects(translation.superview.frame,second),@"Stable lanes");
        NSCAssert(!panel.scrollEnabled && panel.ignoresMouseEvents == (layout!=3),@"Scrolling cannot pause live captions");
        if (layout==3) {
            sendTick(1);
            NSCAssert(!events.count,@"Wheel ignored while live");
            [events removeAllObjects];
        }
        gc_show(UTF8(a),UTF8(he),layout,true,0,stamp,true,0,false);
        NSCAssert(!timeout && ![body.layer animationForKey:@"phrase"],@"Manual review holds still");
        NSCAssert(NSEqualRects(panel.frame,frame) && [original.stringValue isEqual:a] && [translation.stringValue isEqual:he],@"Review both lanes in place");
        if (layout==3) {
            sendTick(-1);
            NSCAssert([events.lastObject[0] integerValue]==NextCaption,@"Next phrase");
            [events removeAllObjects];
        }
        gc_show(UTF8(b),UTF8(@"אבל הלקוח ביקש לדחות את ההשקה ליום חמישי."),layout,true,1,stamp+3500,false,0,false);
        NSCAssert(timeout && !reading && opacityAt(original,@"client")==1,@"Return at full contrast");
        gc_show(UTF8(@"שלום לכולם"),UTF8(@""),layout,false,2,stamp,false,0,false);
        NSCAssert(original.alignment == NSTextAlignmentRight && !translation.stringValue.length,@"Hebrew source");
        gc_hide();
    }
}

static void testToolbar(void) {
    [events removeAllObjects];
    NSString *phrase = @"We’ve approved the new design. Send the final version to Maya by noon.";
    gc_show(UTF8(phrase),UTF8(@""),1,false,1,100,false,150,false);
    NSCAssert(panel.ignoresMouseEvents && hover.valid && !tools.visible,@"Pinned captions pass through");
    updateHover(NSMakePoint(NSMidX(panel.frame),NSMidY(panel.frame)));
    NSCAssert(tools.visible && NSMinY(tools.frame)>=NSMaxY(panel.frame),@"Hover tools never obscure subtitles");
    for (NSButton *button in buttons) NSCAssert(button.image && button.toolTip.length,@"Labeled controls");
    snap(tools.contentView,@"build/toolbar.png");
    snap(surface,@"build/subtitles.png");
    updateHover(NSMakePoint(NSMidX(tools.frame),NSMidY(tools.frame)));
    NSCAssert(tools.visible,@"Can move from caption to controls");
    NSInteger oldSize = original.font.pointSize;
    [buttons[1] performClick:nil];
    NSCAssert(original.font.pointSize == oldSize+1,@"Larger");
    [buttons[0] performClick:nil];
    NSCAssert(original.font.pointSize == oldSize,@"Smaller");
    CGFloat oldAlpha = surface.tileAlpha;
    if (buttons[2].enabled) {
        [buttons[2] performClick:nil];
        NSCAssert(surface.tileAlpha != oldAlpha && panel.alphaValue==1,@"Only background changes");
        [buttons[2] performClick:nil];
        [buttons[2] performClick:nil];
        [buttons[2] performClick:nil];
    }
    if (controls.opacity.enabled) {
        controls.opacity.doubleValue = 0;
        [controls adjustOpacity:controls.opacity];
        NSCAssert(surface.tileAlpha==0 && captionOpacity()==0 && original.shadow && panel.alphaValue==1,@"Clear background with readable text");
        NSCAssert([original.attributedStringValue attribute:NSStrokeWidthAttributeName atIndex:0 effectiveRange:nil],@"Black outline");
        snap(surface,@"build/outline.png");
        setCaptionOpacity(oldAlpha);
    }
    updateHover(NSZeroPoint);
    NSCAssert(!tools.visible,@"Leave to dismiss");
    setType(24);
    NSString *longLine = [phrase stringByAppendingString:phrase];
    gc_show(UTF8(longLine),UTF8(@""),2,false,2,220,false,250,false);
    NSCAssert([original.stringValue hasPrefix:@"…"] && [original.stringValue hasSuffix:@"by noon."],@"Latest words visible");
    NSCAssert(NSMaxY(panel.frame)<=NSMaxY(panel.screen.visibleFrame)-100,@"Top clear of tab bar");
    NSCAssert(ceil([original.cell cellSizeForBounds:NSMakeRect(0,0,NSWidth(original.frame),CGFLOAT_MAX)].height)
              <= primaryHeight,@"Two-line limit");
    setType(oldSize);
    [buttons[5] performClick:nil];
    NSCAssert(live && !captions && !panel.visible && !tools.visible && !hover && !timeout,@"Immediate close leaves capture on");
    toggleCaptions();
    gc_show(UTF8(phrase),UTF8(@""),1,false,3,320,true,0,false);
    post(Partial,0,@"queued draft");
    [buttons[4] performClick:nil];
    NSCAssert([events.firstObject[0] integerValue]==Toggle && !panel.visible && !hover,@"Stop preempts drafts while paused");
    [events removeAllObjects];
    gc_hide();
}

static void testPrivacy(void) {
    float silence[320] = {0};
    NSCAssert(!hasAudioSignal(silence,320),@"Digital silence");
    silence[319] = .0001f;
    NSCAssert(hasAudioSignal(silence,320),@"Quiet input remains available");
    NSCAssert(!recentInput(0,100) && recentInput(100,1899) && !recentInput(100,1900),@"Activity cutoff");
    [events removeAllObjects];
    GlanceDelegate *delegate = GlanceDelegate.new;
    live = NO;
    captions = YES;
    uint64_t now = gc_now();
    inputActivity[0] = now;
    postRecognition(Partial,0,@"delayed",now);
    gc_show(UTF8(@"idle"),UTF8(@""),1,false,1,now,false,now,false);
    NSCAssert(!panel.visible && !events.count && !timeout,@"Idle never accepts an old callback");
    NSCAssert([delegate.quickMenu.itemArray.lastObject.title isEqual:@"Quit Glance"],@"Idle quit");
    live = YES;
    NSCAssert([delegate.quickMenu.itemArray.lastObject.title isEqual:@"Stop & Quit Glance"],@"Live quit");
    postRecognition(Final,0,@"no signal",0);
    gc_preview(1,0,false,true);
    NSCAssert(!previewStep && !events.count && !panel.visible,@"No demo or zero-signal event while listening");
    inputActivity[0] = now-2500;
    inputActivity[1] = now;
    gc_show(UTF8(@"old"),UTF8(@"late"),1,true,1,now,false,now,false);
    NSCAssert(!panel.visible && !timeout,@"A hot microphone cannot revive a stale playback caption");
    gc_show(UTF8(@"new"),UTF8(@""),1,false,2,now,false,now,true);
    NSCAssert(panel.visible && timeout,@"Fresh speech remains visible");
    postRecognition(Partial,1000,@"pending",now);
    NSCAssert(events.count==1,@"New draft queued");
    NSCAssert([delegate applicationShouldTerminate:NSApp]==NSTerminateNow,@"Quit never waits for decoder");
    postRecognition(Partial,1000,@"after quit",now);
    NSCAssert(disconnected && !events.count && !panel.visible && !compactPanel.visible &&
        !tools.visible && !hover && !timeout && !previewStep,@"Disconnect, drop callbacks and hide all panels");
}

int main() {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        [NSApp finishLaunching];
        NSApp.applicationIconImage=[[NSImage alloc] initWithContentsOfFile:@"build/Glance.icns"];
        LanguageChoice *choice = LanguageChoice.current;
        [choice chooseSource:@"es"];
        choice.target = @"en";
        choice.enabled = YES;
        NSCAssert(speechCodes().count == 95 && targetNames().count > 200, @"Speech variants, Auto and translation targets");
        NSCAssert([requiredPacks(@"auto",nil) containsObject:@"tinylid.bin"] &&
                  ![requiredPacks(@"en",nil) containsObject:@"tinylid.bin"],@"Only Auto needs language detection");
        NSCAssert([requiredPacks(@"es",nil) containsObject:@"silero_vad.onnx"],@"Shared VAD");
        NSCAssert([speechPack(@"es") isEqual:speechPack(@"pt")],@"Shared pack");
        NSCAssert(![speechPack(@"fr") isEqual:@"fr-de"],@"Separate speech and translation caches");
        NSCAssert([translationRoute(@"es",@"en") isEqual:@[@"es-en"]],@"Direct Spanish to English");
        NSCAssert([translationRoute(@"fr",@"de") isEqual:@[@"fr-de"]],@"French to German");
        NSCAssert([translationRoute(@"fa",@"pt") isEqual:(@[@"mul-en",@"en-mul"])],@"Multilingual pivot");
        NSCAssert([targetToken(@"pt") isEqual:@">>por<<"],@"Target tag");
        for (NSString *source in speechCodes()) {
            if ([source isEqual:@"auto"]) continue;
            NSCAssert(speechPack(source).length,@"Every source maps to a pack");
            if (![source isEqual:@"en"]) NSCAssert(translationRoute(source,@"en").count == 1,@"Every source can translate to English");
        }
        NSPasteboard *sandbox=[NSPasteboard pasteboardWithUniqueName];
        NSInteger before=sandbox.changeCount;
        copyForPaste(sandbox,before,@"Recent speech");
        NSCAssert([[sandbox stringForType:NSPasteboardTypeString] isEqual:@"Recent speech"],@"Denied permission offers paste");
        copyForPaste(sandbox,before,@"Overwritten");
        NSCAssert([[sandbox stringForType:NSPasteboardTypeString] isEqual:@"Recent speech"],@"Delayed cleanup cannot clobber newer text");
        [sandbox releaseGlobally]; cancelInsertion();
        prepareControls();
        NSCAssert(!captions && controls.compact,@"Dashboard first");
        NSCAssert(controls.sourceMenu.segmentCount == 3 && controls.engine.numberOfItems == 2,@"Input and recognition choices");
        NSCAssert(!selectedModel(),@"Raw recall by default");
        [controls populateModels:@[@"tiny"]];
        [controls.models selectItemAtIndex:1];
        NSCAssert(gc_light() && !selectedModel(),@"Light cleanup is offline");
        [controls.models selectItemAtIndex:2];
        NSCAssert((modelInstalled() ? [selectedModel() isEqual:@"Qwen 0.5B"] : !selectedModel()),@"Model picker");
        [controls.models selectItemAtIndex:0];
        NSWindow *p=[[NSWindow alloc] initWithContentRect:controls.view.bounds styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
        p.contentView=controls.view;
        updateControls(NO,NO,NO,YES,NO,0,2,YES,0,NO);
        NSCAssert([controls.languages.title isEqual:@"Spanish"] && [controls.targets.title isEqual:@"English"],@"Selected pair");
        NSCAssert([controls.targets indexOfItemWithRepresentedObject:@"es"] < 0,@"No same-language translation");
        NSCAssert(!controls.sourceMenu.hidden && !controls.translate.hidden && !controls.opacity.hidden,@"Common controls are visible immediately");
        for (NSControl *control in @[controls.sourceMenu, controls.translate, controls.opacity]) {
            NSView *hit = [controls.view hitTest:NSMakePoint(NSMidX(control.frame),NSMidY(control.frame))];
            NSCAssert(hit == control || [hit isDescendantOf:control], @"Quick control is clickable");
        }
        snap(controls.view,@"build/controls.png");
        [controls changeSize:nil];
        NSCAssert(!controls.compact && !controls.engine.hidden,@"Expose all controls");
        LayoutChoice *notch=controls.placements.lastObject;
        NSCAssert(controls.placements.count==4 && notch.location==4 && !notch.hidden &&
            [controls.view hitTest:NSMakePoint(NSMidX(notch.frame),NSMidY(notch.frame))]==notch,@"Notch is an accessible placement");
        snap(controls.view,@"build/settings.png");
        captions = YES;
        events = NSMutableArray.array;
        NSCAssert(!controls.clear.enabled && !controls.history.enabled, @"Unavailable actions");
        updateControls(NO,NO,NO,YES,NO,2,1,YES,8,YES);
        [choice chooseSource:@"he"];
        choice.target = @"en";
        [controls showChoice];
        NSCAssert(controls.translate.enabled && [controls.targets.title isEqual:@"English"],@"Hebrew can be translated");
        [controls act:controls.clear];
        NSCAssert(controls.clear.danger && !events.count, @"Confirm before deleting");
        [controls cancelClear];
        confirmCopy();
        NSCAssert([controls.clipButton.title isEqual:@"Copied"], @"Copy feedback");
        snap(controls.view,@"build/stopped.png");
        [controls.feedbackTimer fire];
        NSCAssert([controls.clipButton.title isEqual:@"Copy all"], @"Restored copy label");
        [controls act:controls.clear];
        [controls act:controls.clear];
        NSCAssert(events.count == 1 && [events[0][0] integerValue] == Clear, @"Confirmed clear");
        updateControls(YES,NO,NO,YES,YES,0,2,YES,0,YES);
        NSCAssert(controls.translate.enabled && controls.targets.enabled && controls.sourceMenu.enabled,@"Switch inputs and translation during capture");
        controls.translate.state = NSControlStateValueOff;
        [controls act:controls.translate];
        NSCAssert(!choice.enabled && [events.lastObject[0] integerValue]==Translate,@"Switch off during live transcription");
        if (languagesReady() && [requiredPacks(choice.source,choice.target) filteredArrayUsingPredicate:
                [NSPredicate predicateWithBlock:^BOOL(NSString *pack,NSDictionary *bindings) { return !packInstalled(pack); }]].count == 0) {
            controls.translate.state = NSControlStateValueOn;
            [controls act:controls.translate];
            NSCAssert(choice.enabled && !controls.liveDownload && [events.lastObject[0] integerValue]==Translate,@"Switch on installed translation during capture");
        }
        NSInteger currentInput = controls.sourceMenu.selectedSegment;
        controls.sourceMenu.selectedSegment = (currentInput+1)%3;
        [controls changeInput:controls.sourceMenu];
        NSCAssert(controls.proposedInput && !controls.pendingInput && controls.sourceMenu.selectedSegment==currentInput,@"Keep active source until explicit stop");
        [controls changeInput:controls.sourceMenu];
        NSCAssert(!controls.proposedInput && !controls.pendingInput,@"Cancel the switch by reselecting the active input");
        NSPopUpButton *mirror=NSPopUpButton.new;
        connectCleanupMenu(mirror);
        NSCAssert(mirror.numberOfItems==controls.models.numberOfItems && [mirror.menu itemWithTag:modelInstalled() ? 4 : 3],@"Download available from workspace");
        [mirror selectItemAtIndex:1]; [controls changeModel:mirror];
        NSCAssert(gc_light(),@"Workspace and menu share cleanup settings");
        [mirror selectItemAtIndex:0]; [controls changeModel:mirror];
        [controls changeSize:nil];
        snap(controls.view,@"build/quick.png");
        [controls changeSize:nil];
        NSCAssert(controls.duration.enabled && controls.shortcutButton.enabled && controls.recallLabel.enabled,@"Live recall controls");
        captions=NO;
        [controls act:notch];
        NSCAssert(captions && [events.lastObject[0] integerValue]==Position && [events.lastObject[1] integerValue]==4,@"Select notch during capture");
        NSInteger duration=controls.duration.indexOfSelectedItem;
        [controls.duration selectItemAtIndex:2]; [controls changeRecall:controls.duration];
        NSCAssert(recallSeconds()==120,@"Live recall changes immediately");
        [controls.duration selectItemAtIndex:duration]; [controls changeRecall:controls.duration];
        NSCAssert(controls.previous.hidden && controls.next.hidden,@"No navigation arrows while live");
        NSCAssert(controls.history.enabled && !controls.clipButton.enabled,@"Freeze the first draft without exporting it");
        updateControls(YES,NO,NO,YES,YES,0,2,YES,3,YES);
        [controls act:controls.history];
        NSCAssert([events.lastObject[0] integerValue] == LookBack, @"Peek");
        updateControls(YES,NO,NO,YES,YES,0,2,YES,3,CanPause|Paused|CanRewind|CanAdvance);
        NSCAssert(controls.previous.enabled && controls.next.enabled,@"Step through captured speech");
        [controls act:controls.previous];
        NSCAssert([events.lastObject[0] integerValue] == PreviousCaption,@"Previous");
        [controls act:controls.next];
        NSCAssert([events.lastObject[0] integerValue] == NextCaption,@"Next");
        snap(controls.view,@"build/review.png");
        [controls act:controls.history];
        NSCAssert([events.lastObject[0] integerValue] == ReturnToLive, @"Resume");
        updateControls(YES,NO,NO,YES,YES,0,2,YES,3,CanPause|CanRewind);
        snap(controls.view,@"build/live.png");
        p.contentView = nil;
        preparePanel();
        [choice chooseSource:@"es"];
        choice.target = @"en";
        gc_preview(0,[speechCodes() indexOfObject:@"es"],true,false);
        NSCAssert([original.stringValue containsString:@"jueves"] && [translation.stringValue containsString:@"Thursday"],@"Spanish sample");
        NSCAssert([surface.languages isEqual:@"ES  →  EN"] && translation.alignment == NSTextAlignmentLeft,@"English translation layout");
        snap(surface,@"build/spanish-overlay.png");
        [choice chooseSource:@"ar"];
        choice.target = @"en";
        gc_preview(0,[speechCodes() indexOfObject:@"ar"],true,false);
        NSCAssert(original.alignment == NSTextAlignmentRight && translation.alignment == NSTextAlignmentLeft,@"Arabic to English");
        gc_hide();
        testStreaming();
        captions = NO;
        live = NO;
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.35]];
        showIsland();
        NSCAssert(!compactPanel.visible,@"No overlay when idle");
        live = YES;
        refreshDashboard();
        island.mode = @"System + mic";
        island.dual = YES;
        [island updateText:@"We can ship the update on Friday." microphone:NO];
        [island updateText:@"I’ll send Maya the release notes." microphone:YES];
        gc_show(UTF8(@"We can ship the update on Friday."),UTF8(@""),0,false,10,gc_now(),false,0,false);
        gc_show(UTF8(@"I’ll send Maya the release notes."),UTF8(@""),0,false,11,gc_now(),false,0,true);
        NSCAssert(!panel.visible && compactPanel.visible,@"Listening never opens captions by default");

        NSCAssert(NSEqualSizes(compactPanel.frame.size,NSMakeSize(48,2)) && compactPanel.ignoresMouseEvents,
                  @"Speech only shows a click-through hairline");
        NSCAssert(!compactPanel.canBecomeKeyWindow && !compactPanel.hasShadow,@"No focus or shadow");
        NSCAssert(!island.trackingAreas.count,@"No expansion on hover");
        snap(island,@"build/compact.png");
        NSButton *handleButton = notchHandle.contentView.subviews.firstObject;
        [handleButton performClick:nil];
        NSCAssert(island.expanded && !notchHandle.visible,@"Chevron opens the dashboard");
        [island layoutSubtreeIfNeeded];
        [island fitLeft:420 right:68];
        NSCAssert(NSWidth(compactPanel.frame)==island.cameraWidth+488,@"Free space beside a short app menu");
        snap(island,@"build/island.png");
        for (int i=0;i<48;i++) [island commitText:[NSString stringWithFormat:@"Review %d · The release checklist is ready for Friday.",i] microphone:i%2];
        NSArray *dialogue=@[@"Did the test build arrive?",@"Yes, the last two checks passed.",@"How does the smaller window look?",@"Both lines fit now.",@"When should we publish?",@"Let’s finish the review this afternoon."];
        for (NSUInteger i=0;i<dialogue.count;i++) [island commitText:dialogue[i] microphone:i%2];
        testNotchPointer=NSMakePoint(NSMidX(compactPanel.frame),NSMidY(compactPanel.frame));
        [island mouseEntered:NSEvent.new];
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.025]];
        NSCAssert(NSHeight(compactPanel.frame)==island.menuHeight,@"Fast flyby stays compact");
        [island mouseExited:NSEvent.new];
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.17]];
        NSCAssert(NSHeight(compactPanel.frame)==island.menuHeight,@"Exit cancels pending dwell");
        [island fitLeft:135 right:68];
        NSString *longLine=@"This sentence is long enough to overflow the narrow header and must only appear once.";
        [island commitText:longLine microphone:YES];
        [island updateText:longLine microphone:YES];
        testNotchPointer=NSMakePoint(NSMidX(compactPanel.frame),NSMidY(compactPanel.frame));
        [island mouseEntered:NSEvent.new];
        testNotchPointer.x+=45;
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.115]];
        NSCAssert(NSHeight(compactPanel.frame)==island.menuHeight,@"Moving across the notch restarts dwell");
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.115]];
        NSCAssert(NSHeight(compactPanel.frame)==island.menuHeight+66,@"Hover after dwell");
        NSTextView *scrollText=[island valueForKey:@"history"];
        NSCAssert([scrollText.string componentsSeparatedByString:longLine].count==2,@"One copy of long final");
        for (NSView *v in island.subviews) if ([v isKindOfClass:NSTextField.class])
            NSCAssert(![[(NSTextField *)v stringValue] isEqual:longLine],@"No repeated header");
        [island fitLeft:420 right:68];
        snap(island,@"build/hover.png");
        [island toggleHistory];
        [island mouseExited:NSEvent.new];
        NSCAssert(NSHeight(compactPanel.frame)==island.menuHeight+126,@"Pin eight lines");
        snap(island,@"build/dialogue.png");
        NSScrollView *recent=[island valueForKey:@"scroll"];
        NSCAssert(NSMinY(recent.contentView.bounds)>0,@"Review follows the tail");
        [recent.contentView scrollToPoint:NSMakePoint(0,20)];
        [island updateText:@"Test live update" microphone:YES];
        NSCAssert(NSMinY(recent.contentView.bounds)==20,@"Review stays scrolled up");
        [island toggleHistory];
        NSCAssert(NSHeight(compactPanel.frame)==island.menuHeight,@"Return to compact");
        [island fitLeft:135 right:68];
        CGFloat anchor=NSMaxX(compactPanel.frame);
        island.maximumLeft=670;
        NSEvent *(^dragEvent)(NSEventType,CGFloat,NSInteger)=^NSEvent *(NSEventType type,CGFloat x,NSInteger clicks) {
            return [NSEvent mouseEventWithType:type location:NSMakePoint(x,16) modifierFlags:0 timestamp:0
                windowNumber:compactPanel.windowNumber context:nil eventNumber:1 clickCount:clicks pressure:1];
        };
        [island mouseDown:dragEvent(NSEventTypeLeftMouseDown,6,1)];
        [island mouseDragged:dragEvent(NSEventTypeLeftMouseDragged,-319,1)];
        [island mouseUp:dragEvent(NSEventTypeLeftMouseUp,6,1)];
        NSCAssert(island.stripWidth==460 && NSMaxX(compactPanel.frame)==anchor,@"Manual drag passes measured room and pins right edge");
        [island fitLeft:125 right:68];
        NSCAssert(island.stripWidth==460,@"Menu measurements respect manual sizing");
        [island mouseDown:dragEvent(NSEventTypeLeftMouseDown,6,2)];
        NSCAssert(island.stripWidth==125,@"Double click restores automatic fitting");
        [island updateText:@"I’ll send Maya the release notes." microphone:YES];
        for (NSUInteger j=0;j<250;j++) {
            CGFloat width=80+(j*7)%410, right=j%69;
            [island fitLeft:width right:right];
            NSCAssert(NSWidth(compactPanel.frame)<=width+island.cameraWidth+right &&
                      NSMinY(compactPanel.frame)>=island.topEdge-island.menuHeight,@"Fit without stealing tabs or menus");
        }
        [island fitLeft:160 right:64];
        snap(island,@"build/narrow.png");
        [island fitLeft:420 right:68];
        [island mouseDown:[NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:0 context:nil eventNumber:1 clickCount:1 pressure:1]];
        [compactPanel resignKeyWindow];
        NSCAssert(island.expanded,@"Background and focus changes leave dashboard open");
        NSCAssert(NSHeight(compactPanel.frame)<=island.menuHeight,@"Keep the tab bar free");
        [island choose:(NSButton *)[island viewWithTag:1]];
        NSCAssert(island.expanded && captions,@"Captions toggle keeps dashboard pinned");
        [island choose:(NSButton *)[island viewWithTag:1]];
        NSCAssert(NSMaxY(compactPanel.frame)==island.topEdge && !compactPanel.ignoresMouseEvents,@"Island pinned at top");
        [compactPanel cancelOperation:nil];
        NSCAssert(!island.expanded && compactPanel.ignoresMouseEvents && NSEqualRects(compactPanel.frame,island.collapsed),@"Escape immediately restores pass-through");
        toggleDashboard();
        NSCAssert(island.expanded && compactPanel.canBecomeKeyWindow,@"Menu opens dashboard");
        [compactPanel cancelOperation:nil];
        NSCAssert(!compactPanel.keyWindow && compactPanel.visible && compactPanel.ignoresMouseEvents,@"No keyboard or mouse focus after closing");
        live = NO;
        refreshDashboard();
        NSCAssert(!compactPanel.visible,@"Stop hides line");
        toggleDashboard();
        NSCAssert(compactPanel.visible && island.expanded,@"Explicit dashboard while idle");
        [compactPanel cancelOperation:nil];
        NSCAssert(!compactPanel.visible,@"Idle dismissal hides everything");
        live = YES;
        refreshDashboard();
        toggleCaptions();
        NSCAssert(captionsEnabled() && compactPanel.visible && !island.expanded && compactPanel.ignoresMouseEvents,@"Enable independently");
        [events removeAllObjects];
        [compactPanel orderOut:nil];
        testWordIntervals();
        inputActivity[0] = inputActivity[1] = gc_now();
        testFastSpeech();
        inputActivity[0] = inputActivity[1] = gc_now();
        testToolbar();
        render(@"The design review is on Friday.",@"The notes are ready.",NO,4,YES);
        if (island.hasCutout) {
            NSCAssert(surface.ribbon && panel.ignoresMouseEvents && NSMinY(panel.frame)>=island.topEdge-island.menuHeight,@"Notch leaves tabs and pointer free");
            snap(surface,@"build/ribbon.png");
        }
        hideCaptionWindow();
        [choice chooseSource:@"en"];
        choice.target = @"he";
        for (NSUInteger layout = 0; layout < 4; layout++) {
            NSString *question = @"Could we move the meeting to Thursday?";
            render(question,@"",YES,layout,YES);
            CGFloat baseline = NSMinY(panel.frame)+NSMaxY(original.superview.frame);
            render(question,@"נוכל להעביר את הפגישה ליום חמישי?",NO,layout,YES);
            NSCAssert(NSMinY(panel.frame)+NSMaxY(original.superview.frame) == baseline, @"English moved");
            NSCAssert(translation.alignment == NSTextAlignmentRight, @"Hebrew alignment");
            NSCAssert(original.alignment == NSTextAlignmentLeft, @"English alignment");
            NSCAssert(!surface.docked && NSWidth(panel.frame)<=464,@"Independent compact captions");
            if (layout == 3) snap(panel.contentView,@"build/float.png");
            if (!layout) snap(panel.contentView,@"build/caption.png");
        }
        toggleCaptions();
        NSCAssert(!captionsEnabled() && live,@"Closing captions keeps listening");
        gc_hide();
        NSCAssert(!timeout, @"No timer after hiding");
        testPrivacy();
    }
}
