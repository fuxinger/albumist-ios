/// Which of the app's players plays which sound of the film (`FilmSoundConductor.Orders`). Strokes and beds have players of their own; a player
/// is free again when its sound is over.
public struct FilmSoundDesk: Sendable {
    public enum Command: Hashable, Sendable {
        /// The player begins with this sound, whatever it played, this loud (0 ... 1).
        case begin(player: Int, cue: FilmSoundCue, volume: Double)
        case volume(player: Int, Double)
        case end(player: Int)
    }

    /// Players 0 ..< `beds` play beds, the `strokes` after them what sounds once.
    public static let beds = 8, strokes = 12
    public static let players = beds + strokes

    private struct Sound: Sendable {
        var player: Int
        var volume: Double
        /// When a stroke is over; nil: a bed, which ends when it has no gain any more.
        var over: Double?
    }

    private var playing: [FilmSoundCue.ID: Sound] = [:]
    /// Beds that found no player, so that each counts once.
    private var refused: Set<FilmSoundCue.ID> = []
    public private(set) var sounds = 0
    public private(set) var leftOut = 0

    public init() {}

    /// Every player is silent (a new output, or the sound was off): beds begin again with the next frame, strokes do not.
    public mutating func clear() { playing = [:] }

    /// One frame. `cues`: the sounds that have a gain now. `length`: how long a stroke's recording is, nil where there is none.
    public mutating func commands(for orders: FilmSoundConductor.Orders, cues: [FilmSoundCue], now: Double,
                                  length: (FilmSoundCue.Source) -> Double?) -> [Command] {
        var commands: [Command] = []
        for (id, sound) in playing.sorted(by: { $0.key < $1.key }) {
            let isOver = sound.over.map { now >= $0 } ?? false
            guard isOver || orders.gains[id] == nil else { continue }
            playing[id] = nil
            commands.append(.end(player: sound.player))
        }
        for cue in orders.starts where cue.end == nil {
            guard let seconds = length(cue.source) else { continue }
            begin(cue, volume: orders.gains[cue.id] ?? 0, over: now + seconds + 0.1, of: Self.beds..<Self.players, &commands)
        }
        for cue in cues where cue.end != nil && playing[cue.id] == nil {
            guard let volume = orders.gains[cue.id], volume > 0, length(cue.source) != nil else { continue }
            begin(cue, volume: volume, over: nil, of: 0..<Self.beds, &commands)
        }
        for (id, sound) in playing.sorted(by: { $0.key < $1.key }) {
            guard let volume = orders.gains[id], abs(volume - sound.volume) > 1e-4 else { continue }
            playing[id]?.volume = volume
            commands.append(.volume(player: sound.player, volume))
        }
        return commands
    }

    private mutating func begin(_ cue: FilmSoundCue, volume: Double, over: Double?, of players: Range<Int>, _ commands: inout [Command]) {
        let taken = Set(playing.values.map(\.player))
        guard let player = players.first(where: { !taken.contains($0) }) else {
            if refused.insert(cue.id).inserted { leftOut += 1 }
            return
        }
        playing[cue.id] = Sound(player: player, volume: volume, over: over)
        sounds += 1
        commands.append(.begin(player: player, cue: cue, volume: volume))
    }
}
