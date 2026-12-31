#import "Glance.h"
#import <fcntl.h>
#import <CommonCrypto/CommonDigest.h>

// This is the only network operation here. No user data enters the request.
static NSURL *weights(void) {
    NSURL *support=[NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    return [support URLByAppendingPathComponent:@"Glance/Models/Qwen-0.5B-q4_0.gguf"];
}
BOOL modelInstalled(void) {
    return [NSFileManager.defaultManager attributesOfItemAtPath:weights().path error:nil].fileSize==428730208;
}
static BOOL verifiedDownload(NSURL *file) {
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
    return n==0 && [digest isEqual:@"7671c0c304e6ce5a7fc577bcb12aba01e2c155cc2efd29b2213c95b18edaf6ed"];
}
void installSmallModel(void (^done)(NSString *)) {
    NSURL *url=[NSURL URLWithString:@"https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/9217f5db79a29953eb74d5343926648285ec7e67/qwen2.5-0.5b-instruct-q4_0.gguf"];
    NSURLSession *session=[NSURLSession sessionWithConfiguration:NSURLSessionConfiguration.ephemeralSessionConfiguration];
    [[session downloadTaskWithURL:url completionHandler:^(NSURL *file,NSURLResponse *reply,NSError *error){
        NSFileManager *fm=NSFileManager.defaultManager;
        NSURL *target=weights();
        BOOL ok=file && !error && [(NSHTTPURLResponse *)reply statusCode]==200 && verifiedDownload(file)
            && [fm createDirectoryAtURL:target.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil]
            && ([fm fileExistsAtPath:target.path] ? [fm replaceItemAtURL:target withItemAtURL:file backupItemName:nil options:0 resultingItemURL:nil error:nil] : [fm moveItemAtURL:file toURL:target error:nil]);
        dispatch_async(dispatch_get_main_queue(),^{ done(ok ? nil : @"Couldn’t download and verify Qwen. Check your connection and free space."); });
    }] resume];
    [session finishTasksAndInvalidate];
}

// Use a bounded, short-lived helper. Only its private pipes carry text.
NSProgress *cleanSpeech(NSData *data,void (^done)(NSString *)) {
    NSProgress *job=[NSProgress progressWithTotalUnitCount:1];
    NSTask *task=NSTask.new;
    task.executableURL=[NSBundle.mainBundle.bundleURL URLByAppendingPathComponent:@"Contents/Helpers/GlancePolish"];
    task.arguments=@[weights().path];
    NSPipe *inPipe=NSPipe.pipe,*outPipe=NSPipe.pipe;
    task.standardInput=inPipe;
    task.standardOutput=outPipe;
    task.standardError=NSFileHandle.fileHandleWithNullDevice;
    job.cancellationHandler=^{ if (task.running) [task terminate]; };
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{ @autoreleasepool {
        NSDictionary *request=[NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        NSString *speech=[request[@"prompt"] stringByReplacingOccurrencesOfString:@"<|" withString:@"< |"];
        NSString *input=[NSString stringWithFormat:@"<|im_start|>system\n%@<|im_end|>\n<|im_start|>user\n%@<|im_end|>\n<|im_start|>assistant\n",request[@"system"],speech];
        NSData *bytes=[input dataUsingEncoding:NSUTF8StringEncoding];
        NSString *result=nil;
        if (speech.length && bytes.length<24000 && !job.cancelled && [task launchAndReturnError:nil]) {
            fcntl(inPipe.fileHandleForWriting.fileDescriptor,F_SETNOSIGPIPE,1);
            if (job.cancelled && task.running) [task terminate];
            else [inPipe.fileHandleForWriting writeData:bytes error:nil];
            [inPipe.fileHandleForWriting closeFile];
            NSData *response=[outPipe.fileHandleForReading readDataToEndOfFileAndReturnError:nil];
            [task waitUntilExit];
            if (!task.terminationStatus && response.length)
                result=[[[NSString alloc] initWithData:response encoding:NSUTF8StringEncoding] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        }
        dispatch_async(dispatch_get_main_queue(),^{ if (!job.cancelled) done(result); });
    }});
    return job;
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
