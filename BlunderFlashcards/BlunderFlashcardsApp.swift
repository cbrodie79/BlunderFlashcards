import SwiftUI
import UIKit
import ArasanEmbedded
import Foundation

@main
struct BlunderFlashcardsApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
#if DEBUG
                .task {
                    if ProcessInfo.processInfo.arguments.contains("-testB5") {
                        do { try await LocalArasan.shared.testB5() }
                        catch { assertionFailure("Arasan regression failed: \(error)") }
                    }
                }
#endif
        }
    }
}

struct Square: Codable, Sendable {
    let file: Int
    let rank: Int
}

struct ContentView: View {
    @AppStorage("sampleFlashcard.note.v1") private var sampleNote = ""
    @AppStorage("import.username") private var username = ""
    @State private var platform: Platform = .chess
    @State private var count = 5
    @AppStorage("import.blunderThreshold") private var blunderThreshold = -1.0
    @State private var showThresholdHelp = false
    @State private var skippedGameNumbers: [Int] = []
    @State private var cards: [ReviewCard] = []
    @State private var completed: Set<String> = []
    @State private var selected = 0
    @State private var busy = false
    @State private var status = ""
    @State private var job: Task<Void, Never>?
    private var card: ReviewCard { cards.isEmpty ? .sample : cards[min(selected,cards.count-1)] }
    private var note: Binding<String> {
        Binding(get: { cards.isEmpty ? sampleNote : cards[min(selected,cards.count-1)].note },
                set: { value in
                    if cards.isEmpty { sampleNote = value }
                    else { cards[min(selected,cards.count-1)].note = value; save() }
                })
    }
    private struct Stored: Codable { var cards: [ReviewCard]; var completed: Set<String> }
    private static var storageURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("blunder-cards-v1.json")
    }
    private func save() {
        do {
            let url = Self.storageURL
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(Stored(cards: cards, completed: completed)).write(to: url, options: .atomic)
        } catch { status = "Could not save cards: " + error.localizedDescription }
    }
    private func load() {
        guard let data = try? Data(contentsOf: Self.storageURL), let stored = try? JSONDecoder().decode(Stored.self, from: data) else { return }
        cards = stored.cards; completed = stored.completed
    }
    @MainActor private func runImport() {
        guard !busy else { return }
        editingNote = false
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let source = platform, limit = count
        let threshold = Int((-blunderThreshold * 100).rounded())
        skippedGameNumbers = []
        busy = true; status = "Importing games…"
        job = Task {
            defer { busy = false; job = nil }
            do {
                let games = try await GameImporter.recent(source, username: user, count: limit)
                var added = 0, failed = 0
                for (index,game) in games.enumerated() {
                    try Task.checkCancellation()
                    let key = game.id + ":" + user.lowercased()
                    let versionedKey = GameAnalysis.completionKey(for: key, threshold: threshold)
                    if completed.contains(versionedKey) {
                        skippedGameNumbers.append(index + 1)
                        continue
                    }
                    let label = "Analyzing game \(index+1) of \(games.count)"
                    status = label + "…"
                    do {
                        let generated = try await GameAnalysis.analyze(game, username: user, threshold: threshold) { move, total in
                            status = "\(label) · move \(move) of \(total)"
                        }
                        try Task.checkCancellation()
                        let old = cards.filter { $0.id.hasPrefix(key + ":") }
                        let replacements = Set(generated.map(\.id))
                        cards.removeAll {
                            $0.id.hasPrefix(key + ":") &&
                            (replacements.contains($0.id) || $0.note.isEmpty)
                        }
                        // Preserve annotated cards that are no longer flagged, but clearly identify them.
                        for index in cards.indices where cards[index].id.hasPrefix(key + ":") {
                            cards[index].retainedNoteOnly = true
                        }
                        for var result in generated {
                            if let prior = old.first(where: { $0.id == result.id }) {
                                result.note = prior.note
                            } else { added += 1 }
                            cards.append(result)
                        }
                        selected = 0
                        flipped = false
                        // Only the latest settings describe the current collection for this game.
                        completed = GameAnalysis.updatedCompletions(completed, gameKey: key, threshold: threshold)
                        save()
                    } catch is CancellationError { throw CancellationError() }
                    catch let error as EngineFailure { throw error }
                    catch { failed += 1 }
                }
                selected = 0; flipped = false
                status = "Added \(added) cards · \(skippedGameNumbers.count) already analyzed · \(failed) failed"
            } catch is CancellationError { status = "Import cancelled. Completed games saved." }
            catch { status = error.localizedDescription }
            await LocalArasan.shared.finish()
        }
    }
    @State private var flipped = false
    @FocusState private var editingNote: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Environment(\.openURL) private var openURL
    @State private var legacyAnalysisWarning = false
    @State private var confirmDelete = false
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    VStack(spacing: 10) {
                        homeLogo
                            .resizable()
                            .scaledToFit()
                            .frame(width: 84, height: 84)
                            .clipShape(RoundedRectangle(cornerRadius: 22))
                            .accessibilityHidden(true)
                        Text("BlunderFlashcards")
                            .font(.system(.largeTitle, design: .rounded, weight: .bold))
                            .multilineTextAlignment(.center)
                        Text("Your mistakes. Your puzzles.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 12)

                    if cards.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("Start your collection", systemImage: "sparkles")
                                .font(.headline)
                            Text("Import your recent games to turn your blunders into personal flashcards.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(20)
                        .background(homeSurface, in: RoundedRectangle(cornerRadius: 22))
                    } else {
                        homeStatistics
                    }

                    VStack(spacing: 12) {
                        NavigationLink {
                            reviewPage
                        } label: {
                            homeAction("Review flashcards", subtitle: cards.isEmpty ? "Explore an example flashcard" : "Revisit your mistakes", symbol: "rectangle.on.rectangle", prominent: !cards.isEmpty)
                        }
                        .buttonStyle(HomePressStyle())
                        .disabled(busy)
                        NavigationLink {
                            importPage
                        } label: {
                            homeAction("Import recent games", subtitle: "Chess.com or Lichess", symbol: "square.and.arrow.down", prominent: cards.isEmpty)
                        }
                        .buttonStyle(HomePressStyle())
                    }
                    Text("Every blunder is a lesson.")
                        .font(.footnote.italic())
                        .foregroundStyle(.secondary)
                        .padding(.top, 4)
                }
                .padding(24)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .background(homeBackground.ignoresSafeArea())
            .navigationTitle("Blunder Flashcards")
            .toolbar(.hidden, for: .navigationBar)
        }
        .onAppear {
            if !loaded { load(); loaded = true }
        }
    }

    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("reviewedCardIDs.v1") private var reviewedCardIDs = "[]"

    private var reviewedIDs: Set<String> {
        Set((try? JSONDecoder().decode([String].self, from: Data(reviewedCardIDs.utf8))) ?? [])
    }
    private var reviewedCount: Int {
        let ids = reviewedIDs
        return cards.filter { ids.contains($0.id) || !$0.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
    }
    private var homeLogo: Image {
        if let icons = Bundle.main.infoDictionary?["CFBundleIcons"] as? [String: Any],
           let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
           let names = primary["CFBundleIconFiles"] as? [String],
           let name = names.last,
           let icon = UIImage(named: name) {
            return Image(uiImage: icon)
        }
        return Image(systemName: "rectangle.on.rectangle.fill")
    }
    private var homeBackground: Color {
        colorScheme == .dark ? Color(red: 0.082, green: 0.106, blue: 0.098) : Color(red: 0.95, green: 0.97, blue: 0.94)
    }
    private var homeSurface: Color {
        colorScheme == .dark ? Color(red: 0.145, green: 0.192, blue: 0.165) : Color.white
    }
    private var homeAccent: Color { Color(red: 0.65, green: 0.81, blue: 0.55) }

    private var homeStatistics: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("YOUR FLASHCARDS")
                .font(.caption.weight(.semibold))
                .tracking(1.5)
                .foregroundStyle(.secondary)
            HStack(alignment: .top) {
                homeStat(cards.count, label: "Total")
                Spacer()
                homeStat(reviewedCount, label: "Reviewed")
                Spacer()
                homeStat(cards.count - reviewedCount, label: "Remaining")
            }
            ProgressView(value: Double(reviewedCount), total: Double(max(1, cards.count)))
                .tint(colorScheme == .dark ? homeAccent : Color(red: 0.24, green: 0.45, blue: 0.25))
            Text("\(Int(Double(reviewedCount) / Double(max(1, cards.count)) * 100))% reviewed")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .background(homeSurface, in: RoundedRectangle(cornerRadius: 22))
    }

    private func homeStat(_ value: Int, label: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value.formatted())
                .font(.system(.title2, design: .rounded, weight: .bold))
                .monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func homeAction(_ title: String, subtitle: String, symbol: String, prominent: Bool) -> some View {
        HStack(spacing: 16) {
            Image(systemName: symbol)
                .font(.title2.weight(.semibold))
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.system(.headline, design: .rounded))
                Text(subtitle).font(.subheadline).opacity(0.8)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
        }
        .foregroundStyle(prominent ? Color(red: 0.09, green: 0.17, blue: 0.10) : Color.primary)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(prominent ? homeAccent : homeSurface, in: RoundedRectangle(cornerRadius: 20))
        .contentShape(RoundedRectangle(cornerRadius: 20))
    }

    private struct HomePressStyle: ButtonStyle {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.isEnabled) private var isEnabled
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.5)
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: configuration.isPressed)
        }
    }

    private func markCurrentReviewed() {
        guard !cards.isEmpty else { return }
        var ids = reviewedIDs
        guard ids.insert(card.id).inserted else { return }
        if let data = try? JSONEncoder().encode(ids.sorted()) {
            reviewedCardIDs = String(decoding: data, as: UTF8.self)
        }
    }

    private var importPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                    Picker("Platform", selection: $platform) {
                        ForEach(Platform.allCases) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented).disabled(busy)
                    TextField("Chess username", text: $username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textFieldStyle(.roundedBorder)
                        .disabled(busy)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("How many recent games?")
                            .font(.headline)
                        Picker("Recent games", selection: $count) {
                            ForEach([1,5,10,20], id: \.self) { Text("\($0)").tag($0) }
                        }.pickerStyle(.segmented).disabled(busy)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Blunder threshold").font(.headline)
                            Button {
                                showThresholdHelp = true
                            } label: {
                                Image(systemName: "questionmark.circle")
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("About the blunder threshold")
                            Spacer()
                            Text(String(format: "%.1f", blunderThreshold))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $blunderThreshold, in: -5.0 ... -0.5, step: 0.5)
                            .accessibilityLabel("Blunder threshold")
                            .accessibilityValue(String(format: "%.1f", blunderThreshold))
                            .disabled(busy)
                        HStack {
                            Text("Larger mistakes")
                            Spacer()
                            Text("More cards")
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    Text("Arasan · Depth \(GameAnalysis.searchDepth) · On this device").font(.footnote)
                    Link("Arasan source (MIT)", destination: URL(string: "https://github.com/Trickfest/ArasanEmbedded/tree/e6c8b3d915a3ab51834091adb195449fe6439b74")!)
                        .font(.footnote)
                    if busy {
                        ProgressView(status)
                        Button("Cancel") { job?.cancel() }
                    } else {
                        Button("Import & analyze games", action: runImport)
                            .buttonStyle(.borderedProminent)
                            .disabled(username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        if !status.isEmpty { Text(status).font(.footnote).foregroundStyle(.secondary) }
                    }
                    if !skippedGameNumbers.isEmpty {
                        Label("Already analyzed — skipped " + (skippedGameNumbers.count == 1 ? "game " : "games ") + skippedGameNumbers.map { String($0) }.joined(separator: ", "), systemImage: "checkmark.circle")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
            }
            .padding()
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .alert("Blunder threshold", isPresented: $showThresholdHelp) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("A move becomes a flashcard when your evaluation drops by at least this amount, measured in pawn units, regardless of which color you play. For example, −1.0 means a loss of one pawn-equivalent or more. Choose −0.5 for more flashcards, or −2.0 for larger mistakes. Reimporting a game with a different threshold analyzes it again.")
        }
        .navigationTitle("Import recent games")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
    }

    private var reviewPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                    if !cards.isEmpty {
                        HStack {
                            Button("Previous") { editingNote = false; flipped = false; selected -= 1 }.disabled(selected == 0)
                            Spacer()
                            Button(action: shuffleCards) {
                                Label("Shuffle", systemImage: "shuffle")
                            }
                            .disabled(cards.count < 2)
                            Spacer()
                            Button("Next") { editingNote = false; flipped = false; selected += 1 }.disabled(selected+1 >= cards.count)
                        }
                    }
                    HStack {
                        Text(cards.isEmpty ? "EXAMPLE FLASHCARD" : "FLASHCARD \(selected+1) OF \(cards.count)")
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

                    if flipped {
                    Button(action: flip) {
                        Label("Flip flashcard",
                              systemImage: "arrow.triangle.2.circlepath")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    }
            }
            .padding()
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .onAppear { flipped = false }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Review flashcards")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !cards.isEmpty {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button(role: .destructive) {
                            editingNote = false
                            confirmDelete = true
                        } label: {
                            Label("Delete flashcard", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .accessibilityLabel("Flashcard options")
                    }
                }
            }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { editingNote = false }
            }
        }
        .alert("Older flashcard", isPresented: $legacyAnalysisWarning) {
            Button("Continue to Chess.com", action: openAnalysis)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This card predates full position storage. Piece placement and turn are correct, but castling, en passant and move counters are unavailable.")
        }
        .confirmationDialog("Delete this flashcard?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete flashcard", role: .destructive, action: deleteCurrentCard)
            Button("Cancel", role: .cancel) {}
        }
    }

    private func openAnalysis() {
        if let url = card.analysisURL { openURL(url) }
    }

    private func shuffleCards() {
        guard cards.count > 1 else { return }
        editingNote = false
        flipped = false
        cards.shuffle()
        selected = 0
        save()
    }

    private func deleteCurrentCard() {
        guard cards.indices.contains(selected) else { return }
        editingNote = false
        flipped = false
        var ids = reviewedIDs
        ids.remove(card.id)
        if let data = try? JSONEncoder().encode(ids.sorted()) {
            reviewedCardIDs = String(decoding: data, as: UTF8.self)
        }
        cards.remove(at: selected)
        selected = max(0, min(selected, cards.count - 1))
        save()
    }

    private var front: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Review your move")
                    .font(.title2.bold())
                    .onTapGesture(perform: flip)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { flip() }
                Spacer(minLength: 8)
                Button {
                    editingNote = false
                    if card.fen == nil { legacyAnalysisWarning = true }
                    else { openAnalysis() }
                } label: {
                    Label("Analyze", systemImage: "arrow.up.right.square")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Analyze on Chess.com")
            }
            VStack(alignment: .leading, spacing: 16) {
                Chessboard(card: card)
                    .aspectRatio(1, contentMode: .fit)
                    .accessibilityLabel("Chess position before " + card.move)
                VStack(alignment: .leading, spacing: 4) {
                    Text(card.before.map { before in "White evaluation: " + formatScore(before) + " → " + formatScore(card.after ?? 0) } ?? "Example position · No engine analysis")
                    if let engine = card.analysisEngine, let depth = card.analysisDepth {
                        Text("\(engine) · Depth \(depth)")
                    } else if let depth = card.stockfishDepth {
                        Text("Stockfish · Depth \(depth) · Previous analysis")
                    } else if card.before != nil {
                        Text("Legacy analysis · Engine/depth not recorded")
                    }
                    if card.retainedNoteOnly == true {
                        Text("Saved note · Not flagged by latest import")
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                Text("Tap the card to add notes.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: flip)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { flip() }
        }
    }

    private var back: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Notes")
                .font(.title2.bold())

            ZStack(alignment: .topLeading) {
                TextEditor(text: note)
                    .focused($editingNote)
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .accessibilityLabel("Personal explanation")
                if note.wrappedValue.isEmpty {
                    Text("Add notes…")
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

    private func formatScore(_ score: Int) -> String {
        abs(score) > 90000 ? (score > 0 ? "White mates" : "Black mates") : String(format: "%+.2f", Double(score)/100)
    }

    private func flip() {
        editingNote = false
        if !flipped { markCurrentReviewed() }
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
    let card: ReviewCard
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

enum Platform: String, CaseIterable, Identifiable, Codable, Sendable {
    case chess = "Chess.com", lichess = "Lichess"
    var id: String { rawValue }
}
struct ImportedGame: Sendable {
    let id: String
    let pgn: String
    let white: String
    let black: String
    let date: Double
}
enum ImportFailure: LocalizedError {
    case invalidUser, http(Int), invalidGame, unsupported
    var errorDescription: String? {
        switch self {
        case .invalidUser: return "Enter a valid chess username."
        case .http(let code): return "Game server returned HTTP \(code)."
        case .invalidGame: return "Could not read the game's moves."
        case .unsupported: return "Only standard chess games are supported."
        }
    }
}
struct GameImporter {
    struct Archive: Decodable { let archives: [String] }
    struct ChessResponse: Decodable { let games: [ChessGame] }
    struct Player: Decodable { let username: String }
    struct ChessGame: Decodable {
        let url: String
        let pgn: String?
        let white: Player
        let black: Player
        let end_time: Double
        let rules: String
    }
    struct LiPlayer: Decodable {
        struct User: Decodable { let name: String }
        let user: User?
    }
    struct LiGame: Decodable {
        struct Players: Decodable { let white: LiPlayer; let black: LiPlayer }
        let id: String
        let variant: String
        let status: String
        let players: Players
        let pgn: String?
        let lastMoveAt: Double
    }
    static func request(_ url: URL, accept: String = "application/json") async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue(accept, forHTTPHeaderField: "Accept")
        request.setValue("BlunderFlashcards/0.1", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 45
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ImportFailure.http(0) }
        guard (200..<300).contains(http.statusCode) else { throw ImportFailure.http(http.statusCode) }
        return data
    }
    static func recent(_ platform: Platform, username: String, count: Int) async throws -> [ImportedGame] {
        guard !username.isEmpty, username.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil else { throw ImportFailure.invalidUser }
        let user = username.lowercased()
        let decoder = JSONDecoder()
        if platform == .chess {
            let base = "https://api.chess.com/pub/player/\(user)/games/archives"
            let archives = try decoder.decode(Archive.self, from: await request(URL(string: base)!)).archives
            var games: [ImportedGame] = []
            for archive in archives.reversed() {
                try Task.checkCancellation()
                guard let url = URL(string: archive), url.scheme == "https", url.host == "api.chess.com" else { continue }
                let response = try decoder.decode(ChessResponse.self, from: await request(url))
                games += response.games.filter { $0.rules == "chess" && $0.pgn != nil }.map {
                    ImportedGame(id: "chess:" + $0.url, pgn: $0.pgn!, white: $0.white.username, black: $0.black.username, date: $0.end_time)
                }
                if games.count >= count { break }
            }
            return Array(games.sorted { $0.date > $1.date }.prefix(count))
        }
        var url = URLComponents(string: "https://lichess.org/api/games/user/\(user)")!
        url.queryItems = [.init(name: "max", value: String(count)), .init(name: "perfType", value: "ultraBullet,bullet,blitz,rapid,classical,correspondence"), .init(name: "pgnInJson", value: "true"), .init(name: "ongoing", value: "false")]
        let data = try await request(url.url!, accept: "application/x-ndjson")
        return try String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline).compactMap { line in
            let g = try decoder.decode(LiGame.self, from: Data(line.utf8))
            guard g.variant == "standard", !["created","started","aborted"].contains(g.status), let pgn = g.pgn else { return nil }
            return ImportedGame(id: "lichess:" + g.id, pgn: pgn, white: g.players.white.user?.name ?? "", black: g.players.black.user?.name ?? "", date: g.lastMoveAt / 1000)
        }
    }
}

// Replay imported SAN and construct the full position for Arasan.
struct ChessMove: Equatable, Sendable {
    let from: Int
    let to: Int
    var promotion: Int = 0
    var ep = false
    var castle = false
}
struct Position: Sendable {
    // a1=0, h8=63; positive pieces are White; P,N,B,R,Q,K = 1...6.
    var board = [4,2,3,5,6,3,2,4] + Array(repeating: 1, count: 8) + Array(repeating: 0, count: 32) + Array(repeating: -1, count: 8) + [-4,-2,-3,-5,-6,-3,-2,-4]
    var turn = 1
    var rights = 15
    var ep = -1
    var halfmove = 0
    var fullmove = 1
    static let knight = [(1,2),(2,1),(-1,2),(-2,1),(1,-2),(2,-1),(-1,-2),(-2,-1)]
    static let diagonals = [(1,1),(1,-1),(-1,1),(-1,-1)]
    static let straight = [(1,0),(-1,0),(0,1),(0,-1)]
    static func offset(_ square: Int, _ dx: Int, _ dy: Int) -> Int? {
        let x = square % 8 + dx, y = square / 8 + dy
        return (0..<8).contains(x) && (0..<8).contains(y) ? y * 8 + x : nil
    }
    func attacked(_ target: Int, by color: Int) -> Bool {
        for dx in [-1,1] {
            if let p = Self.offset(target, dx, -color), board[p] == color { return true }
        }
        for (dx,dy) in Self.knight {
            if let p = Self.offset(target, dx, dy), board[p] == color * 2 { return true }
        }
        for (index, direction) in (Self.diagonals + Self.straight).enumerated() {
            var square = target
            var distance = 0
            while let next = Self.offset(square, direction.0, direction.1) {
                distance += 1
                let piece = board[next]
                if piece != 0 {
                    if piece == color * 5 || piece == color * (index < 4 ? 3 : 4) || (distance == 1 && piece == color * 6) { return true }
                    break
                }
                square = next
            }
        }
        return false
    }
    func checked(_ color: Int) -> Bool {
        guard let king = board.firstIndex(of: color * 6) else { return true }
        return attacked(king, by: -color)
    }
    func applying(_ move: ChessMove) -> Position {
        var next = self
        let piece = board[move.from]
        next.board[move.from] = 0
        next.board[move.to] = move.promotion == 0 ? piece : turn * move.promotion
        if move.ep { next.board[move.to - turn * 8] = 0 }
        if move.castle {
            let rookFrom = move.to > move.from ? move.from + 3 : move.from - 4
            let rookTo = move.to > move.from ? move.from + 1 : move.from - 1
            next.board[rookTo] = next.board[rookFrom]
            next.board[rookFrom] = 0
        }
        if abs(piece) == 6 { next.rights &= turn == 1 ? 12 : 3 }
        for (square, bit) in [(0,2),(7,1),(56,8),(63,4)] where move.from == square || move.to == square { next.rights &= ~bit }
        next.ep = abs(piece) == 1 && abs(move.to - move.from) == 16 ? (move.from + move.to) / 2 : -1
        next.halfmove = abs(piece) == 1 || board[move.to] != 0 || move.ep ? 0 : halfmove + 1
        next.fullmove = fullmove + (turn == -1 ? 1 : 0)
        next.turn = -turn
        return next
    }
    func legal() -> [ChessMove] {
        var moves: [ChessMove] = []
        for from in 0..<64 where board[from] * turn > 0 {
            let type = abs(board[from])
            func add(_ to: Int, ep: Bool = false, castle: Bool = false) {
                guard board[to] * turn <= 0, abs(board[to]) != 6 else { return }
                if type == 1 && (to / 8 == 0 || to / 8 == 7) {
                    for promotion in [5,4,3,2] { moves.append(ChessMove(from: from, to: to, promotion: promotion)) }
                } else { moves.append(ChessMove(from: from, to: to, ep: ep, castle: castle)) }
            }
            if type == 1 {
                if let to = Self.offset(from, 0, turn), board[to] == 0 {
                    add(to)
                    if from / 8 == (turn == 1 ? 1 : 6), let two = Self.offset(to, 0, turn), board[two] == 0 { add(two) }
                }
                for dx in [-1,1] {
                    if let to = Self.offset(from, dx, turn) {
                        if board[to] * turn < 0 { add(to) }
                        else if to == ep && board[to] == 0 && board[to - turn * 8] == -turn { add(to, ep: true) }
                    }
                }
            } else {
                let dirs = type == 2 ? Self.knight : type == 3 ? Self.diagonals : type == 4 ? Self.straight : Self.diagonals + Self.straight
                for (dx,dy) in dirs {
                    var square = from
                    while let to = Self.offset(square, dx, dy) {
                        if board[to] * turn > 0 { break }
                        add(to)
                        if board[to] != 0 || type == 2 || type == 6 { break }
                        square = to
                    }
                }
                if type == 6 && from == (turn == 1 ? 4 : 60) && !checked(turn) {
                    let bits = turn == 1 ? (1,2) : (4,8)
                    if rights & bits.0 != 0 && board[from+3] == turn*4 && board[from+1] == 0 && board[from+2] == 0 && !attacked(from+1, by: -turn) && !attacked(from+2, by: -turn) { add(from+2, castle: true) }
                    if rights & bits.1 != 0 && board[from-4] == turn*4 && board[from-1] == 0 && board[from-2] == 0 && board[from-3] == 0 && !attacked(from-1, by: -turn) && !attacked(from-2, by: -turn) { add(from-2, castle: true) }
                }
            }
        }
        return moves.filter { !applying($0).checked(turn) }
    }
    var fen: String {
        let castling = [(1,"K"),(2,"Q"),(4,"k"),(8,"q")]
            .filter { (rights & $0.0) != 0 }.map { $0.1 }.joined()
        let target = ep >= 0 ? String(Array("abcdefgh")[ep % 8]) + String(ep / 8 + 1) : "-"
        return ReviewCard.fenPlacement(ranks) + " " + (turn == 1 ? "w" : "b") + " " +
            (castling.isEmpty ? "-" : castling) + " " + target + " " + String(halfmove) + " " + String(fullmove)
    }
    var ranks: [String] {
        let symbols = Array("KQRBNP.PNBRQK")
        return (0..<8).reversed().map { rank in
            String((0..<8).map { file -> Character in
                let piece = board[rank*8+file]
                let glyph = symbols[6 + piece]
                return piece < 0 ? Character(String(glyph).lowercased()) : glyph
            })
        }
    }
    static func square(_ value: String) -> Int? {
        let chars = Array(value)
        guard chars.count == 2, let file = Array("abcdefgh").firstIndex(of: chars[0]), let rank = chars[1].wholeNumberValue, (1...8).contains(rank) else { return nil }
        return (rank-1)*8+file
    }
    func parseSAN(_ raw: String) -> ChessMove? {
        let san = raw.replacingOccurrences(of: "[+#!?]+$", with: "", options: .regularExpression).replacingOccurrences(of: "0", with: "O")
        let moves = legal()
        if san == "O-O" || san == "O-O-O" { return moves.first { $0.castle && ($0.to > $0.from) == (san == "O-O") } }
        let regex = try! NSRegularExpression(pattern: "^([KQRBN]?)([a-h]?)([1-8]?)(x?)([a-h][1-8])(?:=?([QRBN]))?$")
        let ns = san as NSString
        guard let m = regex.firstMatch(in: san, range: NSRange(location: 0, length: ns.length)) else { return nil }
        func group(_ i: Int) -> String { m.range(at: i).location == NSNotFound ? "" : ns.substring(with: m.range(at: i)) }
        let pieces = ["":1,"N":2,"B":3,"R":4,"Q":5,"K":6]
        guard let dest = Self.square(group(5)), let type = pieces[group(1)] else { return nil }
        let promotion = group(6).isEmpty ? 0 : (pieces[group(6)] ?? -1)
        let candidates = moves.filter { move in
            abs(board[move.from]) == type && move.to == dest && move.promotion == promotion &&
            (group(2).isEmpty || String(Array("abcdefgh")[move.from%8]) == group(2)) &&
            (group(3).isEmpty || String(move.from/8+1) == group(3)) &&
            (group(4) == "x") == (board[move.to] != 0 || move.ep)
        }
        return candidates.count == 1 ? candidates[0] : nil
    }
}

enum EngineFailure: LocalizedError {
    case unavailable
    case startup(String)

    var errorDescription: String? {
        switch self {
        case .unavailable: return "Arasan could not finish analysis. Try importing again."
        case .startup(let message): return "Arasan error: " + message
        }
    }
}

// ArasanEmbedded delivers ordered UCI lines on a native background queue.
// Consume a single stream on the main actor so callbacks stay in protocol order.
@MainActor
final class LocalArasan {
    static let shared = LocalArasan()
    private var engine: ArasanEngine?
    private var outputTask: Task<Void, Never>?
    private var uciReady = false
    private var ready = 0
    private var searching = false
    private var occupied = false
    private var score: Int?
    private var depth = -1
    private var engineError: String?

    private func receive(_ line: String) {
        if line.hasPrefix("info string ArasanEmbedded error") {
            engineError = line
            return
        }
        let words = line.split(whereSeparator: { $0.isWhitespace })
        if words.first == "uciok" { uciReady = true; return }
        if words.first == "readyok" { ready += 1; return }
        guard searching else { return }
        if words.first == "bestmove" {
            searching = false
            return
        }
        guard words.first == "info", !words.contains("upperbound"), !words.contains("lowerbound"),
              let d = words.firstIndex(of: "depth"), d+1 < words.count,
              let level = Int(words[d+1]), level >= depth,
              let i = words.firstIndex(of: "score"), i+2 < words.count,
              let value = Int(words[i+2]) else { return }
        if let pv = words.firstIndex(of: "multipv"), pv+1 < words.count, words[pv+1] != "1" { return }
        switch words[i+1] {
        case "cp": score = value
        case "mate": score = value > 0 ? 100000 : -100000
        default: return
        }
        depth = level
    }

    private func wait(until done: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(60)
        while true {
            try Task.checkCancellation()
            if let error = engineError { throw EngineFailure.startup(error) }
            if done() { return }
            guard engine?.isRunning == true, ContinuousClock.now < deadline else { throw EngineFailure.unavailable }
            try await Task.sleep(for: .milliseconds(15))
        }
    }

    private func shutDown() async {
        outputTask?.cancel()
        outputTask = nil
        let oldEngine = engine
        engine = nil
        // Native teardown blocks; never perform it on the UI actor.
        await Task.detached { oldEngine?.stop() }.value
        uciReady = false
        ready = 0
        searching = false
        score = nil
        depth = -1
        engineError = nil
    }

    func finish() async {
        guard !occupied else { return }
        occupied = true
        defer { occupied = false }
        await shutDown()
    }

    private func startIfNeeded() async throws {
        if engine?.isRunning == true { return }
        if engine != nil { await shutDown() }
        let (lines, output) = AsyncStream<String>.makeStream()
        let session = ArasanEngine { line in output.yield(line) }
        engine = session
        outputTask = Task { @MainActor [weak self] in
            for await line in lines {
                guard !Task.isCancelled else { break }
                self?.receive(line)
            }
        }
        do {
            try await Task.detached { try session.start() }.value
        } catch {
            throw EngineFailure.startup(error.localizedDescription)
        }
        try await wait { self.uciReady && self.ready > 0 }
    }

    func beginGame() async throws {
        guard !occupied else { throw EngineFailure.unavailable }
        occupied = true
        defer { occupied = false }
        do {
            try await startIfNeeded()
            guard let engine else { throw EngineFailure.unavailable }
            try await wait { self.uciReady && self.ready > 0 && !self.searching }
            let previous = ready
            // ArasanEmbedded deliberately fixes Threads at one for safe teardown.
            engine.sendCommand("setoption name MultiPV value 1")
            engine.sendCommand("setoption name Hash value 32")
            engine.sendCommand("setoption name Position learning value false")
            engine.sendCommand("ucinewgame")
            engine.sendCommand("isready")
            try await wait { self.ready > previous }
        } catch {
            await shutDown()
            throw error
        }
    }

#if DEBUG
    func testB5() async throws {
        var p = Position()
        p.board = Array(repeating: 0, count: 64)
        p.rights = 0
        for (square, piece) in [4:4, 6:6, 10:1, 14:1, 15:1, 24:1, 25:1, 29:1,
                                35: -2, 40: -1, 41: -1, 42:2, 46: -1, 53: -1, 54: -6, 55: -1, 63: -4] {
            p.board[square] = piece
        }
        assert(p.fen == "7r/5pkp/ppN3p1/3n4/PP3P2/8/2P3PP/4R1K1 w - - 0 1")
        guard let move = p.parseSAN("b5") else { throw ImportFailure.invalidGame }
        try await beginGame()
        let before = try await whiteScore(p)
        let after = try await whiteScore(p.applying(move))
        assert(!GameAnalysis.isBlunder(before, after, 1))
        assert(GameAnalysis.isBlunder(100, 0, 1))
        assert(GameAnalysis.isBlunder(0, 100, -1))
        assert(!GameAnalysis.isBlunder(0, 99, -1))
        assert(GameAnalysis.isBlunder(0, -50, 1, threshold: 50))
        assert(!GameAnalysis.isBlunder(0, -49, 1, threshold: 50))
        assert(GameAnalysis.isBlunder(0, 200, -1, threshold: 200))
        assert(!GameAnalysis.isBlunder(0, 199, -1, threshold: 200))
        assert(!GameAnalysis.isBlunder(0, 200, 1, threshold: 100))
        let gameKey = "game:user"
        let firstKey = GameAnalysis.completionKey(for: gameKey, threshold: 50)
        let secondKey = GameAnalysis.completionKey(for: gameKey, threshold: 100)
        let otherKey = GameAnalysis.completionKey(for: "other:user", threshold: 50)
        assert(firstKey != secondKey)
        let updated = GameAnalysis.updatedCompletions([firstKey, otherKey, "sf18:game:user", "sf14-t100:game:user"], gameKey: gameKey, threshold: 100)
        assert(updated == [secondKey, otherKey])
        assert(!updated.contains(firstKey))
        assert(!updated.contains("sf14-t100:game:user"))
        print("Arasan b5 regression passed", before, after)
        await finish()
    }
#endif

    func whiteScore(_ position: Position) async throws -> Int {
        guard !occupied, !searching, let engine else { throw EngineFailure.unavailable }
        occupied = true
        defer { occupied = false }
        try Task.checkCancellation()

        // No UCI search is needed for a terminal position; some engines do not
        // emit a score when bestmove is 0000. Use the known game outcome.
        if position.legal().isEmpty {
            return position.checked(position.turn) ? -100000 * position.turn : 0
        }

        score = nil
        depth = -1
        searching = true
        engine.sendCommand("position fen \(position.fen)")
        engine.sendCommand("go depth \(GameAnalysis.searchDepth)")
        do {
            try await wait { !self.searching }
            // Arasan can end a fixed-depth search early on a forced move or
            // proven result. Require an exact score, not an aspiration bound.
            guard let result = score else { throw EngineFailure.unavailable }
            return result * position.turn
        } catch {
            if searching { engine.sendCommand("stop") }
            await shutDown()
            throw error
        }
    }
}

struct ReviewCard: Codable, Identifiable, Sendable {
    let id: String
    let ranks: [String]
    let from: Square
    let to: Square
    let move: String
    let white: Bool
    let before: Int?
    let after: Int?
    var note: String = ""
    var fen: String? = nil
    // Retained for decoding cards generated by the previous app version.
    var stockfishDepth: Int? = nil
    var analysisEngine: String? = nil
    var analysisDepth: Int? = nil
    var retainedNoteOnly: Bool? = nil

    static func fenPlacement(_ ranks: [String]) -> String {
        ranks.map { rank in
            var result = ""
            var empty = 0
            for piece in rank {
                if piece == "." { empty += 1 }
                else {
                    if empty > 0 { result += String(empty); empty = 0 }
                    result.append(piece)
                }
            }
            if empty > 0 { result += String(empty) }
            return result
        }.joined(separator: "/")
    }

    var analysisURL: URL? {
        let position = fen ?? (Self.fenPlacement(ranks) + (white ? " w " : " b ") + "- - 0 1")
        var url = URLComponents(string: "https://www.chess.com/analysis")
        url?.queryItems = [URLQueryItem(name: "fen", value: position),
                           URLQueryItem(name: "flip", value: white ? "false" : "true")]
        return url?.url
    }
    static let sample = ReviewCard(id: "sample", ranks: ["r.bqkb.r","pppp.ppp","..n..n..","....p...","..B.P...","...P....","PPP..PPP","RNBQK.NR"], from: Square(file: 6,rank: 0), to: Square(file: 5,rank: 2), move: "Nf3", white: true, before: nil, after: nil, fen: "r1bqkb1r/pppp1ppp/2n2n2/4p3/2B1P3/3P4/PPP2PPP/RNBQK1NR w KQkq - 1 4")
}
struct GameAnalysis {
    static let searchDepth = 14

    static func completionKey(for gameKey: String, threshold: Int) -> String {
        "arasan181-d\(searchDepth)-t\(threshold):" + gameKey
    }

    static func updatedCompletions(_ completed: Set<String>, gameKey: String, threshold: Int) -> Set<String> {
        var result = completed.filter { $0 != gameKey && !$0.hasSuffix(":" + gameKey) }
        result.insert(completionKey(for: gameKey, threshold: threshold))
        return result
    }

    static func isBlunder(_ before: Int, _ after: Int, _ color: Int, threshold: Int = 100) -> Bool {
        (before - after) * color >= threshold
    }
    static func tokens(_ pgn: String) throws -> [String] {
        if pgn.range(of: "(?m)^\\s*\\[(FEN|SetUp)\\s", options: .regularExpression) != nil { throw ImportFailure.unsupported }
        var text = pgn.replacingOccurrences(of: "(?m)^\\s*\\[[^\\n]*\\]\\s*$", with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: "\\{[^}]*\\}|;[^\\n]*", with: " ", options: .regularExpression)
        while text.contains("(") {
            let next = text.replacingOccurrences(of: "\\([^()]*\\)", with: " ", options: .regularExpression)
            guard next != text else { throw ImportFailure.invalidGame }
            text = next
        }
        text = text.replacingOccurrences(of: "\\d+\\.(?:\\.\\.)?|\\$\\d+", with: " ", options: .regularExpression)
        return text.split(whereSeparator: \.isWhitespace).map(String.init).filter { !["1-0","0-1","1/2-1/2","*","e.p."].contains($0) }
    }
    static func analyze(_ game: ImportedGame, username: String, threshold: Int, progress: @MainActor @Sendable (Int, Int) -> Void) async throws -> [ReviewCard] {
        let color: Int
        if game.white.lowercased() == username.lowercased() { color = 1 }
        else if game.black.lowercased() == username.lowercased() { color = -1 }
        else { throw ImportFailure.invalidGame }
        var p = Position()
        var cards: [ReviewCard] = []
        let moves = try tokens(game.pgn)
        guard !moves.isEmpty else { throw ImportFailure.invalidGame }
        try await LocalArasan.shared.beginGame()
        for (ply,san) in moves.enumerated() {
            try Task.checkCancellation()
            guard let move = p.parseSAN(san) else { throw ImportFailure.invalidGame }
            let next = p.applying(move)
            if p.turn == color {
                await progress(ply / 2 + 1, (moves.count + (color == 1 ? 1 : 0)) / 2)
                let before = try await LocalArasan.shared.whiteScore(p)
                let after = try await LocalArasan.shared.whiteScore(next)
                if isBlunder(before, after, color, threshold: threshold) {
                    cards.append(ReviewCard(id: game.id + ":" + username.lowercased() + ":\(ply)", ranks: p.ranks, from: Square(file: move.from%8,rank: move.from/8), to: Square(file: move.to%8,rank: move.to/8), move: san, white: color == 1, before: before, after: after, fen: p.fen, analysisEngine: "Arasan", analysisDepth: searchDepth))
                }
            }
            p = next
        }
        return cards
    }
}
