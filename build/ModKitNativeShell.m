#import "ModKitNativeShell.h"
#import <spawn.h>
#import <sys/wait.h>
#import <sys/poll.h>
#import <signal.h>
#import <dlfcn.h>
#import <fcntl.h>
#import <unistd.h>
#import <errno.h>
extern char **environ;

@implementation ModKitNativeShell
+ (void)execute:(NSString *)command directory:(NSString *)directory root:(BOOL)root timeout:(double)timeout completion:(void (^)(NSDictionary *))completion {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
        NSMutableData *out=[NSMutableData data], *err=[NSMutableData data];
        int op[2]={-1,-1}, ep[2]={-1,-1}; pid_t pid=-1; int rc=0, status=0;
        BOOL expired=NO; NSString *failure=nil;
        NSString *shell=nil;
        for (NSString *path in @[@"/var/jb/bin/sh",@"/bin/sh",@"/usr/bin/sh"]) {
            if (access(path.fileSystemRepresentation,X_OK)==0) { shell=path; break; }
        }
        if (!shell) { failure=@"原生 shell 不存在或不可执行"; rc=ENOENT; }
        if (!failure && (pipe(op)!=0 || pipe(ep)!=0)) { rc=errno; failure=@"无法建立输出管道"; }
        if (!failure) {
            NSString *quoted=[@"'" stringByAppendingString:[[directory stringByReplacingOccurrencesOfString:@"'" withString:@"'\\''"] stringByAppendingString:@"'"]];
            NSString *script=[NSString stringWithFormat:@"cd %@ || exit 125\n%@%@",quoted,root?@"[ \"$(id -u)\" = 0 ] || { echo 'Root identity not acquired' >&2; exit 126; }\n":@"",command];
            posix_spawn_file_actions_t actions; posix_spawnattr_t attr;
            posix_spawn_file_actions_init(&actions); posix_spawnattr_init(&attr);
            posix_spawnattr_setflags(&attr,POSIX_SPAWN_SETPGROUP); posix_spawnattr_setpgroup(&attr,0);
            posix_spawn_file_actions_adddup2(&actions,op[1],STDOUT_FILENO); posix_spawn_file_actions_adddup2(&actions,ep[1],STDERR_FILENO);
            posix_spawn_file_actions_addclose(&actions,op[0]); posix_spawn_file_actions_addclose(&actions,ep[0]);
            posix_spawn_file_actions_addclose(&actions,op[1]); posix_spawn_file_actions_addclose(&actions,ep[1]);
            if (root) {
                int (*persona)(posix_spawnattr_t *,uid_t,uint32_t)=dlsym(RTLD_DEFAULT,"posix_spawnattr_set_persona_np");
                int (*uid)(posix_spawnattr_t *,uid_t)=dlsym(RTLD_DEFAULT,"posix_spawnattr_set_persona_uid_np");
                int (*gid)(posix_spawnattr_t *,gid_t)=dlsym(RTLD_DEFAULT,"posix_spawnattr_set_persona_gid_np");
                if (!persona || !uid || !gid) { rc=ENOSYS; failure=@"系统缺少 persona spawn 接口"; }
                else if ((rc=persona(&attr,99,1)) || (rc=uid(&attr,0)) || (rc=gid(&attr,0))) { failure=@"系统拒绝 Root persona 配置"; }
            }
            if (!failure) {
                const char *argv[]={shell.fileSystemRepresentation,"-c",script.UTF8String,NULL};
                rc=posix_spawn(&pid,shell.fileSystemRepresentation,&actions,&attr,(char *const *)argv,environ);
                if (rc) failure=[NSString stringWithFormat:@"posix_spawn errno=%d",rc];
            }
            posix_spawn_file_actions_destroy(&actions); posix_spawnattr_destroy(&attr);
        }
        if(op[1]>=0)close(op[1]); if(ep[1]>=0)close(ep[1]);
        if (!failure) {
            fcntl(op[0],F_SETFL,fcntl(op[0],F_GETFL)|O_NONBLOCK); fcntl(ep[0],F_SETFL,fcntl(ep[0],F_GETFL)|O_NONBLOCK);
            double deadline=NSProcessInfo.processInfo.systemUptime+MAX(1,timeout); BOOL done=NO;
            while (!done) {
                for(int i=0;i<2;i++) {
                    int fd=i?ep[0]:op[0]; NSMutableData *buffer=i?err:out; char bytes[16384]; ssize_t n;
                    while((n=read(fd,bytes,sizeof(bytes)))>0) { if(buffer.length<16*1024*1024)[buffer appendBytes:bytes length:MIN((NSUInteger)n,16*1024*1024-buffer.length)]; }
                }
                pid_t w=waitpid(pid,&status,WNOHANG);
                if(w==pid)done=YES;
                else if(w<0 && errno!=EINTR) { failure=@"waitpid failed"; done=YES; }
                else if(NSProcessInfo.processInfo.systemUptime>=deadline) { expired=YES; kill(-pid,SIGKILL); kill(pid,SIGKILL); while(waitpid(pid,&status,0)<0 && errno==EINTR){}; done=YES; }
                else { struct pollfd fds[2]={{op[0],POLLIN,0},{ep[0],POLLIN,0}}; poll(fds,2,30); }
            }
            for(int i=0;i<2;i++) { char bytes[16384];ssize_t n;NSMutableData *buffer=i?err:out;while((n=read(i?ep[0]:op[0],bytes,sizeof(bytes)))>0)if(buffer.length<16*1024*1024)[buffer appendBytes:bytes length:MIN((NSUInteger)n,16*1024*1024-buffer.length)]; }
        }
        if(op[0]>=0)close(op[0]); if(ep[0]>=0)close(ep[0]);
        int code=failure?-1:expired?124:WIFEXITED(status)?WEXITSTATUS(status):128+WTERMSIG(status);
        NSDictionary *result=@{@"stdout":[[NSString alloc]initWithData:out encoding:NSUTF8StringEncoding]?:@"",@"stderr":[[NSString alloc]initWithData:err encoding:NSUTF8StringEncoding]?:@"",@"exitCode":@(code),@"error":failure?:@"",@"timedOut":@(expired)};
        dispatch_async(dispatch_get_main_queue(),^{completion(result);});
    });
}
@end
