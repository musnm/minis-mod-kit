//
//  SettingsRegistry.swift
//  build/ — 由 integrate.py 拷进 src/ios/Terminal/Reverse/
//
//  所有功能的设置页入口集中在这里，上游只需要加一行：
//      NavigationLink("逆向功能") { ReverseSettingsView() }
//  或者直接把 ReverseSettingsView() 挂进 SettingsSheet 的 List。
//
//  之前 14 个功能都没有入口，这一步补上。
//
//  GPL-3.0
//

import SwiftUI

public struct ReverseSettingsView: View {

    public init() {}

    public var body: some View {
        List {
            Section {
                NavigationLink("宿主访问") { HostAccessSettingsView() }
                NavigationLink("抓包代理") { ProxySettingsView() }
                NavigationLink("中转站") { RelaySettingsView() }
            } header: {
                Text("逆向功能")
            } footer: {
                Text("按需开启。宿主访问需要 TrollStore / 越狱签名才能读写全盘；官方签名下走目录授权。")
            }

            Section {
                NavigationLink("Hook 编译器") { HookCompilerSettingsView() }
                NavigationLink("注入器") { InjectorSettingsView() }
            } header: {
                Text("注入")
            }

            Section {
                NavigationLink("逆向工具链") { ToolchainSettingsView() }
                NavigationLink("人设注入") { PersonaSettingsView() }
                NavigationLink("反检测") { StealthSettingsView() }
            } header: {
                Text("分析与行为")
            }

            Section {
                NavigationLink("云备份（rclone）") { CloudBackupSettingsView() }
                NavigationLink("实时活动") { LiveActivitySettingsView() }
                NavigationLink("品牌与图标") { BrandingSettingsView() }
            } header: {
                Text("其它")
            }
        }
        .navigationTitle("逆向功能")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 各功能的最小设置页（逻辑已在各自 feature 里，这里只做入口）

struct HookCompilerSettingsView: View {
    @State private var templateReady = false
    @State private var outputCount = 0

    var body: some View {
        Form {
            Section {
                LabeledContent("模板", value: templateReady ? "已就绪" : "缺失")
                LabeledContent("已生成", value: "\(outputCount) 个")
            } footer: {
                Text("模板 FuckEngine.dylib 需先编译：cd features/04-hook-compiler/src/Engine && ./build.sh")
            }
            Section {
                Button("刷新") { refresh() }
            }
        }
        .navigationTitle("Hook 编译器")
        .navigationBarTitleDisplayMode(.inline)
        .task { refresh() }
    }

    private func refresh() {
        templateReady = (try? HookConfigBuilder.templateURL()) != nil
        let dir = HookConfigBuilder.outputDirectory
        outputCount = (try? FileManager.default.contentsOfDirectory(atPath: dir).count) ?? 0
    }
}

struct InjectorSettingsView: View {
    @State private var capability: DynamicInjector.Capability?

    var body: some View {
        Form {
            Section {
                if let capability {
                    LabeledContent("root", value: capability.isRoot ? "是" : "否")
                    LabeledContent("越狱根", value: capability.jailbreakRoot ?? "未检测到")
                    LabeledContent("opainject", value: capability.hasOpainject ? "有" : "无")
                    LabeledContent("ldid", value: capability.hasLdid ? "有" : "无")
                    LabeledContent("kfd", value: capability.hasKFD ? "有" : "无")
                } else {
                    Text("检测中…").foregroundStyle(.secondary)
                }
            } footer: {
                Text("注入是运行时行为，目标 App 重启后失效。无痕模式走 opainject + 信任缓存。")
            }
            Section {
                Button("重新检测") { capability = DynamicInjector.probe() }
            }
        }
        .navigationTitle("注入器")
        .navigationBarTitleDisplayMode(.inline)
        .task { capability = DynamicInjector.probe() }
    }
}

struct ToolchainSettingsView: View {
    @State private var report = "检测中…"

    var body: some View {
        Form {
            Section {
                Text(report)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
            } footer: {
                Text("缺包就在内置终端里跑：\(ReverseToolchain.installCommand)")
            }
            Section {
                Button("重新检测") {
                    Task {
                        report = (try? await ReverseToolchain.probe()) ?? "检测失败"
                    }
                }
            }
        }
        .navigationTitle("逆向工具链")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            report = (try? await ReverseToolchain.probe()) ?? "检测失败"
        }
    }
}

struct PersonaSettingsView: View {
    @State private var enabled = PersonaInjection.isEnabled
    @State private var custom = PersonaInjection.customOverride ?? ""

    var body: some View {
        Form {
            Section {
                Toggle("启用", isOn: $enabled)
                    .onChange(of: enabled) { _, new in PersonaInjection.isEnabled = new }
            }
            Section {
                TextEditor(text: $custom)
                    .font(.system(.caption, design: .monospaced))
                    .frame(minHeight: 220)
                    .onChange(of: custom) { _, new in
                        PersonaInjection.customOverride = new.isEmpty ? nil : new
                    }
            } header: {
                Text("自定义提示词")
            } footer: {
                Text("留空使用内置人设（约 \(PersonaInjection.estimatedTokens(PersonaInjection.defaultPrompt)) token）。")
            }
            Section {
                Button("恢复内置") {
                    custom = ""
                    PersonaInjection.customOverride = nil
                }
            }
        }
        .navigationTitle("人设注入")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct StealthSettingsView: View {
    @State private var enabled = StealthJS.isEnabled
    @State private var seed = StealthJS.seed

    var body: some View {
        Form {
            Section {
                Toggle("启用", isOn: $enabled)
                    .onChange(of: enabled) { _, new in StealthJS.isEnabled = new }
                Stepper("种子 \(seed)", value: $seed, in: 1...99999999)
                    .onChange(of: seed) { _, new in StealthJS.seed = new }
            } footer: {
                Text("同一设备同一站点噪点稳定，避免会话间指纹漂移。改动后需要重新加载网页。")
            }
        }
        .navigationTitle("反检测")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct CloudBackupSettingsView: View {
    @State private var report = "检测中…"

    var body: some View {
        Form {
            Section {
                Text(report)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
            } footer: {
                Text("魔改版把 rclone 编成 Go 静态库；这里用命令行替代，不链 2.7MB Go 代码。")
            }
            Section {
                Button("检测 rclone") {
                    Task {
                        let result = try? await POSIXShellRunner().run("rclone version | head -1", timeout: 20)
                        report = result?.combined ?? "未安装"
                    }
                }
            }
        }
        .navigationTitle("云备份")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            let result = try? await POSIXShellRunner().run("rclone version | head -1", timeout: 20)
            report = result?.combined ?? "未安装（apk add rclone）"
        }
    }
}

struct LiveActivitySettingsView: View {
    var body: some View {
        Form {
            Section {
                Text("AgentWidgetExtension 随包提供，系统设置里可管理实时活动。")
                    .font(.footnote)
            }
        }
        .navigationTitle("实时活动")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct BrandingSettingsView: View {
    var body: some View {
        Form {
            Section {
                Text("改显示名 / Bundle ID / URL scheme / 图标请在打包前用脚本处理：")
                    .font(.footnote)
                Text("python3 toolchain/apply.py --app Minis.app --features 14 --display-name 新名字 --bundle-id com.example.app")
                    .font(.system(.caption2, design: .monospaced))
                    .textSelection(.enabled)
            }
        }
        .navigationTitle("品牌与图标")
        .navigationBarTitleDisplayMode(.inline)
    }
}
