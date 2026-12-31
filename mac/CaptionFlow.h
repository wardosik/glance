#import <AppKit/AppKit.h>

// Show the newest readable portion at the selected size.
@interface CaptionFlow : NSObject
@property BOOL outlined;
- (instancetype)initWithField:(NSTextField *)field;
- (BOOL)show:(NSString *)text width:(CGFloat)width rtl:(BOOL)rtl;
- (void)reset;
@end
