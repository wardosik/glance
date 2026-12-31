#import "CaptionStream.h"
#import <QuartzCore/QuartzCore.h>

@implementation CaptionStream {
    NSTextField *_field;
    NSColor *_ink;
    BOOL _translation;
    NSArray<NSString *> *_words;
    NSArray<NSTextCheckingResult *> *_ranges;
    NSMutableArray<NSNumber *> *_starts;
    NSAttributedString *_base;
    NSTimer *_timer;
}

- (instancetype)initWithField:(NSTextField *)field translation:(BOOL)translation {
    if ((self = [super init])) {
        _field = field;
        _ink = field.textColor;
        _translation = translation;
        _starts = NSMutableArray.array;
    }
    return self;
}

- (void)reset {
    [_timer invalidate];
    _timer = nil;
    if ([_base.string isEqual:_field.stringValue]) _field.attributedStringValue = _base;
    _base = nil;
    _words = nil;
    _ranges = nil;
    [_starts removeAllObjects];
}

// Brighten only new words at the advancing edge. Corrections, rewrapping
// and reordered translations must never dim ink the user has already read.
- (void)paintAt:(CFTimeInterval)now {
    NSMutableAttributedString *frame = nil;
    if (!NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        for (NSUInteger i = 0; i < _ranges.count; ++i) {
            double t = (now - _starts[i].doubleValue) / .080;
            if (t >= 1) continue;
            if (!frame) frame = _base.mutableCopy;
            double alpha = 1 - .22 * pow(1 - MAX(0, t), 3);
            NSColor *color = _ink;
            if (!_translation && i+1 == _ranges.count) {
                CGFloat lift = .75 * (1-MAX(0,t));
                color = [_ink blendedColorWithFraction:lift ofColor:NSColor.systemMintColor] ?: _ink;
            }
            [frame addAttribute:NSForegroundColorAttributeName value:[color colorWithAlphaComponent:alpha]
                          range:_ranges[i].range];
        }
    }
    if (frame) {
        _field.attributedStringValue = frame;
    } else {
        [_timer invalidate];
        _timer = nil;
        if (_base) _field.attributedStringValue = _base;
        _base = nil;
    }
}

- (void)updateAnimated:(BOOL)animated {
    if (!_field.stringValue.length || NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        [self reset];
        return;
    }
    static NSRegularExpression *token;
    if (!token) token = [NSRegularExpression regularExpressionWithPattern:@"\\S+" options:0 error:nil];
    NSString *text = _field.stringValue;
    _ranges = [token matchesInString:text options:0 range:NSMakeRange(0,text.length)];
    NSMutableArray *words = [NSMutableArray arrayWithCapacity:_ranges.count];
    NSCharacterSet *punctuation = [NSCharacterSet characterSetWithCharactersInString:@".,!?…:;"];
    for (NSTextCheckingResult *match in _ranges) {
        NSString *word = [text substringWithRange:match.range];
        [words addObject:[word.lowercaseString stringByTrimmingCharactersInSet:punctuation]];
    }

    // Foundation enumerates removals from the end, then insertions from the
    // beginning. Keep the original clocks of words on BOTH sides of an edit.
    CFTimeInterval now = CACurrentMediaTime();
    NSUInteger added = 0;
    BOOL revised = NO;
    for (NSOrderedCollectionChange *change in [words differenceFromArray:_words ?: @[]]) {
        if (change.changeType == NSCollectionChangeRemove) {
            revised = YES;
            [_starts removeObjectAtIndex:change.index];
        } else {
            BOOL append = animated && !revised && change.index == _starts.count;
            double delay = _translation ? 0 : .018 * MIN(added, 2);
            [_starts insertObject:@(append ? now + delay : 0) atIndex:change.index];
            added++;
        }
    }
    _words = words;
    // Rebuild from the fitted, unanimated label, never from a previous fade.
    NSMutableAttributedString *plain = _field.attributedStringValue.mutableCopy;
    [plain addAttribute:NSForegroundColorAttributeName value:_ink range:NSMakeRange(0,plain.length)];
    _base = plain;
    [self paintAt:now];
    if (_base && !_timer) {
        __weak CaptionStream *weakSelf = self;
        _timer = [NSTimer timerWithTimeInterval:1.0/(NSProcessInfo.processInfo.lowPowerModeEnabled ? 30 : 60) repeats:YES block:^(NSTimer *timer) {
            [weakSelf paintAt:CACurrentMediaTime()];
        }];
        [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
    }
}

- (void)dealloc { [_timer invalidate]; }
@end
