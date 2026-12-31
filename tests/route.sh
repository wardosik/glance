#!/bin/bash
# Exercise the production Carbon registration, UI callback, Blood event loop,
# recent mic selection and AX insertion. The test executable has no audio input.
set -eu
testdir="$PWD/build/route"
mkdir -p "$testdir/build"
cp -R src mac package.blood "$testdir"
mkdir -p "$testdir/.deps/tinyasr/target/release"
cp -R .deps/tinyasr/include "$testdir/.deps/tinyasr"
cp .deps/tinyasr/target/release/libtinyasr.a "$testdir/.deps/tinyasr/target/release/"
cp build/libglancemt.a "$testdir/build/"
export GLANCE_MODEL_DIR="$PWD/build/test-models"
cd "$testdir"
cp ../../assets/languages.json build/; mkdir -p assets; cp ../../assets/languages.json assets/
cat >mac/Audio.m <<'CODE'
#import "Glance.h"
void gc_start(uint64_t language) {
    dispatch_async(dispatch_get_main_queue(),^{
    post(AudioReady,0,nil);
    postRecognition(Final,0,@"Never insert system audio.",gc_now());
    postRecognition(Final,1000,@"Microphone only.",gc_now());
    postRecognition(Partial,1000,@"Live words.",gc_now());
    });
}
void gc_stop(void) { post(Stopped,0,nil); }
void disconnectForQuit(void) {}
CODE
sed -i '' 's/"speexdsp", //' package.blood
sed -i '' 's|, ".deps/speexdsp-1.2.1/include"||' package.blood
sed -i '' '/^uint64_t gc_open(void)/i\
void startFixture(void);
 /        return saved;/i\
        startFixture();
 /        loadDictionary();/c\
        [NSUserDefaults.standardUserDefaults setVolatileDomain:@{@"Microphone":@2,@"HistoryMode":@1,@"LightCleanup":@NO,@"LocalQwen":@NO,@"InsertShortcut":@{@"code":@18,@"flags":@(optionKey),@"label":@"⌥1"}} forName:NSArgumentDomain];\
        [LanguageChoice.current chooseSource:@"en"]; LanguageChoice.current.enabled=NO;
 /        pid_t pid=insertPID;/a\
        if (pid!=getppid()) {fprintf(stderr,"bad check line %d front %d parent %d live %d key %d\n",__LINE__,NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier,getppid(),live,!!recallKey);exit(3);}
' mac/Host.m
cat >>mac/Host.m <<'CODE'
extern void pressMenuInsert(void);
static void checkParent(void) {
    if (NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier!=getppid()) {fprintf(stderr,"bad check line %d front %d parent %d live %d key %d\n",__LINE__,NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier,getppid(),live,!!recallKey);exit(3);}
}
void startFixture(void) {
    alarm(13);
    if (!AXIsProcessTrusted() || !CGPreflightPostEventAccess()) exit(3);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,300*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        AXUIElementRef app=AXUIElementCreateApplication(getppid());
        AXUIElementSetAttributeValue(app,kAXFrontmostAttribute,kCFBooleanTrue);
        CFRelease(app);
    });
    post(Toggle,0,nil);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,800*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        checkParent();
        if (!live || !recallKey || ![recallShortcut() isEqual:@"⌥1"]) {fprintf(stderr,"bad check line %d front %d parent %d live %d key %d\n",__LINE__,NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier,getppid(),live,!!recallKey);exit(3);}
        for (int i=0;i<2;i++) {
            CGEventRef e=CGEventCreateKeyboardEvent(NULL,kVK_ANSI_1,!i);
            CGEventSetFlags(e,i ? 0 : kCGEventFlagMaskAlternate);
            CGEventPost(kCGHIDEventTap,e);
            CFRelease(e);
        }
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,4200*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        checkParent();
        [host openControls:item.button];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,300*NSEC_PER_MSEC),dispatch_get_main_queue(),^{ pressMenuInsert(); });
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,6*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        fprintf(stderr,"%s\n",recentActivity().UTF8String);
        exit(0);
    });
}
CODE
cat >>mac/Controls.m <<'CODE'
void pressMenuInsert(void) { [controls.recallLabel performClick:nil]; }
CODE
blood build --release -o build/route-test
# Model a foreground editor. macOS can activate another app instead of
# restoring a background accessory when the transient popover closes.
sed -e 's/setActivationPolicy(.accessory)/setActivationPolicy(.regular)/' -e 's/build\/insert-test/build\/route-test/' -e 's/driver.terminationStatus == 0 \&\& stages == 7/driver.terminationStatus == 0 \&\& field.string == "Microphone only. Live words.Microphone only. Live words."/' -e 's/AppKit insertion, focus and secure field checks passed/Option-1 and Insert last passed in AppKit/' ../../tests/native-editor.swift >route.swift
swift route.swift
if [[ -n "${ELECTRON:-}" ]]; then
    sed -e 's|build/insert-test|build/route-test|' -e 's/assert.equal(checked,7)/assert.equal(await js("d.textContent"),"Microphone only. Live words.Microphone only. Live words.")\n  assert.equal(await js("submits"),0)/' -e 's/Electron insertion, focus, secure field and no-submit checks passed/Electron Option-1 and Insert last passed/' ../../tests/editor.cjs >route.cjs
    "$ELECTRON" route.cjs
fi
