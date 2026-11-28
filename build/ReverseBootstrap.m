//
//  ReverseBootstrap.m
//  build/ — 由 build/integrate.py 拷进 src/ios/Terminal/Reverse/
//
//  Swift 没有 +load / constructor，用一个 ObjC 文件在镜像加载时拉起 Swift 侧。
//  延迟到主队列，确保 Swift 运行时已经就绪。
//
//  GPL-3.0
//

#import <Foundation/Foundation.h>
#import <objc/runtime.h>

__attribute__((constructor))
static void ReverseBootstrapConstructor(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        Class cls = NSClassFromString(@"ReverseBootstrap");
        if (!cls) { return; }
        SEL sel = NSSelectorFromString(@"start");
        if (![cls respondsToSelector:sel]) { return; }
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
        [cls performSelector:sel];
#pragma clang diagnostic pop
    });
}
