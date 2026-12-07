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
    @AppStorage("sampleFlashcard.note.v1") private var note = ""
    @State private var flipped = false
    @FocusState private var editingNote: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text("FLASHCARD 1 OF 1")
                            .tracking(2)
                        Spacer()
                        Text(flipped ? "Back" : "Front")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                    ZStack {
                        front
                            .opacity(flipped ? 0 : 1)
                            .rotation3DEffect(.degrees(flipped ? 180 : 0), axis: (x: 0, y: 1, z: 0))
                            .allowsHitTesting(!flipped)
                            .accessibilityHidden(flipped)
                        back
                            .opacity(flipped ? 1 : 0)
                            .rotation3DEffect(.degrees(flipped ? 0 : -180), axis: (x: 0, y: 1, z: 0))
                            .allowsHitTesting(flipped)
                            .accessibilityHidden(!flipped)
                    }
                    .padding(16)
                    .background(.background, in: RoundedRectangle(cornerRadius: 20))
                    .overlay {
                        RoundedRectangle(cornerRadius: 20)
                            .strokeBorder(Color.secondary.opacity(0.18))
                            .allowsHitTesting(false)
                    }

                    Button(action: flip) {
                        Label(flipped ? "Return to position" : "Flip flashcard",
                              systemImage: "arrow.triangle.2.circlepath")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding()
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Blunder Flashcards")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { editingNote = false }
                }
            }
        }
    }

    private var front: some View {
        VStack(alignment: .leading, spacing: 16) {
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
            Text("Tap the card to write your explanation.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: flip)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { flip() }
    }

    private var back: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("My explanation")
                .font(.title2.bold())
            Text("Why was this move bad? What did you overlook, and what will you do differently next time?")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            ZStack(alignment: .topLeading) {
                TextEditor(text: $note)
                    .focused($editingNote)
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .accessibilityLabel("Personal explanation")
                if note.isEmpty {
                    Text("Write your lesson in your own words…")
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 11)
                        .padding(.top, 14)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .frame(minHeight: 200)
            .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.secondary.opacity(0.2))
                    .allowsHitTesting(false)
            }

            Label("Automatically saved on this device", systemImage: "checkmark.circle")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func flip() {
        editingNote = false
        if reduceMotion {
            flipped.toggle()
        } else {
            withAnimation(.easeInOut(duration: 0.45)) {
                flipped.toggle()
            }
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
