#import "Glance.h"
#import "History.h"
#import <Security/Security.h>
#import <sqlite3.h>
#import <fcntl.h>
#import <unistd.h>

static dispatch_queue_t storage(void) {
    static dispatch_queue_t q;
    static dispatch_once_t once;
    dispatch_once(&once,^{ q = dispatch_queue_create("glance.history",DISPATCH_QUEUE_SERIAL); });
    return q;
}
static sqlite3 *database;
static SecKeyRef privateKey, publicKey;
static NSMutableArray *session;
static NSInteger mode;
static double lastEntry, chapter;
static BOOL failed;
static NSString * const service = @"com.nirtamir.glance.history.v1";
static const double day = 86400;

// Only fixed event descriptions, never transcript content, prompts or app names.
static NSMutableArray *activity;
void noteActivity(NSString *label) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(),^{ noteActivity(label); });
        return;
    }
    if (!activity) activity = NSMutableArray.array;
    if (activity.count==12) [activity removeObjectAtIndex:0];
    NSString *stamp = [NSDateFormatter localizedStringFromDate:NSDate.date dateStyle:NSDateFormatterNoStyle timeStyle:NSDateFormatterMediumStyle];
    [activity addObject:[NSString stringWithFormat:@"%@    %@",stamp,label]];
    [NSNotificationCenter.defaultCenter postNotificationName:@"GlanceActivity" object:nil];
}
NSString *recentActivity(void) {
    return activity.count ? [activity.reverseObjectEnumerator.allObjects componentsJoinedByString:@"\n"] : @"No activity yet.";
}

NSInteger historyMode(void) {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    return [d objectForKey:@"HistoryMode"] ? [d integerForKey:@"HistoryMode"] : [d boolForKey:@"RollingHistory"];
}
// Only the serial storage queue owns the current file. No transcript text
// enters logs or preferences. A new opt-in or session always gets a new file.
static int textFD = -1;
static NSString *textDirectory;
static NSUInteger micCount, macCount;
static void closeTXT(void) {
    if (textFD >= 0) close(textFD);
    textFD = -1;
}
NSString *textFolder(void) {
    return historyMode()==0 ? [NSUserDefaults.standardUserDefaults stringForKey:@"AutoTXTFolder"] : nil;
}
void setTextFolder(NSString *directory) {
    if (directory) [NSUserDefaults.standardUserDefaults setObject:directory forKey:@"AutoTXTFolder"];
    else [NSUserDefaults.standardUserDefaults removeObjectForKey:@"AutoTXTFolder"];
    dispatch_sync(storage(),^{ closeTXT(); textDirectory = directory.copy; });
    noteActivity(directory ? @"Automatic TXT enabled for new lines" : @"Automatic TXT disabled");
}
static BOOL appendTXT(NSString *words, BOOL mic, double t) {
    if (!textDirectory.length || mode!=0) return YES;
    static NSDateFormatter *formatter;
    if (!formatter) {
        formatter = NSDateFormatter.new;
        formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        formatter.dateFormat = @"yyyy-MM-dd HH.mm.ss";
    }
    NSString *stamp = [formatter stringFromDate:[NSDate dateWithTimeIntervalSince1970:t]];
    if (textFD<0) {
        NSString *name = [NSString stringWithFormat:@"Glance %@ %@.txt",stamp,[NSUUID.UUID.UUIDString substringToIndex:6]];
        NSString *path = [textDirectory stringByAppendingPathComponent:name];
        textFD = open(path.fileSystemRepresentation,O_WRONLY|O_APPEND|O_CREAT|O_EXCL|O_NOFOLLOW|O_CLOEXEC,0600);
        if (textFD<0) return NO;
    }
    NSString *time = [[stamp substringFromIndex:11] stringByReplacingOccurrencesOfString:@"." withString:@":"];
    NSData *bytes = [[NSString stringWithFormat:@"[%@] %@  %@\n",time,mic ? @"MIC" : @"MAC",words] dataUsingEncoding:NSUTF8StringEncoding];
    size_t offset=0;
    while (offset<bytes.length) {
        ssize_t n = write(textFD,(const char *)bytes.bytes+offset,bytes.length-offset);
        if (n<0 && errno==EINTR) continue;
        if (n<=0) return NO;
        offset+=n;
    }
    return YES;
}
void finishHistory(void) {
    dispatch_async(storage(),^{
        closeTXT();
        noteActivity([NSString stringWithFormat:@"Final lines · Mic %lu · Mac %lu",(unsigned long)micCount,(unsigned long)macCount]);
    });
}
NSString *historyNotice(void) {
    if (textFolder().length) return @"Auto TXT on   ·   Plain text   ·   No audio";
    return @[@"Session only   ·   No audio files", @"Rolling text   ·   Clears on stop",
             @"Encrypted text   ·   Last 24 hours   ·   No audio files"][MIN(2,MAX(0,historyMode()))];
}

static NSString *folder(void) {
    return [NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory,NSUserDomainMask,YES).firstObject
            stringByAppendingPathComponent:@"Glance/History"];
}
static BOOL openStore(BOOL create) {
    if (database) return YES;
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *dir = folder();
    if (create && ![fm createDirectoryAtPath:dir withIntermediateDirectories:YES
                                 attributes:@{NSFilePosixPermissions:@0700} error:nil]) return NO;
    NSString *path = [dir stringByAppendingPathComponent:@"captions.sqlite"];
    if (!create && ![fm fileExistsAtPath:path]) return NO;
    int flags = SQLITE_OPEN_READWRITE | (create ? SQLITE_OPEN_CREATE : 0);
    if (sqlite3_open_v2(path.fileSystemRepresentation,&database,flags,NULL)==SQLITE_OK &&
        sqlite3_exec(database,"PRAGMA secure_delete=ON; CREATE TABLE IF NOT EXISTS entries (t REAL, sealed BLOB NOT NULL); CREATE INDEX IF NOT EXISTS by_time ON entries(t);",NULL,NULL,NULL)==SQLITE_OK) {
        [fm setAttributes:@{NSFilePosixPermissions:@0600} ofItemAtPath:path error:nil];
        [[NSURL fileURLWithPath:dir] setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil];
        return YES;
    }
    sqlite3_close(database);
    database = NULL;
    return NO;
}

static BOOL keys(BOOL create) {
    if (privateKey && publicKey) return YES;
    if (!privateKey) {
        NSData *tag = [service dataUsingEncoding:NSUTF8StringEncoding];
        NSDictionary *query = @{(__bridge id)kSecClass:(__bridge id)kSecClassKey,
            (__bridge id)kSecAttrApplicationTag:tag, (__bridge id)kSecAttrKeyClass:(__bridge id)kSecAttrKeyClassPrivate,
            (__bridge id)kSecAttrKeyType:(__bridge id)kSecAttrKeyTypeECSECPrimeRandom,
            (__bridge id)kSecReturnRef:@YES};
        OSStatus status = SecItemCopyMatching((__bridge CFDictionaryRef)query,(CFTypeRef *)&privateKey);
        if (status == errSecItemNotFound && create) {
            NSDictionary *attrs = @{(__bridge id)kSecAttrKeyType:(__bridge id)kSecAttrKeyTypeECSECPrimeRandom,
                (__bridge id)kSecAttrKeySizeInBits:@256,
                (__bridge id)kSecPrivateKeyAttrs:@{(__bridge id)kSecAttrIsPermanent:@YES,
                    (__bridge id)kSecAttrLabel:@"Glance local history",(__bridge id)kSecAttrApplicationTag:tag}};
            privateKey = SecKeyCreateRandomKey((__bridge CFDictionaryRef)attrs,NULL);
        }
    }
    if (privateKey && !publicKey) publicKey = SecKeyCopyPublicKey(privateKey);
    return publicKey != NULL;
}

static BOOL prune(double now) {
    sqlite3_stmt *stmt = NULL;
    BOOL ok = sqlite3_prepare_v2(database,"DELETE FROM entries WHERE t < ?",-1,&stmt,NULL)==SQLITE_OK &&
        sqlite3_bind_double(stmt,1,now-day)==SQLITE_OK && sqlite3_step(stmt)==SQLITE_DONE;
    sqlite3_finalize(stmt);
    return ok;
}

static BOOL writeRow(NSDictionary *entry, sqlite3_int64 rowID) {
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:entry format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
    if (!data || !keys(YES)) return NO;
    NSData *sealed = CFBridgingRelease(SecKeyCreateEncryptedData(publicKey,
        kSecKeyAlgorithmECIESEncryptionCofactorX963SHA256AESGCM,(__bridge CFDataRef)data,NULL));
    if (!sealed) return NO;
    sqlite3_stmt *stmt = NULL;
    const char *sql = rowID ? "UPDATE entries SET t=?,sealed=? WHERE rowid=?" : "INSERT INTO entries VALUES (?,?)";
    BOOL ok = sqlite3_prepare_v2(database,sql,-1,&stmt,NULL)==SQLITE_OK &&
        sqlite3_bind_double(stmt,1,[entry[@"t"] doubleValue])==SQLITE_OK &&
        sqlite3_bind_blob(stmt,2,sealed.bytes,(int)sealed.length,SQLITE_TRANSIENT)==SQLITE_OK &&
        (!rowID || sqlite3_bind_int64(stmt,3,rowID)==SQLITE_OK) &&
        sqlite3_step(stmt)==SQLITE_DONE && sqlite3_changes(database)==1;
    sqlite3_finalize(stmt);
    return ok;
}

static BOOL saveRow(NSDictionary *entry) { return writeRow(entry,0); }

// Edits never recreate a row cleared or expired while the editor was open.
static BOOL replaceRow(NSDictionary *original,NSString *words) {
    if (!words.length || !original) return NO;
    NSMutableDictionary *updated = original.mutableCopy;
    updated[@"text"] = words;
    if (session) {
        NSUInteger i = [session indexOfObject:original];
        if (i!=NSNotFound) { session[i] = updated.copy; return YES; }
    }
    double stamp = [original[@"t"] doubleValue];
    if (!database || stamp < NSDate.date.timeIntervalSince1970-day || !keys(NO)) return NO;
    sqlite3_stmt *stmt=NULL;
    if (sqlite3_prepare_v2(database,"SELECT rowid,sealed FROM entries WHERE t=?",-1,&stmt,NULL)!=SQLITE_OK) return NO;
    sqlite3_bind_double(stmt,1,stamp);
    sqlite3_int64 found=0;
    while (sqlite3_step(stmt)==SQLITE_ROW) {
        NSData *sealed=[NSData dataWithBytes:sqlite3_column_blob(stmt,1) length:sqlite3_column_bytes(stmt,1)];
        NSData *plain=CFBridgingRelease(SecKeyCreateDecryptedData(privateKey,
            kSecKeyAlgorithmECIESEncryptionCofactorX963SHA256AESGCM,(__bridge CFDataRef)sealed,NULL));
        NSDictionary *row=plain ? [NSPropertyListSerialization propertyListWithData:plain options:0 format:nil error:nil] : nil;
        if ([row isEqual:original]) { found=sqlite3_column_int64(stmt,0); break; }
    }
    sqlite3_finalize(stmt);
    return found && writeRow(updated,found);
}

void reviseWords(NSDictionary *original, NSString *words, void (^done)(BOOL)) {
    dispatch_async(storage(),^{
        BOOL ok=replaceRow(original,words);
        dispatch_async(dispatch_get_main_queue(),^{ done(ok); });
    });
}

static void reportFailure(void) {
    if (failed) return;
    failed = YES;
    noteActivity(@"Encrypted history unavailable");
    dispatch_async(dispatch_get_main_queue(),^{
        NSAlert *alert = NSAlert.new;
        alert.messageText = @"Glance can’t save history";
        alert.informativeText = @"Check Keychain access and disk space. Captions continue with temporary text only. Restart captions to retry.";
        [alert runModal];
    });
}
void maintainHistory(void) {
    dispatch_async(storage(),^{
        if (openStore(NO) && !prune(NSDate.date.timeIntervalSince1970) && mode==2) reportFailure();
    });
}
void beginHistory(void) {
    NSInteger selected = historyMode();
    NSString *destination=textFolder();
    noteActivity([NSString stringWithFormat:@"Started · %@ · %@",inputName(),historyNotice()]);
    dispatch_async(storage(),^{
        closeTXT(); textDirectory=destination;
        micCount=macCount=0;
        mode = selected;
        session = selected==0 ? NSMutableArray.array : nil;
        failed = NO;
        chapter = lastEntry = 0;
        if (mode==2 && (!openStore(YES) || !keys(YES) || !prune(NSDate.date.timeIntervalSince1970))) reportFailure();
        dispatch_async(dispatch_get_main_queue(), ^{ historyChanged(); });
    });
}
void markChapter(void) {
    noteActivity(@"New chapter requested");
    dispatch_async(storage(),^{ chapter = 0; });
}
void forgetSession(void) {
    dispatch_async(storage(),^{
        [session removeAllObjects];
        dispatch_async(dispatch_get_main_queue(), ^{ historyChanged(); });
    });
}

static NSDictionary *appendTurn(NSString *words, BOOL mic, double t, uint64_t turn) {
    if (mic) micCount++; else macCount++;
    if (mode==1 || failed) return nil;
    if (!appendTXT(words,mic,t)) {
        closeTXT();
        NSString *bad=textDirectory;
        textDirectory=nil;
        dispatch_async(dispatch_get_main_queue(),^{
            if (![bad isEqual:textFolder()]) return;
            setTextFolder(nil);
            historyChanged();
            NSAlert *a=NSAlert.new;
            a.messageText=@"Automatic TXT saving stopped";
            a.informativeText=@"Glance couldn’t write to the selected folder. The session is still in memory. Use Save TXT before quitting.";
            [a runModal];
        });
    }
    if (!chapter || t-lastEntry >= 180 || t<lastEntry) chapter = t;
    lastEntry = t;
    NSDictionary *row = @{@"t":@(t),@"chapter":@(chapter),@"turn":@(turn),@"mic":@(mic),@"text":words};
    if (mode==2) {
        if (!saveRow(row)) { reportFailure(); return nil; }
    } else [session addObject:row];
    return row;
}
void recordWords(NSString *words, BOOL mic, uint64_t turn) {
    if (!words.length) return;
    double t = NSDate.date.timeIntervalSince1970;
    dispatch_async(storage(),^{ @autoreleasepool { NSDictionary *row = appendTurn(words,mic,t,turn);
        if (row) dispatch_async(dispatch_get_main_queue(),^{ historyAppended(row); }); } });
}
static NSArray *readRows(double now, BOOL *invalid) {
    NSMutableArray *rows = NSMutableArray.array;
    sqlite3_stmt *stmt = NULL;
    if (!prune(now) || sqlite3_prepare_v2(database,"SELECT sealed FROM entries ORDER BY t",-1,&stmt,NULL)!=SQLITE_OK) {
        *invalid = YES;
        return rows;
    }
    int status;
    while ((status=sqlite3_step(stmt))==SQLITE_ROW) @autoreleasepool {
        if (!keys(NO)) { *invalid = YES; break; }
        NSData *sealed = [NSData dataWithBytes:sqlite3_column_blob(stmt,0) length:sqlite3_column_bytes(stmt,0)];
        NSData *plain = CFBridgingRelease(SecKeyCreateDecryptedData(privateKey,
            kSecKeyAlgorithmECIESEncryptionCofactorX963SHA256AESGCM,(__bridge CFDataRef)sealed,NULL));
        NSDictionary *row = plain ? [NSPropertyListSerialization propertyListWithData:plain options:0 format:nil error:nil] : nil;
        if ([row isKindOfClass:NSDictionary.class] && [row[@"text"] isKindOfClass:NSString.class] &&
            [row[@"t"] doubleValue] >= now-day) [rows addObject:row];
        else *invalid = YES;
    }
    if (status!=SQLITE_DONE) *invalid = YES;
    sqlite3_finalize(stmt);
    return rows;
}
void loadHistory(void (^done)(NSArray *,NSString *)) {
    dispatch_async(storage(),^{ @autoreleasepool {
        BOOL invalid = failed;
        NSArray *saved = @[];
        if (openStore(NO)) saved = readRows(NSDate.date.timeIntervalSince1970,&invalid);
        else if ([NSFileManager.defaultManager fileExistsAtPath:[folder() stringByAppendingPathComponent:@"captions.sqlite"]]) invalid = YES;
        NSArray *rows = [saved arrayByAddingObjectsFromArray:session ?: @[]];
        NSString *message = invalid ? @"Some history is unavailable. Check Keychain and storage." : nil;
        dispatch_async(dispatch_get_main_queue(),^{ done(rows,message); });
    }});
}
void eraseHistory(void (^done)(BOOL)) {
    dispatch_async(storage(),^{
        BOOL exists = [NSFileManager.defaultManager fileExistsAtPath:[folder() stringByAppendingPathComponent:@"captions.sqlite"]];
        BOOL ok = (!exists && !database) || (openStore(NO) && sqlite3_exec(database,"DELETE FROM entries",NULL,NULL,NULL)==SQLITE_OK);
        [session removeAllObjects];
        chapter = 0;
        dispatch_async(dispatch_get_main_queue(),^{ done(ok); });
    });
}
void flushHistory(void) { dispatch_sync(storage(),^{ closeTXT(); }); }
