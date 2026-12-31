#import <AppKit/AppKit.h>

// A single focused target, valid only for the requesting app and selection.
@interface Insertion : NSObject
+ (void)resolve:(pid_t)pid valid:(BOOL (^)(void))valid done:(void (^)(Insertion *))done;
- (BOOL)write:(NSString *)text;
@end
