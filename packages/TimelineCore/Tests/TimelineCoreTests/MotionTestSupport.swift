import TimelineCore

/// Non-throwing constructors for fixed values in test assertions. Invalid
/// values collapse to zero/normal so the assertion reports a mismatch instead
/// of failing to compile inside Swift Testing's autoclosures.
func rt(_ num: Int64, _ den: Int64 = 1) -> RationalTime {
    (try? RationalTime(num: num, den: den)) ?? .zero
}

func spd(_ num: Int64, _ den: Int64) -> ClipSpeed {
    (try? ClipSpeed(num: num, den: den)) ?? .normal
}
