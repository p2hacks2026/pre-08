import SwiftUI

// 判定結果（S07）の演出。どれも1回きりの動きにする（点滅・明暗の反転・繰り返しはしない）。
// 「視差効果を減らす」がオンのときは、フェードで出すだけにする。

/// 「！」が完成したときの演出。自分の役によって動きが変わる。
/// - 丸の人: 画面の真ん中に丸。上から棒がぐぐっと近づいてきて「！」になる
/// - 棒の人: 画面の真ん中に棒。上から丸が近づいてくっつき、くるっと回って「！」になる
/// そのあと輪が1回広がり、小さな粒が外へ散って消える。
struct CompletionCelebration: View {
    /// 自分の役（.bar か .dot）
    let role: Role
    var size: CGFloat = 160

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 相手のマークの距離（size の何倍か）
    @State private var partner: CGFloat = 1.4
    @State private var partnerVisible = false
    @State private var rotation: Double
    @State private var shift: CGFloat
    @State private var ringReady = false
    @State private var burst = false

    private let particles: [Particle] = (0..<16).map { Particle(index: $0, count: 16) }

    init(role: Role, size: CGFloat = 160) {
        self.role = role
        self.size = size
        // 「！」の中での位置: 棒の中心は -0.16×size、丸の中心は +0.34×size
        // 自分のマークが画面の真ん中に来るように、最初は全体をずらしておく
        if role == .bar {
            _rotation = State(initialValue: 180)   // 逆さにしておき、最後に回して「！」にする
            _shift = State(initialValue: -0.16 * size)
        } else {
            _rotation = State(initialValue: 0)
            _shift = State(initialValue: -0.34 * size)
        }
    }

    /// 演出が終わるまでの秒数（見出しや点数を出すタイミングに使う）
    static func duration(for role: Role) -> Double { role == .bar ? 2.0 : 1.4 }

    var body: some View {
        ZStack {
            // 輪（1回だけ広がって消える）
            Circle()
                .stroke(Color.white.opacity(0.6), lineWidth: 3)
                .frame(width: size, height: size)
                .scaleEffect(burst ? 1.9 : 0.6)
                .animation(.easeOut(duration: 0.9), value: burst)
                .opacity(ringReady && !burst ? 0.8 : 0)
                .animation(.easeOut(duration: 0.9), value: burst)

            // 散る粒
            ForEach(particles) { p in
                p.shape
                    .rotationEffect(.radians(p.angle + .pi / 2))
                    .offset(x: burst ? CGFloat(cos(p.angle)) * size * p.distance : 0,
                            y: burst ? CGFloat(sin(p.angle)) * size * p.distance : 0)
                    .animation(.easeOut(duration: 0.9), value: burst)
                    .opacity(ringReady && !burst ? 1 : 0)
                    .animation(.easeIn(duration: 0.5).delay(0.45), value: burst)
            }

            // 「！」（棒が上、丸が下）
            VStack(spacing: size * 0.08) {
                RoundedRectangle(cornerRadius: size * 0.1, style: .continuous)
                    .fill(Color.white)
                    .frame(width: size * 0.22, height: size * 0.6)
                    .offset(y: role == .dot ? -partner * size : 0)
                    .opacity(role == .dot && !partnerVisible ? 0 : 1)
                Circle()
                    .fill(Color.white)
                    .frame(width: size * 0.24, height: size * 0.24)
                    // 棒の人は全体が逆さなので、+方向が画面の上になる
                    .offset(y: role == .bar ? partner * size : 0)
                    .opacity(role == .bar && !partnerVisible ? 0 : 1)
            }
            .rotationEffect(.degrees(rotation))
            .offset(y: shift)
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel("「！」が完成しました")
        .onAppear(perform: play)
    }

    private func play() {
        if reduceMotion {
            withAnimation(.easeOut(duration: 0.4)) {
                partner = 0
                partnerVisible = true
                rotation = 0
                shift = 0
            }
            return
        }
        // 1. 相手のマークが上から現れて、ぐぐっと近づく
        after(0.25) {
            withAnimation(.easeOut(duration: 0.7)) {
                partnerVisible = true
                partner = 0.45
            }
        }
        // 2. くっつく
        after(1.05) {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.6)) {
                partner = 0
                if role == .dot { shift = 0 }
            }
            Haptics.impact(.medium)
        }
        if role == .bar {
            // 3. 棒の人: くるっと回って「！」になる
            after(1.4) {
                withAnimation(.spring(response: 0.6, dampingFraction: 0.78)) {
                    rotation = 0
                    shift = 0
                }
            }
            after(1.85, startBurst)
        } else {
            after(1.25, startBurst)
        }
    }

    private func startBurst() {
        // 輪と粒を、見えない位置から出すために、アニメーションなしで準備する
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) { ringReady = true }
        DispatchQueue.main.async {
            burst = true
            Haptics.impact(.rigid)
        }
    }

    private func after(_ seconds: Double, _ work: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    /// 散る粒1つ
    private struct Particle: Identifiable {
        let id: Int
        let angle: Double
        let distance: CGFloat
        let color: Color
        let isCapsule: Bool

        init(index: Int, count: Int) {
            id = index
            angle = Double(index) / Double(count) * 2 * .pi + (index.isMultiple(of: 2) ? 0 : 0.18)
            distance = 0.72 + CGFloat(index % 3) * 0.14
            let colors: [Color] = [.white, Theme.sun1, Theme.mint1, Theme.sky1]
            color = colors[index % colors.count]
            isCapsule = index % 3 != 0
        }

        @ViewBuilder var shape: some View {
            if isCapsule {
                Capsule().fill(color).frame(width: 5, height: 14)
            } else {
                Circle().fill(color).frame(width: 9, height: 9)
            }
        }
    }
}

/// 同じ記号同士で失敗したときの演出。
/// 本人の記号（丸か棒か）は見せない。記号の代わりに人のアイコン同士がぶつかり、相手が跳ね返されて消える。
/// 何回でも探し直せるゲームなので、ここで自分の記号が分かってしまわないようにしている。
struct MismatchBump: View {
    var size: CGFloat = 160

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var partner: CGFloat = 1.4
    @State private var partnerOpacity = 0.0
    @State private var shake: CGFloat = 0
    @State private var showCross = false

    static let duration = 1.3

    private var token: CGFloat { size * 0.42 }

    var body: some View {
        ZStack {
            // 相手（上から来て跳ね返される）
            person
                .offset(y: -partner * size)
                .opacity(partnerOpacity)

            // 自分（真ん中）
            person
                .offset(x: shake)

            // ×
            Image(systemName: "xmark")
                .font(.system(size: 20, weight: .regular))
                .foregroundColor(Theme.sun2)
                .frame(width: 40, height: 40)
                .background(Circle().fill(Color.white))
                .offset(x: token * 0.62, y: -token * 0.62)
                .scaleEffect(showCross ? 1 : 0.4)
                .opacity(showCross ? 1 : 0)
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel("「！」になりませんでした")
        .onAppear(perform: play)
    }

    private var person: some View {
        Image(systemName: "person")
            .font(.system(size: token * 0.45, weight: .light))
            .foregroundColor(.white)
            .frame(width: token, height: token)
            .background(Circle().fill(Color.white.opacity(0.18)))
            .overlay(Circle().stroke(Color.white.opacity(0.85), lineWidth: 2))
    }

    private func play() {
        if reduceMotion {
            withAnimation(.easeOut(duration: 0.4)) { showCross = true }
            return
        }
        let contact = (token + size * 0.02) / size
        after(0.15) {
            withAnimation(.easeOut(duration: 0.45)) {
                partnerOpacity = 1
                partner = contact + 0.25
            }
        }
        // ぶつかる
        after(0.6) {
            withAnimation(.easeIn(duration: 0.1)) { partner = contact }
            Haptics.notify(.warning)
        }
        // 跳ね返される・自分が小さく揺れる
        after(0.7) {
            withAnimation(.easeOut(duration: 0.6)) {
                partner = contact + 0.6
                partnerOpacity = 0
            }
            withAnimation(.spring(response: 0.18, dampingFraction: 0.2)) { shake = 6 }
            after(0.12) { withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) { shake = 0 } }
        }
        after(1.0) {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.65)) { showCross = true }
        }
    }

    private func after(_ seconds: Double, _ work: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }
}
