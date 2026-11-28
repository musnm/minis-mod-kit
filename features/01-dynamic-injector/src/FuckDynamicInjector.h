//
//  FuckDynamicInjector.h
//  Reverse/Inject
//
//  Rebuilt from the AzTuT (Minis 1.14 fork) binary:
//    +[FuckDynamicInjector cliInjectWithDylibPath:bundleID:mode:]
//    -[FuckDynamicInjector runInjectWorkWithDylib:bundleID:]
//    +[FuckDynamicInjector injectDylib:intoBundleID:mode:progress:completion:]
//
//  GPL-3.0 (derivative of OpenMinis/OpenMinis)
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(int, FuckInjectMode) {
    FuckInjectModeStandard = 0,  // task_for_pid + dlopen
    FuckInjectModeClean    = 1,  // opainject + sandbox extension (默认)
};

typedef NS_ENUM(int, FuckInjectStatus) {
    FuckInjectStatusFailed   = 0,   // 子进程返回 0 = 失败
    FuckInjectStatusSpawned  = 10,  // 已下发
};

@interface FuckDynamicInjector : NSObject

/// App 内入口。progress/completion 都会切回主线程。
+ (void)injectDylib:(NSString *)dylibPath
       intoBundleID:(NSString *)bundleID
               mode:(FuckInjectMode)mode
           progress:(nullable void (^)(NSString *message))progress
         completion:(nullable void (^)(BOOL ok, NSString *detail))completion;

/// 子进程入口（root 自举后由 main() 转发过来）。返回值即进程 exit code。
+ (int)cliInjectWithDylibPath:(NSString *)dylibPath
                     bundleID:(NSString *)bundleID
                         mode:(FuckInjectMode)mode;

/// 实例方法：在 root 子进程中真正执行注入并退出进程。
- (void)runInjectWorkWithDylib:(NSString *)dylibPath bundleID:(NSString *)bundleID;

@end

// ---- C helpers（符号表实证，保留原名方便对照） ----
void FuckLog(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
void FuckWriteInjectResult(NSString *bundleID, BOOL ok, NSString *detail);
NSString *FuckResourcePath(NSString *relative);
void *_Nullable FuckLoadLibJailbreak(void);
int FuckTryElevateToRoot(void);

/// 以下三个都可能返回 nil，Swift 侧按 Optional 使用
NSString *_Nullable FuckScanJailbreakRoot(void);
NSString *_Nullable FuckCanonicalExecutablePath(NSString *_Nullable path);
NSString *_Nullable FuckExecPathByScanningBundles(NSString *bundleID);

pid_t FuckFindPIDByExecPath(NSString *_Nullable execPath);
pid_t FuckFindPIDForBundleID(NSString *bundleID);
pid_t FuckProxyForBundleID(NSString *bundleID);

NS_ASSUME_NONNULL_END
