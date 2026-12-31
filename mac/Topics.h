#import <Foundation/Foundation.h>

// Keep the original language and timestamps. No generated claims or persistent index.
static BOOL topicBoundary(NSString *words, double duration) {
    if (duration >= 900) return YES;
    if (duration < 15) return NO;
    static NSRegularExpression *change;
    if (!change) change = [NSRegularExpression regularExpressionWithPattern:
        @"^(?:okay,? |so,? |and )?(?:switching gears|on (another|a different) note|moving on to|next (topic|item)|let.s (?:move on|talk about)|changing the subject|pasemos a|cambiando de tema|passons à|接下来|下一个话题|ننتقل إلى|अगला विषय)"
        options:NSRegularExpressionCaseInsensitive error:nil];
    return [change firstMatchInString:words options:0 range:NSMakeRange(0,MIN(words.length,100))]!=nil;
}

static NSString *topicTitle(NSArray *rows) {
    NSString *text = rows.firstObject[@"text"] ?: @"";
    for (NSDictionary *row in rows) {
        if (text.length>=16 || [row[@"t"] doubleValue]-[rows.firstObject[@"t"] doubleValue]>60) break;
        if ([row[@"text"] length]>text.length) text = row[@"text"];
    }
    static NSRegularExpression *intro;
    if (!intro) intro = [NSRegularExpression regularExpressionWithPattern:
        @"^(?:(?:okay|so|well|great|yeah|right)[, .]+)*(?:let.s (?:review|discuss|talk about)|next topic|moving on to|can we (?:review|discuss)|we need to (?:review|discuss))?[, :]*(?:the )?"
        options:NSRegularExpressionCaseInsensitive error:nil];
    NSRange start = [intro rangeOfFirstMatchInString:text options:0 range:NSMakeRange(0,text.length)];
    if (start.length && NSMaxRange(start)<text.length) text = [text substringFromIndex:NSMaxRange(start)];
    text = [text stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@" .?!。？！"]];
    if (!text.length) return @"Conversation";
    NSRange initial = [text rangeOfComposedCharacterSequenceAtIndex:0];
    return [text stringByReplacingCharactersInRange:initial withString:[text substringWithRange:initial].uppercaseString];
}

static NSString *pointType(NSString *text) {
    static NSArray *patterns;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        NSMutableArray *compiled = NSMutableArray.array;
        for (NSString *pattern in @[@"[?？؟]",@"we (?:agreed|decided)|it.s decided|approved|final decision|agreed to|decidimos|acordamos|nous avons décidé|决定|اتفقنا|तय किया",
            @"(?:i|we)(?:.ll| will| need to| have to| am going to) |action item|please (send|check|update|review)|voy a |tenemos que |je vais |il faut |我会|سأ|हमें"])
            [compiled addObject:[NSRegularExpression regularExpressionWithPattern:pattern options:NSRegularExpressionCaseInsensitive error:nil]];
        patterns = compiled;
    });
    for (NSUInteger i=0;i<patterns.count;i++)
        if ([patterns[i] firstMatchInString:text options:0 range:NSMakeRange(0,text.length)])
            return @[@"Question",@"Decision",@"Next step"][i];
    return @"Highlight";
}

// Prefer a mix of decisions, actions, questions and substantive context.
// Return indices into the filtered chapter so a click always lands on its evidence.
static NSArray<NSNumber *> *topicPoints(NSArray *rows) {
    NSMutableArray *ranked = NSMutableArray.array;
    NSMutableSet *seen = NSMutableSet.set;
    NSMutableDictionary *counts = NSMutableDictionary.dictionary;
    for (NSUInteger i=0;i<rows.count;i++) {
        NSString *text = rows[i][@"text"];
        if ([seen containsObject:text.lowercaseString]) continue;
        [seen addObject:text.lowercaseString];
        NSString *type = pointType(text);
        NSInteger n = [counts[type] integerValue];
        counts[type] = @(n+1);
        NSInteger weight = [type isEqual:@"Decision"] ? 8 : [type isEqual:@"Next step"] ? 6 : [type isEqual:@"Question"] ? 4 : 0;
        NSInteger score = weight + MIN(4,(NSInteger)text.length/16) - MIN(5,n);
        if (text.length<12 && rows.count>1 && !weight) score -= 5;
        [ranked addObject:@{@"i":@(i),@"score":@(score)}];
    }
    [ranked sortUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b){
        NSComparisonResult result = [b[@"score"] compare:a[@"score"]];
        return result ?: [a[@"i"] compare:b[@"i"]];
    }];
    NSMutableArray *chosen = NSMutableArray.array;
    for (NSDictionary *entry in ranked) {
        if (chosen.count==4) break;
        if (chosen.count && [entry[@"score"] intValue]<0) continue;
        [chosen addObject:entry[@"i"]];
    }
    return [chosen sortedArrayUsingSelector:@selector(compare:)];
}
