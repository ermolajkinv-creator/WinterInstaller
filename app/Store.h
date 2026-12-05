#import <Foundation/Foundation.h>

extern NSString *const WGSource;
NSArray<NSDictionary *> *WGReadInstalled(NSError **error);
NSArray<NSDictionary *> *WGReadAvailable(void);
NSArray<NSString *> *WGConfiguredSources(void);
NSString *WGSimulate(NSString *action,NSString *identifier);
BOOL WGIsIdentifier(NSString *value);
BOOL WGCanApply(NSString *action,NSString *identifier);
NSString *WGApply(NSString *action,NSString *identifier,BOOL *success);
