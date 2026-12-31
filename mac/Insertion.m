#import "Insertion.h"
#import <ApplicationServices/ApplicationServices.h>
#import <Carbon/Carbon.h>

static id readAX(AXUIElementRef element, CFStringRef key) {
    CFTypeRef value=NULL;
    if (element) AXUIElementCopyAttributeValue(element,key,&value);
    return CFBridgingRelease(value);
}

static BOOL chromium(NSRunningApplication *app) {
    NSString *bundle=app.bundleIdentifier;
    if ([bundle hasPrefix:@"com.google.Chrome"] || [bundle hasPrefix:@"org.chromium.Chromium"] ||
        [bundle hasPrefix:@"com.microsoft.edgemac"] || [bundle hasPrefix:@"com.brave.Browser"]) return YES;
    NSString *path=[app.bundleURL URLByAppendingPathComponent:@"Contents/Frameworks/Electron Framework.framework"].path;
    return path && [NSFileManager.defaultManager fileExistsAtPath:path];
}

static BOOL same(id a,id b) { return a==b || [a isEqual:b]; }
static BOOL foreground(pid_t pid) {
    return pid>0 && pid!=getpid() && NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier==pid;
}

static id focused(AXUIElementRef owner,pid_t pid) {
    id field=readAX(owner,kAXFocusedUIElementAttribute);
    if (!field) {
        AXUIElementRef system=AXUIElementCreateSystemWide();
        AXUIElementSetMessagingTimeout(system,.12);
        field=readAX(system,kAXFocusedUIElementAttribute);
        CFRelease(system);
    }
    pid_t actual=0;
    if (!field || AXUIElementGetPid((__bridge AXUIElementRef)field,&actual)!=kAXErrorSuccess || actual!=pid) return nil;
    AXUIElementSetMessagingTimeout((__bridge AXUIElementRef)field,.12);
    return field;
}

static BOOL editable(AXUIElementRef ref,BOOL web) {
    if (!ref || [readAX(ref,kAXSubroleAttribute) isEqual:@"AXSecureTextField"] ||
        [readAX(ref,CFSTR("AXProtectedContent")) boolValue]) return NO;
    id role=readAX(ref,kAXRoleAttribute);
    Boolean writable=false;
    BOOL selected=AXUIElementIsAttributeSettable(ref,kAXSelectedTextAttribute,&writable)==kAXErrorSuccess && writable;
    if (!web) return selected;
    // Chromium advertises AXSelectedText writes that succeed without updating
    // contenteditable. Only send text events to a verified, focused editor.
    if (!([role isEqual:@"AXTextField"] || [role isEqual:@"AXTextArea"] || [role isEqual:@"AXComboBox"])) return NO;
    if (![readAX(ref,kAXFocusedAttribute) boolValue] || ![readAX(ref,kAXEnabledAttribute) boolValue]) return NO;
    if (!readAX(ref,kAXSelectedTextRangeAttribute)) return NO;
    if (selected) return YES;
    return AXUIElementIsAttributeSettable(ref,kAXValueAttribute,&writable)==kAXErrorSuccess && writable;
}

@implementation Insertion {
    id _owner, _window, _field, _range;
    BOOL _web;
    pid_t _pid;
}
+ (void)resolve:(pid_t)pid valid:(BOOL (^)(void))valid done:(void (^)(Insertion *))done {
    if (!valid()) return;
    if (!foreground(pid) || !AXIsProcessTrusted()) { done(nil); return; }
    Insertion *target=Insertion.new;
    target->_pid=pid;
    target->_web=chromium(NSWorkspace.sharedWorkspace.frontmostApplication);
    AXUIElementRef app=AXUIElementCreateApplication(pid);
    AXUIElementSetMessagingTimeout(app,.12);
    target->_owner=CFBridgingRelease(app);
    target->_window=readAX(app,kAXFocusedWindowAttribute);
    [target resolveAttempt:0 valid:valid done:done];
}

- (void)resolveAttempt:(NSUInteger)attempt valid:(BOOL (^)(void))valid done:(void (^)(Insertion *))done {
    if (!valid()) return;
    AXUIElementRef app=(__bridge AXUIElementRef)_owner;
    if (!foreground(_pid) || !same(_window,readAX(app,kAXFocusedWindowAttribute))) { done(nil); return; }
    _field=focused(app,_pid);
    AXUIElementRef ref=(__bridge AXUIElementRef)_field;
    if (editable(ref,_web)) {
        _range=readAX(ref,kAXSelectedTextRangeAttribute);
        done(self);
        return;
    }
    id role=readAX(ref,kAXRoleAttribute);
    BOOL loading=!ref || [role isEqual:@"AXGroup"] || [role isEqual:@"AXWebArea"] || [role isEqual:@"AXWindow"];
    if (!loading || attempt>=(_web ? 19 : 2)) { done(nil); return; }
    if (!attempt && _web) {
        AXUIElementSetAttributeValue(app,CFSTR("AXManualAccessibility"),kCFBooleanTrue);
        AXUIElementSetAttributeValue(app,CFSTR("AXEnhancedUserInterface"),kCFBooleanTrue);
    }
    // Cold Electron renderers build their accessibility tree asynchronously.
    // Never wait on the audio worker or retry a write.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(attempt<4 ? 45 : 200)*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        [self resolveAttempt:attempt+1 valid:valid done:done];
    });
}

- (BOOL)write:(NSString *)text {
    AXUIElementRef app=(__bridge AXUIElementRef)_owner, field=(__bridge AXUIElementRef)_field;
    if (!text.length || !foreground(_pid) || !same(_window,readAX(app,kAXFocusedWindowAttribute)) ||
        !same(_field,focused(app,_pid)) || !editable(field,_web) ||
        !same(_range,readAX(field,kAXSelectedTextRangeAttribute)) || !foreground(_pid)) return NO;
    if (!_web) return AXUIElementSetAttributeValue(field,kAXSelectedTextAttribute,(__bridge CFStringRef)text)==kAXErrorSuccess;
    // One process-targeted Unicode payload. No Return event, pasteboard or
    // per-character typing that could continue into the next app.
    NSString *line=[[text componentsSeparatedByCharactersInSet:NSCharacterSet.controlCharacterSet] componentsJoinedByString:@" "];
    if (line.length>16384) return NO;
    NSMutableData *storage=[NSMutableData dataWithLength:line.length*sizeof(unichar)];
    [line getCharacters:storage.mutableBytes range:NSMakeRange(0,line.length)];
    CGEventRef down=CGEventCreateKeyboardEvent(NULL,kVK_ANSI_A,true);
    CGEventRef up=CGEventCreateKeyboardEvent(NULL,kVK_ANSI_A,false);
    BOOL ok=down && up && CGPreflightPostEventAccess();
    if (ok) {
        CGEventSetFlags(down,0); CGEventSetFlags(up,0);
        CGEventKeyboardSetUnicodeString(down,line.length,storage.bytes);
        CGEventKeyboardSetUnicodeString(up,line.length,storage.bytes);
        UniCharCount length=0;
        CGEventKeyboardGetUnicodeString(down,0,&length,NULL);
        ok=length==line.length && foreground(_pid);
        if (ok) { CGEventPostToPid(_pid,down); CGEventPostToPid(_pid,up); }
    }
    if (down) CFRelease(down);
    if (up) CFRelease(up);
    return ok;
}
@end
