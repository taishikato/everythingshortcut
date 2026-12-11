import Testing
@testable import HintCore

struct WindowMatchingTests {
    private func window(_ id: UInt32, _ x: Double) -> WindowInfo {
        WindowInfo(id: WindowID(id), owner: PID(1), ownerName: "A", layer: 0, alpha: 1, bounds: GlobalRect(x: x, y: 0, width: 100, height: 100))
    }

    /// An app's AX windows, as handles with an id answer and a frame answer each, and the reads made, in order.
    private final class App {
        var ids: [Int: Result<UInt32?, ReadError>] = [:]
        var frames: [Int: Result<GlobalRect?, ReadError>] = [:]
        var reads: [String] = []

        func match(_ planned: [WindowInfo], handles: [Int], shouldStop: () -> Bool = { false }) -> WindowMatching.Result<Int> {
            WindowMatching.pair(
                planned: planned, handles: handles,
                windowID: { (handle: Int) throws(ReadError) -> WindowID? in
                    reads.append("id \(handle)")
                    return try (ids[handle] ?? .success(nil)).get().map(WindowID.init)
                },
                frame: { (handle: Int) throws(ReadError) -> GlobalRect? in
                    reads.append("frame \(handle)")
                    return try (frames[handle] ?? .success(nil)).get()
                },
                shouldStop: shouldStop
            )
        }
    }

    private func pairs(_ result: WindowMatching.Result<Int>) -> [[Int]] {
        result.pairs.map { [Int($0.window.id.raw), $0.handle] }
    }

    @Test func windowsWithAnIdPairWithoutReadingAnyFrame() {
        let app = App()
        app.ids = [10: .success(1), 20: .success(2)]
        let result = app.match([window(1, 0), window(2, 200)], handles: [10, 20, 30])
        #expect(pairs(result) == [[1, 10], [2, 20]])
        #expect(result.stop == nil)
        #expect(app.reads == ["id 10", "id 20", "id 30"], "one id read per handle, and no frame read")
    }

    @Test func windowsWithoutAnIdPairByFrameAndEachFrameIsReadOnce() {
        let app = App()
        app.ids = [10: .success(1)]
        app.frames = [30: .success(window(3, 400).bounds), 40: .success(window(4, 600).bounds)]
        let result = app.match([window(1, 0), window(4, 600), window(3, 400), window(5, 800)], handles: [10, 30, 40])
        #expect(pairs(result) == [[1, 10], [4, 40], [3, 30]])
        #expect(result.stop == nil)
        #expect(app.reads == ["id 10", "id 30", "id 40", "frame 30", "frame 40"], "three windows fell back to frames, and each frame still cost one read")
    }

    @Test func aHandleWhoseIdCannotBeReadFallsBackToItsFrame() {
        let app = App()
        app.ids = [30: .failure(.unavailable)]
        app.frames = [30: .success(window(3, 400).bounds)]
        let result = app.match([window(3, 400)], handles: [30])
        #expect(pairs(result) == [[3, 30]])
        #expect(result.stop == nil)
    }

    @Test func theDeadlineEndsIdReadsAndKeepsThePairsAlreadyRead() {
        let app = App()
        app.ids = [10: .success(1), 20: .success(2)]
        app.frames = [20: .success(window(2, 200).bounds)]
        let result = app.match([window(1, 0), window(2, 200)], handles: [10, 20], shouldStop: { app.reads.count >= 1 })
        #expect(pairs(result) == [[1, 10]])
        #expect(result.stop == .budget)
        #expect(app.reads == ["id 10"], "the deadline passed after the first id read, so no IPC followed it")
    }

    @Test func theDeadlineEndsFrameReadsAndKeepsThePairsById() {
        let app = App()
        app.ids = [10: .success(1)]
        app.frames = [30: .success(window(3, 400).bounds), 40: .success(window(4, 600).bounds)]
        let result = app.match(
            [window(4, 600), window(1, 0)], handles: [10, 30, 40],
            shouldStop: { app.reads.contains { $0.hasPrefix("frame") } }
        )
        #expect(pairs(result) == [[1, 10]])
        #expect(result.stop == .budget)
        #expect(app.reads == ["id 10", "id 30", "id 40", "frame 30"], "the deadline passed after the first frame read, so no IPC followed it")
    }

    @Test func anUnresponsiveAppEndsIdReadsAtOnce() {
        let app = App()
        app.ids = [10: .success(1), 20: .failure(.unresponsive), 30: .success(3)]
        app.frames = [30: .success(window(3, 400).bounds)]
        let result = app.match([window(1, 0), window(3, 400)], handles: [10, 20, 30])
        #expect(pairs(result) == [[1, 10]])
        #expect(result.stop == .unresponsive)
        #expect(app.reads == ["id 10", "id 20"])
    }

    @Test func anUnresponsiveIdReadLeavesNoFrameRead() {
        let app = App()
        app.ids = [20: .failure(.unresponsive)]
        app.frames = [30: .success(window(3, 400).bounds)]
        let result = app.match([window(3, 400)], handles: [30, 20])
        #expect(pairs(result).isEmpty)
        #expect(result.stop == .unresponsive)
        #expect(app.reads == ["id 30", "id 20"], "the app stopped answering, so the frame of the handle without an id was not read")
    }

    @Test func anUnresponsiveAppEndsFrameReadsAtOnce() {
        let app = App()
        app.frames = [30: .failure(.unresponsive), 40: .success(window(4, 600).bounds)]
        let result = app.match([window(3, 400), window(4, 600)], handles: [30, 40])
        #expect(pairs(result).isEmpty)
        #expect(result.stop == .unresponsive)
        #expect(app.reads == ["id 30", "id 40", "frame 30"])
    }

    @Test func aHandleWhoseFrameCannotBeReadStaysUnmatched() {
        let app = App()
        app.frames = [30: .failure(.unavailable), 40: .success(window(4, 600).bounds)]
        let result = app.match([window(3, 400), window(4, 600)], handles: [30, 40])
        #expect(pairs(result) == [[4, 40]])
        #expect(result.stop == nil)
    }
}
