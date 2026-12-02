//
//  RemoveBackupDataOperation.swift
//  AltStore
//
//  Created by Riley Testut on 5/13/20.
//  Copyright © 2020 Riley Testut. All rights reserved.
//

import Foundation
import Darwin

/// 卸载 App 后清理 SideStore 的备份目录（<AppGroup>/Backups/<bundleID>）。
///
/// 注意：这一步属于“收尾清理”，失败了也不应该让整条卸载流水线判失败。
/// 之前的行为是 removeItem 一抛错就向上抛，导致：
///   1. App 其实已经卸载成功（installation_proxy 返回 succeeded）；
///   2. 但 SideStore 列表里的记录不摘除，用户反复点删除都报
///      “couldn't be removed because you don't have permission to access it”；
///   3. 看起来像“App 删不掉”。
///
/// 现在改成：优先正常删除；失败则清掉 uchg/权限位后兜底再删一次；
/// 仍然失败只记日志并返回成功，保证卸载流程能走完。
final class RemoveBackupDataOperation: BasePipelineOperation<InstallAppOperationContext, Bool>, @unchecked Sendable
{
    private let coordinator = NSFileCoordinator()
    private let coordinatorQueue = OperationQueue()
    
    override func execute(parentProgress: Progress?) async throws -> Bool {
        let startTime = CFAbsoluteTimeGetCurrent()
        debugLog("[RemoveBackupDataOperation] execute() started")
        defer {
            let elapsed = CFAbsoluteTimeGetCurrent() - startTime
            debugLog("[RemoveBackupDataOperation] execute() took: \(String(format: "%.3fs", elapsed))")
        }
        try await super.executePreconditionCheck(parentProgress: parentProgress)
        self.setProgress(10)
        
        guard let installedApp = self.context.installedApp else {
            throw OperationError.invalidParameters("RemoveBackupDataOperation.main: self.context.installedApp is nil")
        }
        
        self.setProgress(30)
        let backupDirectoryURL: URL? = await installedApp.managedObjectContext?.perform {
            self.backupDirectoryURL(for: installedApp)
        }
        // 拿不到 App Group 路径说明环境本身有问题（例如内置 SideStore 没有 group 权限），
        // 这属于清理步骤的内部问题，同样不应该阻断卸载。
        guard let backupDirectoryURL else {
            debugLog("[RemoveBackupDataOperation] [WARN] 无法解析备份目录（缺少 App Group），跳过清理，bundle=\(installedApp.bundleIdentifier)")
            self.setProgress(100)
            return true
        }
        
        guard FileManager.default.fileExists(atPath: backupDirectoryURL.path) else {
            debugLog("[RemoveBackupDataOperation] Backup directory does not exist, nothing to remove: \(backupDirectoryURL.path)")
            self.setProgress(100)
            return true
        }
        
        self.setProgress(60)
        do {
            let intent = NSFileAccessIntent.writingIntent(with: backupDirectoryURL, options: [.forDeleting])
            try await self.coordinator.coordinate(with: [intent], queue: self.coordinatorQueue)
            
            self.setProgress(80)
            try self.removeBackupItem(at: intent.url, backupDirectoryURL: backupDirectoryURL, coordinatorError: nil)
        } catch {
            // 非致命：记录后尝试兜底删除，绝不影响卸载结果
            debugLog("[RemoveBackupDataOperation] [WARN] 备份目录删除失败，降级为非致命错误：\(error.localizedDescription)，path=\(backupDirectoryURL.path)")
            self.forceRemoveBackupDirectory(at: backupDirectoryURL)
        }
        
        self.setProgress(100)
        return true
    }
    
    private func backupDirectoryURL(for installedApp: InstalledApp) -> URL? {
        FileManager.default.backupDirectoryURL(for: installedApp)
    }
    
    private func removeBackupItem(at url: URL, backupDirectoryURL: URL, coordinatorError: Error?) throws {
        if let coordinatorError { throw coordinatorError }
        guard FileManager.default.fileExists(atPath: url.path) else {
            debugLog("[RemoveBackupDataOperation] Backup directory does not exist at coordinated URL: \(url.path)")
            return
        }
        do {
            try FileManager.default.removeItem(at: url)
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            debugLog("[RemoveBackupDataOperation] Backup directory already absent: \(url.path)")
        } catch {
            debugLog("[RemoveBackupDataOperation] Failed to remove app backup directory \(backupDirectoryURL.lastPathComponent). \(error.localizedDescription)")
            throw error
        }
    }
    
    /// 兜底删除：先递归清掉不可变标记与只读权限，再逐个删除。
    /// IPA 解包/跨容器拷贝经常留下 uchg 或 0555 目录，直接删会报 EPERM。
    private func forceRemoveBackupDirectory(at url: URL) {
        let fm = FileManager.default
        
        if let enumerator = fm.enumerator(at: url,
                                           includingPropertiesForKeys: [.isDirectoryKey],
                                           options: [],
                                           errorHandler: { _, _ in true }) {
            for case let item as URL in enumerator {
                Self.clearImmutableFlags(at: item)
            }
        }
        Self.clearImmutableFlags(at: url)
        
        do {
            try fm.removeItem(at: url)
            debugLog("[RemoveBackupDataOperation] [WARN] 兜底删除成功：\(url.path)")
        } catch {
            // 到这里仍然失败就不再纠缠：备份目录残留不会影响 App 卸载与重新安装
            debugLog("[RemoveBackupDataOperation] [WARN] 兜底删除仍失败，已忽略：\(error.localizedDescription)，path=\(url.path)")
        }
    }
    
    /// 清掉 uchg（用户不可变）标记并把权限改回可读写
    private static func clearImmutableFlags(at url: URL) {
        _ = url.withUnsafeFileSystemRepresentation { path in
            guard let path else { return }
            _ = chflags(path, 0)
            _ = chmod(path, 0o755)
        }
    }
}
