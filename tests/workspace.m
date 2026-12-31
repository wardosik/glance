#import "History.m"
#import "../mac/Workspace.m"
NSString *selectedModel(void) { return nil; }
int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        [NSApp finishLaunching];
        // Use neither a user's database nor a persistent Keychain item.
        NSDictionary *attrs = @{(__bridge id)kSecAttrKeyType:(__bridge id)kSecAttrKeyTypeECSECPrimeRandom,
                                (__bridge id)kSecAttrKeySizeInBits:@256};
        privateKey = SecKeyCreateRandomKey((__bridge CFDictionaryRef)attrs,NULL);
        NSCAssert(privateKey && keys(NO),@"Temporary test key");
        NSCAssert(sqlite3_open(":memory:",&database)==SQLITE_OK,@"Temporary database");
        sqlite3_exec(database,"CREATE TABLE entries(t REAL, sealed BLOB NOT NULL)",NULL,NULL,NULL);
        mode=2;
        double now=NSDate.date.timeIntervalSince1970;
        appendWords(@"Expired",YES,now-day-60);
        appendWords(@"Can we move the demo to Thursday?",NO,now-7100);
        appendWords(@"Thursday works for me.",YES,now-7080);
        appendWords(@"Let's review the release checklist.",NO,now-1420);
        appendWords(@"I’ll send the updated build to Maya by four.",YES,now-1400);
        appendWords(@"Great. Can we also check the subtitles?",NO,now-1320);
        appendWords(@"Yes, I’ll test those before the demo.",YES,now-1300);
        BOOL invalid=NO;
        NSArray *rows = readRows(now,&invalid);
        NSCAssert(!invalid && rows.count==6,@"Encrypted round-trip and expiry");
        NSCAssert(chapters(rows,@"",0,0).count==2,@"Silence starts chapter");
        NSCAssert(chapters(rows,@"thursday",1,0).count==1,@"Mic search");
        NSCAssert(chapters(rows,@"thursday",1,now-3600).count==0,@"Time filter");
        NSCAssert([chapters(rows,@"",2,now-3600).firstObject count]==2,@"System only");
        mode=1;
        appendWords(@"Rolling only",YES,now);
        NSCAssert(readRows(now,&invalid).count==6,@"Rolling sessions do not write");
        mode=2;
        markChapter();
        flushHistory();
        appendWords(@"New topic",YES,now-1290);
        NSCAssert(chapters(readRows(now,&invalid),@"",0,0).count==3,@"Manual chapter");
        Workspace *test = Workspace.new;
        test.status.stringValue = @"Encrypted text   ·   Last 24 hours   ·   Select text to limit what you share.";
        test.rows = rows;
        [test filterRows];
        NSCAssert([test.body.string containsString:@"Maya"],@"Latest chapter");
        NSView *v = test.window.contentView;
        [v layoutSubtreeIfNeeded];
        [v displayIfNeeded];
        NSBitmapImageRep *rep = [v bitmapImageRepForCachingDisplayInRect:v.bounds];
        [v cacheDisplayInRect:v.bounds toBitmapImageRep:rep];
        [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:@"build/workspace.png" atomically:YES];
        sqlite3_close(database);
        CFRelease(privateKey);
        CFRelease(publicKey);
        NSLog(@"Workspace checks passed");
    }
}
