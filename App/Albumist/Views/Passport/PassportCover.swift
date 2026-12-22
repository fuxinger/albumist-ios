import SwiftUI
import AlbumistCore
import AlbumistMap

/// The closed passport as it lies on the start page's tile and in the moments: a little turned, on its pages.
struct PassportObject: View {
    var newest: Passport.Country?
    var since: Int?
    var width: CGFloat = 70

    /// How it lies there, in degrees: also where the moments' book lands.
    static let turn = -14.0, tilt = -7.0

    var body: some View {
        let height = width * PassportCover.size.height / PassportCover.size.width, corner = width * 0.1
        let shape = UnevenRoundedRectangle(topLeadingRadius: corner / 2, bottomLeadingRadius: corner / 2, bottomTrailingRadius: corner,
                                           topTrailingRadius: corner)
        PassportCover(newest: newest, since: since)
            .frame(width: width, height: height)
            .clipShape(shape)
            .background {
                shape.fill(LinearGradient(colors: [PassportStyle.edge, PassportStyle.paper, PassportStyle.edge], startPoint: .leading, endPoint: .trailing))
                    .padding(EdgeInsets(top: 2, leading: 4, bottom: -3, trailing: -3))
                    .shadow(color: .black.opacity(0.28), radius: width * 0.09, x: width * 0.03, y: width * 0.08)
            }
            .rotation3DEffect(.degrees(Self.turn), axis: (x: 0, y: 1, z: 0), perspective: 0.4)
            .rotationEffect(.degrees(Self.tilt))
            .accessibilityHidden(true)
    }
}

/// The passport's cover: petrol, its words pressed in, and in the oval window the newest country, engraved. In the book, on the
/// start page's tile and in the moment of a new country; it scales with its frame (300 by 420).
struct PassportCover: View {
    var newest: Passport.Country?
    var since: Int?
    @State private var engraving: Image?
    @State private var geography = PassportGeography.shared

    static let size = CGSize(width: 300, height: 420)
    private static let window = CGRect(x: 64, y: 150, width: 172, height: 128)
    private static let light = Color(red: 0.91, green: 0.95, blue: 0.945)

    var body: some View {
        GeometryReader { space in
            drawing
                .frame(width: Self.size.width, height: Self.size.height)
                .scaleEffect(x: space.size.width / Self.size.width, y: space.size.height / Self.size.height, anchor: .topLeading)
        }
        .task(id: newest?.cover) {
            guard let id = newest?.cover else { engraving = nil; return }
            // The engraving for dark paper: light lines, as gold leaf would lie on petrol.
            engraving = await PassportPictures.picture(for: id, dark: true)?.engraving
        }
        .environment(\.layoutDirection, .leftToRight)
        .dynamicTypeSize(.large)
        .accessibilityElement()
        .accessibilityLabel(Text("Reisepass, geschlossen"))
    }

    private var drawing: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(stops: [.init(color: Color(red: 0.09, green: 0.39, blue: 0.43), location: 0),
                                   .init(color: Color(red: 0.05, green: 0.29, blue: 0.32), location: 0.55),
                                   .init(color: Color(red: 0.03, green: 0.23, blue: 0.25), location: 1)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Rectangle().fill(.image(PassportTexture.grain)).colorInvert().opacity(0.07)
            LinearGradient(colors: [.black.opacity(0.35), .clear], startPoint: .leading, endPoint: .trailing).frame(width: 22)
            RoundedRectangle(cornerRadius: 9).stroke(.black.opacity(0.28), lineWidth: 1.2).frame(width: 264, height: 384).offset(x: 18, y: 18.8)
            RoundedRectangle(cornerRadius: 9).stroke(Self.light.opacity(0.16), lineWidth: 1).frame(width: 264, height: 384).offset(x: 18, y: 18)
            pressed(Text("Reisepass"), size: 21, spacing: 7.5, strength: 0.9, y: 68)
            if let since { pressed(Text("Seit \(String(since))"), size: 10.5, spacing: 4.5, strength: 0.72, y: 330) }
            pressed(Text(verbatim: "Albumist"), size: 12.5, spacing: 6.5, strength: 0.84, y: 362)
            Self.loops.stroke(Self.light.opacity(0.3), lineWidth: 0.55)
            window.offset(x: Self.window.minX, y: Self.window.minY)
            LinearGradient(stops: [.init(color: .white.opacity(0), location: 0.42), .init(color: .white.opacity(0.14), location: 0.5),
                                   .init(color: .white.opacity(0), location: 0.58)], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .clipped()
    }

    /// Letters pressed into the leather: a dark edge under light ones.
    private func pressed(_ words: Text, size: CGFloat, spacing: CGFloat, strength: Double, y: CGFloat) -> some View {
        let line = words.font(.system(size: size, weight: .semibold)).tracking(spacing).textCase(.uppercase).lineLimit(1).minimumScaleFactor(0.6)
        return ZStack {
            line.foregroundStyle(.black.opacity(0.34)).offset(y: 0.8)
            line.foregroundStyle(Self.light.opacity(strength))
        }
        .frame(width: Self.size.width - 48)
        .offset(x: 24 + spacing / 2, y: y)
    }

    private var window: some View {
        ZStack {
            Ellipse().fill(Color(red: 0.03, green: 0.20, blue: 0.22))
            if let engraving {
                engraving.resizable().scaledToFill().foregroundStyle(Self.light.opacity(0.92))
                    .transition(.opacity)
            } else if let code = newest?.code, let outline = geography.outlines[code] {
                let side = 96.0
                outline.applying(CGAffineTransform(translationX: (Self.window.width - side) / 2, y: (Self.window.height - side) / 2).scaledBy(x: side, y: side))
                    .fill(Self.light.opacity(0.55), style: FillStyle(eoFill: true))
            }
            EllipticalGradient(stops: [.init(color: .clear, location: 0.7), .init(color: .black.opacity(0.42), location: 1)])
        }
        .frame(width: Self.window.width, height: Self.window.height)
        .clipShape(Ellipse())
        .overlay {
            Ellipse().stroke(Color(red: 0.01, green: 0.12, blue: 0.13).opacity(0.55), lineWidth: 2.4)
            Ellipse().inset(by: -1).stroke(Self.light.opacity(0.3), lineWidth: 0.9).offset(y: 1.2)
        }
    }

    /// Six fine loops around the window, like the lines on a banknote.
    private static let loops: Path = {
        var path = Path()
        for loop in 0..<6 {
            for step in 0...720 {
                let angle = Double(step) / 720 * 2 * Double.pi
                let wave = 1 + 0.05 * sin(40 * angle + Double(loop) * .pi / 3) + 0.014 * sin(7 * angle)
                let point = CGPoint(x: window.midX + (window.width / 2 + 14) * wave * cos(angle), y: window.midY + (window.height / 2 + 14) * wave * sin(angle))
                if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
        }
        return path
    }()
}
