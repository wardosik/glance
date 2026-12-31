#import <AppKit/AppKit.h>
#import <AVFoundation/AVFoundation.h>

// Event kinds mirror src/main.blood. Only this bridge crosses the Blood ABI.
typedef NS_ENUM(uint64_t, Action) {
    Quit, Toggle, Position, Language, Translate, Preview, CopyText, SaveText, Clear,
    Partial, Final, Translated, Stopped, Failed, Hide, TranslationFailed,
    AudioReady, LookBack, ReturnToLive, PreviousCaption = 21, NextCaption, FinalWithTail = 24,
    ReviewExpired, Recall, ExpireHistory, CopyRecent
};
void post(Action action, uint64_t arg, NSString *text);
static inline BOOL useMicrophone(void) {
    return [NSUserDefaults.standardUserDefaults integerForKey:@"Microphone"] != 0;
}
static inline BOOL bothInputs(void) {
    return [NSUserDefaults.standardUserDefaults integerForKey:@"Microphone"] == 2;
}
static inline NSString *inputName(void) {
    return bothInputs() ? @"System + mic" : useMicrophone() ? @"Microphone" : @"System audio";
}
void releaseTranslations(void);
void requestMicrophone(void (^done)(BOOL));
void gc_stop(void);
void disconnectForQuit(void);
void postRecognition(Action action, uint64_t channel, NSString *text, uint64_t activity);
uint64_t gc_now(void);

// Measure each input independently, before the decoder can queue a final
// correction. Leave even quiet PCM untouched for recognition.
static inline BOOL hasAudioSignal(const float *samples, NSUInteger count) {
    for (NSUInteger i=0; i<count; i++)
        if (fabsf(samples[i]) >= 1.f/32768.f) return YES;
    return NO;
}
void gc_start(uint64_t lang);
BOOL languagesReady(void);
void downloadLanguages(NSButton *anchor);
int smokeTest(NSString *path, NSUInteger language);

@interface Recognizer : NSObject
- (instancetype)initWithLanguage:(NSUInteger)language sharing:(Recognizer *)owner
                         output:(void (^)(BOOL final, NSUInteger source, NSString *text))output;
- (instancetype)initWithLanguage:(NSUInteger)language
                         output:(void (^)(BOOL final, NSUInteger source, NSString *text))output;
- (void)feed:(const float *)pcm count:(NSUInteger)count;
- (void)finish;
@end

typedef NS_OPTIONS(NSUInteger, ReviewState) {
    CanPause = 1, Paused = 2, CanRewind = 4, CanAdvance = 8, ScrollReview = 16
};
static inline NSUInteger recallSeconds(void) {
    NSInteger n = [NSUserDefaults.standardUserDefaults integerForKey:@"RecallSeconds"];
    return n == 60 || n == 120 ? n : 30;
}
bool gc_rolling(void);
BOOL recallAvailable(void);
NSArray *localNames(NSDictionary *json);
void listModels(void (^done)(NSArray *));
NSURLSessionDataTask *cleanSpeech(NSData *data, void (^done)(NSString *));
NSString *selectedModel(void);
void showWorkspace(void);
void markChapter(void);
NSString *historyNotice(void);
void prepareControls(void);
void confirmCopy(void);
void showControls(NSButton *anchor);
void updateControls(BOOL live, BOOL starting, BOOL finishing, BOOL hasShortcut, BOOL hasHistoryKey,
                    NSUInteger pos, NSUInteger lang, BOOL translate, NSUInteger count, ReviewState review);
BOOL captionsEnabled(void);
void refreshDashboard(void);
void toggleDashboard(void);
void toggleCaptions(void);
void enablePlacementCaptions(void);
void syncCaptions(void);
double captionOpacity(void);
void setCaptionOpacity(double value);
void showDictionary(void);
void loadDictionary(void);
BOOL rememberTerm(NSString *heard, NSString *preferred);
NSString *applyTerms(NSString *text);
BOOL suggestTerms(void);
void observeTerms(NSString *text);
void resetSuggestions(void);
NSString *recallShortcut(void);
BOOL changeShortcut(NSEvent *event);
void connectCleanupMenu(NSPopUpButton *menu);
void installSmallModel(void (^done)(NSString *error));
