# Blunder Flashcards

Import Chess.com or Lichess games and review mistakes on iPhone. Arasan runs locally at target depth 14 with one search thread and a 32 MB hash table. Its NNUE evaluation network ships with ArasanEmbedded. The pinned bridge intentionally fixes Threads at one for safe native teardown; changing this setting is not supported. Network access is needed for game downloads.

## Run
1. Clone this repository and open BlunderFlashcards.xcodeproj in Xcode 26 or later.
2. Select the BlunderFlashcards target, then Signing & Capabilities.
3. Enable Automatically manage signing and select your Apple developer team (Personal Team works for local testing). Change the bundle identifier if needed.
4. Connect/unlock your iPhone, enable Developer Mode if prompted, and choose it as the run destination.
5. Press Command-R.

Requires iOS 26 or newer, Swift 6.2 tooling (Xcode 26+), and Apple arm64 hardware. Intel simulators are not supported by the pinned wrapper. Allow Xcode to resolve the pinned Swift package on the first build. Choose a blunder threshold from -5.0 to -0.5 (default -1.0); it applies to either player color. Reimporting a game after changing the threshold, engine identity, or engine depth replaces its analysis; games already analyzed at the current settings are skipped and identified on the import screen. Cards with personal notes that are no longer flagged are retained and labeled. The review screen shows the recorded engine and target analysis depth (including previous Stockfish cards) and supports shuffling the entire saved collection.

## Verification

Add -testB5 to the Debug scheme launch arguments to exercise the bundled Arasan engine, FEN generation, SAN parsing, color thresholds and old import-key migration. Check the Xcode console for the passing result. Remove the argument before normal imports. For a standalone engine check install python-chess and run python Tests/b5.py /path/to/arasan with its matching network available. The test exercises the same one-thread, depth-14 configuration; verify on a physical iPhone after building.

## Third-party software

[ArasanEmbedded (MIT)](https://github.com/Trickfest/ArasanEmbedded/tree/e6c8b3d915a3ab51834091adb195449fe6439b74) is pinned by revision. The package, Arasan engine and bundled network, and Fathom probing-source notices are included in `BlunderFlashcards/Arasan-Licenses.txt` and copied into the application. The previous Stockfish dependency is no longer linked by this version; legacy flashcards still display the engine that generated them. Review all third-party assets and distribution obligations before distributing builds.
