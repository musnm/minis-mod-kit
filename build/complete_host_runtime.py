#!/usr/bin/env python3
import pathlib,sys
root=pathlib.Path(sys.argv[1]);ios=root/'src/ios';dest=ios/'iSH/Terminal/ModKit'
p=next(dest.glob('*_HostAccessManager.swift'));s=p.read_text()
old='''    public func resolvedPath(_ location: MMKHostLocation) -> String {
        location.key == "jb" ? (resolveJailbreakRoot() ?? location.path) : location.path
    }'''
new='''    public static func canonicalPath(_ path:String)->String {
        URL(fileURLWithPath:path).standardizedFileURL.resolvingSymlinksInPath().path
    }
    public func resolvedPath(_ location: MMKHostLocation) -> String {
        Self.canonicalPath(location.key == "jb" ? (resolveJailbreakRoot() ?? location.path) : location.path)
    }'''
assert s.count(old)==1;s=s.replace(old,new)
s=s.replace('Self.contains(path, under: resolvedPath($0))','Self.contains(Self.canonicalPath(path), under: resolvedPath($0))')
s=s.replace('let clean = URL(fileURLWithPath: path).standardizedFileURL.path','let clean = Self.canonicalPath(path)')
s=s.replace('locations.first(where: { $0.path == clean })','locations.first(where: { resolvedPath($0) == clean })')
p.write_text(s)
p=dest/'ModKitIntegration.swift';s=p.read_text()
s=s.replace('"content":string("UTF8 content")],required:["tool_title","action","path"]','"content":string("UTF8 content"),"bundle_id":string("Bundle identifier for container"),"keyword":string("Filename search"),"limit":AgentToolParam(type:.integer,description:"Maximum results")],required:["tool_title","action"]')
s=s.replace('Actions: ls,read,deliver,write,rm.','Actions: list_apps,container,ls,read,deliver,search,write,rm.')
needle='''            let path=try need("path")
            func guestCopy'''
new='''            let path=(args["path"] as? String) ?? ""
            if action != "list_apps" && action != "container" && path.isEmpty {throw MMKReverseAnalysisError.invalidArgument}
            func guestCopy'''
assert needle in s;s=s.replace(needle,new)
needle='''            switch action {
            case "ls":'''
new='''            switch action {
            case "list_apps":
                let location=MMKHostLocation.builtins.first{$0.key == "apps"}!
                guard ModKitRuntime.host.isAllowed(location) || ModKitRuntime.host.mounted["root"] != nil else {throw MMKHostAccessError.denied}
                let list=try ModKitInstalledCatalog().list(includeSystem:true)
                let rows=list.map { app in ["bundle_id":app.bundleID,"name":app.name,"bundle_path":app.bundleURL.path,"data_container":app.dataContainerURL?.path ?? ""] }
                return String(decoding:try JSONSerialization.data(withJSONObject:rows,options:.prettyPrinted),as:UTF8.self)
            case "container":
                let location=MMKHostLocation.builtins.first{$0.key == "containers"}!
                guard ModKitRuntime.host.isAllowed(location) || ModKitRuntime.host.mounted["root"] != nil else {throw MMKHostAccessError.denied}
                let id=try need("bundle_id")
                guard let app=try ModKitInstalledCatalog().list(includeSystem:true).first(where:{$0.bundleID==id}),let url=app.dataContainerURL else {throw MMKHostAccessError.missingPath}
                return url.path
            case "search":
                let keyword=try need("keyword")
                let limit=min(5000,max(1,(args["limit"] as? Int) ?? 200))
                var pending=[path],found:[String]=[],visited=Set<String>()
                while let directory=pending.popLast(),found.count<limit,visited.count<10000 {
                    let canonical=MMKHostAccessManager.canonicalPath(directory)
                    if !visited.insert(canonical).inserted {continue}
                    for item in try api.list(directory,limit:5000) {
                        if item.name.localizedCaseInsensitiveContains(keyword) {found.append(item.path);if found.count>=limit {break}}
                        if item.directory {pending.append(item.path)}
                    }
                }
                return found.joined(separator:"\\n")
            case "ls":'''
assert needle in s;s=s.replace(needle,new)
p.write_text(s)
print('Canonical host paths, list_apps, container and filename search installed')
