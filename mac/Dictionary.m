#import "Glance.h"
#import "History.h"
#import <Security/Security.h>

// Main thread only. Counts belong to a single listening session. Only
// deliberately saved terms and corrections go to the local Keychain.
static NSDictionary<NSString *,NSString *> *rules;
static NSRegularExpression *matcher;
static NSMutableDictionary<NSString *,NSNumber *> *counts;
static BOOL learning, loaded;
static void refreshDictionary(void);

static NSDictionary *keyQuery(void) {
    return @{(__bridge id)kSecClass:(__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService:@"com.nirtamir.glance.terms.v1",
        (__bridge id)kSecAttrAccount:@"local"};
}
static void compileRules(NSDictionary *items) {
    rules = [items copy];
    matcher = nil;
    if (!items.count) return;
    NSArray *keys = [items.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a,NSString *b) {
        return [@(b.length) compare:@(a.length)];
    }];
    NSMutableArray *patterns = NSMutableArray.array;
    for (NSString *key in keys) [patterns addObject:[NSRegularExpression escapedPatternForString:key]];
    NSString *word = @"[\\p{L}\\p{M}\\p{N}_]";
    NSString *pattern = [NSString stringWithFormat:@"(?<!%@)(?:%@)(?!%@)",word,[patterns componentsJoinedByString:@"|"],word];
    matcher = [NSRegularExpression regularExpressionWithPattern:pattern options:NSRegularExpressionCaseInsensitive error:nil];
}
void loadDictionary(void) {
    if (loaded) return;
    learning = [NSUserDefaults.standardUserDefaults boolForKey:@"SuggestTerms"];
    if (![NSUserDefaults.standardUserDefaults boolForKey:@"HasTerms"]) { loaded = YES; compileRules(@{}); return; }
    NSMutableDictionary *query = keyQuery().mutableCopy;
    query[(__bridge id)kSecReturnData] = @YES;
    CFTypeRef raw = NULL;
    OSStatus status = SecItemCopyMatching((__bridge CFDictionaryRef)query,&raw);
    if (status!=errSecSuccess && status!=errSecItemNotFound) return;
    NSData *data = CFBridgingRelease(raw);
    NSDictionary *items = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : @{};
    if (![items isKindOfClass:NSDictionary.class] || items.count>64) return;
    for (id key in items) if (![items[key] isKindOfClass:NSString.class]) return;
    compileRules(items);
    loaded = YES;
}

static BOOL storeRules(NSDictionary *items) {
    if (!loaded || items.count>64) return NO;
    NSData *data = [NSJSONSerialization dataWithJSONObject:items options:0 error:nil];
    if (!data || data.length>3800) return NO;
    NSDictionary *query = keyQuery();
    NSDictionary *fields = @{(__bridge id)kSecValueData:data,
        (__bridge id)kSecAttrAccessible:(__bridge id)kSecAttrAccessibleWhenUnlockedThisDeviceOnly};
    OSStatus result;
    if (!items.count) {
        result = SecItemDelete((__bridge CFDictionaryRef)query);
        if (result == errSecItemNotFound) result = errSecSuccess;
    } else {
        result = SecItemUpdate((__bridge CFDictionaryRef)query,(__bridge CFDictionaryRef)fields);
        if (result == errSecItemNotFound) {
            NSMutableDictionary *entry = query.mutableCopy;
            [entry addEntriesFromDictionary:fields];
            result = SecItemAdd((__bridge CFDictionaryRef)entry,NULL);
        }
    }
    if (result != errSecSuccess) return NO;
    [NSUserDefaults.standardUserDefaults setBool:items.count!=0 forKey:@"HasTerms"];
    compileRules(items);
    refreshDictionary();
    return YES;
}

BOOL rememberTerm(NSString *heard, NSString *preferred) {
    NSString *key = [heard stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].lowercaseString;
    NSString *value = [preferred stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!key.length) key = value.lowercaseString;
    if (!value.length || value.length>64 || key.length>64 ||
        [key rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location!=NSNotFound ||
        [value rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location!=NSNotFound) return NO;
    NSMutableDictionary *next = rules.mutableCopy;
    next[key] = value;
    return next && storeRules(next);
}
NSString *applyTerms(NSString *text) {
    if (!matcher || !text.length) return text;
    NSArray *matches = [matcher matchesInString:text options:0 range:NSMakeRange(0,text.length)];
    if (!matches.count) return text;
    NSMutableString *result = text.mutableCopy;
    for (NSTextCheckingResult *match in matches.reverseObjectEnumerator) {
        NSString *replacement = rules[[text substringWithRange:match.range].lowercaseString];
        if (replacement) [result replaceCharactersInRange:match.range withString:replacement];
    }
    return result;
}
BOOL suggestTerms(void) { return learning; }
void resetSuggestions(void) { counts = nil; refreshDictionary(); }
void observeTerms(NSString *text) {
    if (!learning || historyMode()==1) return;
    if (!counts) counts = NSMutableDictionary.dictionary;
    NSMutableSet *seen = NSMutableSet.set;
    [text enumerateSubstringsInRange:NSMakeRange(0,text.length) options:NSStringEnumerationByWords
        usingBlock:^(NSString *word,NSRange r,NSRange extended,BOOL *stop) {
            if (word.length<5 || word.length>36 || [word rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet].location!=NSNotFound) return;
            NSString *key = word.lowercaseString;
            if (rules[key] || [seen containsObject:key] || (!counts[key] && counts.count>=384)) return;
            [seen addObject:key];
            counts[key] = @([counts[key] integerValue]+1);
            if (counts[key].integerValue == 3) refreshDictionary();
        }];
}
static NSArray *suggestedWords(void) {
    NSMutableArray *words = NSMutableArray.array;
    for (NSString *key in counts) if (counts[key].integerValue>=3 && !rules[key]) [words addObject:key];
    [words sortUsingComparator:^NSComparisonResult(NSString *a,NSString *b) { return [counts[b] compare:counts[a]]; }];
    return [words subarrayWithRange:NSMakeRange(0,MIN(16,words.count))];
}

@interface WordBook : NSWindowController <NSWindowDelegate>
@property NSTextField *heard, *preferred, *note;
@property NSPopUpButton *saved, *suggestions;
@property NSButton *learn, *remove;
@end
static WordBook *book;
@implementation WordBook
- (instancetype)init {
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,434,334)
        styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable backing:NSBackingStoreBuffered defer:NO];
    if (!(self=[super initWithWindow:w])) return nil;
    w.title = @"Glance  ·  Personal dictionary";
    w.releasedWhenClosed = NO;
    w.delegate = self;
    w.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    w.backgroundColor = [NSColor colorWithSRGBRed:.09 green:.09 blue:.115 alpha:1];
    [w center];
    NSTextField *heading = [NSTextField labelWithString:@"Names & corrections"];
    heading.font = [NSFont systemFontOfSize:19 weight:NSFontWeightSemibold];
    heading.frame = NSMakeRect(20,286,330,28);
    _saved = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(18,242,302,30)];
    _saved.target=self; _saved.action=@selector(select:);
    _remove=[NSButton buttonWithTitle:@"Remove" target:self action:@selector(remove:)];
    _remove.frame=NSMakeRect(322,242,95,30);
    _heard = [[NSTextField alloc] initWithFrame:NSMakeRect(21,201,188,27)];
    _preferred = [[NSTextField alloc] initWithFrame:NSMakeRect(219,201,194,27)];
    _heard.placeholderString=@"Heard as  ·  open ai";
    _preferred.placeholderString=@"Preferred  ·  OpenAI";
    for (NSTextField *field in @[_heard,_preferred]) {
        field.automaticTextCompletionEnabled = NO;
        [field setAccessibilityLabel:field.placeholderString];
    }
    NSButton *save = [NSButton buttonWithTitle:@"Save word or correction" target:self action:@selector(save:)];
    save.frame=NSMakeRect(17,160,400,32);
    save.keyEquivalent=@"\r";
    _learn = [NSButton checkboxWithTitle:@"Suggest repeated terms and learn from edits" target:self action:@selector(toggle:)];
    _learn.frame=NSMakeRect(21,123,398,24);
    _suggestions = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(18,83,399,30)];
    _suggestions.target=self; _suggestions.action=@selector(select:);
    _note=[NSTextField wrappingLabelWithString:@""];
    _note.frame=NSMakeRect(22,12,388,61);
    _note.textColor=NSColor.secondaryLabelColor;
    _note.font=[NSFont systemFontOfSize:12];
    for (NSView *v in @[heading,_saved,_remove,_heard,_preferred,save,_learn,_suggestions,_note]) [w.contentView addSubview:v];
    return self;
}
- (void)refresh {
    NSString *selected = _saved.selectedItem.representedObject;
    [_saved removeAllItems];
    [_saved addItemWithTitle:[NSString stringWithFormat:@"%lu saved  ·  Add a word…",(unsigned long)rules.count]];
    for (NSString *key in [rules.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        [_saved addItemWithTitle:[NSString stringWithFormat:@"%@   →   %@",key,rules[key]]];
        _saved.lastItem.representedObject=key;
    }
    if (selected && rules[selected]) [_saved selectItemAtIndex:[_saved indexOfItemWithRepresentedObject:selected]];
    _remove.enabled = _saved.indexOfSelectedItem>0;
    [_suggestions removeAllItems];
    [_suggestions addItemWithTitle:learning ? @"Heard in three or more lines this session" : @"Suggestions are off"];
    for (NSString *word in suggestedWords()) [_suggestions addItemWithTitle:word];
    _learn.state=learning;
    _suggestions.enabled = learning && _suggestions.numberOfItems>1;
}
- (void)select:(NSPopUpButton *)sender {
    NSString *key = sender==_saved ? sender.selectedItem.representedObject : sender.indexOfSelectedItem>0 ? sender.title : nil;
    if (sender!=_saved) [_saved selectItemAtIndex:0];
    _heard.stringValue=key ?: @"";
    _preferred.stringValue=key ? rules[key] ?: key : @"";
    _remove.enabled = _saved.indexOfSelectedItem>0;
}
- (void)save:(id)sender {
    if (rememberTerm(_heard.stringValue,_preferred.stringValue)) {
        [_saved selectItemAtIndex:0];
        [self select:_saved];
        _note.stringValue=@"Saved on this Mac. New speech uses the preferred spelling. Past transcripts stay unchanged.";
    } else _note.stringValue=@"Couldn’t save. Check Keychain access, enter 1–64 characters or remove an old entry.";
}
- (void)remove:(id)sender {
    NSString *key = _saved.selectedItem.representedObject;
    if (!key) return;
    NSMutableDictionary *next=rules.mutableCopy;
    [next removeObjectForKey:key];
    if (storeRules(next)) { [self select:_saved]; _note.stringValue=@"Removed from this Mac."; }
    else _note.stringValue=@"Couldn’t update the Keychain.";
}
- (void)toggle:(NSButton *)sender {
    learning=sender.state==NSControlStateValueOn;
    [NSUserDefaults.standardUserDefaults setBool:learning forKey:@"SuggestTerms"];
    resetSuggestions();
}
- (void)windowWillClose:(NSNotification *)note {
    _heard.stringValue=_preferred.stringValue=@"";
    [_suggestions removeAllItems];
    [_saved removeAllItems];
}
@end
static void refreshDictionary(void) { if (book.window.visible) [book refresh]; }
void showDictionary(void) {
    loadDictionary();
    if (!book) book=WordBook.new;
    [book refresh];
    book.note.stringValue=loaded ? @"Enter a spelling on the right. Add what you hear on the left if needed. Saved words stay in Keychain. Suggestions clear on Stop and are off in Rolling mode." : @"Unlock your Keychain to edit saved terms.";
    [NSApp activate];
    [book showWindow:nil];
}
