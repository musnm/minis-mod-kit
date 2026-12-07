#import "ModKitAppCatalog.h"
#import <objc/message.h>
#import <dlfcn.h>

@implementation ModKitAppCatalog
+ (NSArray<NSDictionary *> *)installedApps:(BOOL)includeSystem error:(NSError **)error {
    dlopen("/System/Library/Frameworks/MobileCoreServices.framework/MobileCoreServices",RTLD_LAZY);
    Class cls=NSClassFromString(@"LSApplicationWorkspace");
    SEL workspaceSEL=NSSelectorFromString(@"defaultWorkspace");
    if(!cls || ![cls respondsToSelector:workspaceSEL]) {
        if(error)*error=[NSError errorWithDomain:@"ModKitApps" code:1 userInfo:@{NSLocalizedDescriptionKey:@"LSApplicationWorkspace 不可用"}];return @[];
    }
    id workspace=((id(*)(id,SEL))objc_msgSend)(cls,workspaceSEL);
    SEL allSEL=NSSelectorFromString(@"allApplications");
    if(![workspace respondsToSelector:allSEL]) { if(error)*error=[NSError errorWithDomain:@"ModKitApps" code:2 userInfo:@{NSLocalizedDescriptionKey:@"allApplications 不可用"}];return @[]; }
    NSArray *proxies=((id(*)(id,SEL))objc_msgSend)(workspace,allSEL);
    NSMutableArray *result=[NSMutableArray array];
    for(id proxy in proxies) {
        @try {
            id(^value)(NSString *)=^id(NSString *key) { @try{return [proxy valueForKey:key];} @catch(NSException *e){return nil;} };
            NSString *bundleID=value(@"bundleIdentifier"); NSURL *bundle=value(@"bundleURL");
            if(![bundleID isKindOfClass:NSString.class] || ![bundle isKindOfClass:NSURL.class])continue;
            NSString *type=value(@"applicationType");
            if(!includeSystem && [type isEqualToString:@"System"])continue;
            NSURL *container=value(@"dataContainerURL");
            NSMutableDictionary *row=[@{@"bundleID":bundleID,@"name":value(@"localizedName")?:bundleID,@"version":value(@"shortVersionString")?:@"",@"bundlePath":bundle.path?:@""} mutableCopy];
            if([container isKindOfClass:NSURL.class])row[@"containerPath"]=container.path;
            [result addObject:row];
        } @catch(NSException *e) {}
    }
    [result sortUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b){return [a[@"name"] localizedCaseInsensitiveCompare:b[@"name"]];}];
    return result;
}
@end
