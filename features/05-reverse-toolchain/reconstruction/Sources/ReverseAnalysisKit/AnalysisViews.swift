import SwiftUI

@MainActor public struct AnalysisSettingsView: View {
    @ObservedObject private var settings: AnalysisSettings
    private let probe: (() async throws -> String)?
    private let targets: (() -> AnyView)?
    private let injectionLogs: (() -> AnyView)?
    @State private var probing=false
    @State private var result:String?
    public init(settings:AnalysisSettings,probe:(()async throws->String)?=nil,targets:(()->AnyView)?=nil,injectionLogs:(()->AnyView)?=nil){self.settings=settings;self.probe=probe;self.targets=targets;self.injectionLogs=injectionLogs}
    public var body:some View {
        Form {
            Section {
                if let targets {NavigationLink {targets()} label:{Label("目标 App 管理",systemImage:"app.badge")}}
                if let injectionLogs {NavigationLink {injectionLogs()} label:{Label("动态注入日志",systemImage:"doc.text.magnifyingglass")}}
            } header:{Text("目标应用")}
            footer:{Text("枚举本机已安装的 App，查看 Bundle 与数据容器，把主二进制或任意文件复制到沙盒，交给 AI 用 strings / radare2 做静态分析。")}
            Section {
                capability("radare2 反汇编","函数识别、交叉引用、字符串提取（AI 可调用 r2_execute）","cpu",$settings.deepAnalysis)
                capability("r2ghidra 伪代码","输出函数级 C 伪代码，读懂逻辑最快的方式","curlybraces",$settings.deepAnalysis)
            } header:{Text("深度分析")}
            footer:{Text("开启后 AI 获得 r2_execute 工具；可对二进制做函数识别、交叉引用与字符串提取，r2ghidra 插件还能输出函数级 C 伪代码。关闭时 AI 可使用 strings/hexdump 做轻量分析。")}
            Section {
                capability("capstone 指令引擎","脚本内做指令级反汇编解析","cpu.fill",$settings.capstone)
                capability("binutils 工具集","nm / objdump / readelf / strings 符号与结构","wrench.and.screwdriver",$settings.binutils)
                capability("文件与数据库识别","file 类型识别、sqlite3 读目标 App 数据库","doc.text.magnifyingglass",$settings.fileTools)
            } header:{Text("辅助工具")}
            footer:{Text("工具链已内置在 App 中，离线可用，无需联网安装。")}
            Section {
                Button {
                    guard let probe,!probing else{return};probing=true
                    Task {defer{probing=false};do{result=try await probe()}catch{result=error.localizedDescription}}
                } label:{Label(probing ? "检测中…":"检测已内置工具",systemImage:"checkmark.shield")}
                .disabled(probe==nil || probing)
                if let result {Text(result).font(.system(.caption,design:.monospaced)).textSelection(.enabled)}
            } header:{Text("工具链状态")}
        }.navigationTitle("逆向分析")
    }
    private func capability(_ title:String,_ subtitle:String,_ icon:String,_ value:Binding<Bool>)->some View {
        Toggle(isOn:value){HStack(spacing:12){Image(systemName:icon).foregroundColor(.blue);VStack(alignment:.leading,spacing:3){Text(title);Text(subtitle).font(.caption).foregroundColor(.secondary)}}}
    }
}

@MainActor public struct TargetAppsView: View {
    private let catalog: InstalledAppCatalog
    private let delivery: BinaryDelivery
    @State private var apps:[InstalledAppInfo]=[]
    @State private var query=""
    @State private var includeSystem=false
    @State private var status=""
    @State private var loading=false
    public init(catalog:InstalledAppCatalog,delivery:BinaryDelivery){self.catalog=catalog;self.delivery=delivery}
    public var body:some View {
        List {
            Toggle("包含系统 App",isOn:$includeSystem).onChange(of:includeSystem){_ in reload()}.disabled(loading)
            ForEach(apps.filter{query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) || $0.bundleID.localizedCaseInsensitiveContains(query)}) {app in
                NavigationLink {TargetAppDetail(app:app,delivery:delivery)} label:{VStack(alignment:.leading){Text(app.name);Text(app.bundleID).font(.caption).foregroundColor(.secondary)}}
            }
            if loading { ProgressView() }
            if !status.isEmpty { Text(status).font(.caption).foregroundColor(status.hasPrefix("枚举失败") ? .red : .secondary) }
        }
        .searchable(text:$query,prompt:"搜索名称 / Bundle ID")
        .navigationTitle("目标 App 管理")
        .toolbar { Button("刷新") { reload() }.disabled(loading) }
        .onAppear(perform:reload)
    }
    private func reload() {
        guard !loading else { return }
        loading = true
        status = "正在读取已安装 App…"
        let include = includeSystem
        Task { @MainActor in
            let result = await Task.detached(priority: .utility) { () -> Result<[InstalledAppInfo], Error> in
                do { return .success(try catalog.list(includeSystem: include)) }
                catch { return .failure(error) }
            }.value
            loading = false
            switch result {
            case .success(let value):
                apps = value
                status = "读取到 \(value.count) 个 App"
            case .failure(let error):
                apps = []
                status = "枚举失败：\(error.localizedDescription)"
            }
        }
    }
}
@MainActor private struct TargetAppDetail:View {
    let app:InstalledAppInfo
    let delivery:BinaryDelivery
    @State private var status=""
    @State private var encryption:String?
    var body:some View {
        List {
            Section("App 信息"){Text(app.name);Text(app.bundleID).textSelection(.enabled);Text(app.version);if let encryption{Text(encryption).font(.caption)}}
            Section {
                NavigationLink("浏览 Bundle"){AnalysisDirectoryView(url:app.bundleURL,delivery:delivery)}
                if let container=app.dataContainerURL {NavigationLink("浏览数据容器"){AnalysisDirectoryView(url:container,delivery:delivery)}}
                Button("复制主二进制到沙盒供 AI 分析") {
                    do {
                        guard let file=app.executableURL else{throw ReverseAnalysisError.invalidArgument}
                        status=delivery.visiblePath(try delivery.copy(file))
                    } catch { status=error.localizedDescription }
                }
            }
            if !status.isEmpty{Text(status).font(.caption).textSelection(.enabled)}
        }.navigationTitle(app.name).onAppear {
            guard let file=app.executableURL,let slices=try? BinaryInspector.inspect(file) else{return}
            encryption=slices.contains{$0.encrypted} ? "该 App 带 FairPlay 加密，二进制在磁盘上是密文。":"磁盘上已解密，可直接复制二进制做静态分析。"
        }
    }
}
@MainActor private struct AnalysisDirectoryView:View {
    let url:URL
    let delivery:BinaryDelivery
    @State private var entries:[URL]=[]
    @State private var status=""
    var body:some View {
        List {
            ForEach(entries,id:\.path){entry in
                if (try? entry.resourceValues(forKeys:[.isDirectoryKey]).isDirectory)==true {
                    NavigationLink(entry.lastPathComponent){AnalysisDirectoryView(url:entry,delivery:delivery)}
                }else{
                    NavigationLink(entry.lastPathComponent){AnalysisFileView(url:entry,delivery:delivery)}
                }
            }
            if !status.isEmpty{Text(status).font(.caption).foregroundColor(.secondary)}
        }.navigationTitle(url.lastPathComponent).onAppear {
            do{entries=try FileManager.default.contentsOfDirectory(at:url,includingPropertiesForKeys:[.isDirectoryKey]).sorted{$0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending}}
            catch{status="无法读取该目录："+error.localizedDescription}
        }
    }
}
@MainActor private struct AnalysisFileView:View {
    let url:URL
    let delivery:BinaryDelivery
    @State private var preview=""
    @State private var status=""
    var body:some View {
        List {
            Text(url.path).font(.caption).textSelection(.enabled)
            Button("复制到沙盒供 AI 分析") {
                do { status=delivery.visiblePath(try delivery.copy(url)) }
                catch { status=error.localizedDescription }
            }
            if !status.isEmpty{Text(status).font(.caption).textSelection(.enabled)}
            Text(preview).font(.system(.caption,design:.monospaced)).textSelection(.enabled)
        }.navigationTitle(url.lastPathComponent).onAppear {
            do{
                let size=(try FileManager.default.attributesOfItem(atPath:url.path)[.size] as? NSNumber)?.int64Value ?? 0
                if size>512*1024{preview="文件过大（>512KB），不建议文本预览";return}
                let data=try Data(contentsOf:url)
                if let text=String(data:data,encoding:.utf8) {
                    preview=text
                } else {
                    preview=try BinaryInspector.hexdump(url,length:4096)
                }
            }catch{preview=error.localizedDescription}
        }
    }
}
