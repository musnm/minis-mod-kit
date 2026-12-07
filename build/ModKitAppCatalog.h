#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
@interface ModKitAppCatalog : NSObject
+ (NSArray<NSDictionary *> *)installedApps:(BOOL)includeSystem error:(NSError * _Nullable * _Nullable)error;
@end
NS_ASSUME_NONNULL_END
