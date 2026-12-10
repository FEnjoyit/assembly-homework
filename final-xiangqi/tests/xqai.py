"""Reference for the computer opponent (src/YJAI.ASM), and generator of its value table.

Evaluation: every piece is worth a value that depends on its kind and its square (table
below), seen from its own side.  A position is worth (pieces of the side to move) minus
(pieces of the other side).

Search: plain minimax, no pruning, so every root move gets its exact score.
  beginner (level 0)      depth 1, plus a tactical reply after a capture or check
  intermediate (level 1)  depth 2: the computer's move and every reply, then up to two
                          more captures (an exchange on the last move is played out)
  advanced (level 2)      depth 3 with the same tactical extensions, without a node cap
A side that has no legal move in a position the full-width search expands has lost
(checkmate or stalemate, both lost in xiangqi): -(MATE - ply), so a quicker win scores
higher.  After the full width the capture search (quiescence) lets the side to move either
stop there or capture unless checked. In check all evasions count, including blocks.

The 8086 version uses alpha-beta pruning and tries captures first; that must not change the
best score, so the test checks that the move it picks is one of the moves with the best score
here, and that the score it reports is that best score.

    python tests/xqai.py            writes src/YJAITAB.INC
"""
from pathlib import Path

import xqref

HERE = Path(__file__).resolve().parents[1]
MATE = 5000
DEPTH = {0: 1, 1: 2, 2: 3}                       # level -> plies searched in full width
QDEPTH = {0: 3, 1: 4, 2: 4}

BASE = {'k': 10, 'a': 20, 'b': 20, 'n': 40, 'r': 90, 'c': 45, 'p': 10}
KINDS = 'kabnrcp'                          # piece code 1..7 in YJDEFS.INC


def value(kind, f, r):
    """Value of a piece of `kind` on file f, rank r, counted from its own side
    (rank 0 = its own back rank)."""
    centre = 4 - abs(f - 4)                # 0 on an edge file .. 4 on the middle file
    v = BASE[kind]
    if kind == 'p':
        if r == 4:
            v += 2                         # one step forward
        elif r >= 5:                       # across the river: it can also go sideways
            v += 10 + (0, 2, 4, 4, 0)[r - 5] + (centre if r < 9 else 0)
    elif kind == 'n':
        v += centre + (-4, 0, 2, 2, 4, 6, 6, 6, 4, 0)[r]
    elif kind == 'r':
        v += (0, 2, 3, 4, 5, 6, 7, 6, 7, 3)[r] + (2 if 0 < f < 8 else 0)
    elif kind == 'c':
        v += (3 if f == 4 else 0) + (2 if 1 <= r <= 4 else 0)            # central cannon
    elif kind == 'a':
        v += 2 if (f, r) == (4, 1) else 0
    elif kind == 'b':
        v += 2 if (f, r) == (4, 2) else 0
    elif kind == 'k':
        v -= (0, 2, 6)[min(r, 2)]          # the general is safest at home
    return v


def piece_value(ch, f, r):
    """Value of the piece letter `ch` (FEN letter) standing on (f, r)."""
    return value(ch.lower(), f, r if ch.isupper() else 9 - r)


def evaluate(board, side):
    """Pieces of `side` minus pieces of the other side."""
    total = 0
    for r in range(10):
        for f in range(9):
            ch = board[r][f]
            if ch != '.':
                v = piece_value(ch, f, r)
                total += v if xqref.color(ch) == side else -v
    return total


def quiesce(board, side, qd, ply, alpha=-30000, beta=30000):
    checked = xqref.in_check(board, side)
    if checked:
        moves = xqref.legal_moves(board, side)
        if not moves:
            return ply - MATE
    elif qd:
        moves = xqref.pseudo_moves(board, side)
    if qd == 0:
        return evaluate(board, side)
    best = -MATE if checked else evaluate(board, side)
    if best >= beta:
        return best
    alpha = max(alpha, best)
    other = 'b' if side == 'r' else 'r'
    for mv in moves:
        if not checked and board[mv[3]][mv[2]] == '.':
            continue
        cap = xqref.make(board, mv)
        if checked or not xqref.in_check(board, side):
            best = max(best, -quiesce(board, other, qd - 1, ply + 1, -beta, -alpha))
        xqref.unmake(board, mv, cap)
        if best >= beta:
            break
        alpha = max(alpha, best)
    return best


def negamax(board, side, depth, ply, qd, alpha=-30000, beta=30000):
    if depth == 0 and qd == 4 and ply == 3 and xqref.in_check(board, side):
        depth = 1
    if depth == 0:
        return quiesce(board, side, qd, ply, alpha, beta)
    moves = xqref.legal_moves(board, side)
    if not moves:
        return -(MATE - ply)
    other = 'b' if side == 'r' else 'r'
    best = None
    for mv in moves:
        cap = xqref.make(board, mv)
        score = -negamax(board, other, depth - 1, ply + 1, qd, -beta, -alpha)
        xqref.unmake(board, mv, cap)
        best = score if best is None else max(best, score)
        if best >= beta:
            break
        alpha = max(alpha, best)
    return best


def root_scores(board, side, level):
    """{move: exact score} for every legal move of `side`."""
    other = 'b' if side == 'r' else 'r'
    scores = {}
    for mv in xqref.legal_moves(board, side):
        cap = xqref.make(board, mv)
        scores[mv] = -negamax(board, other, DEPTH[level] - 1, 1, QDEPTH[level])
        xqref.unmake(board, mv, cap)
    return scores


def best_moves(board, side, level):
    """(best score, set of ICCS moves that reach it); (None, set()) without a legal move."""
    scores = root_scores(board, side, level)
    if not scores:
        return None, set()
    top = max(scores.values())
    return top, {xqref.iccs(m) for m, s in scores.items() if s == top}


def write_table():
    """src/YJAITAB.INC: one 160-byte block per piece kind, indexed by square - 20H
    (square = (rank + 2) * 16 + file + 2, Red's point of view)."""
    lines = ['; YJAITAB.INC - piece values for YJAI.ASM, generated by tests/xqai.py.',
             '; One block of 160 bytes per piece kind (king, advisor, elephant, horse,',
             '; rook, cannon, pawn), indexed by square - 20H from the side\'s own point',
             '; of view: Black squares are mirrored first (rank r -> 9 - r).',
             'AI_VALUES LABEL BYTE']
    for kind in KINDS:
        block = []
        for row in range(2, 12):
            for col in range(16):
                f, r = col - 2, row - 2
                block.append(value(kind, f, r) if 0 <= f < 9 else 0)
        lines.append('; %s' % {'k': 'king', 'a': 'advisor', 'b': 'elephant', 'n': 'horse',
                               'r': 'rook', 'c': 'cannon', 'p': 'pawn'}[kind])
        for i in range(0, 160, 16):
            lines.append('    DB ' + ','.join('%d' % v for v in block[i:i + 16]))
    (HERE / 'src/YJAITAB.INC').write_bytes(('\r\n'.join(lines) + '\r\n').encode('ascii'))


if __name__ == '__main__':
    write_table()
    b, s = xqref.parse_fen(xqref.START_FEN)
    for level in (0, 1):
        top, moves = best_moves(b, s, level)
        print('level', level, 'best', top, sorted(moves))
