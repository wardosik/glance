#import "Glance.h"
#import "History.h"
#import "Echo.h"
#import <CoreAudio/CoreAudio.h>
#import <CoreAudio/AudioHardware.h>
#import <CoreAudio/CATapDescription.h>
#import <CoreAudio/AudioHardwareTapping.h>
#import <stdatomic.h>

// Core Audio writes to this single-producer ring. Only the worker resamples,
// decodes or allocates buffers. System sound is never sent to a file.
enum { Capacity = 131072, Chunk = 4096 };
typedef struct {
    _Atomic uint64_t write, read, dropped;
    _Atomic int64_t epoch;
    double rate;
    unsigned wakeFrames;
    float samples[Capacity];
} Ring;

@interface Sound : NSObject {
    AudioObjectID tap, aggregate;
    AudioDeviceIOProcID proc;
    Ring ring;
    dispatch_queue_t worker;
    dispatch_source_t wake;
    AVAudioEngine *mic;
    Recognizer *decoder;
    AVAudioConverter *converter;
    AVAudioPCMBuffer *input, *output;
    BOOL running, connecting, started;
    uint64_t lastSignal;
    int64_t fed;
    SpeechTurn turn;
    Sound *secondary;
    Echo *echo;
    __weak Sound *parent;
}
@end

static Sound *active;

static void receive(Ring *r, const AudioBufferList *list, dispatch_source_t signal, uint64_t hostTime) {
    if (!list || list->mNumberBuffers == 0) return;
    AudioBuffer b = list->mBuffers[0];
    if (!b.mData || b.mNumberChannels != 1) return;
    uint64_t start = atomic_load(&r->write);
    unsigned n = b.mDataByteSize/sizeof(float);
    if (n > Capacity - (start - atomic_load(&r->read))) {
        atomic_fetch_add(&r->dropped,n);
        return;
    }
    // Periodically refresh the input clock origins. Distinct devices may drift.
    if (hostTime && (start%32768<n || !atomic_load(&r->epoch))) {
        double time=[AVAudioTime secondsForHostTime:hostTime];
        atomic_store(&r->epoch,llround((time-start/r->rate)*16000));
    }
    unsigned pos = start % Capacity;
    unsigned first = MIN(n,Capacity-pos);
    memcpy(r->samples+pos,b.mData,first*sizeof(float));
    if (n>first) memcpy(r->samples,(float *)b.mData+first,(n-first)*sizeof(float));
    atomic_store(&r->write,start+n);
    // Coalesce small device callbacks into at most 25 ms of input.
    // Even the last short buffer is drained when capture stops.
    if (start+n-atomic_load(&r->read) >= r->wakeFrames) dispatch_source_merge_data(signal,1);
}

@implementation Sound
- (void)drain {
    @autoreleasepool {
        uint64_t end = atomic_load(&ring.write);
        uint64_t at = atomic_load(&ring.read);
        while (at < end) {
            unsigned n = (unsigned)MIN(MIN(Chunk,end-at),Capacity-(at%Capacity));
            input.frameLength = n;
            memcpy(input.floatChannelData[0],ring.samples+(at%Capacity),n*sizeof(float));
            at += n;
            atomic_store(&ring.read,at);
            __block BOOL consumed = NO;
            NSError *error = nil;
            output.frameLength = 0;
            [converter convertToBuffer:output error:&error withInputFromBlock:^AVAudioBuffer *(AVAudioPacketCount count, AVAudioConverterInputStatus *status) {
                if (consumed) { *status = AVAudioConverterInputStatus_NoDataNow; return nil; }
                consumed = YES;
                *status = AVAudioConverterInputStatus_HaveData;
                return self->input;
            }];
            if (error) {
                dispatch_async(dispatch_get_main_queue(), ^{ Sound *owner = self->parent ?: self;
                    if (active==owner && owner->running) [owner end:error.localizedDescription]; });
                return;
            }
            if (output.frameLength) {
                const float *pcm = output.floatChannelData[0];
                if (hasAudioSignal(pcm,output.frameLength)) {
                    if (!lastSignal) noteActivity(parent || (!secondary && useMicrophone()) ? @"Mic · First signal" : @"Mac · First signal");
                    lastSignal = gc_now();
                    observeTurn(&turn,pcm,output.frameLength,lastSignal);
                }
                if (secondary && secondary->echo) referenceAudio(secondary->echo,pcm,output.frameLength);
                if (echo) {
                    Sound *system=parent;
                    int64_t ref=system ? atomic_load(&system->ring.epoch) : 0;
                    int64_t near=atomic_load(&ring.epoch);
                    // Allow 10 ms of reference lookahead for callback skew.
                    int64_t expected=fed-echo->used+near-ref+160;
                    if (ref && near && (!echo->aligned || llabs(expected-echo->cursor)>80)) {
                        echo->aligned=YES;
                        echo->cursor=expected;
                    }
                    reduceEcho(echo,pcm,output.frameLength,decoder);
                    fed+=output.frameLength;
                }
                else [decoder feed:pcm count:output.frameLength];
            }
        }
    }
}

- (OSStatus)connect {
    CATapDescription *desc = [[CATapDescription alloc] initMonoGlobalTapButExcludeProcesses:@[]];
    desc.name = @"Glance captions";
    desc.privateTap = YES;
    desc.muteBehavior = CATapUnmuted;
    OSStatus result = AudioHardwareCreateProcessTap(desc,&tap);
    if (result) return result;
    AudioStreamBasicDescription format = {};
    UInt32 size = sizeof(format);
    AudioObjectPropertyAddress address = {kAudioTapPropertyFormat,kAudioObjectPropertyScopeGlobal,kAudioObjectPropertyElementMain};
    result = AudioObjectGetPropertyData(tap,&address,0,NULL,&size,&format);
    if (result) return result;
    if (format.mFormatID != kAudioFormatLinearPCM || !(format.mFormatFlags & kAudioFormatFlagIsFloat) ||
        format.mBitsPerChannel != 32 || format.mChannelsPerFrame != 1 || format.mSampleRate <= 0) return kAudioFormatUnsupportedDataFormatError;
    if (![self setupBuffers:format.mSampleRate]) return kAudioFormatUnsupportedDataFormatError;
    return [self startSystem:desc];
}

- (BOOL)setupBuffers:(double)rate {
    if (rate <= 0) return NO;
    ring.rate=rate;
    ring.wakeFrames = MIN(Chunk,MAX(1,rate/40));
    AVAudioFormat *native = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:rate channels:1];
    AVAudioFormat *speech = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:16000 channels:1];
    input = [[AVAudioPCMBuffer alloc] initWithPCMFormat:native frameCapacity:Chunk];
    output = [[AVAudioPCMBuffer alloc] initWithPCMFormat:speech frameCapacity:ceil(Chunk*16000/rate)+128];
    converter = [[AVAudioConverter alloc] initFromFormat:native toFormat:speech];
    if (!input || !output || !converter) return NO;
    wake = dispatch_source_create(DISPATCH_SOURCE_TYPE_DATA_ADD,0,0,worker);
    __weak Sound *weakSelf = self;
    dispatch_source_set_event_handler(wake,^{ [weakSelf drain]; });
    dispatch_resume(wake);
    return YES;
}

- (OSStatus)startSystem:(CATapDescription *)desc {
    OSStatus result;
    NSDictionary *config = @{
        @kAudioAggregateDeviceNameKey:@"Glance",
        @kAudioAggregateDeviceUIDKey:NSUUID.UUID.UUIDString,
        @kAudioAggregateDeviceIsPrivateKey:@YES,
        @kAudioAggregateDeviceTapAutoStartKey:@YES,
        @kAudioAggregateDeviceTapListKey:@[@{@kAudioSubTapUIDKey:desc.UUID.UUIDString,@kAudioSubTapDriftCompensationKey:@YES}]
    };
    result = AudioHardwareCreateAggregateDevice((__bridge CFDictionaryRef)config,&aggregate);
    if (result) return result;
    Ring *r = &ring;
    dispatch_source_t signal = wake;
    result = AudioDeviceCreateIOProcIDWithBlock(&proc,aggregate,NULL,
        ^(const AudioTimeStamp *now,const AudioBufferList *in,const AudioTimeStamp *start,AudioBufferList *out,const AudioTimeStamp *end){
            receive(r,in,signal,start && (start->mFlags & kAudioTimeStampHostTimeValid) ? start->mHostTime : 0);
        });
    return result;
}
- (OSStatus)activateSystem { return AudioDeviceStart(aggregate,proc); }

// The system permission dialog can hold AudioDeviceCreateIOProcIDWithBlock
// indefinitely. Create an inert tap off-main. Only the live owner may start it.
- (void)prepareSystem {
    connecting=YES;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        OSStatus status=[self connect];
        dispatch_async(dispatch_get_main_queue(),^{
            self->connecting=NO;
            if (!self->running) { [self disconnect]; return; }
            OSStatus error=status ?: [self activateSystem];
            if (error) {
                [self end:[NSString stringWithFormat:@"Couldn’t start system audio (%d). Check Glance under System Settings → Privacy & Security → Screen & System Audio Recording, then try again.",(int)error]];
            } else {
                self->started=YES;
                if (self->secondary) [self->secondary startMicrophone];
                else post(AudioReady,0,nil);
            }
        });
    });
}

// Separate input rings and resamplers. Both sessions share model weights on one serial worker.
- (void)startMicrophone {
    mic = AVAudioEngine.new;
    AVAudioInputNode *node = mic.inputNode;
    if (echo) noteActivity(@"Mic · Passive echo cancellation enabled");
    else if (parent) noteActivity(@"Mic · Raw input");
    AVAudioFormat *format = [node outputFormatForBus:0];
    if (!format.channelCount || format.commonFormat != AVAudioPCMFormatFloat32 ||
        format.interleaved || ![self setupBuffers:format.sampleRate]) {
        mic = nil;
        [(parent ?: self) end:@"No compatible microphone. Check Sound settings."];
        return;
    }
    __weak Sound *weakSelf = self;
    [node installTapOnBus:0 bufferSize:1024 format:format block:^(AVAudioPCMBuffer *buf, AVAudioTime *when) {
        Sound *sound = weakSelf;
        if (!sound) return;
        receive(&sound->ring,buf.audioBufferList,sound->wake,when.hostTimeValid ? when.hostTime : 0);
    }];
    NSError *error = nil;
    if (![mic startAndReturnError:&error]) {
        [(parent ?: self) end:(error.localizedDescription ?: @"Microphone unavailable.")];
        return;
    }
    post(AudioReady,0,nil);
}

// The signal timestamp travels with the result. A delayed answer after
// silence must not borrow activity from another input or a later session.
- (void)prepareDecoder:(NSUInteger)language sharing:(Recognizer *)owner {
    __weak Sound *weakSelf = self;
    NSUInteger offset = owner ? 1000 : 0;
    decoder = [[Recognizer alloc] initWithLanguage:language sharing:owner
        output:^(BOOL final,NSUInteger lang,NSString *text) {
            Sound *channel = weakSelf;
            if (!channel || !channel->lastSignal) return;
            uint64_t signal = channel->lastSignal, start=channel->turn.start;
            dispatch_async(dispatch_get_main_queue(),^{
                if (active == channel || (active && active->secondary == channel))
                    postUtterance(final ? Final : Partial,offset+lang,text,signal,start);
            });
        }];
}

- (void)begin:(NSUInteger)language {
    running = YES;
    worker = dispatch_queue_create("glance.recognition", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,QOS_CLASS_USER_INITIATED,0));
    BOOL dual = bothInputs();
    if (dual) {
        secondary = Sound.new;
        secondary->parent = self;
        secondary->worker = worker;
        if (reducePlaybackEcho()) {
            Echo *e=calloc(1,sizeof(Echo));
            if (e) e->state=speex_echo_state_init(EchoBlock,2400);
            if (!e || !e->state) { free(e); [self end:@"Echo cancellation unavailable."]; return; }
            int rate=16000;
            speex_echo_ctl(e->state,SPEEX_ECHO_SET_SAMPLING_RATE,&rate);
            secondary->echo=e;
        }
    }
    dispatch_async(worker,^{
        [self prepareDecoder:language sharing:nil];
        if (dual && self->decoder) [self->secondary prepareDecoder:language sharing:self->decoder];
        dispatch_async(dispatch_get_main_queue(),^{
            if (!self->running) return;
            if (!self->decoder || (dual && !self->secondary->decoder)) { [self end:@"Couldn’t load the language pack. Choose the language again to retry the download."]; return; }
            if (useMicrophone()) {
                requestMicrophone(^(BOOL granted) {
                    if (!self->running) return;
                    if (granted && self->secondary) [self prepareSystem];
                    else if (granted) [self startMicrophone];
                    else [self end:nil];
                });
                return;
            }
            [self prepareSystem];
        });
    });
}

- (void)dealloc {
    if (echo) { speex_echo_state_destroy(echo->state); free(echo); }
}
- (void)disconnect {
    if (mic) {
        [mic.inputNode removeTapOnBus:0];
        [mic stop];
        mic = nil;
    }
    if (proc) {
        if (started) AudioDeviceStop(aggregate,proc);
        AudioDeviceDestroyIOProcID(aggregate,proc);
    }
    if (wake) dispatch_source_cancel(wake);
    if (aggregate) AudioHardwareDestroyAggregateDevice(aggregate);
    if (tap) AudioHardwareDestroyProcessTap(tap);
}

- (void)finishChannel {
    [self drain];
    uint64_t dropped=atomic_load(&ring.dropped);
    if (dropped) noteActivity([NSString stringWithFormat:@"%@ · %llu input frames dropped",parent || (!secondary && useMicrophone()) ? @"Mic" : @"Mac",dropped]);
    if (echo) flushEcho(echo,decoder,YES);
    [decoder finish];
    decoder = nil;
}

- (BOOL)detachInputs {
    if (!running) return NO;
    running = NO;
    [secondary disconnect];
    // While connecting there is no active IOProc. Its completion owns
    // cleanup and checks running before activating either input.
    if (!connecting) [self disconnect];
    return YES;
}

- (void)end:(NSString *)error {
    if (![self detachInputs]) return;
    dispatch_async(worker,^{
        [self finishChannel];
        [self->secondary finishChannel];
        dispatch_async(dispatch_get_main_queue(),^{
            if (active == self) active = nil;
            post(error ? Failed : Stopped,0,error);
        });
    });
}
@end

void gc_start(uint64_t language) {
    active = [Sound new];
    [active begin:language];
}
void gc_stop(void) { [active end:nil]; }

// Quit is different from stopping a session to save its final words.
// Disconnect synchronously and let process exit discard unfinished drafts.
void disconnectForQuit(void) {
    [active detachInputs];
    active = nil;
}
