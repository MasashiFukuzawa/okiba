/// Decides when another app has started dragging files.
///
/// No API reports this directly. A drag is inferred when the drag pasteboard changes
/// while the mouse button is down, and the new contents are files.
public struct DragTracker {
    public enum Event: Equatable { case began, ended }

    private var settledCount: Int
    private var isTracking = false

    public init(changeCount: Int) { settledCount = changeCount }

    /// Reports each start and end once, however often it is called.
    public mutating func update(buttonDown: Bool, changeCount: Int, carriesFiles: () -> Bool) -> Event? {
        guard buttonDown else {
            settledCount = changeCount
            defer { isTracking = false }
            return isTracking ? .ended : nil
        }
        // The contents can arrive slightly after the change, so keep checking until they are files.
        guard !isTracking, changeCount != settledCount, carriesFiles() else { return nil }
        isTracking = true
        return .began
    }
}
