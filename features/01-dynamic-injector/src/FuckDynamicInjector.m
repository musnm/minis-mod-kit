//
//  FuckDynamicInjector.m
//  Reverse/Inject
//
//  Rebuilt from AzTuT (Minis 1.14 fork). Evidence:
//    symbols: +[cliInjectWithDylibPath:bundleID:mode:] / -[runInjectWorkWithDylib:bundleID:]
//             +[injectDylib:intoBundleID:mode:progress:completion:]
//             FuckLog FuckWriteInjectResult FuckResourcePath FuckFindPIDForBundleID
//             FuckProxyForBundleID FuckExecPathByScanningBundles FuckCanonicalExecutablePath
//             FuckFindPIDByExecPath FuckLoadLibJailbreak FuckTryElevateToRoot FuckScanJailbreakRoot
//    strings: basebin/opainject | /var/jb/usr/bin/opainject | jbclient_root_steal_ucred
//             jbclient_root_sign_thread | jbclient_root_set_mac_label | jbclient_get_jbroot
//             MINIS_JBROOT | /var/xina | /.jbroot- | -FuckInject | FUCK_INJECT_LOG_PATH
//
//  GPL-3.0
//

#import "FuckDynamicInjector.h"
#import <dlfcn.h>
#import <spawn.h>
#import <signal.h>
#import <unistd.h>
#import <sys/stat.h>
#import <sys/wait.h>
#import <mach-o/dyld.h>
#include <libproc.h>

extern char **environ;

static NSString *const kFuckLogPathKey = @"FUCK_INJECT_LOG_PATH";
static NSString *const kFuckDefaultLog = @"inject_debug.log";

#pragma mark - 日志

void FuckLog(NSString *format, ...) {
    va_list ap;
    va_start(ap, format);
    NSString *msg = [[NSString alloc] initWithFormat:format arguments:ap];
    va_end(ap);

    NSString *path = NSProcessInfo.processInfo.environment[kFuckLogPathKey];
    if (path.length == 0) {
        path = [NSTemporaryDirectory() stringByAppendingPathComponent:kFuckDefaultLog];
    }
    NSString *stamp = [NSDateFormatter localizedStringFromDate:[NSDate date]
                                                    dateStyle:NSDateFormatterNoStyle
                                                    timeStyle:NSDateFormatterMediumStyle];
    NSString *line = [NSString stringWithFormat:@"[FuckInject][%@] %@\n", stamp, msg];

    FILE *fp = fopen(path.fileSystemRepresentation, "a");
    if (fp) {
        fputs(line.UTF8String, fp);
        fclose(fp);
    }
    NSLog(@"[FuckInject] %@", msg);
}

void FuckWriteInjectResult(NSString *bundleID, BOOL ok, NSString *detail) {
    NSString *dir = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    if (dir.length == 0) return;
    NSString *path = [dir stringByAppendingPathComponent:@"inject_last_result.json"];
    NSDictionary *payload = @{
        @"bundleID": bundleID ?: @"",
        @"ok": @(ok),
        @"detail": detail ?: @"",
        @"ts": @([[NSDate date] timeIntervalSince1970]),
    };
    NSData *data = [NSJSONSerialization dataWithJSONObject:payload options:0 error:NULL];
    [data writeToFile:path atomically:YES];
}

#pragma mark - 越狱根发现

NSString *FuckResourcePath(NSString *relative) {
    return [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:relative];
}

/// 候选顺序与魔改版一致：env -> libjailbreak -> 固定路径 -> roothide 随机根
NSString *FuckScanJailbreakRoot(void) {
    NSFileManager *fm = NSFileManager.defaultManager;

    NSString *env = NSProcessInfo.processInfo.environment[@"MINIS_JBROOT"];
    if (env.length && [fm fileExistsAtPath:env]) return env;

    // 用户在 HostAccess 设置里手填的越狱根
    NSString *override = [NSUserDefaults.standardUserDefaults stringForKey:@"reverse.hostAccess.jbroot"];
    if (override.length && [fm fileExistsAtPath:override]) return override;

    // libjailbreak 的权威答案
    void *handle = FuckLoadLibJailbreak();
    if (handle) {
        char *(*getJBRoot)(void) = (char *(*)(void))dlsym(handle, "jbclient_get_jbroot");
        if (getJBRoot) {
            char *p = getJBRoot();
            if (p && [fm fileExistsAtPath:@(p)]) return @(p);
        }
    }

    // 常规越狱根：以 basebin/jailbreakd 作为有效性标记
    for (NSString *root in @[ @"/var/jb", @"/var/xina" ]) {
        if ([fm fileExistsAtPath:[root stringByAppendingPathComponent:@"basebin/jailbreakd"]]) {
            return root;
        }
    }

    // roothide：随机目录，形如 /var/containers/Bundle/Application/.jbroot-XXXXXXXX
    for (NSString *parent in @[ @"/var/containers/Bundle/Application",
                                @"/var/mobile/Containers/Bundle/Application" ]) {
        NSArray<NSString *> *items = [fm contentsOfDirectoryAtPath:parent error:NULL];
        for (NSString *item in items) {
            if (![item hasPrefix:@".jbroot-"]) continue;
            NSString *candidate = [parent stringByAppendingPathComponent:item];
            if ([fm fileExistsAtPath:[candidate stringByAppendingPathComponent:@"basebin/jailbreakd"]]) {
                return candidate;
            }
        }
    }
    return nil;
}

void *FuckLoadLibJailbreak(void) {
    static void *cached = NULL;
    static BOOL tried = NO;
    if (tried) return cached;
    tried = YES;

    NSString *root = FuckScanJailbreakRoot();
    NSMutableArray<NSString *> *candidates = [NSMutableArray arrayWithObjects:
                                              @"basebin/libjailbreak.dylib",
                                              @"usr/lib/libjailbreak.dylib",
                                              @"libjailbreak.dylib", nil];
    if (root.length) {
        [candidates insertObject:[root stringByAppendingPathComponent:@"basebin/libjailbreak.dylib"] atIndex:0];
        [candidates insertObject:[root stringByAppendingPathComponent:@"usr/lib/libjailbreak.dylib"] atIndex:1];
    }
    for (NSString *candidate in candidates) {
        NSString *path = [candidate hasPrefix:@"/"] ? candidate : FuckResourcePath(candidate);
        void *h = dlopen(path.fileSystemRepresentation, RTLD_NOW);
        if (h) {
            FuckLog(@"libjailbreak loaded: %@", path);
            cached = h;
            return cached;
        }
    }
    FuckLog(@"libjailbreak not found");
    return NULL;
}

/// 提权到真实 uid 0（Dopamine / roothide 的 libjailbreak 私有接口）
int FuckTryElevateToRoot(void) {
    void *h = FuckLoadLibJailbreak();
    if (!h) return -1;

    int (*stealUcred)(uint64_t) = (int (*)(uint64_t))dlsym(h, "jbclient_root_steal_ucred");
    int (*signThread)(void) = (int (*)(void))dlsym(h, "jbclient_root_sign_thread");
    int (*setMacLabel)(const char *) = (int (*)(const char *))dlsym(h, "jbclient_root_set_mac_label");

    int rc = -1;
    if (stealUcred) {
        rc = stealUcred(0);
        FuckLog(@"[Elevate] jbclient_root_steal_ucred(0) => %d, euid=%d", rc, geteuid());
    }
    if (signThread) {
        FuckLog(@"[Elevate] jbclient_root_sign_thread => %d", signThread());
    }
    if (setMacLabel) {
        FuckLog(@"[Elevate] jbclient_root_set_mac_label => %d", setMacLabel("sandbox"));
    }
    return rc;
}

#pragma mark - 进程查找

NSString *FuckCanonicalExecutablePath(NSString *path) {
    if (path.length == 0) return nil;
    char resolved[PATH_MAX] = {0};
    if (realpath(path.fileSystemRepresentation, resolved)) return @(resolved);
    return path;
}

NSString *FuckExecPathByScanningBundles(NSString *bundleID) {
    if (bundleID.length == 0) return nil;
    NSFileManager *fm = NSFileManager.defaultManager;
    for (NSString *root in @[ @"/var/containers/Bundle/Application",
                              @"/var/mobile/Containers/Bundle/Application" ]) {
        for (NSString *uuid in [fm contentsOfDirectoryAtPath:root error:NULL]) {
            NSString *container = [root stringByAppendingPathComponent:uuid];
            for (NSString *item in [fm contentsOfDirectoryAtPath:container error:NULL]) {
                if (![item hasSuffix:@".app"]) continue;
                NSString *appPath = [container stringByAppendingPathComponent:item];
                NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:
                                      [appPath stringByAppendingPathComponent:@"Info.plist"]];
                if (![info[@"CFBundleIdentifier"] isEqualToString:bundleID]) continue;
                NSString *exe = info[@"CFBundleExecutable"] ?: item.stringByDeletingPathExtension;
                return [appPath stringByAppendingPathComponent:exe];
            }
        }
    }
    return nil;
}

pid_t FuckFindPIDByExecPath(NSString *execPath) {
    if (execPath.length == 0) return -1;
    NSString *wanted = FuckCanonicalExecutablePath(execPath);

    int bytes = proc_listpids(PROC_ALL_PIDS, 0, NULL, 0);
    if (bytes <= 0) return -1;
    int capacity = bytes / (int)sizeof(pid_t) + 16;
    pid_t *pids = calloc((size_t)capacity, sizeof(pid_t));
    if (!pids) return -1;
    bytes = proc_listpids(PROC_ALL_PIDS, 0, pids, capacity * (int)sizeof(pid_t));

    pid_t found = -1;
    int count = bytes / (int)sizeof(pid_t);
    for (int i = 0; i < count; i++) {
        pid_t pid = pids[i];
        if (pid <= 0) continue;
        char path[PROC_PIDPATHINFO_MAXSIZE] = {0};
        if (proc_pidpath(pid, path, sizeof(path)) <= 0) continue;
        if ([FuckCanonicalExecutablePath(@(path)) isEqualToString:wanted]) {
            found = pid;
            break;
        }
    }
    free(pids);
    return found;
}

pid_t FuckFindPIDForBundleID(NSString *bundleID) {
    if (bundleID.length == 0) return -1;

    // 1) 公开 API：LSApplicationProxy.canonicalExecutablePath
    Class proxyClass = NSClassFromString(@"LSApplicationProxy");
    if (proxyClass) {
        id proxy = [proxyClass performSelector:@selector(applicationProxyForIdentifier:) withObject:bundleID];
        if (proxy) {
            NSString *path = nil;
            if ([proxy respondsToSelector:@selector(canonicalExecutablePath)]) {
                path = [proxy performSelector:@selector(canonicalExecutablePath)];
            }
            pid_t pid = FuckFindPIDByExecPath(path);
            if (pid > 0) return pid;
        }
    }

    // 2) 扫容器目录
    pid_t pid = FuckFindPIDByExecPath(FuckExecPathByScanningBundles(bundleID));
    if (pid > 0) return pid;

    // 3) 代理进程（部分注入通道走 <bundleID>.proxy）
    return FuckProxyForBundleID(bundleID);
}

pid_t FuckProxyForBundleID(NSString *bundleID) {
    if (bundleID.length == 0) return -1;
    NSString *path = FuckExecPathByScanningBundles([bundleID stringByAppendingString:@".proxy"]);
    return FuckFindPIDByExecPath(path);
}

#pragma mark - opainject

static NSString *FuckFindOpainject(void) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSMutableArray<NSString *> *candidates = [NSMutableArray arrayWithObject:FuckResourcePath(@"opainject")];
    NSString *root = FuckScanJailbreakRoot();
    if (root.length) {
        [candidates addObject:[root stringByAppendingPathComponent:@"basebin/opainject"]];
        [candidates addObject:[root stringByAppendingPathComponent:@"usr/bin/opainject"]];
    }
    [candidates addObject:@"/var/jb/basebin/opainject"];
    [candidates addObject:@"/var/jb/usr/bin/opainject"];
    [candidates addObject:@"/usr/bin/opainject"];
    for (NSString *path in candidates) {
        if ([fm isExecutableFileAtPath:path]) return path;
    }
    return nil;
}

static int FuckSpawnAndWait(NSString *executable, NSArray<NSString *> *arguments) {
    char **argv = calloc(arguments.count + 1, sizeof(char *));
    if (!argv) return -1;
    for (NSUInteger i = 0; i < arguments.count; i++) {
        argv[i] = strdup(arguments[i].fileSystemRepresentation);
    }
    pid_t child = 0;
    int rc = posix_spawn(&child, executable.fileSystemRepresentation, NULL, NULL, argv, environ);
    for (NSUInteger i = 0; i < arguments.count; i++) free(argv[i]);
    free(argv);
    if (rc != 0) {
        FuckLog(@"posix_spawn(%@) failed: %d", executable.lastPathComponent, rc);
        return rc;
    }
    int status = 0;
    waitpid(child, &status, 0);
    return WIFEXITED(status) ? WEXITSTATUS(status) : -1;
}

static int FuckRunOpainject(pid_t pid, NSString *dylib, BOOL clean) {
    NSString *opainject = FuckFindOpainject();
    if (!opainject) {
        FuckLog(@"opainject 未找到");
        return -2;
    }
    NSMutableArray<NSString *> *args = [NSMutableArray arrayWithObjects:
                                        opainject, @(pid).stringValue, dylib, nil];
    if (clean) [args addObject:@"--trustcache"];
    int rc = FuckSpawnAndWait(opainject, args);
    FuckLog(@"opainject rc=%d pid=%d clean=%d", rc, pid, clean);
    return rc;
}

#pragma mark - 注入器

@implementation FuckDynamicInjector

+ (int)cliInjectWithDylibPath:(NSString *)dylibPath
                     bundleID:(NSString *)bundleID
                         mode:(FuckInjectMode)mode {
    FuckLog(@"========== FuckInject CLI mode (root subprocess) ==========");
    FuckLog(@"dylib=%@ bundle=%@ mode=%d uid=%d euid=%d", dylibPath, bundleID, mode, getuid(), geteuid());

    if (mode == FuckInjectModeClean) {
        FuckTryElevateToRoot();
    }

    NSFileManager *fm = NSFileManager.defaultManager;
    if (![fm fileExistsAtPath:dylibPath]) {
        FuckLog(@"dylib 文件不存在: %@", dylibPath);
        FuckWriteInjectResult(bundleID, NO, @"dylib missing");
        return FuckInjectStatusFailed;
    }

    pid_t pid = FuckFindPIDForBundleID(bundleID);
    if (pid <= 0) {
        FuckLog(@"目标未运行: %@", bundleID);
        FuckWriteInjectResult(bundleID, NO, @"target not running");
        return FuckInjectStatusFailed;
    }

    int rc = FuckRunOpainject(pid, dylibPath, mode == FuckInjectModeClean);
    BOOL ok = (rc == 0);
    FuckWriteInjectResult(bundleID, ok, [NSString stringWithFormat:@"opainject rc=%d pid=%d", rc, pid]);
    return ok ? FuckInjectStatusSpawned : FuckInjectStatusFailed;
}

- (void)runInjectWorkWithDylib:(NSString *)dylibPath bundleID:(NSString *)bundleID {
    int code = [FuckDynamicInjector cliInjectWithDylibPath:dylibPath
                                                 bundleID:bundleID
                                                     mode:FuckInjectModeClean];
    FuckLog(@"runInjectWork done code=%d", code);
    exit(code);
}

+ (void)injectDylib:(NSString *)dylibPath
       intoBundleID:(NSString *)bundleID
               mode:(FuckInjectMode)mode
           progress:(void (^)(NSString *))progress
         completion:(void (^)(BOOL, NSString *))completion {
    void (^report)(NSString *) = ^(NSString *message) {
        FuckLog(@"[UI] %@", message);
        if (progress) dispatch_async(dispatch_get_main_queue(), ^{ progress(message); });
    };
    void (^finish)(BOOL, NSString *) = ^(BOOL ok, NSString *detail) {
        if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(ok, detail); });
    };

    report(@"正在准备注入…");
    if (![NSFileManager.defaultManager fileExistsAtPath:dylibPath]) {
        finish(NO, @"dylib 文件不存在");
        return;
    }

    pid_t pid = FuckFindPIDForBundleID(bundleID);
    if (pid <= 0) {
        report([NSString stringWithFormat:@"目标 %@ 未运行，正在拉起…", bundleID]);
        Class workspaceClass = NSClassFromString(@"LSApplicationWorkspace");
        id workspace = [workspaceClass performSelector:@selector(defaultWorkspace)];
        [workspace performSelector:@selector(openApplicationWithBundleID:) withObject:bundleID];
        for (int i = 0; i < 20 && pid <= 0; i++) {
            usleep(250 * 1000);
            pid = FuckFindPIDForBundleID(bundleID);
        }
    }
    report([NSString stringWithFormat:@"目标 pid=%d", pid]);

    // root 自举：自己 -FuckInject <dylib> <bundleID> <mode>
    NSString *selfPath = NSProcessInfo.processInfo.arguments.firstObject;
    if (selfPath.length == 0) {
        finish(NO, @"无法定位自身可执行文件");
        return;
    }
    NSString *logPath = NSProcessInfo.processInfo.environment[kFuckLogPathKey];
    if (logPath.length == 0) {
        logPath = [NSTemporaryDirectory() stringByAppendingPathComponent:kFuckDefaultLog];
    }
    setenv(kFuckLogPathKey.UTF8String, logPath.fileSystemRepresentation, 1);

    report(@"正在唤醒注入器执行注入…");
    NSArray<NSString *> *args = @[ selfPath, @"-FuckInject", dylibPath, bundleID, @(mode).stringValue ];
    int code = FuckSpawnAndWait(selfPath, args);

    if (code == FuckInjectStatusSpawned) {
        finish(YES, @"注入成功");
        return;
    }

    // 回退：已 root 的情况下直接调 opainject
    report(@"注入失败，回退到进程内注入…");
    if (pid > 0) {
        int rc = FuckRunOpainject(pid, dylibPath, mode == FuckInjectModeClean);
        finish(rc == 0, rc == 0 ? @"注入成功" : [NSString stringWithFormat:@"注入失败 (opainject rc=%d)", rc]);
    } else {
        finish(NO, @"注入失败：目标进程不存在");
    }
}

@end
