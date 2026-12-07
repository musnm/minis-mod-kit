#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
@interface ModKitAppCatalog : NSObject
+ (NSArray<NSDictionary *> *)installedApps:(BOOL)includeSystem error:(NSError * _Nullable * _Nullable)error __attribute__((swift_error(none)));
@end
NS_ASSUME_NONNULL_END
