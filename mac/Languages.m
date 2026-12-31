#import "Languages.h"
#import <CommonCrypto/CommonDigest.h>
#import <zlib.h>

static NSDictionary *catalog(void) {
    static NSDictionary *data;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *path = [NSBundle.mainBundle pathForResource:@"languages" ofType:@"json"];
#ifdef GLANCE_TEST
        path = @"assets/languages.json";
#endif
        data = [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:path] options:0 error:nil];
    });
    return data;
}

NSString *speechName(NSString *code) {
    return [code isEqual:@"auto"] ? @"Auto · EN + HE" : catalog()[@"sources"][code][0];
}
NSString *speechBase(NSString *code) { return catalog()[@"sources"][code][2]; }
NSString *speechPack(NSString *code) { return [@"asr." stringByAppendingString:catalog()[@"sources"][code][1]]; }
NSDictionary *targetNames(void) { return catalog()[@"targets"]; }
NSString *targetToken(NSString *target) { return catalog()[@"tokens"][target]; }
NSArray *speechCodes(void) {
    static NSArray *codes;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // Keep the three original IDs for existing shortcuts and smoke tests.
        NSMutableArray *items = [catalog()[@"sources"] allKeys].mutableCopy;
        [items removeObjectsInArray:@[@"en",@"he"]];
        [items sortUsingComparator:^NSComparisonResult(NSString *a,NSString *b) {
            return [speechName(a) localizedStandardCompare:speechName(b)];
        }];
        codes = [@[@"en",@"he",@"auto"] arrayByAddingObjectsFromArray:items];
    });
    return codes;
}

// One named bilingual model when available. Otherwise use English as a
// pivot, and only use a multilingual decoder for a token in its vocabulary.
NSArray *translationRoute(NSString *code, NSString *target) {
    NSString *src = speechBase(code);
    if (!src || !target.length || [src isEqual:[target componentsSeparatedByString:@"-"].firstObject]) return @[];
    NSDictionary *models = catalog()[@"models"];
    NSString *pair = [NSString stringWithFormat:@"%@-%@",src,target];
    if (models[pair]) return @[pair];
    NSMutableArray *route = NSMutableArray.array;
    if (![src isEqual:@"en"]) {
        NSString *first = [src stringByAppendingString:@"-en"];
        [route addObject:models[first] ? first : @"mul-en"];
    }
    if (![target isEqual:@"en"]) {
        NSString *last = [@"en-" stringByAppendingString:target];
        if (models[last]) [route addObject:last];
        else if (targetToken(target)) [route addObject:@"en-mul"];
        else return @[];
    }
    return route;
}

NSArray *requiredPacks(NSString *code, NSString *target) {
    NSArray *sources = [code isEqual:@"auto"] ? @[@"en",@"he"] : @[code];
    NSMutableOrderedSet *packs = NSMutableOrderedSet.orderedSet;
    [packs addObject:@"silero_vad.onnx"];
    if ([code isEqual:@"auto"]) [packs addObject:@"tinylid.bin"];
    for (NSString *source in sources) [packs addObject:speechPack(source)];
    for (NSString *source in sources) [packs addObjectsFromArray:translationRoute(source,target)];
    return packs.array;
}

@implementation LanguageChoice
+ (instancetype)current {
    static LanguageChoice *choice;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        choice = [LanguageChoice new];
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        NSString *saved = [defaults stringForKey:@"SpokenCode"];
        NSUInteger old = [defaults integerForKey:@"Options"];
        if (![speechCodes() containsObject:saved]) saved = nil;
        [choice chooseSource:saved ?: speechCodes()[MIN(2,old/10%10)]];
        if (!saved && [defaults objectForKey:@"Options"] && old < 100 && ![choice.source isEqual:@"he"]) {
            choice.target = @"he";
            choice.enabled = YES;
        }
    });
    return choice;
}
- (NSArray *)targets {
    NSMutableArray *choices = NSMutableArray.array;
    for (NSString *code in targetNames()) {
        if ([_source isEqual:@"auto"]) {
            if (![code isEqual:@"en"] && !translationRoute(@"en",code).count) continue;
        } else if (!translationRoute(_source,code).count) continue;
        [choices addObject:code];
    }
    [choices sortUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        return [targetNames()[a] localizedStandardCompare:targetNames()[b]];
    }];
    return choices;
}
- (void)chooseSource:(NSString *)code {
    _source = code;
    NSDictionary *saved = [NSUserDefaults.standardUserDefaults dictionaryForKey:[@"Pair." stringByAppendingString:code]];
    _target = saved[@"target"];
    _enabled = [saved[@"enabled"] boolValue];
    if (!_target || ![self.targets containsObject:_target]) {
        _target = [code isEqual:@"en"] ? @"es" : [code isEqual:@"auto"] ? @"he" : @"en";
        _enabled = NO;
    }
}
- (void)save {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults setObject:_source forKey:@"SpokenCode"];
    [defaults setObject:@{@"target":_target,@"enabled":@(_enabled)} forKey:[@"Pair." stringByAppendingString:_source]];
}
- (NSArray *)packs { return requiredPacks(_source, _enabled ? _target : nil); }
@end

// ASR packs and OPUS pairs can share a name, for example fr-de.
static NSArray *speechMetadata(NSString *pack) {
    if (catalog()[@"detectors"][pack]) return catalog()[@"detectors"][pack];
    return [pack hasPrefix:@"asr."] ? catalog()[@"packs"][[pack substringFromIndex:4]] : nil;
}
static NSString *revision(NSString *pack) {
    return speechMetadata(pack) ? catalog()[@"asr"] : catalog()[@"models"][pack];
}
static NSString *repository(NSString *pack) {
    if (speechMetadata(pack)) return @"TelegramMessenger/TinyASR";
    if ([pack isEqual:@"en-ko"]) return @"ooeoeo/opus-mt-tc-big-en-ko-ct2-float16";
    return [NSString stringWithFormat:@"manancode/opus-mt-%@-ctranslate2-android",pack];
}
NSString *packFolder(NSString *pack) {
    NSString *folder = NSProcessInfo.processInfo.environment[@"GLANCE_MODEL_DIR"];
    if (!folder) folder = [NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory,NSUserDomainMask,YES).firstObject
                           stringByAppendingPathComponent:@"Glance/Models"];
    return [folder stringByAppendingPathComponent:[NSString stringWithFormat:@"%@-%@",pack,revision(pack)]];
}
static NSArray *filenames(NSString *pack) {
    if (catalog()[@"detectors"][pack]) return @[pack];
    return speechMetadata(pack) ? @[@"speech.tzf"] :
        @[@"config.json",@"shared_vocabulary.json",@"source.spm",@"target.spm",@"model.bin"];
}
static NSString *digest(NSData *data) {
    if (!data.length || data.length > UINT32_MAX) return nil;
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes,(CC_LONG)data.length,hash);
    NSMutableString *value = NSMutableString.string;
    for (int i=0;i<sizeof hash;i++) [value appendFormat:@"%02x",hash[i]];
    return value;
}
static NSData *readFile(NSString *path) {
    return [NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:nil];
}
static BOOL checkPack(NSString *pack, BOOL verify) {
    NSString *dir = packFolder(pack);
    NSString *record = [dir stringByAppendingPathComponent:@"installed.plist"];
    NSDictionary *receipt = [NSDictionary dictionaryWithContentsOfFile:record];
    if (!receipt) return NO;
    for (NSString *file in filenames(pack)) {
        NSString *path = [dir stringByAppendingPathComponent:file];
        NSNumber *size = [NSFileManager.defaultManager attributesOfItemAtPath:path error:nil][NSFileSize];
        NSDictionary *entry = receipt[file];
        if (![entry isKindOfClass:NSDictionary.class] || ![size isEqual:entry[@"size"]]) return NO;
        if (verify && ![digest(readFile(path)) isEqual:entry[@"hash"]]) {
            // A same-size damaged file must also fail the lightweight UI check.
            [NSFileManager.defaultManager removeItemAtPath:record error:nil];
            return NO;
        }
    }
    return YES;
}
BOOL packInstalled(NSString *pack) { return checkPack(pack, NO); }
BOOL verifyPack(NSString *pack) { return checkPack(pack, YES); }

static BOOL unpack(NSString *gzip, NSString *path) {
    gzFile input = gzopen(gzip.fileSystemRepresentation,"rb");
    if (!input) return NO;
    FILE *output = fopen(path.fileSystemRepresentation,"wb");
    if (!output) { gzclose(input); return NO; }
    unsigned char buf[65536];
    int n;
    while ((n = gzread(input,buf,sizeof buf)) > 0)
        if (fwrite(buf,1,n,output) != n) break;
    int written = fclose(output), read = gzclose(input);
    return n == 0 && !written && read == Z_OK;
}

// One job per selection. All network, decompression and verification runs
// off the UI thread. A cancelled job can never publish a partial pack.
@interface LanguageDownload ()
@property (atomic) NSURLSessionDownloadTask *task;
@property (atomic) BOOL cancelled;
@property (atomic, copy) NSString *label;
@end

@implementation LanguageDownload
- (void)cancel {
    self.cancelled = YES;
    [self.task cancel];
}
- (NSString *)status {
    NSURLSessionDownloadTask *task = self.task;
    int64_t size = task.countOfBytesExpectedToReceive;
    NSString *label = self.label ?: @"Preparing languages…";
    if (size < 1000000) return label;
    return [NSString stringWithFormat:@"%@ · %.0f / %.0f MB",label,task.countOfBytesReceived/1e6,size/1e6];
}

// Serialize files within a pack to bound memory, including large TC models.
// Only the private download worker waits for URLSession's callback.
- (NSString *)fetch:(NSString *)url into:(NSString *)path {
    if (self.cancelled) return @"Cancelled";
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    __block NSString *failure;
    self.task = [NSURLSession.sharedSession downloadTaskWithURL:[NSURL URLWithString:url]
        completionHandler:^(NSURL *file, NSURLResponse *response, NSError *error) {
            NSInteger status = [(NSHTTPURLResponse *)response statusCode];
            if (error) failure = error.localizedDescription;
            else if (status != 200 || ![response.URL.scheme isEqual:@"https"])
                failure = [NSString stringWithFormat:@"Model server error (%ld)",(long)status];
            else if (![NSFileManager.defaultManager moveItemAtURL:file toURL:[NSURL fileURLWithPath:path] error:&error])
                failure = error.localizedDescription;
            dispatch_semaphore_signal(done);
        }];
    if (self.cancelled) [self.task cancel];
    [self.task resume];
    dispatch_semaphore_wait(done,DISPATCH_TIME_FOREVER);
    self.task = nil;
    return failure;
}

- (NSString *)install:(NSString *)pack in:(NSString *)dir {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *repo = repository(pack), *rev = revision(pack);
    NSString *url = [NSString stringWithFormat:@"https://huggingface.co/%@/resolve/%@/",repo,rev];
    NSArray *asr = speechMetadata(pack);
    NSMutableDictionary *metadata = NSMutableDictionary.dictionary;
    if (!asr) {
        NSString *index = [dir stringByAppendingPathComponent:@"files.json"];
        NSString *error = [self fetch:[NSString stringWithFormat:
            @"https://huggingface.co/api/models/%@/revision/%@?blobs=true",repo,rev] into:index];
        if (error) return error;
        NSData *data = readFile(index);
        NSDictionary *info = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        [fm removeItemAtPath:index error:nil];
        if (![info isKindOfClass:NSDictionary.class] || ![info[@"sha"] isEqual:rev] ||
            ![info[@"siblings"] isKindOfClass:NSArray.class]) return @"Invalid model metadata";
        for (NSDictionary *entry in info[@"siblings"]) {
            if ([entry isKindOfClass:NSDictionary.class] && [filenames(pack) containsObject:entry[@"rfilename"]])
                metadata[entry[@"rfilename"]] = entry;
        }
    }
    NSMutableDictionary *receipt = NSMutableDictionary.dictionary;
    for (NSString *name in filenames(pack)) {
        NSString *remote = name;
        if (asr) {
            NSString *file = [pack hasPrefix:@"asr."] ? [[pack substringFromIndex:4] stringByAppendingString:@".tzf"] : name;
            remote = [NSString stringWithFormat:@"models/%@.gz",file];
        }
        NSString *dest = [dir stringByAppendingPathComponent:name];
        NSString *tmp = asr ? [dest stringByAppendingString:@".gz"] : dest;
        NSDictionary *meta = metadata[name];
        NSDictionary *lfs = meta[@"lfs"];
        if (lfs && ![lfs isKindOfClass:NSDictionary.class]) return @"Invalid file metadata";
        NSString *sha = asr ? asr[1] : lfs[@"sha256"];
        NSNumber *length = asr ? asr[0] : meta[@"size"];
        if (![length isKindOfClass:NSNumber.class] || !length.unsignedIntegerValue ||
            ((asr || lfs || [name isEqual:@"model.bin"]) && (![sha isKindOfClass:NSString.class] || sha.length != 64)))
            return @"Missing model metadata";
        NSString *error = [self fetch:[url stringByAppendingString:remote] into:tmp];
        if (error) return error;
        @autoreleasepool {
            NSData *bytes = readFile(tmp);
            NSString *hash = digest(bytes);
            if (bytes.length != length.unsignedIntegerValue || (sha && ![sha isEqual:hash]))
                return @"Model integrity check failed";
            if ([name hasSuffix:@".json"]) {
                id json = [NSJSONSerialization JSONObjectWithData:bytes options:0 error:nil];
                Class expected = [name isEqual:@"config.json"] ? NSDictionary.class : NSArray.class;
                if (![json isKindOfClass:expected]) return @"Invalid translation data";
            }
            if (asr) {
                if (!unpack(tmp,dest)) return @"Couldn’t unpack speech model";
                [fm removeItemAtPath:tmp error:nil];
                bytes = readFile(dest);
                hash = digest(bytes);
            }
            if (!hash) return @"Empty model file";
            receipt[name] = @{@"hash":hash,@"size":@(bytes.length)};
        }
    }
    if (![receipt writeToFile:[dir stringByAppendingPathComponent:@"installed.plist"] atomically:YES])
        return @"Couldn’t save model";
    return nil;
}

- (void)start:(NSArray *)packs completion:(void (^)(NSString *))completion {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0), ^{
        NSFileManager *fm = NSFileManager.defaultManager;
        NSString *failure = nil;
        for (NSString *pack in packs) {
            if (self.cancelled) break;
            self.label = [NSString stringWithFormat:@"%@ · %@",speechMetadata(pack) ? @"Speech" : @"Translation",pack.pathExtension.length ? pack.pathExtension.uppercaseString : pack.uppercaseString];
            if ([pack isEqual:@"silero_vad.onnx"]) self.label = @"Voice detection";
            if ([pack isEqual:@"tinylid.bin"]) self.label = @"Language detection";
            if (verifyPack(pack)) continue;
            NSString *dest = packFolder(pack);
            NSString *dir = [dest.stringByDeletingLastPathComponent stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
            NSError *err;
            if (![fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:&err]) {
                failure = err.localizedDescription;
                break;
            }
            failure = [self install:pack in:dir];
            if (!failure && !self.cancelled) {
                if ([fm fileExistsAtPath:dest] && !verifyPack(pack)) [fm removeItemAtPath:dest error:nil];
                if (![fm moveItemAtPath:dir toPath:dest error:&err] && !verifyPack(pack)) failure = err.localizedDescription;
            }
            [fm removeItemAtPath:dir error:nil];
            if (failure) break;
        }
        dispatch_async(dispatch_get_main_queue(), ^{ if (!self.cancelled) completion(failure); });
    });
}
@end
