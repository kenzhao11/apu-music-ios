enum FmDurationGuard {
    private static func hasLongTail(mediaDuration: Double, poolDuration: Double) -> Bool {
        poolDuration.isFinite && poolDuration > 0 && mediaDuration.isFinite && mediaDuration - poolDuration > 15
    }

    static func displayDuration(mediaDuration: Double, poolDuration: Double?) -> Double {
        guard let poolDuration, hasLongTail(mediaDuration: mediaDuration, poolDuration: poolDuration) else { return mediaDuration }
        return poolDuration
    }

    static func shouldComplete(position: Double, mediaDuration: Double, poolDuration: Double?) -> Bool {
        guard let poolDuration, hasLongTail(mediaDuration: mediaDuration, poolDuration: poolDuration) else { return false }
        return position.isFinite && position >= poolDuration + 10
    }
}
