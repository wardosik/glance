#import "Surface.m"
#import "CaptionWords.h"
#import "CaptionStream.m"
#import "CaptionFlow.m"
#import "PanelMotion.m"
#import "Notch.m"
#import "Phrases.m"
#import "Host.m"
#import "Controls.m"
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
        NSCAssert([original.stringValue isEqual:@"Could we move"],@"First preview phrase");
        [previewStep fire];
        NSCAssert([original.stringValue isEqual:@"Could we move the meeting"],@"Second preview phrase");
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
    [panel sendEvent:[NSEvent eventWithCGEvent:cg]];
    CFRelease(cg);
}

static void testReviewExit(void) {
    [events removeAllObjects];
    reviewState = CanPause|Paused|ScrollReview;
    checkReviewExit(YES,1000);
    checkReviewExit(NO,1100);
    checkReviewExit(NO,3099);
    NSCAssert(!events.count && leftNotchAt==1100,@"Stay paused for two full seconds");
    checkReviewExit(YES,3100);
    checkReviewExit(YES,8000);
    NSCAssert(!leftNotchAt && !events.count,@"Hovering cancels the pending return");
    checkReviewExit(NO,9000);
    checkReviewExit(NO,10999);
    NSCAssert(!events.count,@"A second departure starts a fresh countdown");
    checkReviewExit(NO,11000);
    NSCAssert(events.count==1 && [events[0][0] integerValue]==ReviewExpired &&
              [events[0][1] integerValue]==9000,@"Return uses the latest departure");
    [events removeAllObjects];
    checkReviewExit(NO,15000);
    reviewState = CanPause|Paused;
    checkReviewExit(NO,17000);
    NSCAssert(!events.count && !leftNotchAt,@"Manual pause stays paused");
    reviewState = CanPause|CanRewind;
}

static void testFastSpeech(void) {
    testPhrases();
    testScroll();
    gc_show(UTF8(@"Budget of 5"),UTF8(@"תקציב של 5"),0,true,0,gc_now(),false,0);
    gc_show(UTF8(@"Budget of 5."),UTF8(@""),0,true,0,gc_now(),false,0);
    NSCAssert([translation.stringValue containsString:@"5"],@"Punctuation alone must not blink the translation");
    gc_show(UTF8(@"Budget of 50."),UTF8(@""),0,true,0,gc_now(),false,0);
    NSCAssert(!translation.stringValue.length,@"A changed number cannot leave stale Hebrew");
    gc_show(UTF8(@"Hello."),UTF8(@"שלום."),0,true,1,gc_now(),false,0);
    gc_show(UTF8(@"Hello."),UTF8(@""),0,true,2,gc_now(),false,0);
    NSCAssert(!translation.stringValue.length,@"New phrases never inherit a translation");
    gc_hide();
    NSString *a = @"We originally planned to launch on Monday,";
    NSString *he = @"במקור תכננו להשיק ביום שני,";
    NSString *b = @"but the client asked us to postpone it until Thursday.";
    uint64_t stamp = gc_now() - 6500;
    [events removeAllObjects];
    reviewState = CanPause|CanRewind;
    for (NSUInteger layout = 0; layout < 4; layout++) {
        gc_show(UTF8(a),UTF8(@""),layout,true,0,stamp,false,300);
        NSRect frame = panel.frame, first = original.superview.frame, second = translation.superview.frame;
        NSCAssert(advance.valid && !timeout,@"No silence timeout while another phrase is queued");
        [advance fire];
        NSCAssert([events.lastObject[0] integerValue] == AdvancePhrase,@"One-shot timer advances");
        [events removeAllObjects];
        gc_show(UTF8(a),UTF8(he),layout,true,0,stamp,false,500);
        NSCAssert(NSEqualRects(panel.frame,frame) && NSEqualRects(original.superview.frame,first),@"No translation reflow");
        gc_show(UTF8(b),UTF8(@""),layout,true,1,stamp+3500,false,0);
        NSCAssert(!advance && [original.stringValue isEqual:b] && !translation.stringValue.length,@"A fresh pair");
        NSCAssert(NSEqualRects(panel.frame,frame) && NSEqualRects(translation.superview.frame,second),@"Stable lanes");
        NSCAssert(panel.scrollEnabled == (layout == 0) && panel.ignoresMouseEvents == (layout==1 || layout==2),@"Only the notch takes scroll");
        if (!layout) {
            NSPoint center = NSMakePoint(NSMidX(frame),NSMidY(frame));
            revealMenuAt(center,0);
            NSCAssert(surface.showHint && !surface.revealMenu && liveButton.hidden,@"Hint on hover");
            NSCAssert(!copyButton.hidden,@"Recall on hover");
            snap(panel.contentView,@"build/recall.png");
            [copyButton performClick:nil];
            NSCAssert([events.lastObject[0] integerValue]==CopyRecent &&
                      [events.lastObject[1] integerValue]==recallSeconds()*1000,@"Copy the selected window");
            [events removeAllObjects];
            sendTick(1);
            NSCAssert(events.count==1 && [events[0][0] integerValue]==PreviousCaption && [events[0][1] integerValue]==1,@"Previous phrase");
            [events removeAllObjects];
            revealMenuAt(center,NSEventModifierFlagOption);
            NSCAssert(panel.ignoresMouseEvents && copyButton.hidden && !surface.showHint,@"Option passes through");
            revealMenuAt(center,0);
            NSCAssert(!panel.ignoresMouseEvents,@"Notch restored");
        }
        gc_show(UTF8(a),UTF8(he),layout,true,0,stamp,true,0);
        NSCAssert(!advance && !timeout && ![body.layer animationForKey:@"phrase"],@"Manual review holds still");
        NSCAssert(NSEqualRects(panel.frame,frame) && [original.stringValue isEqual:a] && [translation.stringValue isEqual:he],@"Review both lanes in place");
        if (!layout) {
            NSCAssert(!liveButton.hidden && surface.reviewing && surface.secondsBehind>=6,@"Time and catch-up control");
            snap(panel.contentView,@"build/phrase-review.png");
            testReviewExit();
            sendTick(-1);
            NSCAssert([events.lastObject[0] integerValue]==NextCaption,@"Next phrase");
            [liveButton performClick:nil];
            NSCAssert([events.lastObject[0] integerValue]==ReturnToLive,@"Live button");
            [events removeAllObjects];
        }
        gc_show(UTF8(b),UTF8(@"אבל הלקוח ביקש לדחות את ההשקה ליום חמישי."),layout,true,1,stamp+3500,false,0);
        NSCAssert(liveButton.hidden && timeout && !reading && opacityAt(original,@"client")==1,@"Return at full contrast");
        gc_show(UTF8(@"שלום לכולם"),UTF8(@""),layout,false,2,stamp,false,0);
        NSCAssert(original.alignment == NSTextAlignmentRight && !translation.stringValue.length,@"Hebrew source");
        gc_hide();
    }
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
        NSCAssert(([localNames(@{@"models":@[@{@"name":@"tiny"},@{@"name":@"remote:cloud"},
            @{@"name":@"alias",@"remote_host":@"elsewhere"}]}) isEqual:@[@"tiny"]]),@"Exclude remote models");
        prepareControls();
        NSCAssert(controls.sourceMenu.numberOfItems == 3 && controls.engine.numberOfItems == 3,@"Input and recognition choices");
        NSCAssert(!selectedModel(),@"Raw recall by default");
        [controls populateModels:@[@"tiny"]];
        [controls.models selectItemAtIndex:1];
        NSCAssert(gc_light() && !selectedModel(),@"Light cleanup is offline");
        [controls.models selectItemAtIndex:2];
        NSCAssert([selectedModel() isEqual:@"tiny"],@"Model picker");
        [controls.models selectItemAtIndex:0];
        NSWindow *p=[[NSWindow alloc] initWithContentRect:controls.view.bounds styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
        p.contentView=controls.view;
        updateControls(NO,NO,NO,YES,NO,0,2,YES,0,NO);
        NSCAssert([controls.languages.title isEqual:@"Spanish"] && [controls.targets.title isEqual:@"English"],@"Selected pair");
        NSCAssert([controls.targets indexOfItemWithRepresentedObject:@"es"] < 0,@"No same-language translation");
        snap(controls.view,@"build/controls.png");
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
        NSCAssert([controls.clipButton.title isEqual:@"Copy"], @"Restored copy label");
        [controls act:controls.clear];
        [controls act:controls.clear];
        NSCAssert(events.count == 1 && [events[0][0] integerValue] == Clear, @"Confirmed clear");
        updateControls(YES,NO,NO,YES,YES,0,2,YES,0,YES);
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
        live = YES;
        showIsland();
        [island expand:NO animated:NO];
        snap(island,@"build/compact.png");
        [island expand:YES animated:NO];
        [island layoutSubtreeIfNeeded];
        snap(island,@"build/island.png");
        NSCAssert(NSMaxY(compactPanel.frame)==NSMaxY(island.collapsed),@"Island pinned at top");
        [compactPanel orderOut:nil];
        testWordIntervals();
        testFastSpeech();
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
            if (!layout) {
                NSCAssert(surface.docked && panel.ignoresMouseEvents, @"Click-through camera mode");
                NSBezierPath *path = notchPath(surface.bounds);
                CGFloat top = NSHeight(surface.bounds);
                NSCAssert([path containsPoint:NSMakePoint(shoulder+2,top-2)], @"No shoulder gap");
                NSCAssert(![path containsPoint:NSMakePoint(shoulder+2,2)], @"Rounded base");
                if (cameraInset > 0) {
                    NSPoint topEdge = NSMakePoint(NSMidX(panel.frame),NSMaxY(panel.frame)-1);
                    revealMenuAt(topEdge,0);
                    NSCAssert(!surface.revealMenu, @"Hover preserves the black notch");
                    revealMenuAt(topEdge,NSEventModifierFlagOption);
                    NSCAssert(surface.revealMenu, @"Menu exposed");
                    snap(panel.contentView,@"build/menu-reveal.png");
                    revealMenuAt(topEdge,0);
                    NSCAssert(!surface.revealMenu, @"Wide notch restored");
                }
                snap(panel.contentView,@"build/caption.png");
            } else {
                NSCAssert(!surface.docked && !menuWatch, @"No camera strip away from notch");
                if (layout == 3) snap(panel.contentView,@"build/float.png");
            }
        }
        gc_hide();
        NSCAssert(!menuWatch && !timeout && !leftNotchAt, @"No timer after hiding");
    }
}
