// Explicit hardware smoke test. The recognizer counts frames and retains no samples.
#import "Audio.m"

static _Atomic uint64_t frames[2];
static BOOL ready, ended, processed, failed;
@implementation Recognizer {
    BOOL _isMicrophone;
}
- (instancetype)initWithLanguage:(NSUInteger)language sharing:(Recognizer *)owner
                         output:(void (^)(BOOL,NSUInteger,NSString *))output {
    if ((self=[super init])) _isMicrophone=owner!=nil;
    return self;
}
- (instancetype)initWithLanguage:(NSUInteger)language output:(void (^)(BOOL,NSUInteger,NSString *))output {
    return [self initWithLanguage:language sharing:nil output:output];
}
- (void)feed:(const float *)pcm count:(NSUInteger)count { atomic_fetch_add(&frames[_isMicrophone],count); }
- (void)finish {}
@end
uint64_t gc_now(void) { return NSProcessInfo.processInfo.systemUptime*1000; }
void requestMicrophone(void (^done)(BOOL)) {
    done([AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio]==AVAuthorizationStatusAuthorized);
}
void postUtterance(Action action,uint64_t channel,NSString *text,uint64_t signal,uint64_t turn) { abort(); }
void post(Action action,uint64_t arg,NSString *text) {
    if (action==AudioReady) ready=YES;
    if (action==Failed) { failed=YES; NSLog(@"%@",text); }
    if (action==Stopped || action==Failed) ended=YES;
}
void noteActivity(NSString *label) {
    if ([label containsString:@"cancellation enabled"]) processed=YES;
    if ([label containsString:@"dropped"]) failed=YES;
    NSLog(@"%@",label);
}
static void waitFor(double duration) {
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:duration]];
}
// Optional isolated hardware path, no system tap or playback.
@interface MicProbe : Sound
@end
@implementation MicProbe
- (OSStatus)connect { return 0; }
- (OSStatus)activateSystem { return 0; }
@end
// Hold a simulated permission request across cancellation. No device APIs.
static dispatch_semaphore_t entered, resumeSetup;
static int cleaned;
@interface PendingTap : Sound
- (void)startPending;
@end
@implementation PendingTap
- (void)startPending {
    running=YES;
    worker=dispatch_queue_create("glance.test",DISPATCH_QUEUE_SERIAL);
    [self prepareSystem];
}
- (OSStatus)connect {
    dispatch_semaphore_signal(entered);
    dispatch_semaphore_wait(resumeSetup,DISPATCH_TIME_FOREVER);
    return 0;
}
- (OSStatus)activateSystem { abort(); }
- (void)disconnect { cleaned++; }
@end
static int testPending(void) {
    alarm(10);
    for (int i=1;i<=100;i++) @autoreleasepool {
        entered=dispatch_semaphore_create(0); resumeSetup=dispatch_semaphore_create(0);
        ended=NO;
        PendingTap *tap=PendingTap.new;
        active=tap;
        [tap startPending];
        if (dispatch_semaphore_wait(entered,dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC))) return 4;
        if (i%2) { gc_stop(); gc_stop(); }
        else disconnectForQuit();
        for (int j=0;j<50 && active;j++) waitFor(.001);
        if (active || ready || (i%2 && !ended)) return 5;
        dispatch_semaphore_signal(resumeSetup);
        for (int j=0;j<50 && cleaned<i;j++) waitFor(.001);
        if (cleaned!=i || ready) return 6;
    }
    NSLog(@"100 suspended starts cancelled cleanly");
    return 0;
}
int main(int argc,char **argv) {
    @autoreleasepool {
        if (argc==2 && !strcmp(argv[1],"--pending")) return testPending();
        [NSUserDefaults.standardUserDefaults registerDefaults:@{@"Microphone":@2}];
        if (!reducePlaybackEcho() || [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio]!=AVAuthorizationStatusAuthorized) return 2;
        // Hard cutoff even if the OS is awaiting process-tap permission.
        alarm(5);
        BOOL micOnly=argc==2 && !strcmp(argv[1],"--mic-only");
        if (micOnly) { active=MicProbe.new; [active begin:0]; }
        else gc_start(0);
        for (int i=0;i<200 && !ready && !ended;i++) waitFor(.02);
        if (ready) waitFor(.75);
        gc_stop();
        for (int i=0;i<150 && !ended;i++) waitFor(.02);
        uint64_t mac=atomic_load(&frames[0]),mic=atomic_load(&frames[1]);
        waitFor(.20);
        NSLog(@"16 kHz frames Mac %llu, Mic %llu, stopped %d",mac,mic,ended && active==nil);
        return failed || !processed || !ready || !ended || active || !mic || (!micOnly && !mac) ||
            mac!=atomic_load(&frames[0]) || mic!=atomic_load(&frames[1]);
    }
}
