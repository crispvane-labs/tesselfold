import CoreServices
import Dispatch
import Foundation

/// Real-time macOS folder watcher combining CoreServices FSEventStream (kFSEventStreamCreateFlagNoDefer)
/// and a kernel kqueue DispatchSourceFileSystemObject so the sidebar updates within ~150ms
/// the second any Markdown note, document, or file of any type is added, renamed, modified, or removed.
@MainActor
public final class LiveFolderWatcher {
    private var eventStream: FSEventStreamRef?
    private var dispatchSource: DispatchSourceFileSystemObject?
    private var watchedFD: Int32 = -1
    private var debounceWorkItem: DispatchWorkItem?
    private var onChange: (() -> Void)?

    public init() {}

    public func startWatching(url: URL, onChange: @escaping @MainActor () -> Void) {
        stopWatching()
        self.onChange = onChange

        startKqueueWatcher(for: url)
        startFSEventStream(for: url)
    }

    public func stopWatching() {
        debounceWorkItem?.cancel()
        debounceWorkItem = nil

        if let stream = eventStream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            eventStream = nil
        }

        if let source = dispatchSource {
            source.cancel()
            dispatchSource = nil
        } else if watchedFD >= 0 {
            close(watchedFD)
        }
        watchedFD = -1
        onChange = nil
    }

    private func scheduleDebouncedCallback() {
        debounceWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                self?.onChange?()
            }
        }
        debounceWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: work)
    }

    private func startKqueueWatcher(for url: URL) {
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return }
        watchedFD = fd

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .delete, .extend, .attrib, .link],
            queue: .main
        )
        source.setEventHandler { [weak self] in
            self?.scheduleDebouncedCallback()
        }
        source.setCancelHandler { [fd] in
            close(fd)
        }
        dispatchSource = source
        source.resume()
    }

    private func startFSEventStream(for url: URL) {
        let pathsToWatch = [url.path] as CFArray
        let unmanagedSelf = Unmanaged.passUnretained(self).toOpaque()
        var context = FSEventStreamContext(
            version: 0,
            info: unmanagedSelf,
            retain: nil,
            release: nil,
            copyDescription: nil
        )

        let callback: FSEventStreamCallback = { _, clientCallBackInfo, _, _, _, _ in
            guard let info = clientCallBackInfo else { return }
            let watcher = Unmanaged<LiveFolderWatcher>.fromOpaque(info).takeUnretainedValue()
            DispatchQueue.main.async {
                watcher.scheduleDebouncedCallback()
            }
        }

        let flags = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagUseCFTypes
            | kFSEventStreamCreateFlagFileEvents
            | kFSEventStreamCreateFlagNoDefer
        )

        guard let stream = FSEventStreamCreate(
            kCFAllocatorDefault,
            callback,
            &context,
            pathsToWatch,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.15,
            flags
        ) else {
            return
        }

        FSEventStreamSetDispatchQueue(stream, DispatchQueue.main)
        if FSEventStreamStart(stream) {
            eventStream = stream
        } else {
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
    }
}
