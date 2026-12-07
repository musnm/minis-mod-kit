#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
@interface ModKitNativeShell : NSObject
+ (void)execute:(NSString *)command directory:(NSString *)directory root:(BOOL)root timeout:(double)timeout completion:(void (^)(NSDictionary *result))completion;
@end
NS_ASSUME_NONNULL_END
