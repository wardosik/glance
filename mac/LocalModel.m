#import "Glance.h"
#import <fcntl.h>
#import <stdatomic.h>
#import <CommonCrypto/CommonDigest.h>

// This is the only network operation here. No user data enters the request.
static NSURL *weights(void) {
    NSURL *support=[NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    return [support URLByAppendingPathComponent:@"Glance/Models/Qwen-0.5B-q4_0.gguf"];
}
BOOL modelInstalled(void) {
    return [NSFileManager.defaultManager attributesOfItemAtPath:weights().path error:nil].fileSize==428730208;
}
static NSURL *whisperFile(void) {
#ifdef GLANCE_MODEL_TEST
    NSString *path=NSProcessInfo.processInfo.environment[@"GLANCE_WHISPER_TEST_MODEL"];
    if (path.length) return [NSURL fileURLWithPath:path];
#endif
    return [weights().URLByDeletingLastPathComponent URLByAppendingPathComponent:@"ggml-small.en.bin"];
}
BOOL whisperInstalled(void) {
    return [NSFileManager.defaultManager attributesOfItemAtPath:whisperFile().path error:nil].fileSize==487614201;
}
static BOOL checkModel(NSURL *file,BOOL whisper) {
    NSInputStream *stream=[NSInputStream inputStreamWithURL:file];
    [stream open];
    CC_SHA256_CTX ctx;
    CC_SHA256_Init(&ctx);
    uint8_t buffer[65536],bytes[CC_SHA256_DIGEST_LENGTH];
    NSInteger n;
    while ((n=[stream read:buffer maxLength:sizeof(buffer)])>0) CC_SHA256_Update(&ctx,buffer,(CC_LONG)n);
    [stream close];
    CC_SHA256_Final(bytes,&ctx);
    NSMutableString *digest=NSMutableString.string;
    for (int i=0;i<sizeof(bytes);i++) [digest appendFormat:@"%02x",bytes[i]];
    return n==0 && [digest isEqual:whisper ? @"c6138d6d58ecc8322097e0f987c32f1be8bb0a18532a3f88f734d1bbf9c41e5d" : @"7671c0c304e6ce5a7fc577bcb12aba01e2c155cc2efd29b2213c95b18edaf6ed"];
}
static BOOL verifiedDownload(NSURL *file) { return checkModel(file,NO); }
void installInsertModel(BOOL whisper,void (^done)(NSString *)) {
    NSURL *url=[NSURL URLWithString:whisper ? @"https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small.en.bin" : @"https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/9217f5db79a29953eb74d5343926648285ec7e67/qwen2.5-0.5b-instruct-q4_0.gguf"];
    NSURLSession *session=[NSURLSession sessionWithConfiguration:NSURLSessionConfiguration.ephemeralSessionConfiguration];
    [[session downloadTaskWithURL:url completionHandler:^(NSURL *file,NSURLResponse *reply,NSError *error){
        NSFileManager *fm=NSFileManager.defaultManager;
        NSURL *target=whisper ? whisperFile() : weights();
        BOOL ok=file && !error && [(NSHTTPURLResponse *)reply statusCode]==200 && (whisper ? checkModel(file,YES) : verifiedDownload(file))
            && [fm createDirectoryAtURL:target.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil]
            && ([fm fileExistsAtPath:target.path] ? [fm replaceItemAtURL:target withItemAtURL:file backupItemName:nil options:0 resultingItemURL:nil error:nil] : [fm moveItemAtURL:file toURL:target error:nil]);
        dispatch_async(dispatch_get_main_queue(),^{ done(ok ? nil : @"Couldn’t download and verify the model. Check your connection and free space."); });
    }] resume];
    [session finishTasksAndInvalidate];
}

// Use a bounded, short-lived helper. Only its private pipes carry text.
static NSProgress *runLocal(NSData *bytes,BOOL whisper,void (^done)(NSString *)) {
    NSProgress *job=[NSProgress progressWithTotalUnitCount:1];
    NSTask *task=NSTask.new;
    task.executableURL=[NSBundle.mainBundle.bundleURL URLByAppendingPathComponent:whisper ? @"Contents/Helpers/GlanceWhisper" : @"Contents/Helpers/GlancePolish"];
    task.arguments=whisper ? @[ @"transcribe",whisperFile().path,@"-", @"--chunks" ] : @[weights().path];
    NSPipe *inPipe=NSPipe.pipe,*outPipe=NSPipe.pipe;
    task.standardInput=inPipe;
    task.standardOutput=outPipe;
    task.standardError=NSFileHandle.fileHandleWithNullDevice;
    job.cancellationHandler=^{ if (task.running) [task terminate]; };
    __block BOOL timeout=NO;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,15*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        if (!job.cancelled && task.running) { timeout=YES; [task terminate]; }
    });
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{ @autoreleasepool {
        NSString *result=nil;
        if (bytes.length && bytes.length<=(whisper ? 3840044 : 23999) && !job.cancelled && [task launchAndReturnError:nil]) {
            fcntl(inPipe.fileHandleForWriting.fileDescriptor,F_SETNOSIGPIPE,1);
            if (job.cancelled && task.running) [task terminate];
            else [inPipe.fileHandleForWriting writeData:bytes error:nil];
            [inPipe.fileHandleForWriting closeFile];
            NSData *response=[outPipe.fileHandleForReading readDataToEndOfFileAndReturnError:nil];
            [task waitUntilExit];
            if (!task.terminationStatus && response.length)
                result=[[[NSString alloc] initWithData:response encoding:NSUTF8StringEncoding] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        }
        dispatch_async(dispatch_get_main_queue(),^{ if (!job.cancelled) done(timeout ? nil : result); });
    }});
    return job;
}

NSProgress *cleanSpeech(NSData *data,void (^done)(NSString *)) {
    NSDictionary *request=[NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    NSString *speech=[request[@"prompt"] stringByReplacingOccurrencesOfString:@"<|" withString:@"< |"];
    NSString *input=[NSString stringWithFormat:@"<|im_start|>system\n%@<|im_end|>\n<|im_start|>user\n%@<|im_end|>\n<|im_start|>assistant\n",request[@"system"],speech];
    NSData *bytes=[input dataUsingEncoding:NSUTF8StringEncoding];
    return runLocal(speech.length ? bytes : nil,NO,done);
}

// Optional English second pass. Disabled by default. The recognizer worker
// writes one post-echo input into a bounded PCM16 ring, never on the IO thread.
static NSLock *ringLock;
static NSMutableData *samples;
static NSUInteger cursor,filled;
static _Atomic int source;
void configureWhisper(BOOL enabled,BOOL secondary,NSUInteger seconds) {
    if (!ringLock) ringLock=NSLock.new;
    [ringLock lock];
    atomic_store(&source,0);
    if (samples) memset_s(samples.mutableBytes,samples.length,0,samples.length);
    samples=enabled ? [NSMutableData dataWithLength:32000*MIN(120,MAX(1,seconds))] : nil;
    cursor=filled=0;
    if (enabled) atomic_store(&source,secondary ? 2 : 1);
    [ringLock unlock];
}
void feedWhisper(const float *pcm,NSUInteger n,BOOL secondary) {
    int track=secondary ? 2 : 1;
    if (atomic_load(&source)!=track) return;
    [ringLock lock];
    if (atomic_load(&source)==track) {
        int16_t *buffer=samples.mutableBytes;
        NSUInteger capacity=samples.length/2;
        for (NSUInteger i=0;i<n;i++) {
            buffer[cursor++]=(int16_t)(fmaxf(-1,fminf(1,pcm[i]))*32767);
            if (cursor==capacity) cursor=0;
        }
        filled=MIN(capacity,filled+n);
    }
    [ringLock unlock];
}
NSData *snapshotWhisper(void) {
    if (!atomic_load(&source)) return nil;
    [ringLock lock];
    uint32_t size=(uint32_t)(filled*2);
    uint32_t header[]={0x46464952,36+size,0x45564157,0x20746d66,16,0x00010001,16000,32000,0x00100002,0x61746164,size};
    NSMutableData *wav=nil;
    if (size>=8000) {
        wav=[NSMutableData dataWithBytes:header length:sizeof(header)];
        if (size==samples.length && cursor<filled)
            [wav appendBytes:(const int16_t *)samples.bytes+cursor length:size-2*cursor];
        [wav appendBytes:samples.bytes length:2*cursor];
    }
    [ringLock unlock];
    return wav;
}
NSProgress *transcribeEnglish(NSData *wav,void (^done)(NSString *)) {
    return runLocal(wav,YES,done);
}

// Small models may answer speech or invent details. Accept typography only.
NSString *checkedCleanup(NSString *original,NSString *candidate) {
    if (!candidate.length) return original;
    NSCharacterSet *punctuation=[NSCharacterSet characterSetWithCharactersInString:@" .,!?;:…“”\""];
    NSString *(^normalized)(NSString *)=^NSString *(NSString *s) {
        NSMutableArray *words=NSMutableArray.array;
        for (NSString *piece in [s.lowercaseString componentsSeparatedByCharactersInSet:punctuation])
            if (piece.length) [words addObject:piece];
        return [words componentsJoinedByString:@" "];
    };
    return [normalized(original) isEqual:normalized(candidate)] ? candidate : original;
}
