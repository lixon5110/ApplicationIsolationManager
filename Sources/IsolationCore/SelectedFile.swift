import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// Restrict reads to the regular file explicitly chosen by the user, even if
/// a file provider replaces the path while a panel is closing.
enum SelectedFile {
    enum Failure: Error { case unsupported, tooLarge, changed, unreadable }

    static func read(_ url: URL, limit: Int, onOpen: ((Int32) throws -> Void)? = nil) throws -> Data {
        guard url.isFileURL else { throw Failure.unsupported }
        let descriptor = url.withUnsafeFileSystemRepresentation { path -> Int32 in
            guard let path else { return -1 }
            return open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        }
        guard descriptor >= 0 else { throw errno == ELOOP ? Failure.unsupported : Failure.unreadable }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? file.close() }
        var initial = stat()
        guard fstat(descriptor, &initial) == 0 else { throw Failure.unreadable }
        guard (initial.st_mode & S_IFMT) == S_IFREG else { throw Failure.unsupported }
        guard initial.st_size <= limit else { throw Failure.tooLarge }
        try onOpen?(descriptor)
        var bytes = Data()
        while bytes.count <= limit {
            guard let chunk = try file.read(upToCount: min(65536, limit + 1 - bytes.count)),
                  !chunk.isEmpty else { break }
            bytes.append(chunk)
        }
        guard bytes.count <= limit else { throw Failure.tooLarge }
        var current = stat()
        let found = url.withUnsafeFileSystemRepresentation { path -> Bool in
            guard let path else { return false }
            return lstat(path, &current) == 0
        }
        guard found, initial.st_ino == current.st_ino, initial.st_dev == current.st_dev,
              initial.st_size == current.st_size, bytes.count == current.st_size,
              sameChangeTime(initial, current) else { throw Failure.changed }
        return bytes
    }

    private static func sameChangeTime(_ a: stat, _ b: stat) -> Bool {
        #if canImport(Darwin)
        let x = a.st_ctimespec, y = b.st_ctimespec
        #else
        let x = a.st_ctim, y = b.st_ctim
        #endif
        return x.tv_sec == y.tv_sec && x.tv_nsec == y.tv_nsec
    }
}

#if os(macOS)
/// A read-only, short-lived invalidation signal. No path, bookmark or file
/// contents are kept. The dispatch source owns an events-only descriptor.
/// The only shared reference is an activated, immutable dispatch source.
/// Its cancellation is thread-safe and closes that descriptor exactly once.
public final class ConfigurationWatch: @unchecked Sendable {
    private let source: any DispatchSourceFileSystemObject

    init(file: URL, matching opened: Int32, onChange: @escaping @Sendable () -> Void) throws {
        let descriptor = file.withUnsafeFileSystemRepresentation { path -> Int32 in
            guard let path else { return -1 }
            return open(path, O_EVTONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        }
        guard descriptor >= 0 else { throw SelectedFile.Failure.unreadable }
        var monitored = stat(), reading = stat()
        guard fstat(descriptor, &monitored) == 0, fstat(opened, &reading) == 0,
              monitored.st_ino == reading.st_ino, monitored.st_dev == reading.st_dev else {
            close(descriptor)
            throw SelectedFile.Failure.changed
        }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor,
            eventMask: [.write, .delete, .rename, .attrib, .extend, .link, .revoke],
            queue: .main
        )
        source.setEventHandler(handler: onChange)
        source.setCancelHandler { close(descriptor) }
        self.source = source
        source.activate()
    }

    deinit { source.cancel() }
}
#endif
