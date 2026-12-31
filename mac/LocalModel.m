#import "Glance.h"

// Only the model picker and an explicit Recall can contact the loopback service.
// Don't allow a redirect to forward speech, or persist request bodies in caches.
@interface LocalOnly : NSObject <NSURLSessionTaskDelegate>
@end
@implementation LocalOnly
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task
        willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request
        completionHandler:(void (^)(NSURLRequest *))completion {
    completion(nil);
}
@end

static NSURLSessionDataTask *request(NSString *route, NSData *data, void (^done)(NSDictionary *)) {
    NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    config.URLCache = nil;
    config.HTTPCookieStorage = nil;
    config.HTTPShouldSetCookies = NO;
    config.URLCredentialStorage = nil;
    config.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    config.connectionProxyDictionary = @{};
    config.timeoutIntervalForResource = data ? 30 : 3;
    NSURLSession *client = [NSURLSession sessionWithConfiguration:config delegate:LocalOnly.new delegateQueue:nil];
    NSString *url = [@"http://127.0.0.1:11434/api/" stringByAppendingString:route];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:url]];
    if (data) {
        req.HTTPMethod = @"POST";
        req.HTTPBody = data;
        [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    }
    NSURLSessionDataTask *task = [client dataTaskWithRequest:req completionHandler:^(NSData *reply, NSURLResponse *response, NSError *error) {
        id json = nil;
        if (!error && [(NSHTTPURLResponse *)response statusCode] == 200 && reply.length)
            json = [NSJSONSerialization JSONObjectWithData:reply options:0 error:nil];
        dispatch_async(dispatch_get_main_queue(), ^{ done([json isKindOfClass:NSDictionary.class] ? json : nil); });
    }];
    [task resume];
    [client finishTasksAndInvalidate];
    return task;
}

NSArray *localNames(NSDictionary *json) {
    NSMutableArray *names = NSMutableArray.array;
    if (![json[@"models"] isKindOfClass:NSArray.class]) return names;
    for (id entry in json[@"models"]) {
        if (![entry isKindOfClass:NSDictionary.class] || entry[@"remote_host"] || entry[@"remote_model"]) continue;
        NSString *name = entry[@"name"];
        if (![name isKindOfClass:NSString.class] || !name.length || [name localizedCaseInsensitiveContainsString:@"cloud"]) continue;
        [names addObject:name];
    }
    return [names sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
}

void listModels(void (^done)(NSArray *)) {
    request(@"tags",nil,^(NSDictionary *json) { done(json ? localNames(json) : nil); });
}

NSURLSessionDataTask *cleanSpeech(NSData *data, void (^done)(NSString *)) {
    return request(@"generate",data,^(NSDictionary *json) {
        NSString *result = json[@"response"];
        if (![result isKindOfClass:NSString.class] || ![json[@"done"] isEqual:@YES] ||
            [json[@"done_reason"] isEqual:@"length"]) { done(nil); return; }
        done([result stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]);
    });
}
