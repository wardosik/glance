// Worker-only mono echo cancellation. Both streams are already at 16 kHz.
// The near queue absorbs callback skew, including decoder stalls. We never
// open an output, modify a playback stream or write audio to disk.
#import <speex/speex_echo.h>
enum { EchoBlock=160, EchoBuffer=16384, NearBuffer=1600 };
typedef struct {
    SpeexEchoState *state;
    int16_t reference[EchoBuffer];
    float pending[NearBuffer];
    int64_t written, cursor, audibleUntil;
    int used;
    BOOL aligned;
} Echo;
static inline int16_t pcm16(float f) { return (int16_t)lrintf(fminf(32767,fmaxf(-32768,f*32768))); }
static inline void referenceAudio(Echo *e,const float *pcm,NSUInteger count) {
    for (NSUInteger i=0;i<count;i++) {
        int16_t sample=pcm16(pcm[i]);
        e->reference[e->written++ % EchoBuffer]=sample;
        if (sample) e->audibleUntil=e->written+2400;
    }
}
static inline void flushEcho(Echo *e,Recognizer *decoder,BOOL ending) {
    int taken=0;
    while (e->used-taken>=EchoBlock) {
        int64_t end=e->cursor+EchoBlock;
        if (!ending && end>e->written && e->used-taken<NearBuffer) break;
        float *mic=e->pending+taken;
        if (e->cursor>=0 && e->cursor>=e->written-EchoBuffer && end<=e->written && e->cursor<e->audibleUntil) {
            int16_t near[EchoBlock],far[EchoBlock],clean[EchoBlock];
            for (int j=0;j<EchoBlock;j++) {
                near[j]=pcm16(mic[j]);
                far[j]=e->reference[(e->cursor+j)%EchoBuffer];
            }
            speex_echo_cancellation(e->state,near,far,clean);
            for (int j=0;j<EchoBlock;j++) mic[j]=clean[j]/32768.f;
        }
        taken+=EchoBlock;
        e->cursor=end;
    }
    if (ending) taken=e->used;
    if (taken) {
        [decoder feed:e->pending count:taken];
        e->used-=taken;
        if (e->used) memmove(e->pending,e->pending+taken,e->used*sizeof(float));
    }
}
static inline void reduceEcho(Echo *e,const float *pcm,NSUInteger count,Recognizer *decoder) {
    while (count) {
        NSUInteger n=MIN(count,NearBuffer-e->used);
        memcpy(e->pending+e->used,pcm,n*sizeof(float));
        e->used+=n;
        flushEcho(e,decoder,NO);
        pcm+=n;
        count-=n;
    }
}
