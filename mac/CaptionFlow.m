#import "CaptionFlow.h"

@implementation CaptionFlow {
    NSTextField *_field;
    NSFont *_font;
    NSColor *_ink;
    NSString *_text;
    CGFloat _width;
    BOOL _rtl, _paintedOutline;
}
- (instancetype)initWithField:(NSTextField *)field {
    if (!(self = [super init])) return nil;
    _field = field;
    _font = field.font;
    _ink = field.textColor;
    return self;
}
- (void)reset {
    _text = nil;
    _field.stringValue = @"";
}
- (BOOL)show:(NSString *)text width:(CGFloat)width rtl:(BOOL)rtl {
    if (_paintedOutline == _outlined && _width == width && _rtl == rtl && [_text isEqualToString:text]) return NO;
    _paintedOutline = _outlined;
    _width = width;
    _rtl = rtl;
    _text = [text copy];
    _field.baseWritingDirection = rtl ? NSWritingDirectionRightToLeft : NSWritingDirectionLeftToRight;
    _field.alignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
    NSMutableParagraphStyle *style = NSMutableParagraphStyle.new;
    style.lineBreakStrategy = NSLineBreakStrategyNone;
    style.alignment = _field.alignment;
    style.baseWritingDirection = _field.baseWritingDirection;
    // Fit the tail, never shrink the chosen type. Search only on overflow.
    NSDictionary *attrs = @{NSFontAttributeName:_font, NSParagraphStyleAttributeName:style,
                            NSForegroundColorAttributeName:_ink};
    if (_outlined) {
        NSMutableDictionary *stroked=attrs.mutableCopy;
        stroked[NSStrokeColorAttributeName]=NSColor.blackColor;
        stroked[NSFontAttributeName]=[NSFont systemFontOfSize:_font.pointSize weight:NSFontWeightBold];
        stroked[NSStrokeWidthAttributeName]=@(-3.5);
        attrs=stroked;
    }
    BOOL (^fits)(NSUInteger) = ^BOOL(NSUInteger start) {
        NSString *suffix = start ? [@"… " stringByAppendingString:[text substringFromIndex:start]] : text;
        self->_field.attributedStringValue = [[NSAttributedString alloc] initWithString:suffix attributes:attrs];
        return ceil([self->_field.cell cellSizeForBounds:NSMakeRect(0,0,width,CGFLOAT_MAX)].height)
            <= NSHeight(self->_field.frame);
    };
    if (text.length && !fits(0)) {
        NSUInteger lo = 0, hi = text.length;
        while (lo < hi) {
            NSUInteger mid = lo + (hi-lo)/2;
            NSRange unit = [text rangeOfComposedCharacterSequenceAtIndex:mid];
            if (fits(unit.location)) hi = unit.location;
            else lo = NSMaxRange(unit);
        }
        NSRange gap = [text rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet
                                          options:0 range:NSMakeRange(lo,text.length-lo)];
        if (gap.location != NSNotFound && gap.location-lo < 22 && NSMaxRange(gap)<text.length &&
            lo && ![NSCharacterSet.whitespaceAndNewlineCharacterSet characterIsMember:[text characterAtIndex:lo-1]])
            lo = NSMaxRange(gap);
        fits(lo);
    } else if (!text.length) _field.stringValue = @"";
    return YES;
}
@end
