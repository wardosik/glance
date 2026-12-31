#import "Insertion.h"
#import <ApplicationServices/ApplicationServices.h>

#define CHECK(c,...) do { if (!(c)) { NSLog(__VA_ARGS__); exit(1); } } while (0)

static void waitFor(double seconds) {
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}
static void step(const char *name) {
    puts(name); fflush(stdout);
    char reply[8];
    if (!fgets(reply,sizeof reply,stdin)) exit(3);
    waitFor(.04);
}
static Insertion *resolve(pid_t pid) {
    __block BOOL complete=NO;
    __block Insertion *field=nil;
    [Insertion resolve:pid valid:^BOOL{return YES;} done:^(Insertion *target) {
        field=target;
        complete=YES;
    }];
    while (!complete) waitFor(.004);
    return field;
}
int main(int argc,char **argv) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        // Only interact with the fixture that launched this child.
        if (!AXIsProcessTrusted() || argc!=2 || atoi(argv[1])!=getppid()) return 2;
        pid_t pid=getppid();
        AXUIElementRef app=AXUIElementCreateApplication(pid);
        AXUIElementSetAttributeValue(app,kAXFrontmostAttribute,kCFBooleanTrue);
        CFRelease(app);
        waitFor(.2);
        for (int i=0;i<100;i++) {
            waitFor(.018);
            Insertion *editor=resolve(pid);
            CHECK([editor write:@"QA 🌍 Москва 12:30. "],@"Insert failed at %i, keep the test editor focused",i);
        }
        step("batch");
        CHECK([resolve(pid) write:[@"abcd" stringByPaddingToLength:3200 withString:@"abcd" startingAtIndex:0]],@"Long insert");
        step("long");
        Insertion *before=resolve(pid);
        step("move"); CHECK(before && ![before write:@"wrong cursor"],@"Reject moved cursor");
        before=resolve(pid);
        step("switch"); CHECK(before && ![before write:@"wrong editor"],@"Reject focus change");
        step("secure"); CHECK(!resolve(pid),@"Reject secure fields");
        step("button"); CHECK(!resolve(pid),@"Reject non-editable controls");
        step("verify");
    }
    return 0;
}
