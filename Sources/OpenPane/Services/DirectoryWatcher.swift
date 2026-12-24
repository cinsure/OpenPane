import Foundation

final class DirectoryWatcher {
    private var fileDescriptor: Int32 = -1
    private var source: DispatchSourceFileSystemObject?
    private let queue = DispatchQueue(label: "com.openpane.directorywatcher", qos: .utility)
    private var debounceWorkItem: DispatchWorkItem?
    private var watchedPath: String?

    func watch(url: URL, onChange: @escaping @Sendable () -> Void) {
        let path = url.path
        if watchedPath == path && source != nil {
            return
        }
        stop()

        let fd = open(path, O_EVTONLY)
        guard fd >= 0 else { return }

        fileDescriptor = fd
        watchedPath = path

        let dispatchSource = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .delete, .rename, .extend, .link, .revoke],
            queue: queue
        )

        dispatchSource.setEventHandler { [weak self] in
            guard let self else { return }
            self.debounceWorkItem?.cancel()
            let work = DispatchWorkItem {
                onChange()
            }
            self.debounceWorkItem = work
            self.queue.asyncAfter(deadline: .now() + 0.14, execute: work)
        }

        dispatchSource.setCancelHandler {
            close(fd)
        }

        source = dispatchSource
        dispatchSource.resume()
    }

    func stop() {
        debounceWorkItem?.cancel()
        debounceWorkItem = nil
        if let src = source {
            src.cancel()
            source = nil
        } else if fileDescriptor >= 0 {
            close(fileDescriptor)
        }
        fileDescriptor = -1
        watchedPath = nil
    }

    deinit {
        stop()
    }
}
