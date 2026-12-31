#import "Glance.h"
#import <IOKit/ps/IOPowerSources.h>
#import <IOKit/ps/IOPSKeys.h>
#import "Languages.h"
#import "CaptionWords.h"
#import "Phrases.h"
#import "tinyasr.h"
#import "tinylid.h"

extern const char *gl_translate(const char *dir, const char *text, const char *prefix);

static NSString *detector(NSString *file) {
    return verifyPack(file) ? [packFolder(file) stringByAppendingPathComponent:file] : nil;
}

static dispatch_queue_t queue;
static NSArray *verified;
extern void gl_release_models(void);

// Release only after pending final lines finish on the same serial worker.
void releaseTranslations(void) {
    if (queue) dispatch_async(queue, ^{
        gl_release_models();
        verified = nil;
    });
}

static NSString *translateText(NSString *text, NSString *code, NSString *target) {
    NSArray *route = translationRoute(code,target);
    if (!route.count) return nil;
    // Only the serial translation worker (or the standalone smoke test) enters here.
    if (![verified isEqual:route]) {
        for (NSString *pack in route) if (!verifyPack(pack)) return nil;
        verified = route;
    }
    // Fast speech can commit several sentences together. OPUS sometimes ends
    // after the first one. Translate each sentence, keeping one caption ID.
    CFStringTokenizerRef sentences = CFStringTokenizerCreate(NULL,(__bridge CFStringRef)text,
        CFRangeMake(0,text.length),kCFStringTokenizerUnitSentence,
        (__bridge CFLocaleRef)[NSLocale localeWithLocaleIdentifier:speechBase(code)]);
    NSMutableArray *parts = NSMutableArray.array;
    while (CFStringTokenizerAdvanceToNextToken(sentences) != kCFStringTokenizerTokenNone) {
        CFRange r = CFStringTokenizerGetCurrentTokenRange(sentences);
        NSString *sentence = [[text substringWithRange:NSMakeRange(r.location,r.length)]
            stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!sentence.length) continue;
        for (NSString *pack in route) {
            NSString *prefix = [pack isEqual:@"en-mul"] ? targetToken(target) : nil;
            const char *result = gl_translate(packFolder(pack).fileSystemRepresentation,sentence.UTF8String,prefix.UTF8String);
            if (!result || !*result) {
                CFRelease(sentences);
                return nil;
            }
            sentence = [NSString stringWithUTF8String:result];
        }
        [parts addObject:sentence];
    }
    CFRelease(sentences);
    return [parts componentsJoinedByString:@" "];
}

#define BYTES(x) const uint8_t *x, size_t x##Len
static uint64_t latestDraft;

void gc_request(BYTES(bytes), uint64_t token, bool final, uint64_t source) {
    @autoreleasepool {
        if (!queue) queue = dispatch_queue_create("glance.translation", DISPATCH_QUEUE_SERIAL);
        NSString *input = [[NSString alloc] initWithBytes:bytes length:bytesLen encoding:NSUTF8StringEncoding];
        NSString *code = speechCodes()[source], *target = LanguageChoice.current.target;
        __atomic_store_n(&latestDraft, token, __ATOMIC_RELEASE);
        dispatch_async(queue, ^{
            @autoreleasepool {
                if (!final && token != __atomic_load_n(&latestDraft, __ATOMIC_ACQUIRE)) return;
                NSString *result = translateText(input,code,target);
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (![LanguageChoice.current.target isEqual:target] || !LanguageChoice.current.enabled) return;
                    if (result.length) post(Translated, token, result);
                    else if ([LanguageChoice.current.target isEqual:target] && LanguageChoice.current.enabled &&
                             token == __atomic_load_n(&latestDraft, __ATOMIC_ACQUIRE))
                        post(TranslationFailed, token, @"Couldn’t translate this language pair. Captions still work.");
                });
            }
        });
    }
}

@implementation Recognizer {
    tinyasr_models *models[2];
    tinyasr_session *stream;
    TinylidModel *identifier;
    NSUInteger source, quiet, zeroFrames;
    BOOL automatic;
    Recognizer *modelOwner;
    double committedThrough;
    NSMutableData *pending;
    void (^emit)(BOOL, NSUInteger, NSString *);
}

- (instancetype)initWithLanguage:(NSUInteger)language output:(void (^)(BOOL, NSUInteger, NSString *))output {
    return [self initWithLanguage:language sharing:nil output:output];
}

- (instancetype)initWithLanguage:(NSUInteger)language sharing:(Recognizer *)owner
                         output:(void (^)(BOOL, NSUInteger, NSString *))output {
    self = [super init];
    if (!self) return nil;
    emit = [output copy];
    char error[512] = {};
    NSString *vadPath = detector(@"silero_vad.onnx");
    if (!vadPath) return nil;
    modelOwner = owner;
    NSInteger mode = [NSUserDefaults.standardUserDefaults integerForKey:@"DecoderMode"];
    CFTypeRef info = IOPSCopyPowerSourcesInfo();
    BOOL battery = info && CFEqual(IOPSGetProvidingPowerSourceType(info),CFSTR(kIOPSBatteryPowerValue));
    if (info) CFRelease(info);
    BOOL conserve = mode == 2 || (mode == 0 && (!bothInputs() || battery || NSProcessInfo.processInfo.lowPowerModeEnabled));
    automatic = language == 2;
    if (language >= speechCodes().count) return nil;
    for (int i=0; i<(automatic ? 2 : 1); i++) {
        if (owner) { models[i] = owner->models[i]; continue; }
        NSString *pack = speechPack(speechCodes()[automatic ? i : language]);
        if (!verifyPack(pack)) return nil;
        NSString *path = [packFolder(pack) stringByAppendingPathComponent:@"speech.tzf"];
        models[i] = tinyasr_load_file(path.fileSystemRepresentation,
                                      vadPath.fileSystemRepresentation,error,sizeof(error));
        if (!models[i]) return nil;
        tinyasr_set_threads(models[i], conserve ? 1 : 3);
    }
    if (language == 2) {
        NSString *path = detector(@"tinylid.bin");
        if (!path) return nil;
        NSData *lid = [NSData dataWithContentsOfFile:path];
        NSData *vad = [NSData dataWithContentsOfFile:vadPath];
        identifier = tinylid_load(lid.bytes, lid.length);
        if (!identifier || tinylid_set_vad(identifier,vad.bytes,vad.length)) return nil;
        pending = NSMutableData.data;
    } else if (![self begin:language]) return nil;
    return self;
}

- (BOOL)begin:(NSUInteger)lang {
    char error[512] = {};
    source = lang;
    committedThrough = 0; // TinyASR timestamps restart with each new stream.
    stream = tinyasr_session_new(models[automatic ? lang : 0], speechCodes()[lang].UTF8String, NULL,4,0,error,sizeof(error));
    return stream != NULL;
}

- (void)events:(const char *)json {
    if (!json || !strcmp(json,"[]")) return;
    NSData *data = [NSData dataWithBytesNoCopy:(void *)json length:strlen(json) freeWhenDone:NO];
    NSArray *events = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    for (NSDictionary *event in events) {
        BOOL final = [event[@"type"] isEqual:@"commit"];
        if (!final && ![event[@"type"] isEqual:@"partial"]) continue;
        NSString *line = captionWords(event,final,&committedThrough);
        if (line.length) emit(final, source, [line copy]);
    }
}

- (void)flush {
    if (!stream) return;
    [self events:tinyasr_session_finish(stream)];
    tinyasr_session_free(stream);
    stream = NULL;
}

// In bilingual mode keep the beginning of a turn until we have enough speech
// to identify it, then replay the entire prefix into the selected recognizer.
- (void)route {
    NSUInteger n = pending.length/sizeof(float);
    if (!n) return;
    char code[32] = {};
    int found = tinylid_detect(identifier, pending.bytes, n, "en,he", code, sizeof(code), NULL);
    if (found == 1 && [self begin:!strcmp(code,"he")])
        [self events:tinyasr_session_push(stream,pending.bytes,n)];
    pending.length = 0;
}

- (void)feed:(const float *)pcm count:(NSUInteger)n {
    // Only skip sustained digital silence, never threshold quiet speech.
    // Allow the longest end-of-turn timeout (three seconds) plus margin.
    if (n && !pcm[0]) {
        NSUInteger i=1;
        while (i<n && pcm[i]==0) i++;
        if (i==n) {
            if (zeroFrames>=4*16000) return;
            zeroFrames+=n;
        } else zeroFrames=0;
    } else zeroFrames=0;
    if (!identifier) {
        [self events:tinyasr_session_push(stream,pcm,n)];
        return;
    }
    while (n) {
        NSUInteger block = MIN(320,n);
        float peak = 0;
        for (NSUInteger i=0; i<block; i++) peak = fmaxf(peak, fabsf(pcm[i]));
        quiet = peak < 0.005 ? quiet + block : 0;
        if (stream) [self events:tinyasr_session_push(stream,pcm,block)];
        else {
            [pending appendBytes:pcm length:block*sizeof(float)];
            if (pending.length >= 16000*sizeof(float) || quiet >= 8000) [self route];
        }
        if (quiet >= 8000) { [self flush]; quiet = 0; }
        pcm += block;
        n -= block;
    }
}

- (void)finish {
    if (pending.length) [self route];
    [self flush];
}
- (void)dealloc {
    if (stream) tinyasr_session_free(stream);
    if (!modelOwner) for (int i=0; i<2; i++) if (models[i]) tinyasr_free(models[i]);
    if (identifier) tinylid_free(identifier);
}
@end

// Exercise the actual bundled libraries without touching any live audio.
int smokeTest(NSString *path, NSUInteger language) {
    NSString *target = LanguageChoice.current.enabled ? LanguageChoice.current.target : nil;
    AVAudioFile *in = [[AVAudioFile alloc] initForReading:[NSURL fileURLWithPath:path] error:nil];
    if (!in || in.processingFormat.sampleRate != 16000 || in.processingFormat.channelCount != 1) return 2;
    __block BOOL partial = NO, final = NO, failed = NO;
    BOOL timing = [NSProcessInfo.processInfo.environment[@"GLANCE_TEST_TIMING"] boolValue];
    BOOL realtime = [NSProcessInfo.processInfo.environment[@"GLANCE_TEST_REALTIME"] boolValue];
    __block NSUInteger frames = 0, first = 0, updates = 0;
    __block NSTimeInterval start = 0, firstWall = 0;
    NSTimeInterval peakDelay = 0;
    NSString *otherPath=NSProcessInfo.processInfo.environment[@"GLANCE_TEST_SECOND_WAV"];
    AVAudioFile *other=otherPath.length ? [[AVAudioFile alloc] initForReading:[NSURL fileURLWithPath:otherPath] error:nil] : nil;
    if (otherPath.length && (!other || other.processingFormat.sampleRate!=16000 || other.processingFormat.channelCount!=1)) return 2;
    BOOL paired = other || [NSProcessInfo.processInfo.environment[@"GLANCE_TEST_PAIR"] boolValue];
    NSMutableArray *left = paired ? NSMutableArray.array : nil;
    NSMutableArray *right = paired ? NSMutableArray.array : nil;
    Recognizer *r = [[Recognizer alloc] initWithLanguage:language output:^(BOOL done, NSUInteger lang, NSString *text) {
        if (!done) {
            if (!partial) {
                first = frames;
                firstWall = NSProcessInfo.processInfo.systemUptime - start;
            }
            updates++;
            partial = YES;
            return;
        }
        final = YES;
        [left addObject:text];
        for (NSString *phrase in [captionPhrases(text) componentsSeparatedByString:@"\n"]) {
            printf("%s\t%s\n",speechCodes()[lang].UTF8String,phrase.UTF8String);
            if (!translationRoute(speechCodes()[lang],target).count) continue;
            NSString *result = translateText(phrase,speechCodes()[lang],target);
            if (![result length]) failed = YES;
            else printf("translation\t%s\n",result.UTF8String);
        }
    }];
    Recognizer *second = paired && r ? [[Recognizer alloc] initWithLanguage:language sharing:r
        output:^(BOOL done,NSUInteger lang,NSString *text) {
            if (done) [right addObject:text];
        }] : nil;
    AVAudioPCMBuffer *buf = [[AVAudioPCMBuffer alloc] initWithPCMFormat:in.processingFormat frameCapacity:320];
    start = NSProcessInfo.processInfo.systemUptime;
    while ([in readIntoBuffer:buf error:nil] && buf.frameLength) @autoreleasepool {
        frames += buf.frameLength;
        NSTimeInterval due = start + frames / 16000.;
        if (realtime) {
            NSTimeInterval wait = due - NSProcessInfo.processInfo.systemUptime;
            if (wait > 0) [NSThread sleepForTimeInterval:wait];
        }
        [r feed:buf.floatChannelData[0] count:buf.frameLength];
        if (!other) [second feed:buf.floatChannelData[0] count:buf.frameLength];
        else if ([other readIntoBuffer:buf error:nil] && buf.frameLength)
            [second feed:buf.floatChannelData[0] count:buf.frameLength];
        if (realtime) peakDelay = MAX(peakDelay, NSProcessInfo.processInfo.systemUptime - due);
    }
    while (other && [other readIntoBuffer:buf error:nil] && buf.frameLength)
        [second feed:buf.floatChannelData[0] count:buf.frameLength];
    [r finish];
    [second finish];
    if (realtime) fprintf(stderr,"first_partial_wall_ms=%.1f peak_feed_overrun_ms=%.1f\n",
                          firstWall*1000, peakDelay*1000);
    if (timing || realtime) fprintf(stderr,"audio_ms=%lu first_partial_audio_ms=%lu partials=%lu\n",
                        frames/16, first/16, updates);
    if (other) {
        if (!second || !right.count) return 3;
        for (NSString *chunk in right) for (NSString *phrase in [captionPhrases(chunk) componentsSeparatedByString:@"\n"])
            fprintf(stderr,"%s\t%s\n",speechCodes()[language].UTF8String,phrase.UTF8String);
    } else if (paired && (!second || ![left isEqual:right])) return 3;
    return partial && final && !failed ? 0 : 1;
}
