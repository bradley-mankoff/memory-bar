/// The Bar label currently shown in the menu bar, kept so the caller can
/// redraw only when it changes: macOS redraws the menu bar item once per
/// display, about 35 to 40 milliseconds each time, so an unchanged label
/// must leave the item alone. `update` reports whether the text or colour
/// differs from what is shown (the first label always does), and the
/// caller publishes a new label image only then.
public struct DisplayedBarLabel: Equatable, Sendable {
    private var text: String?
    private var color: MemoryColor?

    public init() {}

    /// Shows this text and colour, returning whether they differ from what
    /// was shown before.
    @discardableResult
    public mutating func update(text: String, color: MemoryColor) -> Bool {
        guard self.text != text || self.color != color else { return false }
        self.text = text
        self.color = color
        return true
    }
}
