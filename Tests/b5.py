"""Run with python-chess and an Arasan executable built from the pinned source."""
import sys
import chess
import chess.engine

board = chess.Board("7r/5pkp/ppN3p1/3n4/PP3P2/8/2P3PP/4R1K1 w - - 0 1")
with chess.engine.SimpleEngine.popen_uci(sys.argv[1]) as engine:
    engine.configure({"Threads": 1, "Hash": 32, "OwnBook": False, "Position learning": False})
    def evaluate():
        info = engine.analyse(board, chess.engine.Limit(depth=14))
        return info["score"].white().score(mate_score=100000)
    before = evaluate()
    board.push_san("b5")
    after = evaluate()
    print(before, after)
    assert before - after < 100
