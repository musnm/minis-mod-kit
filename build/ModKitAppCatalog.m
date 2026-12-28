#import "ModKitAppCatalog.h"
#import <objc/message.h>
#import <dlfcn.h>

static NSError *ModKitCatalogError(NSInteger code, NSString *message) {
    return [NSError errorWithDomain:@"ModKitApps" code:code userInfo:@{NSLocalizedDescriptionKey: message}];
}

@implementation ModKitAppCatalog
+ (NSArray<NSDictionary *> *)installedApps:(BOOL)includeSystem error:(NSError **)error {
    @try {
        dlopen("/System/Library/Frameworks/MobileCoreServices.framework/MobileCoreServices", RTLD_LAZY);
        Class cls = NSClassFromString(@"LSApplicationWorkspace");
        SEL workspaceSEL = NSSelectorFromString(@"defaultWorkspace");
        if (!cls || ![cls respondsToSelector:workspaceSEL]) {
            if (error) *error = ModKitCatalogError(1, @"系统 App 枚举服务不可用");
            return @[];
        }
        id workspace = ((id(*)(id, SEL))objc_msgSend)(cls, workspaceSEL);
        SEL allSEL = NSSelectorFromString(@"allApplications");
        if (!workspace || ![workspace respondsToSelector:allSEL]) {
            if (error) *error = ModKitCatalogError(2, @"系统 App 枚举接口不可用");
            return @[];
        }
        id objects = ((id(*)(id, SEL))objc_msgSend)(workspace, allSEL);
        if (![objects isKindOfClass:NSArray.class]) {
            if (error) *error = ModKitCatalogError(3, @"系统 App 枚举返回了无效数据");
            return @[];
        }
        NSMutableArray *result = [NSMutableArray array];
        for (id proxy in (NSArray *)objects) {
            @try {
                id (^value)(NSString *) = ^id(NSString *key) {
                    @try { return [proxy valueForKey:key]; }
                    @catch (NSException *exception) { return nil; }
                };
                NSString *bundleID = value(@"bundleIdentifier");
                NSURL *bundle = value(@"bundleURL");
                if (![bundleID isKindOfClass:NSString.class] || ![bundle isKindOfClass:NSURL.class]) continue;
                NSString *type = value(@"applicationType");
                if (!includeSystem && [type isEqualToString:@"System"]) continue;
                NSURL *container = value(@"dataContainerURL");
                NSString *name = value(@"localizedName");
                NSString *version = value(@"shortVersionString");
                NSMutableDictionary *row = [@{
                    @"bundleID": bundleID,
                    @"name": [name isKindOfClass:NSString.class] ? name : bundleID,
                    @"version": [version isKindOfClass:NSString.class] ? version : @"",
                    @"bundlePath": bundle.path ?: @""
                } mutableCopy];
                if ([container isKindOfClass:NSURL.class]) row[@"containerPath"] = container.path ?: @"";
                [result addObject:row];
            } @catch (NSException *exception) {
                continue;
            }
        }
        [result sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            return [a[@"name"] localizedCaseInsensitiveCompare:b[@"name"]];
        }];
        return result;
    } @catch (NSException *exception) {
        if (error) *error = ModKitCatalogError(4, [NSString stringWithFormat:@"枚举已安装 App 失败：%@", exception.reason ?: @"未知异常"]);
        return @[];
    }
}
@end
