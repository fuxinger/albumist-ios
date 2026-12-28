import Foundation

/// A photo outside the window: what stands under it, and which part of it the window shows.
struct Foto: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var wann: String
    /// width / height of the whole photo
    var form: Double
    /// The part in the window: 0 left or top, 1 right or bottom, and how much larger than needed to fill.
    var l: [Double]
    /// The part at the top of the trip: 0 top, 1 bottom.
    var mitte: Double
    /// The wall's colours at its upper and lower edge (0 to 255), in the light ("h") and the dark ("d") look.
    var rand: [String: [[Double]]]
}

struct Probe: Codable {
    var fotos: [String: Foto]
    /// The large widget's day, one photo after the other: the first until `beginn`, then a new one every `schritt` seconds.
    var folge: [String]
    var schritt: Double
    var beginn: Double
    /// The one photo of the other sizes.
    var fest: [String: String]
    /// Milliseconds the tap's work waits before iOS may load the widget anew: the movement is over by then.
    var nachlauf: Double?
    /// Milliseconds until the app flies on after iOS has opened it, seconds of the flight, and where the window's middle stands then.
    var warte: Double?
    var dauer: Double?
    var start: Double?
    /// How each widget is built, to find out what iOS moves: "voll", "ruhig" (no layer of its own identity), "eine" (one movement for all),
    /// "einfach" (a bar and a word, no pictures).
    var art: [String: String]?
    /// 1: the shade goes up and down by itself at `beginn` and every `schritt` seconds after it, without a tap.
    var wippe: Double?

    private func nummer(_ date: Date) -> Int {
        let t = date.timeIntervalSince1970
        return t < beginn ? 0 : min(1 + Int((t - beginn) / schritt), folge.count - 1)
    }

    func foto(_ date: Date, _ groesse: String) -> (Foto, Int)? {
        if groesse != "l" { return (fest[groesse].flatMap { fotos[$0] }).map { ($0, 0) } }
        guard !folge.isEmpty, let foto = fotos[folge[nummer(date)]] else { return nil }
        return (foto, nummer(date))
    }

    /// The moments after `date` at which the large widget shows another photo.
    func wechsel(nach date: Date) -> [Date] {
        guard folge.count > 1 else { return [] }
        return (0..<folge.count - 1).map { Date(timeIntervalSince1970: beginn + Double($0) * schritt) }.filter { $0 > date }
    }
}

/// Where everything lies in a widget of one size, in points: the same numbers as the rendered pictures.
struct Masse {
    let box: CGSize
    let oeffnung: CGRect
    /// The shades, inside the opening.
    let rollos: [CGRect]
    /// How far a shade travels up.
    let weg: Double

    static let l = Masse(box: CGSize(width: 344, height: 366), oeffnung: CGRect(x: 56.4, y: 27.6, width: 237.2, height: 272),
                         rollos: [CGRect(x: -3.2, y: -4.4, width: 244, height: 249.2)], weg: 220.8)
    static let m = Masse(box: CGSize(width: 344, height: 162), oeffnung: CGRect(x: 16.8, y: 13.6, width: 310.4, height: 108.8),
                         rollos: [-3.6, 108.4, 220.4].map { CGRect(x: $0, y: -4.4, width: 93.6, height: 100) }, weg: 83.2)
    static let x = Masse(box: CGSize(width: 344, height: 570), oeffnung: CGRect(x: 46.4, y: 41.2, width: 258.4, height: 410),
                         rollos: [CGRect(x: -3.2, y: -4.8, width: 264.8, height: 379.2)], weg: 347.6)
    static func von(_ groesse: String) -> Masse { groesse == "m" ? m : groesse == "x" ? x : l }
}

/// The flight through the window into the trip, as numbers: progress 0 to 1 in, where everything lies out.
struct Flugstand {
    /// How large the window is, and where its middle stands.
    var k: Double
    var mitte: CGPoint
    /// Where the whole photo lies, and the part of the screen it may fill.
    var foto: CGRect
    var oben: Double
    var unten: Double
    /// How far below its place the trip's text still stands.
    var rutsch: Double
    var scheibe: Double
    var seite: Double
    var worte: Double

    private static func misch(_ a: Double, _ b: Double, _ p: Double) -> Double { a + (b - a) * p }
    static func teil(_ t: Double, _ a: Double, _ b: Double) -> Double {
        let p = min(max((t - a) / (b - a), 0), 1)
        return p * p * (3 - 2 * p)
    }

    /// The whole photo behind the window: `k` how large the window is, (mx, my) where its middle stands.
    static func imFenster(_ foto: Foto, _ k: Double, _ mx: Double, _ my: Double) -> CGRect {
        let o = Masse.l.oeffnung, ar = o.width / o.height, ph = min(1, foto.form / ar) / foto.l[2], pw = ph * ar, f = o.height * k / ph
        return CGRect(x: mx - o.width * k / 2 - (foto.form - pw) * foto.l[0] * f, y: my - o.height * k / 2 - (1 - ph) * foto.l[1] * f, width: foto.form * f, height: f)
    }

    /// The whole photo when it fills `box`.
    static func deckt(_ foto: Foto, _ box: CGRect, _ ky: Double) -> CGRect {
        let hoch = max(box.width / foto.form, box.height), breit = hoch * foto.form
        return CGRect(x: box.minX - (breit - box.width) / 2, y: box.minY - (hoch - box.height) * ky, width: breit, height: hoch)
    }

    /// `kopf`: the photo's place at the top of the trip; `start`: where the window's middle stands in the first picture.
    init(_ p: Double, _ foto: Foto, schirm: CGSize, kopf: CGRect, start: Double) {
        let o = Masse.l.oeffnung, zoom = schirm.width / Masse.l.box.width, halb = schirm.width / 2
        let a = Self.imFenster(foto, zoom, halb, start), b = Self.deckt(foto, kopf, foto.mitte)
        k = Self.misch(zoom, 7.5, pow(p, 3.2))
        mitte = CGPoint(x: halb, y: Self.misch(start, 300, p))
        let breit = max(Self.misch(a.width, b.width, 1 - pow(1 - p, 3)), min(b.width, o.width * k + 6))
        let q = abs(b.width - a.width) < 0.01 ? p : (breit - a.width) / (b.width - a.width)
        self.foto = CGRect(x: Self.misch(a.minX, b.minX, q), y: Self.misch(a.minY, b.minY, q), width: Self.misch(a.width, b.width, q), height: Self.misch(a.height, b.height, q))
        let ende = Self.teil(p, 0.70, 1), tief = min(b.maxY, schirm.height)
        oben = Self.misch(0, kopf.minY, ende)
        unten = Self.misch(tief, kopf.maxY, ende)
        rutsch = (tief - kopf.maxY) * (1 - ende)
        scheibe = 1 - Self.teil(p, 0.05, 0.4)
        seite = Self.teil(p, 0.3, 0.55)
        worte = 1 - Self.teil(p, 0, 0.22)
    }
}
