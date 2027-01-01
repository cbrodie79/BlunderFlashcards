# Blunder Flashcards

Import Chess.com or Lichess games and review mistakes on iPhone. Stockfish runs locally at depth 14 with four search threads and a 32 MB hash table. Both NNUE files ship with the package. Network access is needed for game downloads.

## Run
1. Clone this repository and open BlunderFlashcards.xcodeproj in Xcode 15 or later.
2. Select the BlunderFlashcards target, then Signing & Capabilities.
3. Enable Automatically manage signing and select your Apple developer team (Personal Team works for local testing). Change the bundle identifier if needed.
4. Connect/unlock your iPhone, enable Developer Mode if prompted, and choose it as the run destination.
5. Press Command-R.

Requires iOS 17 or newer. Allow Xcode to resolve the pinned Swift package on the first build. Choose a blunder threshold from -5.0 to -0.5 (default -1.0); it applies to either player color. Reimporting a game after changing the threshold or engine depth replaces its analysis; games already analyzed at the current settings are skipped and identified on the import screen. Cards with personal notes that are no longer flagged are retained and labeled. The review screen shows the actual recorded analysis depth and supports shuffling the entire saved collection.

## Verification

Add -testB5 to the Debug scheme launch arguments to exercise the bundled engine, FEN generation, SAN parsing and color thresholds. Check the Xcode console for the passing result. Remove the argument before normal imports. For a standalone engine check install python-chess and run python Tests/b5.py /path/to/stockfish with its networks available.

## Third-party software

[Stockfish and iOS wrapper source](https://github.com/SoumitSaha/StockFishKit_iOS/tree/de7bb4f4615b7faf775be148e7a28c8b5e87011a) is pinned by revision. Stockfish's GPLv3 license is included in BlunderFlashcards/Stockfish-GPL-3.txt and copied into the app. Before distributing builds, review licensing for the combined app, wrapper and distribution channel and make the corresponding buildable source available.
