/// Pairs the windows a scan planned (from the window list) with the app's AX windows.
/// Generic over `Handle`, so the shell passes `AXUIElement` and tests pass `Int`.
public enum WindowMatching {
    public struct Result<Handle> {
        public var pairs: [(window: WindowInfo, handle: Handle)] = []
        /// Nil when every id and frame the match needed was read. Otherwise `pairs` is a valid partial
        /// result, and the scan of this app ends.
        public var stop: StopReason?
    }

    /// A planned window pairs with the handle that has its id, else with the first handle without an id
    /// whose frame equals its bounds.
    ///
    /// Invariants:
    /// - `windowID` costs one IPC (`_AXUIElementGetWindow` is a Mach round trip bounded by the messaging
    ///   timeout, like any AX read). It runs once per handle, in order. A nil id, or any error other than
    ///   `.unresponsive`, leaves the handle to the frame fallback.
    /// - `frame` costs one IPC. It runs only when some planned window has no handle by id, and then at
    ///   most once per handle without an id, however many planned windows fall back to frames.
    /// - `shouldStop` is checked before every `windowID` and `frame` call. Cancellation and the scan
    ///   deadline both feed it.
    /// - `.unresponsive` from either call ends all further reads.
    /// - After a stop, windows are still paired by the ids already read, and no window is paired by frame.
    public static func pair<Handle>(
        planned: [WindowInfo],
        handles: [Handle],
        windowID: (Handle) throws(ReadError) -> WindowID?,
        frame: (Handle) throws(ReadError) -> GlobalRect?,
        shouldStop: () -> Bool
    ) -> Result<Handle> {
        var result = Result<Handle>()
        var identified: [WindowID: Handle] = [:]
        var unidentified: [Handle] = []
        for handle in handles {
            if shouldStop() { result.stop = .budget; break }
            do throws(ReadError) {
                if let id = try windowID(handle) {
                    identified[id] = handle
                } else {
                    unidentified.append(handle)
                }
            } catch {
                if error == .unresponsive { result.stop = .unresponsive; break }
                unidentified.append(handle)
            }
        }

        var frames: [GlobalRect?]?
        for info in planned {
            if let handle = identified[info.id] {
                result.pairs.append((info, handle))
                continue
            }
            guard result.stop == nil else { continue }
            if frames == nil {
                var read: [GlobalRect?] = []
                for handle in unidentified {
                    if shouldStop() { result.stop = .budget; break }
                    do throws(ReadError) {
                        read.append(try frame(handle))
                    } catch {
                        if error == .unresponsive { result.stop = .unresponsive; break }
                        read.append(nil)
                    }
                }
                frames = read
            }
            guard result.stop == nil, let index = frames?.firstIndex(of: info.bounds) else { continue }
            result.pairs.append((info, unidentified[index]))
        }
        return result
    }
}
