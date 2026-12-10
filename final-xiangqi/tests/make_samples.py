"""Write samples/YIJIAN0.YJR, a records file with three sample games for the demo.

  slot 1  the intermediate level (Red) against the beginner, mate on move 53
          (the fixed-seed game G 1 0 502 of the AI test, logs/AI.OUT)
  slot 2  the advanced level (Red) against the intermediate one, mate on move 24
          (the fixed-seed game G 2 1 501 of the AI test, logs/DEEP.OUT)
  slot 3  the opening Central Cannon against Screen Horses, eight moves

Every move is checked with the reference rules (tests/xqref.py), every game must start
from the standard opening, as replay does.  Copy the file next to YIJIAN.EXE (the DOS
directory where it is installed, d:\\work for the launcher) and the shelf shows the games.

File layout (src/YJFILES.INC): 'YJR2', generation (word), checksum (word), then per slot
the number of moves (word) and 400 (from, to) square pairs, then PZ_DONE (word).  The
checksum starts from the generation and takes each data byte with ROL 1, XOR.
"""
from pathlib import Path

import xqref

HERE = Path(__file__).resolve().parents[1]
MAX_PLY = 400
OPENING = ['h2e2', 'h9g7', 'h0g2', 'i9h9', 'i0h0', 'b9c7', 'c3c4', 'c6c5']


def games_in(path):
    """The GM move lists of a YJPERFT output, one list per GEND."""
    games, cur = [], []
    for line in path.read_text(encoding='ascii', errors='replace').splitlines():
        parts = line.split()
        if parts and parts[0] == 'GM':
            cur.append(parts[1])
        elif parts and parts[0] == 'GEND':
            games.append(cur)
            cur = []
    return games


def square(name):
    return (int(name[1]) + 2) * 16 + ord(name[0]) - ord('a') + 2


def checked(moves):
    """The moves, after replaying them from the opening; and the final status."""
    board, side = xqref.parse_fen(xqref.START_FEN)
    for mv in moves:
        m = (ord(mv[0]) - 97, int(mv[1]), ord(mv[2]) - 97, int(mv[3]))
        if m not in xqref.legal_moves(board, side):
            raise SystemExit('illegal move %s' % mv)
        xqref.make(board, m)
        side = 'b' if side == 'r' else 'r'
    return moves, xqref.status(board, side)


def slot(moves):
    data = bytearray(2 + 2 * MAX_PLY)
    data[0:2] = len(moves).to_bytes(2, 'little')
    for i, mv in enumerate(moves):
        data[2 + 2 * i] = square(mv[:2])
        data[3 + 2 * i] = square(mv[2:])
    return bytes(data)


def checksum(gen, data):
    ax = gen
    for b in data:
        ax = ((ax << 1) | (ax >> 15)) & 0xFFFF        # ROL AX,1
        ax ^= b                                      # XOR AL,byte
    return ax


def build():
    ai = games_in(HERE / 'logs/AI.OUT')
    deep = games_in(HERE / 'logs/DEEP.OUT')
    games = [ai[1], deep[0], OPENING]               # G 1 0 502; G 2 1 501; the opening
    for g in games:
        moves, status = checked(g)
        print('%3d moves, ends %s' % (len(moves), status))
    record = b''.join(slot(g) for g in games) + (0).to_bytes(2, 'little')
    gen = 0
    data = b'YJR2' + gen.to_bytes(2, 'little') + checksum(gen, record).to_bytes(2, 'little') + record
    out = HERE / 'samples'
    out.mkdir(exist_ok=True)
    (out / 'YIJIAN0.YJR').write_bytes(data)
    print('wrote samples/YIJIAN0.YJR, %d bytes' % len(data))
    return games


if __name__ == '__main__':
    build()
