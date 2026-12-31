#import "Glance.h"
#import "Echo.h"
// A fixed delay and a second independent signal. No devices or recordings.
static double residual, nearEnergy;
static NSUInteger offset;
@implementation Recognizer
- (instancetype)initWithLanguage:(NSUInteger)language sharing:(Recognizer *)owner output:(void (^)(BOOL,NSUInteger,NSString *))output { return self; }
- (instancetype)initWithLanguage:(NSUInteger)language output:(void (^)(BOOL,NSUInteger,NSString *))output { return self; }
- (void)finish {}
- (void)feed:(const float *)pcm count:(NSUInteger)count {
    for (int j=0;j<count;j++,offset++) {
        if (offset>=16000*8) nearEnergy+=pcm[j]*pcm[j];
        else if (offset>=16000*6) residual+=pcm[j]*pcm[j];
    }
}
@end
int main(void) {
    @autoreleasepool {
        Echo echo={.state=speex_echo_state_init(EchoBlock,2400)};
        int rate=16000;
        speex_echo_ctl(echo.state,SPEEX_ECHO_SET_SAMPLING_RATE,&rate);
        float ring[4096]={};
        double before=0, speech=0;
        Recognizer *decoder=Recognizer.new;
        srand(151);
        for (int i=0;i<1000;i++) {
            float playback[EchoBlock],mic[EchoBlock];
            for (int j=0;j<EchoBlock;j++) {
                int index=i*EchoBlock+j;
                playback[j]=ring[index%4096]=(rand()/(float)RAND_MAX-.5f)*.4f;
                float reflection=.3*ring[(index+4096-480)%4096];
                float near=i<800 ? 0 : (rand()/(float)RAND_MAX-.5f)*.2f;
                mic[j]=reflection+near;
                if (i>=600 && i<800) before+=reflection*reflection;
                speech+=near*near;
            }
            referenceAudio(&echo,playback,EchoBlock);
            reduceEcho(&echo,mic,EchoBlock,decoder);
        }
        speex_echo_state_destroy(echo.state);
        printf("Echo reduction %.1f dB, simultaneous independent energy ratio %.3f, frames %lu\n",10*log10(before/residual),nearEnergy/speech,(unsigned long)offset);
        return offset!=160000 || residual>before*.1 || nearEnergy/speech<.65 || nearEnergy/speech>1.3;
    }
}
