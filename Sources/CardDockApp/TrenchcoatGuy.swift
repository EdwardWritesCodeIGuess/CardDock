import SwiftUI
import AppKit
import AVFoundation

/// Trenchcoat Guy, a joke you turn on in Settings › Just for fun. A shifty cartoon guy in a
/// trenchcoat stands beside Flashcards, Learn, and Spell. Flip a card and he flashes you… the answer
/// (his coat is lined with flashcards). Get one wrong and a boxing glove on a spring pops out of his
/// coat, boyoyoing. Get one right and he shows off a gold medal. Everyone stays fully dressed.
///
/// He is drawn in code with scribbly outlines that wobble a few times a second, like an old
/// hand-drawn cartoon, so there are no image files.
struct TrenchcoatGuy: View {
    enum Kind: Equatable, Sendable {
        case flash, right, wrong
        var duration: Double {
            switch self {
            case .flash: return 1.5
            case .right: return 1.8
            case .wrong: return 2.2
            }
        }
    }

    struct Event: Equatable {
        var id = UUID()
        var kind: Kind
        var start = Date()
        var line = Int.random(in: 0..<600)
    }

    static let settingKey = "trenchcoatGuy"
    static let soundKey = "trenchcoatGuySounds"
    /// Screenshots only: show him even when the setting is off, frozen this far into an event. With a
    /// kind, that event starts as the screen opens; without one, he waits for the mode to cue him.
    nonisolated(unsafe) static var preview: (kind: Kind?, at: Double)?

    var event: Event?
    @AppStorage(TrenchcoatGuy.soundKey) private var sounds = true

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
            Canvas { ctx, size in
                let frozen = Self.preview
                let now = timeline.date.timeIntervalSinceReferenceDate
                let elapsed = frozen?.at ?? event.map { timeline.date.timeIntervalSince($0.start) } ?? 999
                let scene = GuyScene(kind: event?.kind, t: elapsed, clock: frozen == nil ? now : 0,
                                     line: event?.line ?? 0, frame: frozen == nil ? Int(now * 8) : 1)
                let scale = min(size.width / GuyScene.width, size.height / GuyScene.height)
                ctx.translateBy(x: (size.width - GuyScene.width * scale) / 2, y: size.height - GuyScene.height * scale)
                ctx.scaleBy(x: scale, y: scale)
                scene.draw(&ctx)
            }
        }
        .onChange(of: event) { _, new in
            if let new, sounds, Self.preview == nil { GuySounds.play(new.kind) }
        }
        .accessibilityElement()
        .accessibilityLabel("Trenchcoat Guy")
        .allowsHitTesting(false)
    }
}

/// How a study mode tells Trenchcoat Guy what just happened. Does nothing when he isn't showing.
struct FlasherCue {
    var fire: (TrenchcoatGuy.Kind) -> Void = { _ in }
    func callAsFunction(_ kind: TrenchcoatGuy.Kind) { fire(kind) }
}

private struct FlasherCueKey: EnvironmentKey {
    static let defaultValue = FlasherCue()
}

extension EnvironmentValues {
    var flasher: FlasherCue {
        get { self[FlasherCueKey.self] }
        set { self[FlasherCueKey.self] = newValue }
    }
}

// MARK: Drawing

/// One frame of Trenchcoat Guy, in a 200 × 380 box. He stands in the bottom 330; the speech bubble
/// uses the top 50.
private struct GuyScene {
    static let width: CGFloat = 200
    static let height: CGFloat = 380

    var kind: TrenchcoatGuy.Kind?
    /// Seconds since the current event started.
    var t: Double
    /// Seconds, for idle fidgeting.
    var clock: Double
    var line: Int
    /// Changes 8 times a second, re-jittering every outline.
    var frame: Int
    /// Keeps the two mirrored halves from jittering identically.
    var salt = 0

    static let inkColor = Color(red: 0.10, green: 0.08, blue: 0.08)
    static let skin = Color(red: 0.97, green: 0.79, blue: 0.60)
    static let skinShade = Color(red: 0.90, green: 0.62, blue: 0.47)
    static let coat = Color(red: 0.79, green: 0.64, blue: 0.40)
    static let coatShade = Color(red: 0.62, green: 0.48, blue: 0.28)
    static let lining = Color(red: 0.56, green: 0.13, blue: 0.19)
    static let hat = Color(red: 0.31, green: 0.25, blue: 0.19)
    static let hatBand = Color(red: 0.14, green: 0.11, blue: 0.09)
    static let hair = Color(red: 0.36, green: 0.25, blue: 0.15)
    static let shirt = Color(red: 0.97, green: 0.96, blue: 0.89)
    static let boxers = Color(red: 0.87, green: 0.22, blue: 0.27)
    static let gold = Color(red: 1.0, green: 0.80, blue: 0.22)
    static let glove = Color(red: 0.86, green: 0.13, blue: 0.13)
    static let mouth = Color(red: 0.45, green: 0.08, blue: 0.10)

    static let fontName: String? = ["MarkerFelt-Wide", "ChalkboardSE-Bold"].first { NSFont(name: $0, size: 12) != nil }
    static func font(_ size: CGFloat) -> Font { fontName.map { .custom($0, size: size) } ?? .system(size: size, weight: .heavy, design: .rounded) }

    static func lines(_ kind: TrenchcoatGuy.Kind) -> [(String, String)] {
        switch kind {
        case .flash: return [("psst…", "wanna see the answer?"), ("FLASH!", "get it? flash card."), ("hey kid.", "answers. real cheap."), ("*flash*", "heh. that's the answer.")]
        case .wrong: return [("BOYOYOING!", "nope."), ("BOYOYOING!", "wrong, dude."), ("BOYOYOING!", "ooh. not even close.")]
        case .right: return [("NICE.", "you're on fire, dude."), ("OH YEAH.", "gold medal stuff."), ("CORRECT.", "*tips hat*")]
        }
    }

    var active: Bool { kind.map { t >= 0 && t < $0.duration } ?? false }

    /// 0 with the coat shut, 1 with it thrown wide open.
    var open: Double {
        guard let kind, t >= 0, t < kind.duration else { return 0 }
        if t < 0.14 { let x = t / 0.14; return 1 - pow(1 - x, 3) }
        let closing = kind.duration - 0.35
        if t > closing { let x = (kind.duration - t) / 0.35; return x * x * (3 - 2 * x) }
        return 1
    }

    /// Each coat flap swings like a door hinged at his side seam (seen from the front, that's a
    /// horizontal squash that flips over), so the open coat stays inside his space. 1 is shut, about
    /// -0.9 is thrown wide open with the lining showing. It flutters after it snaps open.
    var flapSwing: CGFloat {
        var degrees = open * 150
        if let kind, t > 0.14, t < kind.duration - 0.35 { degrees += 12 * exp(-9 * (t - 0.14)) * sin(28 * (t - 0.14)) }
        return CGFloat(cos(degrees * .pi / 180))
    }
    static let hinge: CGFloat = 58

    func draw(_ ctx: inout GraphicsContext) {
        let bob = CGFloat(sin(clock * 2.2) * 1.2)
        ctx.drawLayer { g in
            g.translateBy(x: 0, y: 50)
            if kind == .flash && active && t < 0.35 { burst(&g) }
            legs(&g)
            g.drawLayer { u in
                u.translateBy(x: 0, y: bob)
                torso(&u)
                if kind == .right && open > 0 { medal(&u) }
                flap(&u, mirrored: false)
                flap(&u, mirrored: true)
                arm(&u, mirrored: false)
                arm(&u, mirrored: true)
                head(&u)
                if kind == .wrong && open > 0 { spring(&u) }
                if kind == .right && open > 0.3 { sparkles(&u) }
            }
        }
        if active { bubble(&ctx) }
    }

    // MARK: Parts

    private func burst(_ g: inout GraphicsContext) {
        let r = CGFloat(60 + 70 * t)
        let points = (0..<24).map { i -> CGPoint in
            let a = Double(i) / 24 * 2 * .pi, rr = i % 2 == 0 ? r : r * 0.55
            return CGPoint(x: 100 + rr * CGFloat(cos(a)), y: 175 + rr * CGFloat(sin(a)))
        }
        g.drawLayer { b in
            b.opacity = pow(max(0, 1 - t / 0.35), 2)
            b.fill(poly(points), with: .color(Color(red: 1, green: 0.96, blue: 0.62)))
            b.fill(oval(CGPoint(x: 100, y: 175), r * 0.42, r * 0.42), with: .color(.white))
        }
    }

    private func legs(_ g: inout GraphicsContext) {
        ink(&g, poly(pts([(86, 250), (95, 250), (94, 300), (87, 300)])), Self.skin)
        ink(&g, poly(pts([(105, 250), (114, 250), (113, 300), (106, 300)])), Self.skin)
        let hairs: [[(Double, Double)]] = [[(88, 272), (86, 268)], [(92, 281), (90, 277)], [(89, 262), (87, 258)], [(108, 270), (110, 266)], [(111, 283), (113, 279)], [(110, 261), (112, 257)]]
        for hair in hairs {
            ink(&g, poly(pts(hair), closed: false, amount: 0.3), nil, 1.2)
        }
        for x in [86.0, 105.0] {
            ink(&g, poly(pts([(x, 287), (x + 9, 287), (x + 9, 301), (x, 301)]), amount: 0.4), .white, 1.6)
            g.stroke(poly(pts([(x + 0.8, 291), (x + 8.2, 291)]), closed: false, amount: 0.3), with: .color(Self.glove), lineWidth: 1.8)
        }
        ink(&g, oval(CGPoint(x: 85, y: 306), 11, 5.5), Color(red: 0.16, green: 0.12, blue: 0.10))
        ink(&g, oval(CGPoint(x: 115, y: 306), 11, 5.5), Color(red: 0.16, green: 0.12, blue: 0.10))
    }

    /// Neck, a stained undershirt, and heart boxers: only seen when the coat is open.
    private func torso(_ g: inout GraphicsContext) {
        ink(&g, poly(pts([(93, 96), (107, 96), (108, 124), (92, 124)])), Self.skin)
        ink(&g, poly(pts([(74, 122), (86, 119), (92, 129), (100, 133), (108, 129), (114, 119), (126, 122), (130, 206), (70, 206)])), Self.shirt)
        g.fill(oval(CGPoint(x: 111, y: 168), 6, 4, amount: 0.4), with: .color(Color(red: 0.88, green: 0.82, blue: 0.55)))
        ink(&g, poly(pts([(69, 204), (131, 204), (133, 256), (104, 256), (100, 244), (96, 256), (67, 256)])), Self.boxers)
        ink(&g, poly(pts([(69, 211), (131, 211)]), closed: false, amount: 0.4), nil, 1.6)
        for (x, y) in [(82.0, 224.0), (118, 228), (91, 242), (112, 216), (79, 247), (122, 247)] {
            g.fill(heart(CGPoint(x: x, y: y), 3.2), with: .color(.white))
        }
    }

    private func medal(_ g: inout GraphicsContext) {
        let swing = 0.35 * exp(-2 * t) * sin(9 * t)
        g.drawLayer { m in
            m.opacity = min(1, open * 1.5)
            m.translateBy(x: 100, y: 122); m.rotate(by: .radians(swing)); m.translateBy(x: -100, y: -122)
            let blue = Color(red: 0.18, green: 0.38, blue: 0.82)
            let straps: [[(Double, Double)]] = [[(92, 122), (99, 152)], [(108, 122), (101, 152)]]
            for strap in straps {
                let path = poly(pts(strap), closed: false, amount: 0.3)
                m.stroke(path, with: .color(Self.inkColor), style: StrokeStyle(lineWidth: 7, lineCap: .round))
                m.stroke(path, with: .color(blue), style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
            }
            ink(&m, oval(CGPoint(x: 100, y: 164), 13, 13, n: 16), Self.gold, 2.2)
            ink(&m, star(CGPoint(x: 100, y: 164), 8), Color(red: 0.96, green: 0.62, blue: 0.10), 1.2)
        }
    }

    private func flap(_ g: inout GraphicsContext, mirrored: Bool) {
        var side = self
        side.salt = mirrored ? 17 : 0
        let scene = side, swing = flapSwing
        g.drawLayer { l in
            if mirrored { l.translateBy(x: 200, y: 0); l.scaleBy(x: -1, y: 1) }
            l.translateBy(x: Self.hinge, y: 0); l.scaleBy(x: abs(swing) < 0.02 ? 0.02 : swing, y: 1); l.translateBy(x: -Self.hinge, y: 0)
            scene.flapBody(&l)
        }
    }

    private func flapBody(_ l: inout GraphicsContext) {
        ink(&l, poly(pts([(100, 117), (86, 115), (62, 121), (56, 150), (50, 230), (46, 262), (102, 262), (102, 140)])), Self.coat, 2.4)
        // The lining shows once the flap has turned past edge-on.
        let inside = Double(min(1, max(0, (0.15 - flapSwing) / 0.3)))
        if inside > 0 {
            l.drawLayer { n in
                n.opacity = inside
                ink(&n, poly(pts([(97, 123), (66, 126), (60, 152), (55, 228), (52, 256), (97, 256)])), Self.lining, 1.6)
                if kind == .right {
                    for (x, y) in [(78.0, 152.0), (70, 196), (82, 234)] { ink(&n, star(CGPoint(x: x, y: y), 9), Self.gold, 1.4) }
                } else {
                    for (x, y, a) in [(78.0, 148.0, -8.0), (72, 188, 6), (80, 228, -4)] { miniCard(&n, CGPoint(x: x, y: y), a) }
                }
            }
        }
        if inside < 1 {
            l.drawLayer { o in
                o.opacity = 1 - inside
                ink(&o, curve(pts([(86, 115), (93, 132), (101, 152)])), nil, 2)
                ink(&o, poly(pts([(51, 183), (102, 183), (102, 193), (50, 193)])), Self.coatShade, 1.8)
                for y in [165.0, 215] { ink(&o, oval(CGPoint(x: 95, y: y), 2.6, 2.6, amount: 0.2), Self.hatBand, 1) }
                ink(&o, curve(pts([(60, 222), (70, 221), (80, 223)])), nil, 1.8)
            }
        }
    }

    /// A flashcard safety-pinned inside the coat, like watches for sale.
    private func miniCard(_ g: inout GraphicsContext, _ center: CGPoint, _ degrees: Double) {
        g.drawLayer { m in
            m.translateBy(x: center.x, y: center.y); m.rotate(by: .degrees(degrees))
            ink(&m, poly(pts([(-11, -7.5), (11, -7.5), (11, 7.5), (-11, 7.5)]), amount: 0.4), .white, 1.3)
            ink(&m, poly(pts([(-7, -2), (7, -2)]), closed: false, amount: 0.3), nil, 1)
            ink(&m, poly(pts([(-7, 2.5), (4, 2.5)]), closed: false, amount: 0.3), nil, 1)
            m.fill(Path(ellipseIn: CGRect(x: -1.6, y: -9.6, width: 3.2, height: 3.2)), with: .color(Self.gold))
        }
    }

    private func arm(_ g: inout GraphicsContext, mirrored: Bool) {
        var side = self
        side.salt = mirrored ? 29 : 11
        let scene = side
        g.drawLayer { l in
            if mirrored { l.translateBy(x: 200, y: 0); l.scaleBy(x: -1, y: 1) }
            scene.armBody(&l)
        }
    }

    /// The hand grips the coat's front edge, so it holds the coat shut, then throws it open.
    private func armBody(_ l: inout GraphicsContext) {
        let grip = CGPoint(x: 99, y: 176)
        let hand = CGPoint(x: Self.hinge + (grip.x - Self.hinge) * flapSwing, y: grip.y - CGFloat(open) * 6)
        let shoulder = CGPoint(x: 64, y: 127)
        let vx = hand.x - shoulder.x, vy = hand.y - shoulder.y, length = max(1, hypot(vx, vy))
        var px = -vy / length, py = vx / length
        if px > 0 { px = -px; py = -py }   // Elbows stick out, away from the body.
        let elbow = CGPoint(x: (shoulder.x + hand.x) / 2 + px * 24, y: (shoulder.y + hand.y) / 2 + py * 24)
        let sleeve = curve([j(shoulder), j(elbow), j(hand)], amount: 0)
        l.stroke(sleeve, with: .color(Self.inkColor), style: StrokeStyle(lineWidth: 15, lineCap: .round, lineJoin: .round))
        l.stroke(sleeve, with: .color(Self.coat), style: StrokeStyle(lineWidth: 11, lineCap: .round, lineJoin: .round))
        ink(&l, oval(hand, 6.5, 6, amount: 0.4), Self.skin, 1.8)
    }

    private func head(_ g: inout GraphicsContext) {
        ink(&g, oval(CGPoint(x: 75, y: 78), 5, 8), Self.skin)
        ink(&g, oval(CGPoint(x: 125, y: 78), 5, 8), Self.skin)
        ink(&g, blob(pts([(100, 44), (116, 48), (125, 62), (126, 80), (121, 96), (108, 106), (98, 108), (86, 103), (77, 92), (74, 74), (78, 57), (88, 47)])), Self.skin, 2.4)
        // Stubble.
        for (x, y) in [(84.0, 94.0), (88, 99), (93, 102), (99, 104), (105, 103), (111, 100), (116, 95), (119, 89), (81, 88), (90, 104), (108, 106), (114, 103)] {
            g.fill(Path(ellipseIn: CGRect(x: x - 0.7, y: y - 0.7, width: 1.4, height: 1.4)), with: .color(Self.inkColor.opacity(0.55)))
        }
        // Scraggly hair under the hat.
        let strands: [[(Double, Double)]] = [[(77, 54), (73, 60), (75, 67)], [(81, 55), (78, 63)], [(123, 54), (127, 60), (125, 67)], [(119, 55), (122, 63)]]
        for strand in strands {
            g.stroke(curve(pts(strand)), with: .color(Self.hair), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
        }
        // Eyebrows: a shifty twitch now and then, wiggling while he's showing off.
        let lift = CGFloat(active ? 4 + 2.5 * sin(t * 18) : 3 * pow(max(0, sin(clock * 1.3)), 12))
        let brows: [[(Double, Double)]] = [[(80, 59), (88, 56), (96, 59)], [(104, 59), (112, 56), (120, 59)]]
        for brow in brows {
            g.stroke(curve(pts(brow.map { ($0.0, $0.1 - Double(lift)) })), with: .color(Self.inkColor), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        }
        // Sunglasses.
        ink(&g, poly(pts([(79, 63), (97, 63), (96, 73), (81, 74)])), Color(red: 0.07, green: 0.07, blue: 0.09), 2)
        ink(&g, poly(pts([(103, 63), (121, 63), (119, 74), (104, 73)])), Color(red: 0.07, green: 0.07, blue: 0.09), 2)
        ink(&g, poly(pts([(97, 65), (103, 65)]), closed: false), nil, 2)
        g.stroke(poly(pts([(83, 71), (88, 65)]), closed: false, amount: 0.3), with: .color(.white.opacity(0.75)), lineWidth: 1.5)
        g.stroke(poly(pts([(107, 71), (112, 65)]), closed: false, amount: 0.3), with: .color(.white.opacity(0.75)), lineWidth: 1.5)
        // A big nose.
        ink(&g, oval(CGPoint(x: 104, y: 82), 8.5, 10), Self.skinShade, 2.2)
        g.fill(Path(ellipseIn: CGRect(x: 100, y: 86, width: 2.4, height: 2)), with: .color(Self.inkColor.opacity(0.7)))
        mouth(&g)
        hat(&g)
    }

    private func mouth(_ g: inout GraphicsContext) {
        switch active ? kind : nil {
        case .flash?:
            ink(&g, blob(pts([(88, 92), (112, 91), (108, 99), (100, 102), (92, 99)]), amount: 0.4), Self.mouth, 2)
            g.fill(poly(pts([(90, 92.5), (110, 92), (109, 95), (91, 95.5)]), amount: 0.3), with: .color(.white))
        case .wrong?:
            ink(&g, oval(CGPoint(x: 100, y: 97), 7, 6.5, amount: 0.4), Self.mouth, 2)
            g.fill(oval(CGPoint(x: 100, y: 100.5), 4, 2.4, amount: 0.2), with: .color(Color(red: 0.95, green: 0.45, blue: 0.5)))
        case .right?:
            ink(&g, blob(pts([(86, 91), (114, 90), (110, 100), (100, 104), (90, 100)]), amount: 0.4), Self.mouth, 2)
            g.fill(poly(pts([(88, 91.5), (112, 91), (111, 95), (89, 95.5)]), amount: 0.3), with: .color(.white))
        case nil:
            g.stroke(curve(pts([(90, 95), (99, 98), (110, 92)])), with: .color(Self.inkColor), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
        }
    }

    private func hat(_ g: inout GraphicsContext) {
        let tip = CGFloat(kind == .right && active ? open * 9 : 0)
        let scene = self
        g.drawLayer { h in
            h.translateBy(x: 100, y: 50 - tip); h.rotate(by: .degrees(-6)); h.translateBy(x: -100, y: -50)
            scene.ink(&h, scene.oval(CGPoint(x: 100, y: 50), 35, 6.5, n: 18), Self.hat)
            scene.ink(&h, scene.blob(scene.pts([(80, 51), (81, 36), (84, 26), (93, 21), (100, 25), (107, 21), (116, 26), (119, 36), (120, 51)])), Self.hat)
            scene.ink(&h, scene.poly(scene.pts([(81, 41), (119, 41), (120, 49), (80, 49)])), Self.hatBand, 1.8)
        }
    }

    /// The wrong-answer gag: a boxing glove on a spring shoots out of his coat and wobbles.
    private func spring(_ g: inout GraphicsContext) {
        let t0 = max(0, t - 0.1)
        let out = (1 - exp(-7 * t0) * cos(17 * t0)) * min(1, open * 1.2)
        let angle = atan2(-0.62, -0.78) + 0.5 * exp(-2.2 * t0) * sin(19 * t0)
        let length = CGFloat(72 * out)
        guard length > 4 else { return }
        let scene = self
        g.drawLayer { s in
            s.translateBy(x: 100, y: 178); s.rotate(by: .radians(angle))
            var points: [CGPoint] = [.zero]
            for i in 1..<18 { points.append(CGPoint(x: length * CGFloat(i) / 18, y: i % 2 == 0 ? -6 : 6)) }
            points.append(CGPoint(x: length, y: 0))
            let coil = scene.poly(points, closed: false, amount: 0.5)
            s.stroke(coil, with: .color(Self.inkColor), style: StrokeStyle(lineWidth: 4.4, lineCap: .round, lineJoin: .round))
            s.stroke(coil, with: .color(Color(red: 0.80, green: 0.82, blue: 0.85)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            s.translateBy(x: length, y: 0)
            scene.ink(&s, scene.poly(scene.pts([(0, -10), (9, -11), (9, 11), (0, 10)])), .white, 2)
            scene.ink(&s, scene.blob(scene.pts([(8, -14), (22, -18), (36, -12), (41, 0), (36, 13), (22, 17), (8, 13)])), Self.glove, 2.4)
            scene.ink(&s, scene.blob(scene.pts([(12, -13), (20, -21), (28, -17), (24, -11)])), Self.glove, 2)
            s.stroke(scene.curve(scene.pts([(26, -7), (31, -1), (33, 6)])), with: .color(.white.opacity(0.7)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
        }
    }

    private func sparkles(_ g: inout GraphicsContext) {
        for (i, p) in [(52.0, 108.0), (150, 118), (40, 170), (160, 196), (134, 92)].enumerated() {
            let s = CGFloat((0.6 + 0.4 * sin(t * 12 + Double(i) * 1.7)) * open)
            let c = CGPoint(x: p.0, y: p.1)
            let shape = [(0.0, -7.0), (1.8, -1.8), (7, 0), (1.8, 1.8), (0, 7), (-1.8, 1.8), (-7, 0), (-1.8, -1.8)]
                .map { CGPoint(x: c.x + CGFloat($0.0) * s, y: c.y + CGFloat($0.1) * s) }
            ink(&g, poly(shape, amount: 0.2), Self.gold, 1)
        }
    }

    private func bubble(_ ctx: inout GraphicsContext) {
        guard let kind else { return }
        let options = Self.lines(kind)
        let (big, small) = options[line % options.count]
        let pop = CGFloat(t < 0.12 ? 0.6 + 0.4 * (t / 0.12) : 1)
        let scene = self
        ctx.drawLayer { b in
            b.opacity = min(1, (kind.duration - t) / 0.25)
            b.translateBy(x: 100, y: 30); b.scaleBy(x: pop, y: pop); b.translateBy(x: -100, y: -30)
            let shape = scene.blob(scene.pts([(10, 8), (60, 3), (140, 3), (190, 8), (195, 30), (188, 49), (122, 52), (114, 64), (104, 52), (30, 52), (8, 47), (5, 26)]), amount: 0.6)
            scene.ink(&b, shape, .white, 2.2)
            b.draw(Text(big).font(Self.font(kind == .wrong ? 19 : 17)).foregroundColor(kind == .wrong ? Self.glove : Self.inkColor), at: CGPoint(x: 100, y: 19), anchor: .center)
            b.draw(Text(small).font(Self.font(12.5)).foregroundColor(Self.inkColor), at: CGPoint(x: 100, y: 39), anchor: .center)
        }
    }

    // MARK: Sketchy shapes

    func pts(_ list: [(Double, Double)]) -> [CGPoint] { list.map { CGPoint(x: $0.0, y: $0.1) } }

    func noise(_ x: CGFloat, _ y: CGFloat, _ seed: Int) -> CGFloat {
        let xi = Int((x * 8).rounded()), yi = Int((y * 8).rounded())
        var h = UInt64(bitPattern: Int64(xi &* 73_856_093 ^ yi &* 19_349_663 ^ frame &* 83_492_791 ^ seed &* 2_654_435_761))
        h ^= h >> 33; h &*= 0xff51_afd7_ed55_8ccd; h ^= h >> 33; h &*= 0xc4ce_b9fe_1a85_ec53; h ^= h >> 33
        return CGFloat(h % 2001) / 1000 - 1
    }

    /// A point nudged a little, differently each frame: the "line boil" of hand-drawn cartoons.
    func j(_ p: CGPoint, _ amount: CGFloat = 0.9) -> CGPoint {
        CGPoint(x: p.x + noise(p.x, p.y, 1 + salt) * amount, y: p.y + noise(p.x, p.y, 2 + salt) * amount)
    }

    func poly(_ points: [CGPoint], closed: Bool = true, amount: CGFloat = 0.9) -> Path {
        var path = Path()
        let p = points.map { j($0, amount) }
        guard let first = p.first else { return path }
        path.move(to: first)
        for q in p.dropFirst() { path.addLine(to: q) }
        if closed { path.closeSubpath() }
        return path
    }

    /// A smooth closed shape through the midpoints of the given corners.
    func blob(_ points: [CGPoint], amount: CGFloat = 0.9) -> Path {
        var path = Path()
        let p = points.map { j($0, amount) }
        guard p.count > 2 else { return path }
        func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        path.move(to: mid(p[p.count - 1], p[0]))
        for i in p.indices { path.addQuadCurve(to: mid(p[i], p[(i + 1) % p.count]), control: p[i]) }
        path.closeSubpath()
        return path
    }

    /// A smooth open line from the first point to the last.
    func curve(_ points: [CGPoint], amount: CGFloat = 0.9) -> Path {
        var path = Path()
        let p = points.map { j($0, amount) }
        guard p.count > 1 else { return path }
        path.move(to: p[0])
        if p.count == 2 { path.addLine(to: p[1]); return path }
        for i in 1..<(p.count - 1) {
            let to = i == p.count - 2 ? p[p.count - 1] : CGPoint(x: (p[i].x + p[i + 1].x) / 2, y: (p[i].y + p[i + 1].y) / 2)
            path.addQuadCurve(to: to, control: p[i])
        }
        return path
    }

    func oval(_ c: CGPoint, _ rx: CGFloat, _ ry: CGFloat, n: Int = 14, amount: CGFloat = 0.9) -> Path {
        blob((0..<n).map { i in
            let a = Double(i) / Double(n) * 2 * .pi
            return CGPoint(x: c.x + rx * CGFloat(cos(a)), y: c.y + ry * CGFloat(sin(a)))
        }, amount: amount)
    }

    func star(_ c: CGPoint, _ r: CGFloat) -> Path {
        poly((0..<10).map { i in
            let a = -Double.pi / 2 + Double(i) * .pi / 5, rr = i % 2 == 0 ? r : r * 0.45
            return CGPoint(x: c.x + rr * CGFloat(cos(a)), y: c.y + rr * CGFloat(sin(a)))
        }, amount: 0.3)
    }

    func heart(_ c: CGPoint, _ s: CGFloat) -> Path {
        var path = Path()
        path.addEllipse(in: CGRect(x: c.x - s * 0.95, y: c.y - s * 0.7, width: s, height: s))
        path.addEllipse(in: CGRect(x: c.x - s * 0.05, y: c.y - s * 0.7, width: s, height: s))
        path.move(to: CGPoint(x: c.x - s * 0.92, y: c.y))
        path.addLine(to: CGPoint(x: c.x + s * 0.92, y: c.y))
        path.addLine(to: CGPoint(x: c.x, y: c.y + s * 0.95))
        path.closeSubpath()
        return path
    }

    func ink(_ ctx: inout GraphicsContext, _ path: Path, _ fill: Color?, _ width: CGFloat = 2.2) {
        if let fill { ctx.fill(path, with: .color(fill)) }
        ctx.stroke(path, with: .color(Self.inkColor), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }
}

// MARK: Sound effects

/// Made on the fly, so there are no sound files: a camera shutter for a flash, a twangy boing for a
/// wrong answer, and a three-note chime for a right one.
@MainActor
enum GuySounds {
    private static var players: [String: AVAudioPlayer] = [:]
    private static let rate = 22_050.0

    static func play(_ kind: TrenchcoatGuy.Kind) {
        guard !Speaker.muted else { return }
        let key = "\(kind)"
        if players[key] == nil, let player = try? AVAudioPlayer(data: wav(samples(kind))) {
            player.volume = 0.45
            player.prepareToPlay()
            players[key] = player
        }
        guard let player = players[key] else { return }
        player.currentTime = 0
        player.play()
    }

    private static func samples(_ kind: TrenchcoatGuy.Kind) -> [Float] {
        switch kind {
        case .wrong:
            var phase = 0.0
            return (0..<Int(rate * 0.9)).map { i in
                let t = Double(i) / rate
                let pitch = 150 + 70 * exp(-3 * t) * sin(2 * .pi * 13 * t) + 60 * exp(-5 * t)
                phase += 2 * .pi * pitch / rate
                let envelope = min(1, t / 0.005) * exp(-3.4 * t)
                return Float((sin(phase) + 0.35 * sin(2 * phase) + 0.2 * sin(3 * phase)) * envelope * 0.5)
            }
        case .right:
            let notes: [(start: Double, pitch: Double)] = [(0, 784), (0.09, 988), (0.18, 1319)]
            return (0..<Int(rate * 0.75)).map { i in
                let t = Double(i) / rate
                let sum = notes.reduce(0.0) { total, note in
                    guard t >= note.start else { return total }
                    let u = t - note.start
                    return total + (sin(2 * .pi * note.pitch * u) + 0.3 * sin(4 * .pi * note.pitch * u)) * exp(-9 * u) * min(1, u / 0.004)
                }
                return Float(sum * 0.3)
            }
        case .flash:
            var seed: UInt32 = 0x1234_5678, previous = 0.0
            return (0..<Int(rate * 0.16)).map { i in
                let t = Double(i) / rate
                seed = seed &* 1_664_525 &+ 1_013_904_223
                let white = Double(seed >> 8) / Double(1 << 24) * 2 - 1
                let click = white - previous   // A crude high-pass makes it sound like a shutter.
                previous = white
                let envelope = [0.0, 0.065].reduce(0.0) { total, start in
                    t >= start && t < start + 0.035 ? max(total, exp(-110 * (t - start))) : total
                }
                return Float(click * envelope * 0.45)
            }
        }
    }

    private static func wav(_ samples: [Float]) -> Data {
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        let bytes = UInt32(samples.count * 2)
        data.append(contentsOf: Array("RIFF".utf8)); append(UInt32(36) + bytes)
        data.append(contentsOf: Array("WAVEfmt ".utf8)); append(UInt32(16)); append(UInt16(1)); append(UInt16(1))
        append(UInt32(rate)); append(UInt32(rate * 2)); append(UInt16(2)); append(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); append(bytes)
        for sample in samples { append(Int16(max(-1, min(1, sample)) * 32_000)) }
        return data
    }
}
