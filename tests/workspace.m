#import "History.m"
#import "Dictionary.m"
#import "../mac/Workspace.m"
static NSDictionary *appendWords(NSString *text,BOOL mic,double stamp) { return appendTurn(text,mic,stamp,0); }
NSString *recallShortcut(void) { return @"⌥1"; }
NSString *selectedModel(void) { return nil; }
void connectCleanupMenu(NSPopUpButton *menu) { [menu addItemWithTitle:@"Light · No model"]; }
void showAdvanced(void) {}
int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        [NSApp finishLaunching];
        NSString *temp=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        NSFileManager *files=NSFileManager.defaultManager;
        NSCAssert([files createDirectoryAtPath:temp withIntermediateDirectories:NO attributes:nil error:nil],@"Temporary folder");
        textDirectory=temp; mode=1;
        NSCAssert(appendTXT(@"Private",YES,5) && textFD==-1,@"Rolling mode skips plain text");
        mode=0;
        NSCAssert(appendTXT(@"First",YES,6) && appendTXT(@"Second",NO,7),@"Write both inputs");
        closeTXT(); textDirectory=nil;
        NSString *path=[temp stringByAppendingPathComponent:[files contentsOfDirectoryAtPath:temp error:nil].firstObject];
        NSString *txt=[NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
        NSCAssert([txt containsString:@"MIC  First\n"] && [txt hasSuffix:@"MAC  Second\n"] && [files attributesOfItemAtPath:path error:nil].filePosixPermissions==0600,@"Private timestamped lines");
        [files removeItemAtPath:temp error:nil];
        compileRules(@{@"pablo sanchez":@"Pablo Sánchez", @"pablo":@"Pablo", @"acme":@"ACME"});
        NSCAssert([applyTerms(@"pablo sanchez at Acme, not AcmeLabs.") isEqual:@"Pablo Sánchez at ACME, not AcmeLabs."],@"Longest exact term wins");
        compileRules(@{});
        learning=YES;
        observeTerms(@"Testing testing testing");
        observeTerms(@"Testing again");
        NSCAssert(!suggestedWords().count,@"One vote per line");
        observeTerms(@"Testing again");
        NSCAssert([suggestedWords() containsObject:@"testing"],@"Session suggestions");
        WordBook *dictionary = WordBook.new;
        [dictionary refresh];
        NSCAssert(dictionary.suggestions.enabled && dictionary.suggestions.numberOfItems==2,@"Review repeated words");
        [dictionary.suggestions selectItemAtIndex:1];
        [dictionary select:dictionary.suggestions];
        NSCAssert([dictionary.heard.stringValue isEqual:@"testing"] && !rules.count,@"Suggestion is not committed until approved");
        resetSuggestions();
        NSCAssert(!suggestedWords().count,@"Stop forgets candidates");
        learning=NO;
        quietKeychain();
        NSCAssert(quietKeys,@"Automatic Keychain prompts disabled");
        // Use neither a user's database nor a persistent Keychain item.
        NSDictionary *attrs = @{(__bridge id)kSecAttrKeyType:(__bridge id)kSecAttrKeyTypeECSECPrimeRandom,
                                (__bridge id)kSecAttrKeySizeInBits:@256};
        privateKey = SecKeyCreateRandomKey((__bridge CFDictionaryRef)attrs,NULL);
        NSCAssert(privateKey && keys(NO),@"Temporary test key");
        NSCAssert(sqlite3_open(":memory:",&database)==SQLITE_OK,@"Temporary database");
        sqlite3_exec(database,"CREATE TABLE entries(t REAL, sealed BLOB NOT NULL)",NULL,NULL,NULL);
        mode=2;
        double now=NSDate.date.timeIntervalSince1970;
        appendWords(@"Expired",YES,now-86460);
        appendWords(@"Can we move the demo to Thursday?",NO,now-7100);
        appendWords(@"Thursday works for me.",YES,now-7080);
        appendWords(@"Let's review the release checklist.",NO,now-1420);
        appendWords(@"I’ll send the updated build to Maya by four.",YES,now-1400);
        appendWords(@"Great. Can we also check the subtitles?",NO,now-1320);
        appendWords(@"Yes, I’ll test those before the demo.",YES,now-1300);
        BOOL invalid=NO;
        NSArray *rows = readRows(now-86400,now+1,&invalid);
        NSCAssert(!invalid && rows.count==6,@"Encrypted range query");
        NSCAssert(readRows(0,now+1,&invalid).count==7,@"Old history retained across range reads");
        mode=1;
        appendWords(@"Rolling only",YES,now);
        NSCAssert(readRows(now-86400,now+1,&invalid).count==6,@"Rolling sessions do not write");
        mode=2;
        Workspace *test = Workspace.new;
        test.status.stringValue = @"Encrypted text   ·   Until deleted   ·   No audio files";
        test.start=now-86400; test.end=now+60;
        test.rows = rows.mutableCopy;
        [test filterRows];
        NSCAssert([test.body.string containsString:@"Maya"],@"Latest chapter");
        NSCAssert(test.chapters.count==2 && test.trace.hidden,@"Conversations indexed across time gaps");
        NSEvent *selectAll=[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:NSEventModifierFlagCommand timestamp:0 windowNumber:test.window.windowNumber context:nil characters:@"a" charactersIgnoringModifiers:@"a" isARepeat:NO keyCode:0];
        [test.window makeFirstResponder:test.body];
        NSCAssert([test.window performKeyEquivalent:selectAll] && test.context.length==test.body.string.length,@"Command-A includes entire transcript");
        [test.body setSelectedRange:NSMakeRange(0,0)];
        [test toggleTrace]; [test toggleTrace];
        NSView *v = test.window.contentView;
        [v layoutSubtreeIfNeeded];
        [v displayIfNeeded];
        NSBitmapImageRep *rep = [v bitmapImageRepForCachingDisplayInRect:v.bounds];
        [v cacheDisplayInRect:v.bounds toBitmapImageRep:rep];
        [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:@"build/workspace.png" atomically:YES];
        NSCAssert(test.ranges.count==6 && !test.context.length,@"One continuous timeline");
        [test jump:1];
        [test next];
        NSCAssert(test.trace.index==2,@"Skip silence");
        [test previous];
        NSCAssert(test.trace.index==1 && [test.minute containsString:@"Thursday"] && ![test.minute containsString:@"Maya"],@"Copy follows playhead");
        test.query.stringValue=@"Thursday"; [test filterRows];
        NSCAssert(test.ranges.count==2,@"Search across gaps");
        test.query.stringValue=@""; [test filterRows];
        [test.window setContentSize:NSMakeSize(1080,724)];
        NSCAssert(NSWidth(test.logView.frame)==780 && NSWidth(test.trace.frame)==780,@"Responsive transcript and timeline");
        [test.body setSelectedRange:[test.ranges[1] rangeValue]];
        NSCAssert([test.context isEqual:@"Thursday works for me."],@"Exact timeline selection");
        [test receive:@{@"text":@"We agreed on Friday for the review.",@"t":@(now-1280),@"mic":@NO,@"chapter":rows.lastObject[@"chapter"]}];
        NSCAssert(test.ranges.count==7 && [test.context isEqual:@"Thursday works for me."],@"Live append preserves selection");
        [test.body setSelectedRange:NSMakeRange(0,0)];
        [test goLatest];
        [v layoutSubtreeIfNeeded];
        [v displayIfNeeded];
        rep = [v bitmapImageRepForCachingDisplayInRect:v.bounds];
        [v cacheDisplayInRect:v.bounds toBitmapImageRep:rep];
        [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:@"build/transcript.png" atomically:YES];
        [test.list selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
        [test openChapter];
        NSCAssert(test.shown.count==5 && ![test.body.string containsString:@"Thursday"],@"Conversation view");
        [test askLocal];
        NSDate *deadline=[NSDate dateWithTimeIntervalSinceNow:4];
        while (!test.rows[2][@"summary"] && deadline.timeIntervalSinceNow>0)
            [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]];
        NSString *summary=test.rows[2][@"summary"];
        NSCAssert([summary containsString:@"Maya"] && [summary containsString:@"Mac audio"] && !test.digest.hidden,@"Saved inline source-aware highlights");
        [recent removeAllObjects];
        NSCAssert([readRows(now-86400,now+1,&invalid)[2][@"summary"] isEqual:summary],@"Encrypted summary survives cold read");
        [v layoutSubtreeIfNeeded];
        rep = [v bitmapImageRepForCachingDisplayInRect:v.bounds];
        [v cacheDisplayInRect:v.bounds toBitmapImageRep:rep];
        [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:@"build/summary.png" atomically:YES];
        [test allRows];
        [test.track selectItemAtIndex:1];
        [test filterRows];
        NSCAssert(test.ranges.count==3,@"Filter both topics by input");
        [test goLatest];
        [test.track selectItemAtIndex:0];
        NSNumber *key=@(now-95);
        test.rows=NSMutableArray.array;
        [test filterRows];
        for (NSUInteger j=0;j<200;j++) {
            [test receive:@{@"t":@(now-95+j*.4),@"mic":@(j%2),@"text":@"Testing live follow.",@"chapter":key}];
        }
        NSCAssert(test.ranges.count==200 && [test atEnd],@"Long sessions keep following");
        [test draft:@"Partial preview" mic:YES];
        NSCAssert(test.drafts[@YES] && [test.body.string containsString:@"Partial preview"] && test.rows.count==200,@"Draft inside transcript, outside saved rows");
        [test draft:nil mic:YES];
        NSCAssert(![test.body.string containsString:@"Partial preview"],@"Draft removal");
        [test.logView.contentView scrollToPoint:NSZeroPoint];
        [test receive:@{@"t":@(now-8),@"turn":@17,@"mic":@NO,@"text":@"How did he know?",@"chapter":key}];
        [test receive:@{@"t":@(now-6),@"turn":@17,@"mic":@NO,@"text":@"How did he see?",@"chapter":key}];
        NSCAssert([test.body.string containsString:@"How did he know? How did he see?"] && ![test atEnd],@"Single heading for a turn, preserve scrollback");
        [test receive:@{@"t":@(now-4),@"turn":@18,@"mic":@NO,@"text":@"A pause.",@"chapter":key}];
        NSCAssert(![test.body.string containsString:@"see? A pause."] && [[test.body.string substringWithRange:[test.ranges.lastObject rangeValue]] isEqual:@"A pause."],@"Silence creates heading, edit ranges survive");
        [test goLatest];
        NSCAssert([test atEnd],@"Resume following");
        SpeechTurn turn={0};
        float sound[]={.1f,.1f}, quiet[]={.0001f,.0001f};
        observeTurn(&turn,sound,2,1000); observeTurn(&turn,sound,2,2200);
        observeTurn(&turn,quiet,2,3500);
        NSCAssert(turn.start==1000 && turn.last==2200,@"Quiet noise does not extend speech");
        observeTurn(&turn,sound,2,4000);
        NSCAssert(turn.start==4000,@"Real pause splits the turn");
        test.eventsLabel=[NSTextField labelWithString:@""];
        [NSNotificationCenter.defaultCenter addObserver:test selector:@selector(updateActivity:) name:@"GlanceActivity" object:nil];
        noteActivity(@"Testing events");
        NSCAssert([test.eventsLabel.stringValue containsString:@"Testing events"],@"Activity updates in place");
        [test windowWillClose:[NSNotification notificationWithName:NSWindowWillCloseNotification object:test.window]];
        NSCAssert(!test.rows && !test.body.string.length && !test.trace.rows,@"Clear hidden speech");
        NSCAssert(replaceRow(rows[1],@"Thursday is fine."),@"Archive edit");
        NSCAssert(!replaceRow(rows[1],@"Stale edit"),@"No stale overwrite");
        NSCAssert([readRows(now-86400,now+1,&invalid)[1][@"text"] isEqual:@"Thursday is fine."],@"Encrypted update survives reload");
        for (int j=0;j<400;j++) appendWords([NSString stringWithFormat:@"Line %d",j],YES,now+j*.1);
        [recent removeAllObjects];
        [test reload];
        [test windowWillClose:[NSNotification notificationWithName:NSWindowWillCloseNotification object:test.window]];
        [test reload];
        deadline=[NSDate dateWithTimeIntervalSinceNow:6];
        while ((test.loading || test.paging) && deadline.timeIntervalSinceNow>0)
            [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]];
        NSCAssert(test.rows.count==406 && test.shown.count==406 && [test.body.string containsString:@"Line 399"] && [test.body.string containsString:@"Thursday is fine."],@"Rapid close and reopen recovers full multi-page transcript");
        NSCAssert([test.window performKeyEquivalent:selectAll] && test.context.length==test.body.string.length,@"Select all after paging");
        for (NSUInteger j=0;j<test.shown.count;j++)
            NSCAssert([[test.body.string substringWithRange:[test.ranges[j] rangeValue]] isEqual:test.shown[j][@"text"]],@"Correct edit range after paging");
        appendWords(@"Same timestamp",YES,now+40);
        appendWords(@"Other input",NO,now+40);
        NSCAssert(pageRows(0,now+41,&invalid,1).count==2,@"Page never loses a simultaneous phrase");
        session=[@[rows[0]] mutableCopy];
        NSCAssert(replaceRow(rows[0],@"Local edit") && [session[0][@"text"] isEqual:@"Local edit"],@"Session edit");
        // Old rows are excluded before key lookup. No real key or interactive
        // access is used. Simulate a denied decrypt with an unrelated test key.
        sqlite3_exec(database,"UPDATE entries SET sealed=substr(sealed,5)",NULL,NULL,NULL);
        [recent removeAllObjects];
        NSCAssert(earlierBlocked && lockedSample(NO) && !readRows(0,DBL_MAX,&invalid).count && !earlierKey,@"Startup skips locked archive");
        earlierKey=SecKeyCreateRandomKey((__bridge CFDictionaryRef)attrs,NULL);
        earlierBlocked=NO;
        invalid=NO;
        NSCAssert(!readRows(0,DBL_MAX,&invalid).count && invalid && earlierBlocked,@"First failed decrypt stops loop");
        invalid=NO;
        for (int i=0;i<50;i++)
            NSCAssert(!readRows(0,DBL_MAX,&invalid).count && !invalid,@"No automatic retries after denial");
        appendWords(@"Newest",YES,now+50);
        NSCAssert(readRows(0,DBL_MAX,&invalid).count==1,@"New transcripts remain usable with locked history");
        CFRelease(earlierKey);
        earlierKey=(SecKeyRef)CFRetain(privateKey);
        earlierBlocked=NO;
        NSCAssert(readRows(0,DBL_MAX,&invalid).count==410 && !invalid,@"Authorized archive merges both generations");
        CFRelease(earlierKey);
        sqlite3_close(database);
        CFRelease(privateKey);
        CFRelease(publicKey);
        NSLog(@"Workspace checks passed");
    }
}
