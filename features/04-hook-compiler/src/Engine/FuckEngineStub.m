//
//  FuckEngineStub.m
//  Reverse/Hook/Engine
//
//  预留 64KB 的 __DATA,__fuckeng_hk section。hook_compile 产物就是把
//  HookConfigBuilder 生成的 JSON 覆写进这段区域（文件内偏移不变，无需重签布局）。
//
//  注意：必须是 const + used，否则优化阶段会被丢掉。
//
//  GPL-3.0
//

#include <stddef.h>

#define FUCK_ENGINE_CONFIG_CAPACITY (64 * 1024)

__attribute__((used, section("__DATA,__fuckeng_hk")))
const char FuckEngineConfigSection[FUCK_ENGINE_CONFIG_CAPACITY] = "{}";

/// 引擎侧校验用（导出符号，便于外部检查模板是否合格）
const size_t FuckEngineConfigCapacity = FUCK_ENGINE_CONFIG_CAPACITY;
