#import <Foundation/Foundation.h>

// Called from the main-thread event loop. Storage and Keychain access run on
// one private queue. No audio, drafts or translations enter the archive.
NSInteger historyMode(void);
void quietKeychain(void);
BOOL historyIsLocked(NSString *message);
void requestHistoryAccess(void (^done)(BOOL));
void noteActivity(NSString *label);
NSString *recentActivity(void);
void beginHistory(void);
void recordWords(NSString *words, BOOL mic, uint64_t turn);
void displayDraft(NSString *words, BOOL mic);
void resetDrafts(void);
void forgetSession(void);
void fileSummary(NSDictionary *original,NSString *summary,void (^done)(BOOL));
void loadHistory(double start,double end,int limit,void (^done)(NSArray *rows, NSString *warning));
void eraseHistory(void (^done)(BOOL));
void flushHistory(void);
void historyChanged(void);
void historyAppended(NSDictionary *row);
void reviseWords(NSDictionary *original, NSString *words, void (^done)(BOOL));
NSString *textFolder(void);
void setTextFolder(NSString *directory);
void finishHistory(void);
