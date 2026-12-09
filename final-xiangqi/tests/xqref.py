"""Reference xiangqi rules in Python, used to cross-check the 8086 rules engine.

Coordinates follow ICCS: files a-i from Red's left, ranks 0-9 from Red's back rank.
Board cells hold FEN letters: upper case = Red, lower case = Black, '.' = empty.
"""

START_FEN = 'rnbakabnr/9/1c5c1/p1p1p1p1p/9/9/P1P1P1P1P/1C5C1/9/RNBAKABNR w'

ORTHO = ((0, 1), (0, -1), (1, 0), (-1, 0))
HORSE = (((1, 2), (0, 1)), ((-1, 2), (0, 1)), ((1, -2), (0, -1)), ((-1, -2), (0, -1)),
         ((2, 1), (1, 0)), ((2, -1), (1, 0)), ((-2, 1), (-1, 0)), ((-2, -1), (-1, 0)))


def parse_fen(fen):
    rows, side = fen.split()[:2]
    board = [['.'] * 9 for _ in range(10)]
    for i, row in enumerate(rows.split('/')):
        rank, f = 9 - i, 0
        for ch in row:
            if ch.isdigit():
                f += int(ch)
            else:
                board[rank][f] = ch
                f += 1
        if f != 9:
            raise ValueError('bad FEN row ' + row)
    return board, ('r' if side in 'wr' else 'b')


def to_fen(board, side):
    rows = []
    for rank in range(9, -1, -1):
        out, gap = '', 0
        for f in range(9):
            ch = board[rank][f]
            if ch == '.':
                gap += 1
            else:
                out += (str(gap) if gap else '') + ch
                gap = 0
        rows.append(out + (str(gap) if gap else ''))
    return '/'.join(rows) + ' ' + ('w' if side == 'r' else 'b')


def color(ch):
    return None if ch == '.' else ('r' if ch.isupper() else 'b')


def on_board(f, r):
    return 0 <= f < 9 and 0 <= r < 10


def in_palace(f, r, side):
    return 3 <= f <= 5 and (r <= 2 if side == 'r' else r >= 7)


def own_half(r, side):
    return r <= 4 if side == 'r' else r >= 5


def pseudo_moves(board, side):
    moves = []
    fwd = 1 if side == 'r' else -1
    for r in range(10):
        for f in range(9):
            ch = board[r][f]
            if color(ch) != side:
                continue
            kind = ch.lower()

            def add(tf, tr):
                if on_board(tf, tr) and color(board[tr][tf]) != side:
                    moves.append((f, r, tf, tr))
            if kind == 'k':
                for df, dr in ORTHO:
                    if in_palace(f + df, r + dr, side):
                        add(f + df, r + dr)
            elif kind == 'a':
                for df in (1, -1):
                    for dr in (1, -1):
                        if in_palace(f + df, r + dr, side):
                            add(f + df, r + dr)
            elif kind == 'b':
                for df in (2, -2):
                    for dr in (2, -2):
                        tf, tr = f + df, r + dr
                        if on_board(tf, tr) and own_half(tr, side) and \
                                board[r + dr // 2][f + df // 2] == '.':
                            add(tf, tr)
            elif kind == 'n':
                for (df, dr), (lf, lr) in HORSE:
                    if on_board(f + df, r + dr) and board[r + lr][f + lf] == '.':
                        add(f + df, r + dr)
            elif kind == 'r':
                for df, dr in ORTHO:
                    tf, tr = f + df, r + dr
                    while on_board(tf, tr):
                        add(tf, tr)
                        if board[tr][tf] != '.':
                            break
                        tf, tr = tf + df, tr + dr
            elif kind == 'c':
                for df, dr in ORTHO:
                    tf, tr = f + df, r + dr
                    screen = False
                    while on_board(tf, tr):
                        occupant = board[tr][tf]
                        if not screen:
                            if occupant == '.':
                                add(tf, tr)
                            else:
                                screen = True
                        elif occupant != '.':
                            if color(occupant) != side:
                                add(tf, tr)
                            break
                        tf, tr = tf + df, tr + dr
            elif kind == 'p':
                add(f, r + fwd)
                if not own_half(r, side):
                    add(f + 1, r)
                    add(f - 1, r)
    return moves


def find_king(board, side):
    target = 'K' if side == 'r' else 'k'
    for r in range(10):
        for f in range(9):
            if board[r][f] == target:
                return f, r
    return None


def attacked(board, f, r, side):
    """True when square (f, r) of `side` is attacked by the other side."""
    enemy = 'b' if side == 'r' else 'r'

    def is_enemy(ch, kind):
        return color(ch) == enemy and ch.lower() == kind
    for df, dr in ORTHO:
        tf, tr = f + df, r + dr
        screens = 0
        while on_board(tf, tr):
            ch = board[tr][tf]
            if ch != '.':
                if screens == 0 and (is_enemy(ch, 'r') or (df == 0 and is_enemy(ch, 'k'))):
                    return True
                if screens == 1 and is_enemy(ch, 'c'):
                    return True
                screens += 1
                if screens == 2:
                    break
            tf, tr = tf + df, tr + dr
    for (df, dr), (lf, lr) in HORSE:
        hf, hr = f - df, r - dr          # horse that would land on (f, r)
        if on_board(hf, hr) and is_enemy(board[hr][hf], 'n') and board[hr + lr][hf + lf] == '.':
            return True
    efwd = 1 if enemy == 'r' else -1
    if on_board(f, r - efwd) and is_enemy(board[r - efwd][f], 'p'):
        return True
    for df in (1, -1):
        if on_board(f + df, r) and is_enemy(board[r][f + df], 'p') and not own_half(r, enemy):
            return True
    return False


def make(board, move):
    f, r, tf, tr = move
    captured = board[tr][tf]
    board[tr][tf], board[r][f] = board[r][f], '.'
    return captured


def unmake(board, move, captured):
    f, r, tf, tr = move
    board[r][f], board[tr][tf] = board[tr][tf], captured


def legal_moves(board, side):
    result = []
    for mv in pseudo_moves(board, side):
        cap = make(board, mv)
        kf, kr = find_king(board, side)
        if not attacked(board, kf, kr, side):
            result.append(mv)
        unmake(board, mv, cap)
    return result


def in_check(board, side):
    kf, kr = find_king(board, side)
    return attacked(board, kf, kr, side)


def perft(board, side, depth):
    if depth == 0:
        return 1
    other = 'b' if side == 'r' else 'r'
    total = 0
    for mv in legal_moves(board, side):
        cap = make(board, mv)
        total += perft(board, other, depth - 1)
        unmake(board, mv, cap)
    return total


def status(board, side):
    """'play', 'check', 'mate' (checkmated) or 'stalemate' for the side to move."""
    check = in_check(board, side)
    if legal_moves(board, side):
        return 'check' if check else 'play'
    return 'mate' if check else 'stalemate'


def iccs(move):
    f, r, tf, tr = move
    return 'abcdefghi'[f] + str(r) + 'abcdefghi'[tf] + str(tr)


NAMES = {'k': ('帅', '将'), 'a': ('仕', '士'), 'b': ('相', '象'), 'n': ('马', '马'),
         'r': ('车', '车'), 'c': ('炮', '炮'), 'p': ('兵', '卒')}
CN_NUM = '一二三四五六七八九'


def chinese(board, move):
    """Chinese notation of `move` on `board` (before the move), e.g. 炮二平五 / 马8进7."""
    f, r, tf, tr = move
    ch = board[r][f]
    side, kind = color(ch), ch.lower()
    name = NAMES[kind][0 if side == 'r' else 1]

    def num(n):
        return CN_NUM[n - 1] if side == 'r' else str(n)

    def file_no(x):
        return 9 - x if side == 'r' else x + 1
    same = [rr for rr in range(10) if board[rr][f] == ch]
    if len(same) >= 2:
        order = sorted(same, reverse=(side == 'r'))   # front piece first
        k, n = order.index(r), len(order)
        if n == 2:
            tag = '前后'[k]
        elif n == 3:
            tag = '前中后'[k]
        else:
            tag = '前' if k == 0 else ('后' if k == n - 1 else CN_NUM[k])
        head = tag + name
    else:
        head = name + num(file_no(f))
    up = (tr - r) if side == 'r' else (r - tr)
    if tr == r:
        return head + '平' + num(file_no(tf))
    action = '进' if up > 0 else '退'
    if kind in 'nab':
        return head + action + num(file_no(tf))
    return head + action + num(abs(up))


if __name__ == '__main__':
    b, s = parse_fen(START_FEN)
    for d in range(1, 4):
        print('perft', d, perft(b, s, d))
