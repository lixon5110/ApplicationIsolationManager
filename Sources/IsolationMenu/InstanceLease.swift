import Darwin
import Foundation

/// A crash releases this kernel lock. The empty file contains no PID, path
/// or preference data. Never unlink it, as that could split concurrent owners.
final class InstanceLease {
    enum Failure: Error, Equatable { case busy, unavailable }
    private let fd: Int32

    convenience init() throws {
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                  appropriateFor: nil, create: true)
        let folder = support.appendingPathComponent("local.aim.Manager.AutoQuit", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try self.init(in: folder)
    }

    init(in folder: URL) throws {
        guard folder.isFileURL else { throw Failure.unavailable }
        let root = open(folder.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard root >= 0 else { throw Failure.unavailable }
        defer { close(root) }
        var info = stat()
        guard fstat(root, &info) == 0, info.st_uid == geteuid() else { throw Failure.unavailable }
        let file = openat(root, "instance.lock", O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK, 0o600)
        guard file >= 0 else { throw Failure.unavailable }
        guard fstat(file, &info) == 0, info.st_uid == geteuid(), info.st_nlink == 1,
              info.st_mode & S_IFMT == S_IFREG else {
            close(file)
            throw Failure.unavailable
        }
        guard flock(file, LOCK_EX | LOCK_NB) == 0 else {
            let busy = errno == EWOULDBLOCK
            close(file)
            throw busy ? Failure.busy : Failure.unavailable
        }
        fd = file
    }

    deinit { close(fd) }
}
