import SwiftUI

@main
struct BlunderFlashcardsApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

// Position before 4. Nf3, following 1. e4 e5 2. Bc4 Nc6 3. d3 Nf6.
// This is a display fixture, not an engine-classified blunder.
struct SampleFlashcard {
    let ranks = [
        "r.bqkb.r",
        "pppp.ppp",
        "..n..n..",
        "....p...",
        "..B.P...",
        "...P....",
        "PPP..PPP",
        "RNBQK.NR"
    ]
    let from = Square(file: 6, rank: 0)
    let to = Square(file: 5, rank: 2)
    let move = "Nf3"
}

struct Square {
    let file: Int
    let rank: Int // zero-based, from White's side
}

struct ContentView: View {
    private let card = SampleFlashcard()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("FLASHCARD 1 OF 1")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .tracking(2)
                    Text("Review your move")
                        .font(.title2.bold())
                    Text("White to move")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Chessboard(card: card)
                        .aspectRatio(1, contentMode: .fit)
                        .accessibilityLabel("Chess position before White moves knight from g1 to f3")
                    HStack(spacing: 10) {
                        Image(systemName: "arrow.up.right")
                            .foregroundStyle(.orange)
                        Text("Played move: " + card.move)
                            .font(.headline)
                    }
                    Text("Example position · No engine analysis")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(16)
                .background(.background, in: RoundedRectangle(cornerRadius: 20))
                .overlay {
                    RoundedRectangle(cornerRadius: 20)
                        .strokeBorder(Color.secondary.opacity(0.18))
                }
                .padding()
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Blunder Flashcards")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

struct Chessboard: View {
    let card: SampleFlashcard
    private let light = Color(red: 0.94, green: 0.86, blue: 0.73)
    private let dark = Color(red: 0.56, green: 0.43, blue: 0.31)
    private let glyphs: [Character: String] = [
        "K": "♔", "Q": "♕", "R": "♖", "B": "♗", "N": "♘", "P": "♙",
        "k": "♚", "q": "♛", "r": "♜", "b": "♝", "n": "♞", "p": "♟︎"
    ]

    var body: some View {
        GeometryReader { proxy in
            let cell = min(proxy.size.width, proxy.size.height) / 8
            ZStack(alignment: .topLeading) {
                VStack(spacing: 0) {
                    ForEach(0..<8, id: \.self) { row in
                        HStack(spacing: 0) {
                            ForEach(0..<8, id: \.self) { file in
                                let piece = Array(card.ranks[row])[file]
                                let isLight = (row + file).isMultiple(of: 2)
                                ZStack {
                                    Rectangle().fill(isLight ? light : dark)
                                    if let glyph = glyphs[piece] {
                                        Text(glyph)
                                            .font(.system(size: cell * 0.76))
                                            .foregroundStyle(Color.black)
                                    }
                                    if file == 0 {
                                        Text(String(8 - row))
                                            .font(.system(size: cell * 0.19, weight: .semibold))
                                            .foregroundStyle(isLight ? dark : light)
                                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                            .padding(2)
                                    }
                                    if row == 7 {
                                        Text(String(Array("abcdefgh")[file]))
                                            .font(.system(size: cell * 0.19, weight: .semibold))
                                            .foregroundStyle(isLight ? dark : light)
                                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                                            .padding(2)
                                    }
                                }
                                .frame(width: cell, height: cell)
                            }
                        }
                    }
                }
                Canvas { context, _ in
                    let start = center(card.from, cell: cell)
                    let end = center(card.to, cell: cell)
                    let dx = end.x - start.x
                    let dy = end.y - start.y
                    let length = hypot(dx, dy)
                    guard length > 0 else { return }
                    let ux = dx / length
                    let uy = dy / length
                    let head = cell * 0.38
                    let halfWidth = cell * 0.19
                    let base = CGPoint(x: end.x - ux * head, y: end.y - uy * head)
                    var shaft = Path()
                    shaft.move(to: start)
                    shaft.addLine(to: base)
                    let color = Color.orange.opacity(0.88)
                    context.stroke(shaft, with: .color(color), style: StrokeStyle(lineWidth: cell * 0.15, lineCap: .round))
                    var tip = Path()
                    tip.move(to: end)
                    tip.addLine(to: CGPoint(x: base.x - uy * halfWidth, y: base.y + ux * halfWidth))
                    tip.addLine(to: CGPoint(x: base.x + uy * halfWidth, y: base.y - ux * halfWidth))
                    tip.closeSubpath()
                    context.fill(tip, with: .color(color))
                }
                .frame(width: cell * 8, height: cell * 8)
                .allowsHitTesting(false)
            }
            .frame(width: cell * 8, height: cell * 8)
            .clipShape(RoundedRectangle(cornerRadius: 5))
        }
    }

    private func center(_ square: Square, cell: CGFloat) -> CGPoint {
        CGPoint(x: (CGFloat(square.file) + 0.5) * cell,
                y: (CGFloat(7 - square.rank) + 0.5) * cell)
    }
}
