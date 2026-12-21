import Foundation

/// The text shared with a wait ("Burger '37 is ~8 min right now — Hokie Queue <link>").
public enum ShareText {
    public static func message(spotName: String, reading: WaitReading, source: ReadingSource, link: URL) -> String {
        let tail = " — Hokie Queue \(link.absoluteString)"
        switch reading {
        case .minutes(let m):
            var s = m == 0 ? "\(spotName) has no line right now" : "\(spotName) is ~\(m) min right now"
            if case .live(let ago) = source {
                s += ago < 1 ? ", timed by students just now" : ", timed by students \(ago) min ago"
            }
            return s + tail
        case .busyness(let b):
            let word: String
            switch b { case .notBusy: word = "not busy"; case .moderate: word = "moderately busy"; case .busy: word = "busy" }
            return "\(spotName) is \(word) right now" + tail
        case .occupancy(let p, _, _):
            return "\(spotName) is \(p)% full right now" + tail
        case .closed:
            return "\(spotName) is closed right now" + tail
        case .noEstimate, .liveUnavailable:
            return "Check the wait at \(spotName) on Hokie Queue \(link.absoluteString)"
        }
    }
}
