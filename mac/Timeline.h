// Horizontal time scale. Heights show phrase density, not audio levels.
@interface Timeline : NSView
@property(nonatomic, strong) NSArray *rows;
@property NSMutableData *density;
@property NSUInteger binnedRows;
@property NSUInteger index;
@property(copy) void (^jump)(NSUInteger);
@end
@implementation Timeline
- (void)setRows:(NSArray *)rows {
    if (_rows!=rows) _density=nil;
    _rows=rows;
}
- (BOOL)acceptsFirstResponder { return YES; }
- (void)resetCursorRects { [self addCursorRect:self.bounds cursor:NSCursor.crosshairCursor]; }
- (double)stamp:(NSUInteger)i { return [_rows[i][@"t"] doubleValue]; }
- (CGFloat)fraction:(NSUInteger)i {
    return ([self stamp:i]-[self stamp:0])/MAX(1,[self stamp:_rows.count-1]-[self stamp:0]);
}
- (void)drawRect:(NSRect)r {
    CGFloat w=NSWidth(self.bounds)-88;
    [shade(0x1c1d26) setFill];
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:12 yRadius:12] fill];
    NSUInteger count=MAX(1,floor(w/4));
    // Each filtered list is append-only. Moving the playhead only redraws
    // the existing bins, even for a long date range.
    if (!_density || _density.length!=count*2 || _binnedRows!=_rows.count) {
        _density=[NSMutableData dataWithLength:count*2];
        uint8_t *levels=_density.mutableBytes;
        double start=[_rows.firstObject[@"t"] doubleValue];
        double scale=count/MAX(1,[_rows.lastObject[@"t"] doubleValue]-start);
        for (NSDictionary *row in _rows) {
            NSUInteger slot=MIN(count-1,(NSUInteger)(MAX(0,[row[@"t"] doubleValue]-start)*scale));
            NSUInteger bin=slot+([row[@"mic"] boolValue] ? count : 0);
            if (levels[bin]<6) levels[bin]++;
        }
        _binnedRows=_rows.count;
    }
    const uint8_t *bins=_density.bytes;
    NSFont *mono=[NSFont monospacedSystemFontOfSize:10 weight:NSFontWeightMedium];
    for (int t=0;t<2;t++) {
        CGFloat y=61-t*22;
        NSColor *ink=shade(t ? 0x6ce6c0 : 0xb9adff);
        [(t ? @"MIC" : @"MAC") drawAtPoint:NSMakePoint(16,y-6) withAttributes:@{NSFontAttributeName:mono,NSForegroundColorAttributeName:ink}];
        for (NSUInteger i=0;i<count;i++) {
            int n=bins[t*count+i];
            CGFloat h=n ? 6+n*2 : 2;
            [(n ? ink : shade(0x393b48)) setFill];
            NSRectFill(NSMakeRect(54+floor(w*i/count),y-h/2,3,h));
        }
    }
    if (!_rows.count) return;
    BOOL days=[self stamp:_rows.count-1]-[self stamp:0]>86400 || anotherDay(_rows.firstObject[@"t"],_rows.lastObject[@"t"]);
    NSDateFormatter *fmt=NSDateFormatter.new;
    fmt.dateFormat=days ? @"MMM d HH:mm" : @"HH:mm:ss";
    int divisions=_rows.count==1 ? 0 : 5;
    for (int i=0;i<=divisions;i++) {
        CGFloat f=(CGFloat)i/MAX(divisions,1);
        double stamp=[self stamp:0]+f*([self stamp:_rows.count-1]-[self stamp:0]);
        NSString *tick=[fmt stringFromDate:[NSDate dateWithTimeIntervalSince1970:stamp]];
        [tick drawAtPoint:NSMakePoint(54+round(f*(w-(days ? 73 : 49))),7) withAttributes:@{NSFontAttributeName:mono,NSForegroundColorAttributeName:shade(0xb2b4c5)}];
    }
    CGFloat x=54+round([self fraction:MIN(_index,_rows.count-1)]*w);
    [NSColor.whiteColor setFill];
    NSRectFill(NSMakeRect(x-1,25,2,51));
    [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(x-4,72,8,7) xRadius:2 yRadius:2] fill];
}
- (void)mouseDown:(NSEvent *)event {
    [self.window makeFirstResponder:self];
    [self mouseDragged:event];
}
- (void)mouseDragged:(NSEvent *)event {
    if (!_rows.count) return;
    CGFloat f=([self convertPoint:event.locationInWindow fromView:nil].x-54)/(NSWidth(self.bounds)-88);
    NSUInteger lo=0,hi=_rows.count-1;
    while (lo<hi) {
        NSUInteger mid=(lo+hi)/2;
        if ([self fraction:mid]<f) lo=mid+1;
        else hi=mid;
    }
    if (lo && f-[self fraction:lo-1]<[self fraction:lo]-f) lo--;
    _jump(lo);
}
- (void)keyDown:(NSEvent *)event {
    if (event.keyCode==123 && _index) _jump(_index-1);
    else if (event.keyCode==124 && _index+1<_rows.count) _jump(_index+1);
    else [super keyDown:event];
}
@end
