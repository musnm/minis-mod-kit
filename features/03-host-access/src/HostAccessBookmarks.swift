//
//  HostAccessBookmarks.swift
//  features/03-host-access
//
//  官方签名（无 platform-application）时的降级通道：用 security-scoped bookmark
//  访问用户亲手授权的目录。魔改版在 App Store 签名下也会退化到这条路。
//
//  用法：
//      let url = try HostAccessBookmarks.shared.pickDirectory()      // UIDocumentPicker
//      HostAccessBookmarks.shared.save(url)                          // 持久化
//      try HostAccessBookmarks.shared.withAccess(to: somePath) { url in
//          // 在授权范围内读写
//      }
//
//  GPL-3.0
//

import Foundation
import UIKit
import UniformTypeIdentifiers

public final class HostAccessBookmarks: NSObject, ObservableObject {

    public static let shared = HostAccessBookmarks()

    private let defaultsKey = "reverse.hostAccess.bookmarks"
    @Published public private(set) var roots: [String] = []

    private var continuation: CheckedContinuation<URL?, Never>?
    private weak var presenter: UIViewController?

    public override init() {
        super.init()
        roots = UserDefaults.standard.stringArray(forKey: defaultsKey) ?? []
    }

    // MARK: 选择目录

    /// 弹 UIDocumentPicker 让用户授权一个目录，返回解析后的 URL
    @MainActor
    public func pickDirectory(from viewController: UIViewController? = nil) async -> URL? {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
        picker.allowsMultipleSelection = false
        picker.delegate = self
        presenter = viewController ?? Self.topViewController()
        presenter?.present(picker, animated: true)

        return await withCheckedContinuation { continuation in
            self.continuation = continuation
        }
    }

    // MARK: 持久化

    /// 保存一个目录授权。bookmark 在 App 重装后失效，属正常。
    @discardableResult
    public func save(_ url: URL) -> Bool {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        do {
            let data = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
            var stored = UserDefaults.standard.array(forKey: defaultsKey) as? [Data] ?? []
            stored.append(data)
            UserDefaults.standard.set(stored, forKey: defaultsKey)
            roots.append(url.path)
            return true
        } catch {
            return false
        }
    }

    /// 已授权根目录
    public func authorizedRoots() -> [URL] {
        let stored = UserDefaults.standard.array(forKey: defaultsKey) as? [Data] ?? []
        return stored.compactMap { data in
            var stale = false
            return try? URL(resolvingBookmarkData: data,
                            options: [],
                            relativeTo: nil,
                            bookmarkDataIsStale: &stale)
        }
    }

    public func clear() {
        UserDefaults.standard.removeObject(forKey: defaultsKey)
        roots = []
    }

    // MARK: 访问

    /// 路径是否落在某个已授权目录内
    public func covers(_ path: String) -> Bool {
        let normalized = (try? HostPathPolicy.normalize(path)) ?? path
        return authorizedRoots().contains { root in
            HostPathPolicy.contains(base: root.path, child: normalized)
        }
    }

    /// 在授权范围内执行；没有授权就抛错，交给上层提示"请先授权目录"
    public func withAccess<T>(to path: String, _ body: (URL) throws -> T) throws -> T {
        let normalized = (try? HostPathPolicy.normalize(path)) ?? path
        for root in authorizedRoots() where HostPathPolicy.contains(base: root.path, child: normalized) {
            let scoped = root.startAccessingSecurityScopedResource()
            defer { if scoped { root.stopAccessingSecurityScopedResource() } }
            return try body(URL(fileURLWithPath: normalized))
        }
        throw HostAccessError.notMounted
    }

    private static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}

extension HostAccessBookmarks: UIDocumentPickerDelegate {

    public func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        continuation?.resume(returning: urls.first)
        continuation = nil
    }

    public func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        continuation?.resume(returning: nil)
        continuation = nil
    }
}
