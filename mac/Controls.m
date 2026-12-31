#import "Glance.h"
#import <ApplicationServices/ApplicationServices.h>
#import "History.h"
#import "Languages.h"
#import <QuartzCore/QuartzCore.h>

// One prompt for both choosing an input and starting with a saved choice.
// Permission alone never starts listening.
void requestMicrophone(void (^done)(BOOL)) {
    static NSMutableArray *waiting;
    if (waiting) { if (done) [waiting addObject:[done copy]]; return; }
    AVAuthorizationStatus status = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio];
    if (status == AVAuthorizationStatusAuthorized) { if (done) done(YES); return; }
    if (status == AVAuthorizationStatusNotDetermined) {
        waiting = NSMutableArray.array;
        if (done) [waiting addObject:[done copy]];
        [AVCaptureDevice requestAccessForMediaType:AVMediaTypeAudio completionHandler:^(BOOL granted) {
            dispatch_async(dispatch_get_main_queue(), ^{
                NSArray *callbacks = waiting;
                waiting = nil;
                for (void (^callback)(BOOL) in callbacks) callback(granted);
                if (!granted && useMicrophone()) requestMicrophone(nil);
            });
        }];
        return;
    }
    if (done) done(NO);
    NSAlert *alert = NSAlert.new;
    alert.messageText = @"Enable the microphone for Glance";
    alert.informativeText = @"Turn on Glance in Privacy & Security → Microphone, then start listening. You can also choose System audio to leave the microphone off.";
    [alert addButtonWithTitle:@"Open Microphone Settings"];
    [alert addButtonWithTitle:@"Cancel"];
    if ([alert runModal] == NSAlertFirstButtonReturn)
        [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone"]];
}

static NSColor *rgb(unsigned c) {
    return [NSColor colorWithSRGBRed:((c>>16)&255)/255. green:((c>>8)&255)/255. blue:(c&255)/255. alpha:1];
}

static NSBezierPath *roundBox(NSRect r, CGFloat radius) {
    return [NSBezierPath bezierPathWithRoundedRect:r xRadius:radius yRadius:radius];
}

static NSDictionary *typeStyle(CGFloat size, NSFontWeight weight, NSColor *ink) {
    return @{NSFontAttributeName:[NSFont systemFontOfSize:size weight:weight], NSForegroundColorAttributeName:ink};
}

// Let AppKit own focus, activation and accessibility. Match the two shortcut
// rows without embedding spacing or keyboard glyphs in their spoken labels.
@interface MenuAction : NSButton
@property(copy) NSString *shortcut, *symbol;
@property BOOL active, hovered, danger;
@property NSTrackingArea *hoverArea;
@end

@implementation MenuAction
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_hoverArea) [self removeTrackingArea:_hoverArea];
    _hoverArea = [[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited|NSTrackingActiveAlways|NSTrackingInVisibleRect
        owner:self userInfo:nil];
    [self addTrackingArea:_hoverArea];
}
- (void)mouseEntered:(NSEvent *)event { _hovered = YES; self.needsDisplay = YES; }
- (void)mouseExited:(NSEvent *)event { _hovered = NO; self.needsDisplay = YES; }
- (void)viewDidMoveToWindow { [super viewDidMoveToWindow]; _hovered = NO; }
- (void)drawRect:(NSRect)dirty {
    BOOL primary = self.tag == Toggle;
    BOOL workspace = self.action==@selector(openHistory:);
    BOOL history = self.tag == LookBack;
    BOOL nav = self.tag == PreviousCaption || self.tag == NextCaption;
    BOOL row = primary || history;
    BOOL hot = self.enabled && (_hovered || self.highlighted);
    NSColor *ink = rgb(!self.enabled ? 0x8c8d9a : primary ? 0x151426 : workspace ? 0x80f3cf :
        _danger ? 0xffaaa8 : history || self.tag == Preview ? 0xc4bfff : 0xe0e0e8);
    NSColor *fill = primary ? rgb(_active ? 0xffb3aa : 0xb9b3ff) :
        workspace ? rgb(0x19312e) : (history || nav) ? rgb(0x25252e) : _danger ? rgb(0x3c272b) : NSColor.clearColor;
    NSBezierPath *base = roundBox(self.bounds,primary ? 10 : 7);
    [fill setFill];
    [base fill];
    if (hot) {
        [[NSColor colorWithWhite:self.highlighted && primary ? 0 : 1 alpha:self.highlighted ? 0.14 : 0.075] setFill];
        [base fill];
    }
    CGFloat mid = NSMidY(self.bounds), size = primary ? 17 : 14;
    NSDictionary *style = typeStyle(primary ? 14 : 12, primary ? NSFontWeightSemibold : NSFontWeightMedium,ink);
    NSSize text = [self.title sizeWithAttributes:style];
    CGFloat x = row ? 13 : round((NSWidth(self.bounds)-size-(self.title.length ? text.width+6 : 0))/2);
    NSImageSymbolConfiguration *config = [NSImageSymbolConfiguration configurationWithPaletteColors:@[ink]];
    NSImage *image = [[NSImage imageWithSystemSymbolName:_symbol accessibilityDescription:nil]
                     imageWithSymbolConfiguration:config];
    CGFloat scale = size / MAX(1,MAX(image.size.width,image.size.height));
    NSSize fit = NSMakeSize(image.size.width*scale,image.size.height*scale);
    [image drawInRect:NSMakeRect(x+(size-fit.width)/2,mid-fit.height/2,fit.width,fit.height)];
    [self.title drawAtPoint:NSMakePoint(x+size+(row ? 10 : 6),round(mid-text.height/2)) withAttributes:style];
    if (_shortcut.length) {
        CGFloat right = NSWidth(self.bounds)-10;
        for (NSInteger i=_shortcut.length-1; i>=0; i--) {
            NSString *key = [_shortcut substringWithRange:NSMakeRange(i,1)];
            NSRect box = NSMakeRect(right-19,mid-10,19,20);
            [[ink colorWithAlphaComponent:primary ? 0.11 : 0.09] setFill];
            [roundBox(box,4) fill];
            NSDictionary *small = typeStyle(11,NSFontWeightMedium,ink);
            NSSize bounds = [key sizeWithAttributes:small];
            [key drawAtPoint:NSMakePoint(round(NSMidX(box)-bounds.width/2),round(mid-bounds.height/2)) withAttributes:small];
            right -= 22;
        }
    }
}
@end

@interface LayoutChoice : MenuAction
@property NSInteger location;
@end

@implementation LayoutChoice
- (BOOL)isFlipped { return NO; }
- (void)drawRect:(NSRect)dirty {
    BOOL on = self.state == NSControlStateValueOn;
    NSBezierPath *base = roundBox(NSInsetRect(self.bounds,.5,.5),10);
    [rgb(on ? 0x2c293f : self.hovered ? 0x26262d : 0x1d1e24) setFill];
    [base fill];
    [rgb(on ? 0xa79efc : self.hovered ? 0x505057 : 0x303139) setStroke];
    [base stroke];
    CGFloat mid = NSMidX(self.bounds);
    NSRect monitor = NSMakeRect(mid-22,29,44,27);
    [NSGraphicsContext saveGraphicsState];
    [roundBox(monitor,5) addClip];
    NSGradient *sky = [[NSGradient alloc] initWithStartingColor:rgb(on ? 0xb9b2ff : 0x858599)
                                                   endingColor:rgb(on ? 0x514984 : 0x434455)];
    [sky drawInRect:monitor angle:90];
    for (NSInteger i=0; i<2; i++) {
        NSBezierPath *ridge = NSBezierPath.bezierPath;
        [ridge moveToPoint:NSMakePoint(mid-22,29)];
        [ridge lineToPoint:NSMakePoint(mid-22,45-6*i)];
        [ridge lineToPoint:NSMakePoint(mid+6-13*i,35-4*i)];
        [ridge lineToPoint:NSMakePoint(mid+22,48-8*i)];
        [ridge lineToPoint:NSMakePoint(mid+22,29)];
        [rgb(i ? 0x28283b : (on ? 0x655c97 : 0x555568)) setFill];
        [ridge fill];
    }
    CGFloat y[] = {47,31,43,37,52};
    CGFloat x = mid - (self.location == 3 ? 6 : 12);
    [NSColor.blackColor setFill];
    [roundBox(NSMakeRect(x,y[_location],24,_location ? 7 : 13),3) fill];
    [rgb(0xe2dfff) setFill];
    [roundBox(NSMakeRect(x+4,y[_location]+3,16,1.5),.75) fill];
    [NSGraphicsContext restoreGraphicsState];
    NSDictionary *attrs = typeStyle(11,NSFontWeightMedium,rgb(on ? 0xe3deff : 0xbfc0cc));
    [self.title drawAtPoint:NSMakePoint(round(mid-[self.title sizeWithAttributes:attrs].width/2),8) withAttributes:attrs];
    if (self.highlighted) { [[NSColor colorWithWhite:1 alpha:0.1] setFill]; [base fill]; }
}
@end

static NSPopover *popover;
@interface Controls : NSViewController
@property BOOL compact;
@property MenuAction *settings, *quit;
@property NSArray *expandedFrames;
@property MenuAction *captionToggle, *start, *sample, *clipButton, *save, *clear;
@property MenuAction *history, *previous, *next;
@property NSTextField *note, *summary, *translationLabel;
@property NSSwitch *translate;
@property NSPopUpButton *languages, *targets, *engine;
@property NSSegmentedControl *sourceMenu;
@property NSSlider *opacity;
@property NSTextField *opacityText;
@property LanguageDownload *liveDownload;
@property NSString *pendingTarget;
@property NSTimer *liveProgress;
@property BOOL recording;
@property NSNumber *pendingInput, *proposedInput;
@property NSPopUpButton *duration, *models;
@property NSPopUpButton *rolling;
@property MenuAction *recallLabel;
@property NSButton *shortcutButton;
@property id shortcutMonitor;
@property(weak) NSPopUpButton *mirror;
@property LanguageDownload *download;
@property NSTimer *progressTimer;
@property NSString *downloadError, *menuSource, *idleNote, *idleShortcut;
@property NSArray *downloading;
@property NSMutableArray<LayoutChoice *> *placements;
@property NSTimer *clearTimer, *feedbackTimer;
@end

@implementation Controls
- (NSTextField *)text:(NSString *)label frame:(NSRect)frame size:(CGFloat)size color:(unsigned)c {
    NSTextField *t = [NSTextField labelWithString:label];
    t.font = [NSFont systemFontOfSize:size weight:NSFontWeightMedium];
    t.textColor = rgb(c);
    t.frame = frame;
    [self.view addSubview:t];
    return t;
}
- (MenuAction *)button:(NSString *)text symbol:(NSString *)symbol frame:(NSRect)frame action:(Action)action {
    MenuAction *b = [MenuAction new];
    b.target = self;
    b.action = @selector(act:);
    b.title = text;
    b.symbol = symbol;
    b.tag = action;
    b.frame = frame;
    b.bordered = NO;
    [self.view addSubview:b];
    return b;
}
- (void)divider:(CGFloat)y {
    NSBox *box = [[NSBox alloc] initWithFrame:NSMakeRect(18,y,318,1)];
    box.boxType = NSBoxCustom;
    box.borderWidth = 0;
    box.fillColor = rgb(0x2b2b32);
    [self.view addSubview:box];
}
- (void)loadView {
    self.view = [[NSView alloc] initWithFrame:NSMakeRect(0,0,354,692)];
    self.view.wantsLayer = YES;
    self.view.layer.backgroundColor = rgb(0x15151a).CGColor;
    self.view.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    NSImageView *icon = [NSImageView imageViewWithImage:NSApp.applicationIconImage];
    icon.frame = NSMakeRect(15,635,42,42);
    [self.view addSubview:icon];
    [self text:@"Glance" frame:NSMakeRect(63,656,125,19) size:15 color:0xf3f3f6];
    _note = [self text:@"" frame:NSMakeRect(63,638,145,16) size:11 color:0xadadba];
    _quit = [self button:@"Quit" symbol:@"power" frame:NSMakeRect(278,641,62,30) action:Quit];
    _quit.danger = YES;
    _quit.toolTip = @"Stop listening and quit Glance immediately";
    [_quit setAccessibilityLabel:_quit.toolTip];
    MenuAction *dashboard = [self button:@"" symbol:@"rectangle.topthird.inset.filled" frame:NSMakeRect(208,640,32,32) action:Quit];
    dashboard.action = @selector(openDashboard:);
    dashboard.toolTip = @"Show or hide notch controls";
    [dashboard setAccessibilityLabel:dashboard.toolTip];
    _settings = [self button:@"" symbol:@"slider.horizontal.3" frame:NSMakeRect(242,640,32,32) action:Quit];
    _settings.action = @selector(openHistory:);
    [_settings setAccessibilityLabel:@"Transcript library"];
    _start = [self button:@"Start listening" symbol:@"waveform" frame:NSMakeRect(18,543,318,39) action:Toggle];
    _captionToggle = [self button:@"Add live captions" symbol:@"captions.bubble" frame:NSMakeRect(12,506,192,32) action:Preview];
    _captionToggle.action = @selector(toggleWindow:);
    _sample = [self button:@"Preview" symbol:@"eye" frame:NSMakeRect(246,508,90,28) action:Preview];
    _placements = NSMutableArray.array;
    const NSUInteger order[] = {1,2,3,4};
    for (NSUInteger i=0; i<sizeof(order)/sizeof(order[0]); i++) {
        LayoutChoice *b = [LayoutChoice new];
        b.location = order[i];
        b.title = @[@"",@"Bottom",@"Top",@"Floating",@"Notch"][b.location];
        b.tag = Position;
        b.target = self;
        b.action = @selector(act:);
        b.bordered = NO;
        b.frame = NSMakeRect(18+81*i,337,75,67);
        [b setAccessibilityLabel:b.title];
        [b setAccessibilityRole:NSAccessibilityRadioButtonRole];
        [self.view addSubview:b];
        [_placements addObject:b];
    }
    [self divider:414];
    [self text:@"Spoken language" frame:NSMakeRect(16,304,132,18) size:13 color:0xe1e2e9];
    _translationLabel = [self text:@"Translate to" frame:NSMakeRect(16,478,104,18) size:13 color:0xe1e2e9];
    _languages = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(144,299,194,28)];
    _targets = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(116,473,169,28)];
    for (NSPopUpButton *menu in @[_languages,_targets]) {
        menu.tag = Language;
        menu.target = self;
        menu.action = @selector(act:);
        menu.font = [NSFont systemFontOfSize:12];
        [self.view addSubview:menu];
    }
    [_languages setAccessibilityLabel:@"Spoken language"];
    [_targets setAccessibilityLabel:@"Translation language"];
    [self fillMenu:_languages codes:speechCodes()];
    _translate = [[NSSwitch alloc] initWithFrame:NSMakeRect(296,475,40,25)];
    _translate.controlSize = NSControlSizeSmall;
    _translate.tag = Translate;
    _translate.target = self;
    _translate.action = @selector(act:);
    [_translate setAccessibilityLabel:@"Show translation"];
    [self.view addSubview:_translate];
    _sourceMenu = [NSSegmentedControl segmentedControlWithLabels:@[@"System",@"Microphone",@"Both"]
        trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(changeInput:)];
    _sourceMenu.frame = NSMakeRect(15,588,324,33);
    _sourceMenu.segmentDistribution = NSSegmentDistributionFillProportionally;
    _sourceMenu.selectedSegment = bothInputs() ? 2 : useMicrophone();
    _sourceMenu.selectedSegmentBezelColor = rgb(0x524884);
    [_sourceMenu setAccessibilityLabel:@"Audio input"];
    NSArray *symbols = @[@"speaker.wave.2",@"mic",@"waveform"];
    for (NSInteger i=0;i<3;i++) {
        [_sourceMenu setImage:[NSImage imageWithSystemSymbolName:symbols[i] accessibilityDescription:nil] forSegment:i];
        [_sourceMenu setImageScaling:NSImageScaleProportionallyDown forSegment:i];
    }
    [_sourceMenu setToolTip:@"System audio and microphone" forSegment:2];
    [self.view addSubview:_sourceMenu];
    [self text:@"Background" frame:NSMakeRect(16,442,98,18) size:13 color:0xe1e2e9];
    _opacity = [NSSlider sliderWithValue:94 minValue:0 maxValue:100 target:self action:@selector(adjustOpacity:)];
    _opacity.frame = NSMakeRect(117,440,156,22);
    _opacity.continuous = YES;
    [_opacity setAccessibilityLabel:@"Caption background opacity"];
    [self.view addSubview:_opacity];
    _opacityText = [self text:@"" frame:NSMakeRect(277,442,60,18) size:12 color:0xbcb6ff];
    _opacityText.alignment = NSTextAlignmentRight;
    [self text:@"Recognition" frame:NSMakeRect(16,253,128,18) size:13 color:0xe1e2e9];
    _engine = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(144,248,194,28)];
    [_engine addItemsWithTitles:@[@"Efficient · Full quality", @"Fast · Full quality"]];
    _engine.font = [NSFont systemFontOfSize:12];
    [_engine selectItemAtIndex:[NSUserDefaults.standardUserDefaults integerForKey:@"DecoderMode"]==1 ? 1 : 0];
    [_engine setAccessibilityLabel:@"Recognition mode"];
    _engine.toolTip = @"Same full decoder in every mode. Efficient uses one decoder thread. Fast uses three unless Low Power Mode is on.";
    _engine.target = self;
    _engine.action = @selector(changeEngine:);
    [self.view addSubview:_engine];
    [self text:@"Insert format" frame:NSMakeRect(16,215,128,18) size:13 color:0xe1e2e9];
    _models = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(144,210,194,28)];
    _models.font = [NSFont systemFontOfSize:12];
    [_models setAccessibilityLabel:@"Format inserted text"];
    _models.toolTip = @"Applies only to Insert last. Your original transcript stays intact.";
    _models.target = self;
    _models.action = @selector(changeModel:);
    [self.view addSubview:_models];
    [self populateModels:@[]];
    _recallLabel = [self button:@"Insert last" symbol:@"text.insert" frame:NSMakeRect(12,168,99,32) action:Recall];
    _recallLabel.action=@selector(insertRecent:);
    _recallLabel.toolTip=@"Insert recent speech at the cursor. Both uses microphone words only.";
    _shortcutButton=[NSButton buttonWithTitle:recallShortcut() target:self action:@selector(recordShortcut:)];
    _shortcutButton.frame=NSMakeRect(244,168,96,32);
    _shortcutButton.toolTip=@"Click to change shortcut. Press Escape to cancel.";
    [_shortcutButton setAccessibilityLabel:@"Change insert shortcut"];
    [self.view addSubview:_shortcutButton];
    _duration = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(109,171,133,28)];
    [_duration addItemsWithTitles:@[@"30 seconds",@"1 minute",@"2 minutes"]];
    [_duration selectItemAtIndex:recallSeconds()/60];
    _duration.font = [NSFont systemFontOfSize:12];
    [_duration setAccessibilityLabel:@"Insert recent speech at cursor"];
    _duration.target = self;
    _duration.action = @selector(changeRecall:);
    [self.view addSubview:_duration];
    [self text:@"History" frame:NSMakeRect(16,143,118,18) size:13 color:0xe1e2e9];
    _rolling = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(144,137,194,28)];
    [_rolling addItemsWithTitles:@[@"Session · In memory", @"Rolling · Clear on stop", @"Until deleted · Encrypted"]];
    _rolling.font = [NSFont systemFontOfSize:12];
    [_rolling setAccessibilityLabel:@"History retention"];
    _rolling.target = self;
    _rolling.action = @selector(changeRecall:);
    [_rolling selectItemAtIndex:historyMode()];
    _rolling.toolTip = historyNotice();
    [self.view addSubview:_rolling];
    _previous = [self button:@"Back" symbol:@"chevron.left" frame:NSMakeRect(16,96,83,35) action:PreviousCaption];
    _previous.toolTip = @"Previous phrase";
    [_previous setAccessibilityLabel:_previous.toolTip];
    _history = [self button:@"Review captions" symbol:@"pause.fill" frame:NSMakeRect(104,96,146,35) action:LookBack];
    _next = [self button:@"Next" symbol:@"chevron.right" frame:NSMakeRect(255,96,83,35) action:NextCaption];
    _next.toolTip = @"Next phrase";
    [_next setAccessibilityLabel:_next.toolTip];
    [self divider:79];
    _summary = [self text:@"" frame:NSMakeRect(16,51,315,17) size:11 color:0xadadba];
    _clipButton = [self button:@"Copy all" symbol:@"doc.on.doc" frame:NSMakeRect(10,12,94,30) action:CopyText];
    _save = [self button:@"Save TXT…" symbol:@"square.and.arrow.down" frame:NSMakeRect(113,12,122,30) action:SaveText];
    _clear = [self button:@"Clear" symbol:@"trash" frame:NSMakeRect(252,12,92,30) action:Clear];
    NSMutableArray *frames = NSMutableArray.array;
    for (NSView *v in self.view.subviews) [frames addObject:[NSValue valueWithRect:v.frame]];
    _expandedFrames = frames;
}
- (void)changeSize:(id)sender {
    _compact = !_compact;
    _settings.symbol = _compact ? @"slider.horizontal.3" : @"arrow.backward";
    _settings.toolTip = _compact ? @"Transcript library" : @"Return to library";
    [_settings setAccessibilityLabel:_settings.toolTip];
    _settings.needsDisplay = YES;
    NSSize size = NSMakeSize(354,_compact ? 386 : 692);
    self.view.frame = NSMakeRect(0,0,size.width,size.height);
    [self.view.subviews enumerateObjectsUsingBlock:^(NSView *v,NSUInteger i,BOOL *stop) {
        NSRect frame = [self.expandedFrames[i] rectValue];
        CGFloat y = NSMinY(frame);
        v.hidden = self.compact && y>79 && y<=414;
        if (y>=414) frame.origin.y += self.compact ? -306 : 0;

        if ([v.identifier isEqual:@"workspace"]) frame.origin.y=87;
        if (self.compact && (v==self.duration || v==self.shortcutButton || v==self.recallLabel)) {
            v.hidden=NO;
            frame.origin.y=y-80;
        }
        v.frame = frame;
    }];
    popover.contentSize = size;
    [self reviewLayout];
}
- (void)reviewLayout {
    BOOL reviewing = _history.active;
    _previous.hidden = _next.hidden = !reviewing || _compact;
    _history.hidden = _compact || !_history.enabled;
    _history.frame = reviewing ? NSMakeRect(104,96,146,35) : NSMakeRect(16,96,322,35);
    _history.shortcut = @"";
}
- (void)adjustOpacity:(NSSlider *)slider { setCaptionOpacity(slider.doubleValue/100.); }
- (void)openDashboard:(id)sender {
    [popover performClose:nil];
    toggleDashboard();
}
- (void)toggleWindow:(id)sender { toggleCaptions(); }
- (void)openHistory:(id)sender {
    [popover performClose:nil];
    if (!_compact) [self changeSize:nil];
    showWorkspace();
}
- (void)insertRecent:(id)sender {
    if (!_recording) { dismissControls(); openInsertSettings(); return; }
    recallFromMenu();
}
- (void)stopRecordingShortcut {
    if (_shortcutMonitor) [NSEvent removeMonitor:_shortcutMonitor];
    _shortcutMonitor=nil;
    _shortcutButton.title=recallShortcut();
}
- (void)recordShortcut:(id)sender {
    if (_shortcutMonitor) { [self stopRecordingShortcut]; return; }
    _shortcutButton.title=@"Press keys…";
    __weak Controls *weak=self;
    _shortcutMonitor=[NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown handler:^NSEvent *(NSEvent *e) {
        Controls *c=weak;
        if (e.keyCode==53 || changeShortcut(e)) [c stopRecordingShortcut];
        else {
            c.shortcutButton.title=@"Try again";
            c.summary.stringValue=@"Use ⌘, ⌃ or ⌥ plus a free key, or a function key.";
        }
        return nil;
    }];
}
- (void)syncModels {
    if (!_mirror) return;
    _mirror.menu=_models.menu.copy;
    [_mirror selectItemAtIndex:_models.indexOfSelectedItem];
    _mirror.enabled=_models.enabled;
}
- (void)populateModels:(NSArray *)names {
    [_models removeAllItems];
    [_models addItemWithTitle:@"Verbatim · No cleanup"];
    [_models addItemWithTitle:@"Light · No model"];
    _models.lastItem.tag = 2;
    _models.lastItem.toolTip = @"Tidy punctuation and spacing, plus basic English capitalization and contractions. No model required.";
    BOOL installed=modelInstalled();
    [_models addItemWithTitle:installed ? @"Qwen 0.5B · Local" : @"Download Qwen · 429 MB…"];
    _models.lastItem.tag=installed ? 4 : 3;
    if (installed) _models.lastItem.representedObject=@"Qwen 0.5B";
    BOOL ready=whisperInstalled();
    [_models addItemWithTitle:ready ? @"Whisper · English" : @"Get Whisper · 488 MB…"];
    _models.lastItem.tag=ready ? 5 : 6;
    _models.lastItem.toolTip=@"Recheck recent English speech on insert. Uses a temporary audio buffer in memory while listening in English.";
    [_models selectItemAtIndex:ready && [NSUserDefaults.standardUserDefaults boolForKey:@"UseWhisper"] ? 3 : installed && [NSUserDefaults.standardUserDefaults boolForKey:@"LocalQwen"] ? 2 :
        [NSUserDefaults.standardUserDefaults boolForKey:@"LightCleanup"] ? 1 : 0];
    [self syncModels];
}
- (void)changeModel:(NSPopUpButton *)sender {
    NSInteger tag=sender.selectedItem.tag;
    BOOL whisper=tag==5 || tag==6;
    if (whisper && ![NSUserDefaults.standardUserDefaults boolForKey:@"UseWhisper"]) {
        NSAlert *a=NSAlert.new;
        a.messageText=@"Recheck English speech on insert?";
        a.informativeText=@"Whisper Small uses the last 30–120 seconds of audio in memory while listening in English. Both inputs uses only the mic. Stop clears the buffer. Live captions and saved text stay unchanged. Other languages use the live transcript.";
        [a addButtonWithTitle:@"Cancel"]; [a addButtonWithTitle:tag==6 ? @"Download 488 MB & enable" : @"Enable"];
        if ([a runModal]!=NSAlertSecondButtonReturn) { [self populateModels:@[]]; return; }
    }
    if (tag!=3 && tag!=6) {
        [_models selectItemAtIndex:sender.indexOfSelectedItem];
        [NSUserDefaults.standardUserDefaults setBool:tag==2 forKey:@"LightCleanup"];
        [NSUserDefaults.standardUserDefaults setBool:tag==4 forKey:@"LocalQwen"];
        [NSUserDefaults.standardUserDefaults setBool:whisper forKey:@"UseWhisper"];
        refreshWhisper();
        [self syncModels];
        return;
    }
    [_models selectItemAtIndex:sender.indexOfSelectedItem];
    _models.selectedItem.title=@"Downloading…";
    _models.enabled=NO;
    [self syncModels];
    installInsertModel(whisper,^(NSString *error){
        self.models.enabled=YES;
        if (!error) {
            [NSUserDefaults.standardUserDefaults setBool:!whisper forKey:@"LocalQwen"];
            [NSUserDefaults.standardUserDefaults setBool:whisper forKey:@"UseWhisper"];
            refreshWhisper();
        }
        [self populateModels:@[]];
        if (error) { NSAlert *a=NSAlert.new; a.messageText=error; [a runModal]; }
        else noteActivity(whisper ? @"Whisper ready on this Mac" : @"Qwen ready on this Mac");
    });
}
- (void)changeRecall:(id)sender {
    NSInteger seconds[] = {30,60,120};
    [NSUserDefaults.standardUserDefaults setInteger:seconds[_duration.indexOfSelectedItem] forKey:@"RecallSeconds"];
    if (sender==_duration) { refreshWhisper(); return; }
    if (sender == _rolling && _rolling.indexOfSelectedItem == 2 && historyMode()!=2) {
        NSAlert *a = NSAlert.new;
        a.messageText = @"Save encrypted transcripts on this Mac?";
        a.informativeText = @"Future final text and input labels will be encrypted with a Keychain key. Timestamps remain visible on disk. Text stays until you delete it. No audio files are kept. Changing modes does not erase prior history.";
        [a addButtonWithTitle:@"Cancel"];
        [a addButtonWithTitle:@"Enable history"];
        if ([a runModal]!=NSAlertSecondButtonReturn) { [_rolling selectItemAtIndex:historyMode()]; return; }
    }
    if (_rolling.indexOfSelectedItem==1 && textFolder().length) setTextFolder(nil);
    [NSUserDefaults.standardUserDefaults setInteger:_rolling.indexOfSelectedItem forKey:@"HistoryMode"];
    _rolling.toolTip = historyNotice();
    historyChanged();
    refreshDashboard();
}
- (void)showSwitchConfirmation {
    _start.title = _proposedInput ? [@"Stop & switch to " stringByAppendingString:
        [_sourceMenu labelForSegment:_proposedInput.integerValue]] : @"Stop listening";
    _start.needsDisplay = YES;
}
- (void)changeInput:(NSSegmentedControl *)sender {
    NSInteger selected = sender.selectedSegment;
    if (_recording) {
        sender.selectedSegment = bothInputs() ? 2 : useMicrophone();
        // Confirm on the existing Stop button. A modal alert over a
        // transient popover can hide the controls or stall the event pump.
        _proposedInput = selected==sender.selectedSegment ? nil : @(selected);
        [self showSwitchConfirmation];
        return;
    }
    [NSUserDefaults.standardUserDefaults setInteger:selected forKey:@"Microphone"];
    refreshDashboard();
    _idleNote = @"Listening off";
    [self refreshDownload];
    if (selected) requestMicrophone(nil);
}
- (void)changeEngine:(NSPopUpButton *)sender {
    [NSUserDefaults.standardUserDefaults setInteger:sender.indexOfSelectedItem forKey:@"DecoderMode"];
}
- (void)fillMenu:(NSPopUpButton *)menu codes:(NSArray *)codes {
    [menu removeAllItems];
    BOOL spoken = menu == _languages;
    NSArray *quick = spoken ? @[@"en",@"zh-Hans",@"hi",@"es",@"ar",@"fr",@"auto"] : @[@"en",@"zh",@"hi",@"es",@"ar",@"fr"];
    NSMutableArray *rest = codes.mutableCopy;
    [rest removeObjectsInArray:quick];
    for (NSArray *section in @[quick,rest]) {
        if (section == rest) [menu.menu addItem:NSMenuItem.separatorItem];
        for (NSString *code in section) {
            if (section == quick && ![codes containsObject:code]) continue;
            [menu addItemWithTitle:spoken ? speechName(code) : targetNames()[code]];
            menu.lastItem.representedObject = code;
        }
    }
}

- (void)showChoice {
    LanguageChoice *choice = LanguageChoice.current;
    if (![_menuSource isEqual:choice.source]) {
        _menuSource = choice.source;
        [self fillMenu:_targets codes:choice.targets];
        [_languages selectItemAtIndex:[_languages indexOfItemWithRepresentedObject:choice.source]];
    }
    [_targets selectItemAtIndex:[_targets indexOfItemWithRepresentedObject:_pendingTarget ?: choice.target]];
    _translate.state = _pendingTarget || choice.enabled;
    _translationLabel.stringValue = _pendingTarget ? @"Loading…" : @"Translate to";
    _translationLabel.textColor = rgb(choice.enabled ? 0xe1e2e9 : 0xadadba);
    _targets.toolTip = _targets.enabled ? targetNames()[choice.target] : @"Stop listening to change the translation language.";
}

- (void)refreshDownload {
    if (!_languages.enabled) return;
    BOOL ready = languagesReady();
    _start.active = NO;
    _start.title = _download ? @"Cancel download" : _downloadError ? @"Retry download" :
                   ready ? @"Start listening" : @"Download language packs";
    _start.symbol = _download ? @"xmark.circle" : ready ? @"waveform" : @"arrow.down.circle";
    _start.shortcut = ready ? _idleShortcut : @"";
    _start.needsDisplay = YES;
    _note.toolTip = _downloadError;
    LanguageChoice *choice = LanguageChoice.current;
    BOOL pivot = choice.enabled && (translationRoute(choice.source,choice.target).count == 2 ||
        ([choice.source isEqual:@"auto"] && translationRoute(@"he",choice.target).count == 2));
    _note.stringValue = _download ? _download.status : _downloadError ? @"Download failed · Hover for details" :
        !ready ? @"Off · Download required" : pivot ? @"Off · Via English" : _idleNote;
}

- (void)cancelDownload {
    [_download cancel];
    _download = nil;
    _downloadError = nil;
    [_progressTimer invalidate];
    _progressTimer = nil;
}

- (void)fetchSelection {
    NSArray *packs = LanguageChoice.current.packs;
    if (_download && packs.count >= _downloading.count &&
        [[packs subarrayWithRange:NSMakeRange(0,_downloading.count)] isEqual:_downloading]) return;
    [self cancelDownload];
    if (!languagesReady()) {
        noteActivity(@"Requested language files from Hugging Face");
        _downloading = packs;
        _download = LanguageDownload.new;
        [_download start:packs completion:^(NSString *error) {
            [self cancelDownload];
            self.downloadError = error;
            if (!error && ![packs isEqual:LanguageChoice.current.packs]) [self fetchSelection];
            else [self refreshDownload];
        }];
        _progressTimer = [NSTimer scheduledTimerWithTimeInterval:.2 repeats:YES block:^(NSTimer *timer){
            [self refreshDownload];
        }];
    }
    [self refreshDownload];
}

- (void)cancelClear {
    [_clearTimer invalidate];
    _clearTimer = nil;
    _clear.danger = NO;
    _clear.title = @"Clear";
    _clear.toolTip = @"Clear transcript";
}
- (void)viewDidDisappear {
    [super viewDidDisappear];
    if (_proposedInput) {
        _proposedInput = nil;
        if (_recording) [self showSwitchConfirmation];
    }
    [self stopRecordingShortcut];
    [self cancelClear];
}
- (void)cancelLiveDownload {
    [_liveDownload cancel];
    _liveDownload = nil;
    _pendingTarget = nil;
    [_liveProgress invalidate];
    _liveProgress = nil;
}
- (void)applyTranslation:(NSString *)target enabled:(BOOL)enabled {
    LanguageChoice *choice = LanguageChoice.current;
    [self cancelLiveDownload];
    choice.target = target;
    choice.enabled = enabled;
    [choice save];
    [self showChoice];
    _translate.toolTip = @"Translate live captions on this Mac";
    post(Translate,0,nil);
}
- (void)translateWhileLive:(NSControl *)sender {
    LanguageChoice *choice = LanguageChoice.current;
    NSString *target = _targets.selectedItem.representedObject;
    BOOL enable = sender == _targets || _translate.state == NSControlStateValueOn;
    [self cancelLiveDownload];
    if (!enable) { [self applyTranslation:choice.target enabled:NO]; return; }
    NSArray *packs = requiredPacks(choice.source,target);
    BOOL missing = NO;
    for (NSString *pack in packs) if (!packInstalled(pack)) missing = YES;
    if (!missing) { [self applyTranslation:target enabled:YES]; return; }
    _pendingTarget = target;
    [self showChoice];
    _translate.toolTip = @"Turn off to cancel the language download";
    _liveDownload = LanguageDownload.new;
    noteActivity(@"Requested translation files from Hugging Face");
    [_liveDownload start:packs completion:^(NSString *error) {
        if (!self.recording || ![target isEqual:self.pendingTarget]) return;
        if (error) {
            [self cancelLiveDownload];
            [self showChoice];
            self.translationLabel.stringValue = @"Retry ↗";
            self.translate.toolTip = error;
            self.translationLabel.toolTip = error;
            return;
        }
        [self applyTranslation:target enabled:YES];
    }];
    _liveProgress = [NSTimer scheduledTimerWithTimeInterval:.4 repeats:YES block:^(NSTimer *timer) {
        self.translationLabel.stringValue = self.liveDownload.status;
    }];
}
- (void)act:(NSControl *)control {
    NSUInteger kind = control.tag;
    if (kind == Toggle && _recording && _proposedInput) {
        _pendingInput = _proposedInput;
        _proposedInput = nil;
    }
    if (kind == Toggle && _download) {
        [self cancelDownload];
        [self refreshDownload];
        return;
    }
    if (kind == Toggle && _languages.enabled && !languagesReady()) {
        [self fetchSelection];
        return;
    }
    if (kind == Language || kind == Translate) {
        if (_recording) { [self translateWhileLive:control]; return; }
        LanguageChoice *choice = LanguageChoice.current;
        if (control == _languages) [choice chooseSource:_languages.selectedItem.representedObject];
        else if (control == _targets) {
            choice.target = _targets.selectedItem.representedObject;
            choice.enabled = YES;
        } else choice.enabled = _translate.state == NSControlStateValueOn;
        [choice save];
        [self showChoice];
        if (_languages.enabled) {
            [self fetchSelection];
            post(Language,[speechCodes() indexOfObject:choice.source],nil);
        } else post(Translate,0,nil);
        return;
    }
    if (kind==Position && _recording && (!captionsEnabled() || ((LayoutChoice *)control).location==4)) enablePlacementCaptions();
    if (kind == Quit) { [NSApp terminate:nil]; return; }
    if (kind == LookBack && _history.active) kind = ReturnToLive;
    if (kind == Clear && !_clearTimer) {
        _clear.danger = YES;
        _clear.title = @"Clear?";
        _clear.toolTip = @"Click again to remove this transcript from memory.";
        _clearTimer = [NSTimer scheduledTimerWithTimeInterval:3 repeats:NO block:^(NSTimer *timer){ [self cancelClear]; }];
        return;
    }
    [self cancelClear];
    NSUInteger arg = kind == Position ? ((LayoutChoice *)control).location : 0;
    if (kind == Toggle || kind == SaveText) [popover performClose:nil];
    post(kind,arg,nil);
}
@end

static Controls *controls;
void connectCleanupMenu(NSPopUpButton *menu) {
    controls.mirror=menu; menu.target=controls; menu.action=@selector(changeModel:);
    [controls syncModels];
}
bool gc_light(void) { return controls.models.selectedItem.tag == 2; }
NSString *selectedModel(void) { return controls.models.selectedItem.representedObject; }

BOOL languagesReady(void) {
    if (controls.download) return NO;
    for (NSString *pack in LanguageChoice.current.packs) if (!packInstalled(pack)) return NO;
    return YES;
}

void downloadLanguages(NSButton *anchor) {
    if (!popover.shown) showControls(anchor);
    if (!controls.download) [controls fetchSelection];
}

void confirmCopy(void) {
    [controls.feedbackTimer invalidate];
    controls.clipButton.symbol = @"checkmark";
    controls.clipButton.title = @"Copied";
    controls.feedbackTimer = [NSTimer scheduledTimerWithTimeInterval:1.5 repeats:NO block:^(NSTimer *timer){
        controls.clipButton.symbol = @"doc.on.doc";
        controls.clipButton.title = @"Copy all";
    }];
}

void prepareControls(void) {
    controls = [Controls new];
    popover = NSPopover.new;
    popover.contentViewController = controls;
    popover.behavior = NSPopoverBehaviorTransient;
    popover.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    [controls loadViewIfNeeded];
    [controls changeSize:nil];
}

BOOL controlsVisible(void) { return popover.shown; }
void dismissControls(void) { popover.animates=NO; [popover performClose:nil]; }
static void refreshInsert(void) {
    BOOL allowed=AXIsProcessTrusted();
    BOOL enable=!allowed && !controls.recording;
    controls.recallLabel.title=enable ? @"Access…" : allowed ? @"Insert last" : @"Copy last";
    controls.recallLabel.symbol=enable ? @"lock.open" : @"text.insert";
    controls.recallLabel.toolTip=allowed ? @"Insert at the cursor. Both uses mic only." : @"Allow Glance in Privacy & Security → Accessibility to insert at the cursor.";
    if (enable) controls.recallLabel.enabled=YES;
    controls.recallLabel.needsDisplay=YES;
}
void showAdvanced(void) {
    if (controls.compact) [controls changeSize:nil];
    showPreferencesPopover();
}
void showControls(NSButton *anchor) {
    refreshInsert();
    popover.animates = NSApp.currentEvent.type == NSEventTypeLeftMouseUp &&
                       !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    if (popover.shown) [popover performClose:nil];
    else [popover showRelativeToRect:anchor.bounds ofView:anchor preferredEdge:NSRectEdgeMinY];
}

void updateControls(BOOL live, BOOL starting, BOOL finishing, BOOL hasShortcut, BOOL hasHistoryKey,
                    NSUInteger pos, NSUInteger lang, BOOL translate, NSUInteger count, ReviewState review) {
    NSString *title = finishing ? @"Finishing…" : starting ? @"Cancel start" : live ? @"Stop listening" : @"Start listening";
    controls.start.symbol = live || starting ? @"stop.fill" : @"waveform";
    controls.start.active = live || starting;
    controls.start.title = title;
    controls.start.shortcut = hasShortcut ? @"⌥⌘G" : @"";
    controls.start.enabled = !finishing;
    controls.start.needsDisplay = YES;
    controls.note.stringValue = finishing ? @"Off · Finishing text" : starting ? @"Starting…" : live ?
        ([@"Live · " stringByAppendingString:inputName()]) :
        @"Listening off";
    controls.note.textColor = rgb(live ? 0xafa7ff : 0xadadba);
    controls.history.shortcut = live && !hasHistoryKey ? @"" : @"⌥⌘B";
    controls.history.enabled = captionsEnabled() && (review & CanPause) != 0;
    controls.history.active = (review & Paused) != 0;
    controls.previous.enabled = captionsEnabled() && (review & CanRewind) != 0;
    controls.next.enabled = captionsEnabled() && (review & CanAdvance) != 0;
    controls.history.title = controls.history.active ? @"Go live" : @"Review captions";
    controls.history.symbol = controls.history.active ? @"forward.end.fill" : @"pause.fill";
    controls.history.toolTip = controls.history.active ? @"Jump to the newest words." :
        @"Pause the words while Glance keeps listening. Tap the shortcut to toggle or hold for a quick pause.";
    controls.history.needsDisplay = YES;
    [controls reviewLayout];
    syncCaptions();
    controls.recallLabel.enabled=live && !finishing;
    controls.recallLabel.needsDisplay=YES;
    if (!controls.shortcutMonitor) controls.shortcutButton.title=live && !recallAvailable() ? @"Busy · Edit" : recallShortcut();
    controls.rolling.enabled = !live && !starting && !finishing;
    controls.duration.enabled = controls.shortcutButton.enabled = !starting && !finishing;
    BOOL transition = controls.recording!=live;
    controls.recording = live;
    if (transition || !live) refreshInsert();
    if (!live || finishing) controls.proposedInput = nil;
    if (controls.proposedInput) [controls showSwitchConfirmation];
    controls.sourceMenu.enabled = !starting && !finishing;
    controls.engine.enabled = controls.sample.enabled = !live && !starting && !finishing;
    if (!live && !starting && !finishing && controls.pendingInput) {
        controls.sourceMenu.selectedSegment = controls.pendingInput.integerValue;
        controls.pendingInput = nil;
        [controls changeInput:controls.sourceMenu];
    }
    for (LayoutChoice *b in controls.placements) {
        b.state = b.location == pos;
        [b setAccessibilityValue:@(b.state)];
    }
    if (!live || finishing) [controls cancelLiveDownload];
    controls.languages.enabled = !live && !starting && !finishing;
    controls.targets.enabled = !starting && !finishing;
    controls.languages.toolTip = live ? @"Stop listening to change language" : @"Type a language name in the menu";
    [controls showChoice];
    controls.translate.enabled = !starting && !finishing;
    if (controls.languages.enabled) {
        controls.idleNote = controls.note.stringValue;
        controls.idleShortcut = controls.start.shortcut;
        [controls refreshDownload];
    }
    controls.clipButton.enabled = controls.save.enabled = count > 0;
    controls.clear.enabled = count > 0 && !live && !starting;
    if (!controls.clear.enabled && controls.clearTimer) [controls cancelClear];
    controls.summary.stringValue = textFolder().length || (live && historyMode()!=0) ? historyNotice() : count ? [NSString stringWithFormat:@"%lu caption%@ · %@",(unsigned long)count,
        count == 1 ? @"" : @"s", live ? @"In memory" : @"Save before your next session"] :
        live ? @"Waiting for the first caption…" : @"No transcript yet";
}

void syncCaptions(void) {
    controls.opacity.doubleValue = captionOpacity()*100;
    controls.opacity.enabled = !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceTransparency;
    controls.opacityText.stringValue = controls.opacity.enabled ?
        [NSString stringWithFormat:@"%ld%%",(long)controls.opacity.integerValue] : @"Opaque";
    controls.opacity.toolTip = controls.opacity.enabled ? @"Caption background opacity" : @"Reduce Transparency is on in macOS Accessibility settings.";
    controls.captionToggle.title = captionsEnabled() ? @"Hide live captions" : @"Add live captions";
    controls.captionToggle.symbol = captionsEnabled() ? @"captions.bubble.fill" : @"captions.bubble";
    controls.captionToggle.needsDisplay = YES;
}
