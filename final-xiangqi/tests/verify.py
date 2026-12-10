"""Build YIJIAN in DOSBox-X with MASM 5.00 / LINK and verify it.

Stages (all run by default):
  build   assemble and link YIJIAN.EXE and the test programs
  rules   compare the 8086 rules engine with tests/xqref.py (perft, legal
          moves, game status, Chinese notation)
  ai      compare the computer's choices with tests/xqai.py (best score,
          move among the best), tactical positions, whole games of the
          computer against itself, timing at the course CPU speed
  tsr     install, pop up, play, hide, undo, uninstall ... driven by
          DOSBox-X AUTOTYPE and the resident far API, checked through
          DEBUG dumps of video memory and YIJIAN /S
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import random
import re
import shutil
import subprocess
import sys

HERE = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(HERE / 'tests'))
import xqref  # noqa: E402
import xqai  # noqa: E402
import xqpuzzle  # noqa: E402

MODULES = ('YJMAIN', 'YJKEY', 'YJMOUSE', 'YJMENU', 'YJRULE', 'YJAI', 'YJDRAW', 'YJFONT')
SHOW = subprocess.SW_HIDE                   # DOSBox-X window state for test runs
ATTEMPTS = {}                               # DOSBox-X runs that needed a retry
KEYBOARD_ROUNDS = []                        # failed checks of each keyboard round
TEST_MODULES = ('YJPERFT', 'TWAIT', 'HOOK1C')


def dos_text(path, text):
    path.write_bytes(text.replace('\r\n', '\n').replace('\n', '\r\n').encode('ascii'))


def read(path):
    return path.read_text(encoding='cp437', errors='replace')


class Dos:
    def __init__(self, course):
        self.course = course
        self.work = course / 'dos/work'
        self.scratch = course / 'dos/tests/YJ'
        self.scratch.mkdir(parents=True, exist_ok=True)
        self.extra = b''

    def run(self, tag, lines, timeout=120, fast=False):
        """Run DOS batch `lines` in DOSBox-X; return True when it reached the end.
        Only the build runs in d:\\work.  Everything else runs in d:\\tests\\yj\\run,
        with fresh copies of the programs and no saved games: an installation of
        YIJIAN reads and writes YIJIAN0.YJR and YIJIAN1.YJR in its directory, and
        d:\\work is where the launcher installs it for the player, whose saved games
        the tests must never read nor touch."""
        if tag != 'BUILD':
            run = self.scratch / 'RUN'
            run.mkdir(exist_ok=True)
            for f in run.glob('YIJIAN?.YJR'):
                f.unlink()
            for name in ('YIJIAN.EXE', 'TWAIT.EXE', 'HOOK1C.EXE', 'YJPERFT.EXE'):
                if (self.work / name).exists():
                    shutil.copyfile(self.work / name, run / name)
        return self._run(tag, lines, timeout, fast, '\\work' if tag == 'BUILD' else '\\tests\\yj\\run')

    def _run(self, tag, lines, timeout, fast, cwd):
        """Each line is followed by a step number in <tag>.TRC, to locate a hang."""
        marker = self.scratch / (tag + '.OK')
        marker.unlink(missing_ok=True)
        trace = 'd:\\tests\\yj\\%s.TRC' % tag
        (self.scratch / (tag + '.TRC')).unlink(missing_ok=True)
        traced = []
        for i, ln in enumerate(lines):
            traced.append(ln)
            if not ln.lower().startswith('if '):
                traced.append('echo %d >> %s' % (i, trace))
        script = 'YJ' + tag + '.BAT'
        dos_text(self.scratch / script, '\n'.join(
            ['@echo off', 'cd ' + cwd, *traced,
             'echo PASS > d:\\tests\\yj\\' + marker.name, 'goto end', ':fail', ':end']) + '\n')
        conf = (self.course / 'dosbox-course.conf').read_bytes()
        if fast:
            conf = conf.replace(b'cycles=10000', b'cycles=max')
        if self.extra:                       # extra sections, only in the test copy
            conf = conf.replace(b'[autoexec]', self.extra + b'[autoexec]')
        config = self.course / 'tmp' / ('YJ' + tag + '.conf')
        config.write_bytes(conf + ('\r\ncall d:\\tests\\yj\\%s\r\nexit\r\n' % script).encode('ascii'))
        env = os.environ.copy()
        env.pop('SDL_VIDEODRIVER', None)
        env.pop('SDL_AUDIODRIVER', None)
        startup = subprocess.STARTUPINFO()
        startup.dwFlags |= subprocess.STARTF_USESHOWWINDOW
        startup.wShowWindow = SHOW
        proc = subprocess.Popen([str(self.course / 'tools/dosbox-x/dosbox-x.exe'), '-noconsole', '-conf', str(config)],
                                cwd=self.scratch, env=env, startupinfo=startup,
                                creationflags=subprocess.CREATE_NO_WINDOW,
                                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        try:
            proc.wait(timeout=timeout)
        except subprocess.TimeoutExpired:
            trc = self.scratch / (tag + '.TRC')
            steps = read(trc).split() if trc.exists() else []
            last = int(steps[-1]) if steps else -1
            cpu = None
            try:
                import psutil
                cpu = psutil.Process(proc.pid).cpu_percent(interval=3.0)
            except Exception as exc:          # diagnostics only
                cpu = repr(exc)
            print('%s timed out after step %d: %r; dosbox-x cpu %s%%' %
                  (tag, last, lines[last + 1] if last + 1 < len(lines) else None, cpu))
            keep = self.course / 'tmp' / ('YJHANG_' + tag)
            shutil.rmtree(keep, ignore_errors=True)
            shutil.copytree(self.scratch, keep)
            proc.kill()
            proc.wait()
            return False
        return marker.exists()

    def out(self, name):
        return read(self.scratch / name)

    def run_retry(self, tag, lines, timeout, tries=3):
        """DOSBox-X AUTOTYPE sometimes freezes the emulator even with no
        resident program installed (logs/压力对照.md), so a run that times
        out is repeated.  The number of attempts is kept in ATTEMPTS."""
        for n in range(1, tries + 1):
            if self.run(tag, lines, timeout=timeout):
                ATTEMPTS[tag] = n
                return True
            print('%s attempt %d did not finish; retrying' % (tag, n))
        ATTEMPTS[tag] = tries
        return False


def build(dos, logs):
    for p in list((HERE / 'src').iterdir()) + [HERE / 'tests' / (m + '.ASM') for m in TEST_MODULES]:
        if p.suffix.upper() in ('.ASM', '.INC') and p.exists():
            dos_text(dos.work / p.name.upper(), p.read_text(encoding='ascii'))
    lines = []
    for m in MODULES + TEST_MODULES:
        lines += ['masm %s.ASM,%s.OBJ,%s.LST; > d:\\tests\\yj\\%s.LOG' % (m, m, m, m), 'if errorlevel 1 goto fail']
    lines += ['link %s,YIJIAN.EXE,YIJIAN.MAP /MAP; > d:\\tests\\yj\\LINK.LOG' % '+'.join(MODULES),
              'if errorlevel 1 goto fail',
              'link YJPERFT+YJRULE+YJAI,YJPERFT.EXE,YJPERFT.MAP /MAP; > d:\\tests\\yj\\LINKP.LOG',
              'if errorlevel 1 goto fail',
              'link TWAIT; > d:\\tests\\yj\\LINKT.LOG', 'if errorlevel 1 goto fail',
              'link HOOK1C; > d:\\tests\\yj\\LINKH.LOG', 'if errorlevel 1 goto fail']
    ok = dos.run('BUILD', lines)
    report = {}
    for m in MODULES + TEST_MODULES:
        log = dos.scratch / (m + '.LOG')
        text = read(log) if log.exists() else ''
        report[m] = bool(re.search(r'\b0\s+Warning Errors', text) and re.search(r'\b0\s+Severe\s+Errors', text))
        if not report[m] and text:
            print('----', m)
            print('\n'.join(l for l in text.splitlines() if 'rror' in l or 'arning' in l))
    for name in ('LINK.LOG', 'LINKP.LOG', 'LINKT.LOG', 'LINKH.LOG'):
        log = dos.scratch / name
        text = read(log) if log.exists() else 'missing'
        report[name] = not re.search(r'\b(error|warning)\b', text, re.I) and log.exists()
        if not report[name]:
            print('----', name)
            print(text)
    if not ok or not all(report.values()):
        raise SystemExit('build failed: %s' % report)
    logs.mkdir(exist_ok=True)
    for m in MODULES:
        shutil.copyfile(dos.scratch / (m + '.LOG'), logs / (m + '.LOG'))
        shutil.copyfile(dos.work / (m + '.LST'), logs / (m + '.LST'))
    for name in ('LINK.LOG',):
        shutil.copyfile(dos.scratch / name, logs / name)
    shutil.copyfile(dos.work / 'YIJIAN.MAP', logs / 'YIJIAN.MAP')
    (HERE / 'bin').mkdir(exist_ok=True)
    shutil.copyfile(dos.work / 'YIJIAN.EXE', HERE / 'bin/YIJIAN.EXE')
    return report


NAMED_POSITIONS = [
    ('opening', xqref.START_FEN),
    ('horse_leg', '3k5/9/9/9/9/9/9/2P6/2N6/4K4 w'),        # c2 blocks the horse
    ('elephant_eye', '3k5/9/9/9/9/9/9/9/3A5/2B1K4 w'),     # d1 blocks c0-e2
    ('cannon_screen', '4k4/9/4r4/9/4p4/9/9/4C4/9/3K5 w'),  # captures e7 over e5
    ('flying_general', '4k4/9/9/9/9/4R4/9/9/9/4K4 w'),     # the rook is pinned
    ('in_check', '3k5/9/9/9/9/9/9/9/9/r3K4 w'),            # rook checks along rank 0
    ('checkmate', '3k5/3R5/3R5/9/9/9/9/9/9/4K4 b'),
    ('stalemate', '3k5/R8/9/9/9/9/9/9/9/4K4 b'),           # kun bi
    ('two_cannons', '4k4/9/9/9/9/9/4C4/9/4C4/3K5 w'),      # qian pao / hou pao
    ('three_pawns', '3k5/4P4/4P4/4P4/9/9/9/9/9/5K3 w'),    # qian / zhong / hou
    ('four_pawns', '3k5/9/4P4/4P4/4P4/4P4/9/9/9/5K3 w'),
    ('black_pawns', '4k4/9/9/9/9/4p4/4p4/9/9/3K5 b'),
    ('black_horses', '3k5/9/9/9/4n4/9/4n4/9/9/5K3 b'),
    ('black_rooks', '3k5/9/4r4/9/4r4/9/9/9/9/3K5 b'),      # front / back rook for Black
]
STATUS_CODE = {'play': 0, 'check': 1, 'mate': 2, 'stalemate': 3}


def rule_cases(seed=20261207, games=4, snapshots=(6, 12, 20, 30, 44, 60, 80)):
    """Named rule positions plus positions from seeded random games."""
    cases = list(NAMED_POSITIONS)
    rnd = random.Random(seed)
    for g in range(games):
        board, side = xqref.parse_fen(xqref.START_FEN)
        for ply in range(1, max(snapshots) + 1):
            moves = xqref.legal_moves(board, side)
            if not moves:
                break
            xqref.make(board, rnd.choice(moves))
            side = 'b' if side == 'r' else 'r'
            if ply in snapshots:
                cases.append(('game%d_ply%d' % (g + 1, ply), xqref.to_fen(board, side)))
    return cases


def glyph_codes():
    sys.path.insert(0, str(HERE / 'tests'))
    import make_font
    return {ch: 0x80 + i for i, (_, ch) in enumerate(make_font.GLYPHS)}


def rules(dos, logs):
    cases = rule_cases()
    codes = glyph_codes()
    deep = {'opening': 3, 'game1_ply20': 3, 'game2_ply30': 3, 'cannon_screen': 3}
    lines, expected_perft = [], []
    for name, fen in cases:
        lines.append('L ' + fen)
        depths = [1, 2] + ([3] if name in deep else [])
        for d in depths:
            lines.append('P %d %s' % (d, fen))
            board, side = xqref.parse_fen(fen)
            expected_perft.append((name, d, xqref.perft(board, side, d)))
    dos_text(dos.scratch / 'RULES.IN', '\n'.join(lines) + '\n')
    ok = dos.run('RULES', ['YJPERFT < d:\\tests\\yj\\RULES.IN > d:\\tests\\yj\\RULES.OUT'], timeout=600, fast=True)
    out = dos.out('RULES.OUT').splitlines()
    shutil.copyfile(dos.scratch / 'RULES.IN', logs / 'RULES.IN')
    shutil.copyfile(dos.scratch / 'RULES.OUT', logs / 'RULES.OUT')
    checks, rows, pos = {'driver_finished': ok}, [], 0

    def take():
        nonlocal pos
        pos += 1
        return out[pos - 1] if pos - 1 < len(out) else ''
    perft_iter = iter(expected_perft)
    for name, fen in cases:
        board, side = xqref.parse_fen(fen)
        fen_line = take()
        status_line = take()
        moves_line = take()
        legal = xqref.legal_moves(board, side)
        expect_status = STATUS_CODE[xqref.status(board, side)]
        got_moves, notes_ok = {}, True
        n = int(moves_line.split()[1]) if moves_line.startswith('MOVES ') else -1
        for _ in range(max(n, 0)):
            parts = take().split()
            got_moves[parts[0]] = [int(x, 16) for x in parts[1:]]
        end_line = take()
        for mv in legal:
            want = [codes.get(c, ord(c)) for c in xqref.chinese(board, mv)]
            if got_moves.get(xqref.iccs(mv)) != want:
                notes_ok = False
        case_ok = {
            'fen': fen_line == 'FEN ' + xqref.to_fen(board, side),
            'status': status_line == 'STATUS %d' % expect_status,
            'moves': set(got_moves) == {xqref.iccs(m) for m in legal} and n == len(legal),
            'notation': notes_ok,
            'end': end_line == 'END',
        }
        perfts = []
        while True:
            line = out[pos] if pos < len(out) else ''
            if not line.startswith('PERFT '):
                break
            pos += 1
            ename, depth, nodes = next(perft_iter)
            got = line.split()
            perfts.append({'depth': depth, 'expected': nodes, 'got': int(got[2])})
            case_ok['perft%d' % depth] = (ename == name and int(got[1]) == depth and int(got[2]) == nodes)
        rows.append({'name': name, 'fen': fen, 'status': expect_status, 'legal_moves': len(legal),
                     'perft': perfts, 'checks': case_ok})
        for k, v in case_ok.items():
            checks['%s.%s' % (name, k)] = v
    special = {   # rule facts that the named positions are meant to show
        'horse_leg_blocked': 'c1d3' not in {xqref.iccs(m) for m in xqref.legal_moves(*xqref.parse_fen(NAMED_POSITIONS[1][1]))},
        'elephant_eye_blocked': 'c0e2' not in {xqref.iccs(m) for m in xqref.legal_moves(*xqref.parse_fen(NAMED_POSITIONS[2][1]))},
        'cannon_jumps_screen': 'e2e7' in {xqref.iccs(m) for m in xqref.legal_moves(*xqref.parse_fen(NAMED_POSITIONS[3][1]))},
        'flying_general_pins_rook': not any(m[1] == 4 and m[3] == 4 and m[2] != 4 for m in
                                            xqref.legal_moves(*xqref.parse_fen(NAMED_POSITIONS[4][1]))),
        'check_detected': xqref.status(*xqref.parse_fen(NAMED_POSITIONS[5][1])) == 'check',
        'checkmate_detected': xqref.status(*xqref.parse_fen(NAMED_POSITIONS[6][1])) == 'mate',
        'stalemate_detected': xqref.status(*xqref.parse_fen(NAMED_POSITIONS[7][1])) == 'stalemate',
    }
    checks.update({'fact.' + k: v for k, v in special.items()})
    (logs / '规则对照.json').write_text(json.dumps(rows, ensure_ascii=False, indent=1), encoding='utf-8')
    return checks


# ----------------------------------------------------------------------
# Computer opponent
# ----------------------------------------------------------------------

AI_POSITIONS = [
    ('free_horse', '3k5/9/9/9/2n6/9/9/2R6/9/5K3 w'),           # nothing guards the horse
    ('mate_or_horse', '3k5/9/9/9/2n6/9/9/2R6/9/4K4 w'),        # the king on e0 also makes c2d2 a forced mate
    ('defended_cannon', '2r1k4/9/9/2c6/9/9/9/2R6/9/3K5 w'),     # bait: the rook on c9 takes back
    ('mate_in_one', '3k5/R8/1R5n1/8p/9/9/9/9/9/4K4 w'),         # b7b9 / b7d7 mate; b7h7 takes a horse
    ('stop_mate', '3k5/R8/1R5n1/7r1/9/9/9/9/9/4K4 b'),         # countercheck or Red mates next
]
AI_NODE_CAP = 10000                       # NODE_CAP in YJAI.ASM
LEVEL_NAME = {0: 'beginner', 1: 'intermediate'}


def parse_move(mv):
    return ord(mv[0]) - 97, int(mv[1]), ord(mv[2]) - 97, int(mv[3])


def ai_cases():
    """Opening, the tactical positions and every other position of the
    seeded random games used for the rules engine."""
    games = [c for c in rule_cases() if c[0].startswith('game')]
    return [('opening', xqref.START_FEN)] + AI_POSITIONS + games[::2]


def ai(dos, logs):
    """The 8086 search against the reference search of tests/xqai.py.  Runs
    at the course CPU speed (cycles=10000), so the timer ticks it reports
    are what a player waits."""
    cases = ai_cases()
    lines = []
    for i, (name, fen) in enumerate(cases):
        for level in (0, 1):
            lines.append('A %d %d %s' % (level, 1000 + i, fen))
    quiet_mate = '3k5/2R6/9/9/2N6/2p6/9/9/9/4K4 w'
    deep_cases = cases + [('quiet_mate', quiet_mate)]
    for i, (_, fen) in enumerate(deep_cases):
        lines.append('A 2 %d %s' % (1000 + i, fen))
    for level in (0, 0, 1, 1):               # the same seed twice: the same choice
        lines.append('A %d 4242 %s' % (level, xqref.START_FEN))
    for seed in range(1, 9):                 # other seeds: other equal moves
        lines.append('A 0 %d %s' % (seed, xqref.START_FEN))
    games = [(0, 1, 501), (1, 0, 502)]       # (Red's level, Black's level, seed)
    for red, black, seed in games:
        lines.append('G %d %d %d 200 %s' % (red, black, seed, xqref.START_FEN))
    dos_text(dos.scratch / 'AI.IN', '\n'.join(lines) + '\n')
    ok = dos.run('AI', ['YJPERFT < d:\\tests\\yj\\AI.IN > d:\\tests\\yj\\AI.OUT'], timeout=600)
    out = dos.out('AI.OUT').splitlines()
    shutil.copyfile(dos.scratch / 'AI.IN', logs / 'AI.IN')
    shutil.copyfile(dos.scratch / 'AI.OUT', logs / 'AI.OUT')
    checks, rows, pos = {'driver_finished': ok}, [], 0
    ticks = {0: [], 1: []}
    nodes = {0: [], 1: []}
    chosen = {}

    def take():
        nonlocal pos
        pos += 1
        return out[pos - 1] if pos - 1 < len(out) else ''
    for name, fen in cases:
        board, side = xqref.parse_fen(fen)
        for level in (0, 1):
            parts = take().split()
            top, best = xqai.best_moves(board, side, level)
            got = parts[1] if len(parts) == 5 and parts[0] == 'AI' else None
            score = int(parts[2]) if got else None
            if got:
                nodes[level].append(int(parts[3]))
                ticks[level].append(int(parts[4]))
            chosen[(name, level)] = got
            case = {'move_among_best': got in best, 'score_is_best': score == top,
                    'under_node_cap': got is not None and int(parts[3]) < AI_NODE_CAP}
            rows.append({'name': name, 'fen': fen, 'level': level, 'move': got, 'score': score,
                         'nodes': int(parts[3]) if got else None, 'ticks': int(parts[4]) if got else None,
                         'best_score': top, 'best_moves': sorted(best), 'checks': case})
            for k, v in case.items():
                checks['%s.%s.%s' % (name, LEVEL_NAME[level], k)] = v
    advanced = []
    for i, (name, fen) in enumerate(deep_cases):
        b, side = xqref.parse_fen(fen)
        tag, move, score, count, elapsed = take().split()
        score, count, elapsed = int(score), int(count), int(elapsed)
        valid = tag == 'AI' and move in {xqref.iccs(m) for m in xqref.legal_moves(b, side)}
        checks['advanced.' + name + '.legal'] = valid
        checks['advanced.' + name + '.budget'] = 0 < count <= AI_NODE_CAP
        if count == AI_NODE_CAP:
            shallow = rows[2 * i + 1]
            checks['advanced.' + name + '.fallback'] = (move, score) == (shallow['move'], shallow['score'])
        if name in ('free_horse', 'defended_cannon', 'stop_mate', 'quiet_mate'):
            top, best = xqai.best_moves(b, side, 2)
            checks['advanced.' + name + '.exact'] = score == top and move in best
        if name == 'quiet_mate':
            checks['advanced.forced_win'] = score == xqai.MATE - 3 and xqai.best_moves(b, side, 1)[0] < score
        advanced.append(dict(name=name, fen=fen, move=move, score=score, nodes=count, ticks=elapsed))
    print('advanced: %d positions, mean %.1f ticks, max %d, %d budget stops' % (
        len(advanced), sum(r['ticks'] for r in advanced) / len(advanced),
        max(r['ticks'] for r in advanced), sum(r['nodes'] == AI_NODE_CAP for r in advanced)))
    again = [take() for _ in range(4)]       # move, score and nodes agree in each pair
    checks['same_seed_same_choice'] = (all(len(a.split()) == 5 for a in again) and
                                       again[0].split()[:4] == again[1].split()[:4] and
                                       again[2].split()[:4] == again[3].split()[:4])
    seeded = [take().split() for _ in range(8)]
    checks['other_seeds_other_equal_moves'] = len({p[1] for p in seeded if len(p) == 5}) >= 2
    # tactical facts the positions are there to show
    facts = {
        'beginner_takes_a_free_horse': chosen[('free_horse', 0)] == 'c2c5',
        'intermediate_prefers_forced_mate_to_horse': chosen[('mate_or_horse', 1)] == 'c2d2',
        'beginner_avoids_the_bait': chosen[('defended_cannon', 0)] not in (None, 'c2c6'),
        'intermediate_sees_the_rook_take_back': chosen[('defended_cannon', 1)] not in (None, 'c2c6'),
        'beginner_finds_the_mate': chosen[('mate_in_one', 0)] in ('b7b9', 'b7d7'),
        'beginner_develops_instead_of_sacrificing': chosen[('opening', 0)] in ('b0c2', 'h0g2'),
        'intermediate_prevents_mate': chosen[('stop_mate', 1)] in ('h6h0', 'h6e6'),
        'intermediate_finds_the_mate': chosen[('mate_in_one', 1)] in ('b7b9', 'b7d7'),
        'intermediate_opens_with_a_horse': chosen[('opening', 1)] in ('b0c2', 'h0g2'),
    }
    checks.update({'fact.' + k: v for k, v in facts.items()})
    # whole games of the computer against itself
    game_rows = []
    for red, black, seed in games:
        board, side = xqref.parse_fen(xqref.START_FEN)
        legal_all, best_all, moves = True, True, []
        end = None
        while True:
            line = take()
            if line.startswith('GEND'):
                end = line.split()
                break
            parts = line.split()
            if len(parts) != 4 or parts[0] != 'GM':
                legal_all = False
                break
            mv = parse_move(parts[1])
            level = red if side == 'r' else black
            if mv not in xqref.legal_moves(board, side):
                legal_all = False
                break
            # every move of the beginner, every fourth of the intermediate
            if level == 0 or len(moves) % 4 == 0:
                top, best = xqai.best_moves(board, side, level)
                if parts[1] not in best or int(parts[2]) != top:
                    best_all = False
            moves.append(parts[1])
            nodes[level].append(int(parts[3]))
            xqref.make(board, mv)
            side = 'b' if side == 'r' else 'r'
        status = xqref.status(board, side)
        tag = 'game_%s_vs_%s' % (LEVEL_NAME[red], LEVEL_NAME[black])
        finished = end is not None and int(end[1]) == len(moves) and int(end[2]) == STATUS_CODE[status]
        over = status in ('mate', 'stalemate')
        winner = ('Black' if side == 'r' else 'Red') if over else None
        checks[tag + '.all_moves_legal'] = legal_all
        checks[tag + '.moves_among_best'] = best_all
        checks[tag + '.end_status_agrees'] = finished
        checks[tag + '.played_to_the_end'] = over
        game_rows.append({'red': LEVEL_NAME[red], 'black': LEVEL_NAME[black], 'seed': seed, 'plies': len(moves),
                          'result': status, 'winner': winner, 'moves': moves})
    summary = {lv: {'positions': len(ticks[lv]), 'mean_ticks': sum(ticks[lv]) / max(len(ticks[lv]), 1),
                    'max_ticks': max(ticks[lv] or [0]), 'mean_nodes': sum(nodes[lv]) / max(len(nodes[lv]), 1),
                    'max_nodes': max(nodes[lv] or [0])} for lv in (0, 1)}
    for lv in (0, 1):
        print('ai %s: %d positions, %.1f ticks (%.0f ms) on average, at most %d; nodes %.0f on average, at most %d' % (
            LEVEL_NAME[lv], summary[lv]['positions'], summary[lv]['mean_ticks'],
            summary[lv]['mean_ticks'] * 54.9, summary[lv]['max_ticks'], summary[lv]['mean_nodes'],
            summary[lv]['max_nodes']))
    # Play a second pair at maximum emulator speed. Keep their timings
    # separate from the fixed-speed benchmark above. Replay every ply in Python.
    matches = [(2, 1, 501), (1, 2, 502)]
    dos_text(dos.scratch / 'DEEP.IN', ''.join(
        'G %d %d %d 140 %s\n' % (*pair, xqref.START_FEN) for pair in matches))
    checks['advanced.matches_finished'] = dos.run(
        'DEEP', [r'YJPERFT < d:\tests\yj\DEEP.IN > d:\tests\yj\DEEP.OUT'], fast=True, timeout=240)
    shutil.copyfile(dos.scratch / 'DEEP.IN', logs / 'DEEP.IN')     # the samples come from here
    shutil.copyfile(dos.scratch / 'DEEP.OUT', logs / 'DEEP.OUT')   # (tests/make_samples.py)
    stream = iter(dos.out('DEEP.OUT').splitlines())
    for red, black, seed in matches:
        board, side = xqref.parse_fen(xqref.START_FEN)
        moves, seen = [], {}
        tag = 'advanced.as_' + ('red' if red == 2 else 'black')
        valid = True
        end = []
        for line in stream:
            parts = line.split()
            if parts[0] == 'GEND':
                end = parts
                break
            move = parse_move(parts[1])
            if parts[0] != 'GM' or move not in xqref.legal_moves(board, side):
                valid = False
                break
            moves.append(parts[1])
            xqref.make(board, move)
            side = 'b' if side == 'r' else 'r'
            fen = xqref.to_fen(board, side)
            seen[fen] = seen.get(fen, 0) + 1
        status = xqref.status(board, side)
        checks[tag + '.legal'] = valid and bool(moves)
        checks[tag + '.status'] = (end == ['GEND', str(len(moves)), str(STATUS_CODE[status])]
                                   and (len(moves) == 140 or status in ('mate', 'stalemate')))
        # In the old Red game the same 8-ply loop persisted to move 140.
        checks[tag + '.no_persistent_loop'] = max(seen.values(), default=0) <= 3
        winner = ('Black' if side == 'r' else 'Red') if status in ('mate', 'stalemate') else None
        game_rows.append(dict(red='advanced' if red == 2 else 'intermediate',
                              black='advanced' if black == 2 else 'intermediate',
                              seed=seed, plies=len(moves), result=status, winner=winner,
                              moves=moves, limit=140, max_occurrences=max(seen.values(), default=0)))
    for g in game_rows:
        print('game %s (Red) vs %s (Black): %d plies, %s, winner %s' % (g['red'], g['black'], g['plies'],
                                                                     g['result'], g['winner']))
    matches = level_matches(dos, checks)
    puzzles = endgame_proofs(checks)
    (logs / '人机对照.json').write_text(json.dumps({'positions': rows, 'advanced': advanced, 'games': game_rows, 'timing': summary,
                                                  'repeat': again, 'seeds': [' '.join(p) for p in seeded],
                                                  'matches': matches, 'endgames': puzzles},
                                                 ensure_ascii=False, indent=1), encoding='utf-8')
    return checks


def endgame_proofs(checks):
    """Every endgame level: a forced win in exactly its limit (no quicker one),
    with the stored solution among the winning first moves; the menu has one
    line per level and src/YJPUZZLE.INC is what tests/xqpuzzle.py writes."""
    rows = []
    for i, (fen, n, sol, game, title, note) in enumerate(xqpuzzle.LEVELS, 1):
        ok, why, first = xqpuzzle.check_level(fen, n)
        names = sorted(xqref.iccs(m) for m in first)
        checks['endgame.level%d.proven' % i] = ok and sol in names
        rows.append({'level': i, 'name': title, 'fen': fen, 'red_moves': n, 'solution': sol,
                     'winning_first_moves': names, 'game': game, 'why_the_name': note, 'problem': why})
    lines = re.search(r'^PZ_LINES\s+EQU\s+(\d+)', (HERE / 'src/YJPZLIST.INC').read_text(encoding='ascii'), re.M)
    checks['endgame.menu_lines_match'] = lines is not None and int(lines.group(1)) == len(xqpuzzle.LEVELS)
    inc = HERE / 'src/YJPUZZLE.INC'
    before = inc.read_bytes()
    xqpuzzle.write_include()
    checks['endgame.include_up_to_date'] = inc.read_bytes() == before
    inc.write_bytes(before)
    return rows


def level_matches(dos, checks):
    """One game shows little about strength.  Each pair of neighbouring
    levels plays 8 seeds with both colours (16 games, at most 200 plies,
    maximum emulator speed); the higher level must win more games than the
    lower one.  Every move is replayed in Python; a perpetual-check loss
    (status 4 or 5, judged by YJRULE.ASM) counts for the other side."""
    names = {0: 'beginner', 1: 'intermediate', 2: 'advanced'}
    games = [(r, b, seed) for lo, hi in ((0, 1), (1, 2)) for seed in range(601, 609)
             for r, b in ((lo, hi), (hi, lo))]
    dos_text(dos.scratch / 'MATCH.IN', ''.join('G %d %d %d 200 %s\n' % (r, b, s, xqref.START_FEN)
                                              for r, b, s in games))
    checks['match.finished'] = dos.run(
        'MATCH', [r'YJPERFT < d:\tests\yj\MATCH.IN > d:\tests\yj\MATCH.OUT'], fast=True, timeout=900)
    stream = iter(dos.out('MATCH.OUT').splitlines())
    tally = {}
    legal_all = statuses_agree = True
    rows = []
    for red, black, seed in games:
        board, side = xqref.parse_fen(xqref.START_FEN)
        plies, end = 0, []
        for line in stream:
            parts = line.split()
            if parts and parts[0] == 'GEND':
                end = parts
                break
            if len(parts) != 4 or parts[0] != 'GM' or parse_move(parts[1]) not in xqref.legal_moves(board, side):
                legal_all = False
                break
            xqref.make(board, parse_move(parts[1]))
            side = 'b' if side == 'r' else 'r'
            plies += 1
        code = int(end[2]) if len(end) == 3 else -1
        status = xqref.status(board, side)
        if code in (4, 5):                   # Python has no repetition rule: trust the 8086 judge
            winner = black if code == 4 else red
        else:
            statuses_agree &= code == STATUS_CODE[status] and int(end[1]) == plies
            winner = (black if side == 'r' else red) if status in ('mate', 'stalemate') else None
        key = '%s_over_%s' % (names[max(red, black)], names[min(red, black)])
        t = tally.setdefault(key, {'higher': 0, 'lower': 0, 'unfinished': 0})
        t['unfinished' if winner is None else 'higher' if winner == max(red, black) else 'lower'] += 1
        rows.append({'red': names[red], 'black': names[black], 'seed': seed, 'plies': plies, 'status': code,
                     'winner': names.get(winner)})
    checks['match.all_moves_legal'] = legal_all
    checks['match.end_status_agrees'] = statuses_agree
    for key, t in tally.items():
        checks['match.' + key] = t['higher'] > t['lower']
        print('match %s: %d won, %d lost, %d unfinished' % (key.replace('_over_', ' vs '), t['higher'],
                                                             t['lower'], t['unfinished']))
    return {'tally': tally, 'games': rows}


# ----------------------------------------------------------------------
# Resident program
# ----------------------------------------------------------------------

KEY = {'up': 0x48, 'down': 0x50, 'left': 0x4B, 'right': 0x4D, 'enter': 0x1C, 'space': 0x39,
       'esc': 0x01, 'u': 0x16, 'n': 0x31, 'm': 0x32, 't': 0x14, 'r': 0x13, 'f12': 0x58, 'backspace': 0x0E}
PIECE_CODE = {'k': 1, 'a': 2, 'b': 3, 'n': 4, 'r': 5, 'c': 6, 'p': 7}
DUMP_RE = re.compile(r'^([0-9A-F]{4}):([0-9A-F]{4})  (.*)$')


def sq(name):
    return (int(name[1]) + 2) * 16 + ord(name[0]) - ord('a') + 2


def sq_name(s):
    return 'abcdefghi'[s % 16 - 2] + str(s // 16 - 2)


def board_bytes(board):
    out = {}
    for r in range(10):
        for f in range(9):
            ch = board[r][f]
            out[(r + 2) * 16 + f + 2] = 0 if ch == '.' else PIECE_CODE[ch.lower()] | (0 if ch.isupper() else 8)
    return out


def map_symbols(path):
    syms = {}
    for m in re.finditer(r'^\s*0000:([0-9A-F]{4})\s+(\w+)\s*$', read(path), re.M):
        syms[m.group(2)] = int(m.group(1), 16)
    return syms


def debug_blocks(text):
    """Split redirected DEBUG output into (command, response lines)."""
    blocks = []
    for ln in text.splitlines():
        if ln.startswith('-'):
            blocks.append([ln[1:].strip(), []])
        elif blocks:
            blocks[-1][1].append(ln)
    return blocks


def parse_dump(lines):
    mem = {}
    for ln in lines:
        m = DUMP_RE.match(ln)
        if not m:
            continue
        base = int(m.group(2), 16) & ~15
        body = m.group(3)
        for k in range(16):
            s = body[3 * k:3 * k + 2]
            if re.fullmatch('[0-9A-F]{2}', s):
                mem[base + k] = int(s, 16)
    return mem


class ApiScript:
    """DEBUG script that calls the resident far API (found via INT 09H)."""

    def __init__(self, syms):
        self.s = syms
        self.lines = ['a 100', 'push cs', 'pop es', 'xor ax,ax', 'mov ds,ax', 'mov ax,[0026]',
                      'push cs', 'pop ds', 'push ax', 'mov ax,%04X' % syms['RES_API'], 'push ax',
                      'mov bp,sp', 'mov ax,cx', 'call far [bp]', 'mov es,[bp+2]', 'add sp,4', 'int 3', '']
        self.snaps = []
        self.cursor = sq('h2')

    def call(self, ah, al=0):
        self.lines += ['r cx', '%04X' % (ah << 8 | al), 'g=100']

    def key(self, name):
        self.call(1, KEY[name])
        self.call(1, KEY[name] | 0x80)

    def keys(self, *names):
        for n in names:
            self.key(n)

    def goto(self, target):
        """Arrow keys from the tracked cursor square to `target` (ICCS)."""
        t = sq(target)
        df, dr = t % 16 - self.cursor % 16, t // 16 - self.cursor // 16
        self.keys(*(['right'] * df if df > 0 else ['left'] * -df))
        self.keys(*(['up'] * dr if dr > 0 else ['down'] * -dr))
        self.cursor = t

    def move(self, mv):
        self.goto(mv[:2])
        self.key('enter')
        self.goto(mv[2:])
        self.key('enter')

    def load_fen(self, fen):
        self.lines += ['e 200 "%s" 0' % fen, 'r di', '0200']
        self.call(3)

    def snap(self, tag, expect):
        lo, hi = self.s['VISIBLE'], self.s['SND_PTR'] + 2
        self.lines += ['d es:%X l %X' % (lo, hi - lo), 'd es:%X l E0' % self.s['BOARD'],
                       'd es:%X l 5' % self.s['SIDE'], 'd 40:49 l 1',
                       'd es:%X l 4' % self.s['MOUSE_OK'], 'd es:%X l 8' % self.s['SCREEN'],
                       'd es:%X l 3' % self.s['AI_LEVEL']]
        self.snaps.append((tag, expect))

    def computer(self, level, side, seed):
        """Far API AH = 5: the position on the board against the computer."""
        self.lines += ['r bx', '%04X' % side, 'r dx', '%04X' % seed]
        self.call(5, level)

    def hold_computer(self, ticks=0x60):
        """Make the computer wait longer (about 5 s) before its move, so the
        next few keys surely arrive on its turn."""
        self.lines.append('e es:%X %X' % (self.s['AI_WAIT'], ticks))

    def wait_stub(self):
        """Routine at 3E0H: wait until the BIOS tick count has changed 18
        times (about a second), with interrupts on, so the timer handler runs."""
        self.stub(0x3E0, 'push ds', 'mov ax,40', 'mov ds,ax', 'mov cx,12', 'mov bx,[6c]', 'cmp bx,[6c]',
                  'je 3ed', 'loop 3e9', 'pop ds')

    def wait(self):
        self.lines.append('g=3E0')

    def stub(self, addr, *code):
        """Assemble a small routine at `addr` (ends with INT 3)."""
        self.lines += ['a %X' % addr, *code, 'int 3', '']

    def mouse_stub(self):
        """Routine at 180H: far call to MOUSE_EVENT exactly as the driver
        calls it, AX = event bits (taken from BX), CX = x, DX = y."""
        self.stub(0x180, 'xor ax,ax', 'mov ds,ax', 'mov ax,[0026]', 'push cs', 'pop ds', 'push ax',
                  'mov ax,%04X' % self.s['MOUSE_EVENT'], 'push ax', 'mov bp,sp', 'mov ax,bx',
                  'call far [bp]', 'mov es,[bp+2]', 'add sp,4')

    def mouse(self, events, px, py):
        """Mouse event at pixel (px, py) of mode 13H (the driver counts x twice)."""
        self.lines += ['r bx', '%04X' % events, 'r cx', '%04X' % (2 * px), 'r dx', '%04X' % py, 'g=180']

    def click(self, px, py):
        self.mouse(2, px, py)

    def save(self, name, vga=True):
        self.lines += ['n d:\\tests\\yj\\%s' % name, 'r bx', '0', 'r cx', 'FA00' if vga else 'FA0',
                       'w %s' % ('a000:0' if vga else 'b800:0')]


def scenario_checks(syms, script, out_text, checks, rows, prefix):
    """Compare every snapshot of `script` (an ApiScript run through DEBUG,
    output `out_text`) with what it expects; add the results to `checks`."""
    dumps = {'ui': [], 'board': [], 'side': [], 'mode': [], 'mouse': [], 'menu': [], 'ai': []}
    for cmd, resp in debug_blocks(out_text):
        if cmd == 'd es:%X l 3' % syms['AI_LEVEL']:
            dumps['ai'].append(parse_dump(resp))
        if cmd.startswith('d es:%X l' % syms['VISIBLE']):
            dumps['ui'].append(parse_dump(resp))
        elif cmd.startswith('d es:%X l E0' % syms['BOARD']):
            dumps['board'].append(parse_dump(resp))
        elif cmd.startswith('d es:%X l 5' % syms['SIDE']):
            dumps['side'].append(parse_dump(resp))
        elif cmd == 'd 40:49 l 1':
            dumps['mode'].append(parse_dump(resp))
        elif cmd == 'd es:%X l 4' % syms['MOUSE_OK']:
            dumps['mouse'].append(parse_dump(resp))
        elif cmd == 'd es:%X l 8' % syms['SCREEN']:
            dumps['menu'].append(parse_dump(resp))
    codes = glyph_codes()
    seen = {}
    for i, (tag, want) in enumerate(script.snaps):
        try:
            ui, bd, sd, md, mo, mn, ad = (dumps['ui'][i], dumps['board'][i], dumps['side'][i], dumps['mode'][i],
                                          dumps['mouse'][i], dumps['menu'][i], dumps['ai'][i])
        except IndexError:
            checks['%s.%s.dumped' % (prefix, tag)] = False
            continue

        def u(name, size=1):
            off = syms[name]
            return ui[off] if size == 1 else ui[off] | ui[off + 1] << 8
        got = {'visible': u('VISIBLE'), 'busy': u('BUSY'), 'mode': md.get(0x49), 'sel': u('SEL_SQ'),
               'state': u('GAME_STATE'), 'check': u('CHECK_SQ'), 'confirm': u('CONFIRM_NEW'),
               'cursor': u('CUR_SQ'), 'last': (u('LAST_FROM'), u('LAST_TO')),
               'ply': sd[syms['SIDE'] + 3] | sd[syms['SIDE'] + 4] << 8,
               'hints': sorted(ui[syms['HINT_N'] + 1 + k] for k in range(u('HINT_N'))),
               'clock': (u('CLOCK', 2), ui[syms['CLOCK'] + 2] | ui[syms['CLOCK'] + 3] << 8),
               'mouse_ok': mo.get(syms['MOUSE_OK']), 'mouse_on': mo.get(syms['MOUSE_ON']),
               'hover': mo.get(syms['HOVER_BTN']),
               'sandbox': u('SANDBOX'), 'sb_start': u('SB_START', 2),
               'screen': mn.get(syms['SCREEN']), 'game_on': mn.get(syms['GAME_ON']),
               'game_mode': mn.get(syms['GAME_MODE']), 'list_sel': mn.get(syms['LIST_SEL']),
               'menu_msg': mn.get(syms['MENU_MSG']), 'menu_confirm': mn.get(syms['MENU_CONFIRM']),
               'ai_level': ad.get(syms['AI_LEVEL']), 'ai_side': ad.get(syms['AI_SIDE'])}
        seen[tag] = got
        note_bytes = []
        for k in range(8):
            v = ui[syms['NOTE_TXT'] + k]
            if v == 0:
                break
            note_bytes.append(v)
        row = {'step': tag, 'checks': {}}
        def fen_is(fen):
            fb, fs = xqref.parse_fen(fen)
            return (all(bd.get(syms['BOARD'] + k) == v for k, v in board_bytes(fb).items()) and
                    sd[syms['SIDE']] == (0 if fs == 'r' else 8))
        for key, val in want.items():
            if key == 'fen':
                ok = fen_is(val)
            elif key == 'fen_in':                            # one of these positions
                ok = any(fen_is(f) for f in val)
            elif key == 'over':                              # checkmate or stalemate
                ok = (got['state'] >= 2) == val
            elif key == 'clock':
                ok = all(t < 18 for t in got['clock'])      # reset; at most one tick since
            elif key == 'clock_as':                          # stood still since snapshot `val`
                ok = val in seen and got['clock'] == seen[val]['clock']
            elif key == 'clock_moved_from':                  # ran on since snapshot `val`
                ok = val in seen and got['clock'] != seen[val]['clock']
            elif key == 'red_clock_moved_from':
                ok = val in seen and got['clock'][0] > seen[val]['clock'][0]
            elif key == 'black_clock_as':
                ok = val in seen and got['clock'][1] == seen[val]['clock'][1]
            elif key == 'note':
                ok = note_bytes == [codes.get(c, ord(c)) for c in val]
            else:
                ok = got[key] == (list(val) if isinstance(val, list) else val)
            row['checks'][key] = ok
            checks['%s.%s.%s' % (prefix, tag, key)] = ok
        rows.append(row)


def leaves_no_reply(board, move):
    """True when Red's `move` leaves Black without a legal move."""
    cap = xqref.make(board, move)
    done = not xqref.legal_moves(board, 'b')
    xqref.unmake(board, move, cap)
    return done


def same_outside_clocks(a, b):
    """Two mode 13H screens are equal apart from the two clock fields."""
    clock_rows = set(range(24, 40)) | set(range(42, 58))   # BLACK_Y, RED_Y in YJDRAW.ASM
    return len(a) == len(b) == 64000 and all(
        a[y * 320:y * 320 + 320] == b[y * 320:y * 320 + 320] or
        (y in clock_rows and a[y * 320:y * 320 + 256] == b[y * 320:y * 320 + 256] and
         a[y * 320 + 296:y * 320 + 320] == b[y * 320 + 296:y * 320 + 320])
        for y in range(200))


def registers_after(out_text, command):
    """Register values DEBUG printed after each `command` (e.g. 'g=3C0')."""
    found = []
    for cmd, resp in debug_blocks(out_text):
        if cmd.lower() == command.lower():
            found.append(dict(re.findall(r'\b([A-Z]{2})=([0-9A-F]{4})\b', '\n'.join(resp))))
    return [{k: int(v, 16) for k, v in regs.items()} for regs in found]


def tsr(dos, logs, images):
    syms = map_symbols(dos.work / 'YIJIAN.MAP')
    sc = dos.scratch
    for f in sc.glob('*.BIN'):
        f.unlink()
    checks = {}

    y = 'd:\\tests\\yj\\'

    # ---------- run 1: the real keyboard path, through AUTOTYPE ----------
    # DOSBox-X AUTOTYPE loses keys and sometimes freezes, more often when any
    # program hooks the keyboard path (logs/压力对照.md).  So this round is a
    # smoke test that is repeated up to three times; every attempt and its
    # failed checks are kept in KEYBOARD_ROUNDS.
    def keyboard_round():
        checks = {}
        def text_capture(script, binname):
            dos_text(sc / script, '\n'.join([
                'n d:\\tests\\yj\\%s' % binname, 'r bx', '0', 'r cx', 'FA0', 'w b800:0',
                'd 40:49 l 1', 'd 40:50 l 2', 'd 40:1a l 24', 'i 61', 'q']) + '\n')
        for i in range(5):
            text_capture('SCR%d.IN' % i, 'TXT%d.BIN' % i)
        dos_text(sc / 'SHOT.IN', '\n'.join([
            'n d:\\tests\\yj\\KEYS1.BIN', 'r bx', '0', 'r cx', 'FA00', 'w a000:0',
            'd 40:49 l 1', 'd 40:1a l 24', 'q']) + '\n')
        dos_text(sc / 'KBUF.IN', 'd 40:1a l 24\nq\n')
        dos_text(sc / 'MODE.IN', 'd 40:49 l 1\nq\n')
        for f in sc.glob('MODE??.OUT'):
            f.unlink()
        dos_text(sc / 'VEC.IN', 'd 0:24 l 4\nd 0:70 l 4\nq\n')
        dos_text(sc / 'FONT.IN', '\n'.join(['a 100', 'mov ax,1130', 'mov bh,06', 'int 10', 'int 3', '',
                                            'g=100', 'n d:\\tests\\yj\\FONT.BIN', 'r bx', '0', 'r cx', '1000',
                                            'w es:bp', 'q']) + '\n')
        y = 'd:\\tests\\yj\\'
        run1 = [
            'cls',
            'debug < %sFONT.IN > %sFONT.OUT' % (y, y),
            'debug < %sVEC.IN > %sVEC0.OUT' % (y, y),
            'mem > %sMEM0.OUT' % y,
            'YIJIAN /? > %sHELP.OUT' % y, 'if errorlevel 1 goto fail',
            'YIJIAN /S > %sSTAT0.OUT' % y, 'if not errorlevel 1 goto fail', 'if errorlevel 2 goto fail',
            'YIJIAN /U > %sUN0.OUT' % y, 'if not errorlevel 1 goto fail', 'if errorlevel 2 goto fail',
            'YIJIAN /Q > %sBAD.OUT' % y, 'if not errorlevel 2 goto fail',
            'cls',
            'YIJIAN', 'if errorlevel 1 goto fail',
            'mem > %sMEM1.OUT' % y,
            'YIJIAN > %sAGAIN.OUT' % y, 'if not errorlevel 1 goto fail', 'if errorlevel 2 goto fail',
            'YIJIAN /S > %sSTAT1.OUT' % y,
            'debug < %sSCR0.IN > %sSCR0.OUT' % (y, y),
            'autotype -w 0.2 -p 0.1 a b c', 'TWAIT 20',
            'debug < %sKBUF.IN > %sKBUF1.OUT' % (y, y), 'TWAIT 0 F',
            # F12 opens the main menu; Enter (New game), Enter (Two players), then play
            'autotype -w 0.2 f12', 'TWAIT 14',
            'autotype -w 0.2 -p 0.15 enter enter', 'TWAIT 19',
            'autotype -w 0.2 -p 0.15 enter left left left enter', 'TWAIT 28',
            'debug < %sSHOT.IN > %sSHOT.OUT' % (y, y),
            'YIJIAN /S > %sSTAT2.OUT' % y,
            # Split the long navigation burst so DOSBox-X can drain its keyboard queue.
            'autotype -w 0.2 -p 0.15 right right right', 'TWAIT 20',
            'autotype -w 0.2 -p 0.15 up up up up', 'TWAIT 23',
            'autotype -w 0.2 -p 0.15 up up up enter', 'TWAIT 23',
            'autotype -w 0.2 -p 0.15 left down down enter', 'TWAIT 23',
            'YIJIAN /S > %sSTAT3.OUT' % y, 'TWAIT 40', 'YIJIAN /S > %sSTAT3B.OUT' % y,
            'autotype -w 0.2 f12', 'TWAIT 20',
            'debug < %sSCR1.IN > %sSCR1.OUT' % (y, y),
            'YIJIAN /S > %sSTAT4.OUT' % y, 'TWAIT 40', 'YIJIAN /S > %sSTAT4B.OUT' % y,
            'autotype -w 0.2 -p 0.1 x y', 'TWAIT 20',
            'debug < %sKBUF.IN > %sKBUF2.OUT' % (y, y), 'TWAIT 0 F',
            # five show/hide cycles, one F12 per AUTOTYPE, mode checked each time
            # (long AUTOTYPE bursts lose keys in DOSBox-X, see logs/压力对照.md)
            *[step for c in range(5) for step in (
                'autotype -w 0.1 f12', 'TWAIT 12', 'debug < %sMODE.IN > %sMODE%d1.OUT' % (y, y, c),
                'autotype -w 0.1 f12', 'TWAIT 12', 'debug < %sMODE.IN > %sMODE%d2.OUT' % (y, y, c))],
            'debug < %sSCR2.IN > %sSCR2.OUT' % (y, y),
            'YIJIAN /S > %sSTAT5.OUT' % y,
            'autotype -w 0.2 f12', 'TWAIT 20',
            'YIJIAN /U > %sUN1.OUT' % y, 'if errorlevel 1 goto fail',
            'debug < %sSCR3.IN > %sSCR3.OUT' % (y, y),
            'debug < %sVEC.IN > %sVEC1.OUT' % (y, y),
            'mem > %sMEM2.OUT' % y,
            'YIJIAN /S > %sSTAT6.OUT' % y, 'if not errorlevel 1 goto fail',
            'YIJIAN > nul', 'HOOK1C',
            'YIJIAN /U > %sUN2.OUT' % y, 'if not errorlevel 2 goto fail',
            'YIJIAN /S > %sSTAT7.OUT' % y, 'if errorlevel 1 goto fail',
        ]
        waits = 0
        for i, ln in enumerate(run1):
            if ln.startswith('TWAIT'):
                run1[i] = '%s > %sTW%02d.OUT' % (ln, y, waits)
                waits += 1
        for f in sc.glob('TW*.OUT'):
            f.unlink()
        checks['run1_finished'] = dos.run_retry('T1', run1, timeout=75)
        stalls = [read(f).strip() for f in sorted(sc.glob('TW*.OUT')) if 'STALL' in read(f)]
        for s in stalls:
            print('timer stall:', s)
        checks['timer_never_stalled'] = not stalls

        def stat(name):
            p = sc / name
            return read(p) if p.exists() else ''

        def field(text, key):
            m = re.search(r'^%s\s*: (.*)$' % key, text, re.M)
            return m.group(1).strip() if m else None

        def kbuf(name):
            mem = parse_dump(read(sc / name).splitlines())
            head, tail = mem[0x1A] | mem[0x1B] << 8, mem[0x1C] | mem[0x1D] << 8
            chars, p = [], head
            while p != tail and len(chars) < 16:
                chars.append(chr(mem[p]))
                p = p + 2 if p + 2 < 0x3E else 0x1E
            return ''.join(chars)

        start_board, _ = xqref.parse_fen(xqref.START_FEN)
        after1 = [row[:] for row in start_board]
        xqref.make(after1, (7, 2, 4, 2))
        after2 = [row[:] for row in after1]
        xqref.make(after2, (7, 9, 6, 7))
        checks['help_text'] = 'Usage: YIJIAN' in stat('HELP.OUT') and 'YIJIAN /P' in stat('HELP.OUT')
        checks['status_before_install'] = 'not installed' in stat('STAT0.OUT')
        checks['remove_before_install'] = 'not installed' in stat('UN0.OUT')
        checks['bad_option'] = 'Unknown option' in stat('BAD.OUT')
        checks['second_install_refused'] = 'already installed' in stat('AGAIN.OUT')
        s1 = stat('STAT1.OUT')
        checks['status_after_install'] = (field(s1, 'Board') == 'hidden' and field(s1, 'To move') == 'Red' and
                                          field(s1, 'Moves') == '0' and field(s1, 'FEN') == xqref.START_FEN and
                                          (field(s1, 'Mode') or '').startswith('no game started yet'))
        checks['status_reports_mouse_driver'] = (field(s1, 'Mouse') or '').startswith('INT 33H driver found')
        checks['keys_reach_dos_when_hidden'] = kbuf('KBUF1.OUT') == 'abc'
        shot = parse_dump(read(sc / 'SHOT.OUT').splitlines())
        checks['f12_switches_to_mode_13h'] = shot.get(0x49) == 0x13
        s2 = stat('STAT2.OUT')
        checks['keyboard_move_pao_er_ping_wu'] = (field(s2, 'Board') == 'shown, game' and field(s2, 'Moves') == '1' and
                                                  field(s2, 'Last move') == 'h2e2' and
                                                  field(s2, 'FEN') == xqref.to_fen(after1, 'b'))
        checks['keyboard_menu_starts_two_players'] = field(s2, 'Mode') == 'two players at one keyboard'
        checks['board_keys_do_not_reach_dos'] = kbuf('SHOT.OUT') == ''
        s3, s3b = stat('STAT3.OUT'), stat('STAT3B.OUT')
        checks['keyboard_move_ma_8_jin_7'] = (field(s3, 'Moves') == '2' and field(s3, 'Last move') == 'h9g7' and
                                              field(s3, 'FEN') == xqref.to_fen(after2, 'r'))
        checks['clock_runs_while_shown'] = field(s3, 'Clocks') != field(s3b, 'Clocks')
        s4, s4b = stat('STAT4.OUT'), stat('STAT4B.OUT')
        checks['f12_hides_board'] = field(s4, 'Board') == 'hidden' and field(s4, 'Moves') == '2'
        checks['clock_paused_while_hidden'] = field(s4, 'Clocks') == field(s4b, 'Clocks')
        txt0 = (sc / 'TXT0.BIN').read_bytes()
        scr0 = parse_dump(read(sc / 'SCR0.OUT').splitlines())
        def mode_of(name):
            p = sc / name
            return parse_dump(read(p).splitlines()).get(0x49) if p.exists() else None
        checks['five_keyboard_toggles'] = all(mode_of('MODE%d1.OUT' % c) == 0x13 and mode_of('MODE%d2.OUT' % c) == 3
                                              for c in range(5))
        for i, label in ((1, 'after_hide'), (2, 'after_5_toggles'), (3, 'after_remove_while_shown')):
            scr = parse_dump(read(sc / ('SCR%d.OUT' % i)).splitlines())
            checks['text_screen_restored_' + label] = (sc / ('TXT%d.BIN' % i)).read_bytes() == txt0
            checks['text_mode_and_cursor_' + label] = (scr.get(0x49) == 3 and
                                                       (scr.get(0x50), scr.get(0x51)) == (scr0.get(0x50), scr0.get(0x51)))
            checks['speaker_off_' + label] = any(re.fullmatch(r'[0-9A-F]{2}', l.strip()) and int(l, 16) & 3 == 0
                                                for l in read(sc / ('SCR%d.OUT' % i)).splitlines())
        checks['keys_reach_dos_again'] = kbuf('KBUF2.OUT') == 'xy'
        s5 = stat('STAT5.OUT')
        checks['game_kept_over_5_toggles'] = (field(s5, 'Board') == 'hidden' and field(s5, 'Moves') == '2' and
                                               field(s5, 'FEN') == xqref.to_fen(after2, 'r'))
        checks['remove_message'] = 'removed' in stat('UN1.OUT')
        v0, v1 = parse_dump(read(sc / 'VEC0.OUT').splitlines()), parse_dump(read(sc / 'VEC1.OUT').splitlines())
        checks['vectors_restored'] = all(v0.get(a) == v1.get(a) for a in list(range(0x24, 0x28)) + list(range(0x70, 0x74)))
        mem_free = [re.search(r'Conventional\s+\S+\s+\S+\s+(\S+)', stat('MEM%d.OUT' % i)) for i in range(3)]
        largest = [re.search(r'Largest executable program size\s+\S+ \(([\d,]+) bytes\)', stat('MEM%d.OUT' % i))
                   for i in range(3)]
        sizes = [int(m.group(1).replace(',', '')) if m else None for m in largest]
        checks['memory_released'] = sizes[0] is not None and sizes[0] == sizes[2]
        # about 35 KiB with saved games and endgames: 152 glyphs (4864 bytes,
        # the level names included), the menu screens, 4000 bytes of saved
        # text screen, 2406 of saved games and 1429 to keep the live game
        # during a replay, 2304 of search move lists, 640 of mouse state
        checks['resident_size_reasonable'] = sizes[0] is not None and 0 < sizes[0] - sizes[1] < 40 * 1024
        checks['refuses_remove_when_1c_hooked'] = 'Cannot remove' in stat('UN2.OUT')
        checks['still_installed_after_refusal'] = 'installed at segment' in stat('STAT7.OUT')
        return checks

    for attempt in range(3):
        result = keyboard_round()
        failed = sorted(k for k, v in result.items() if not v)
        KEYBOARD_ROUNDS.append(failed)
        if not failed:
            break
        print('keyboard round %d failed %s; repeating' % (attempt + 1, failed))
    checks.update(result)

    # ---------- run 2: deterministic scenarios through the far API ----------
    api = ApiScript(syms)
    # The mouse pointer appears with the board; these screenshots are of the
    # board alone, so the routine at 3A0H hides it (INT 33H function 2).
    api.stub(0x3A0, 'mov ax,2', 'int 33')
    api.wait_stub()
    api.save('TXTA.BIN', vga=False)
    # --- menus: the first F12 opens the main menu, 新的对局 selected
    api.key('f12')
    api.lines.append('g=3A0')
    api.snap('menu_first', {'visible': 1, 'mode': 0x13, 'screen': 1, 'game_on': 0, 'list_sel': 2,
                            'mouse_ok': 1, 'mouse_on': 1})
    api.save('MENU.BIN')
    api.key('up')
    api.key('enter')                        # 继续对局 without a game: refused
    api.snap('continue_needs_game', {'screen': 1, 'list_sel': 1, 'game_on': 0})
    api.key('up')
    api.snap('menu_wraps_round', {'list_sel': 4})
    api.key('down')
    api.key('down')
    api.snap('menu_down', {'list_sel': 2, 'screen': 1})
    api.save('MNINC.BIN')
    api.call(4)
    api.save('MNFULL.BIN')
    api.key('enter')
    api.snap('mode_list', {'screen': 2, 'list_sel': 1, 'menu_msg': 0})
    api.key('down')
    api.snap('computer_selected', {'list_sel': 2, 'menu_msg': 0})
    api.save('MODES.BIN')
    api.key('enter')                        # 人机对弈: levels and sides
    api.snap('computer_list', {'screen': 4, 'list_sel': 2, 'game_on': 0})
    api.save('AILIST.BIN')
    api.key('up')
    api.snap('computer_list_wraps', {'screen': 4, 'list_sel': 7})
    api.key('esc')
    api.snap('computer_list_esc', {'screen': 2, 'list_sel': 2, 'game_on': 0})
    api.key('enter')
    api.keys('up', 'enter')                 # 返回 in the computer list
    api.snap('computer_list_back', {'screen': 2, 'list_sel': 2})
    api.keys('down', 'enter')
    api.snap('record_list', {'screen': 5, 'list_sel': 1})
    api.key('esc')
    api.key('down')
    api.snap('puzzle_selected', {'list_sel': 4, 'menu_msg': 0})
    api.key('enter')                        # 残局闯关: the list of levels
    api.snap('puzzle_list', {'screen': 7, 'list_sel': 1, 'game_on': 0})
    api.key('esc')
    api.snap('puzzle_list_esc', {'screen': 2, 'list_sel': 4, 'game_on': 0})
    api.key('down')
    api.key('enter')                        # 返回
    api.snap('mode_list_back', {'screen': 1, 'list_sel': 2})
    api.key('enter')
    api.key('esc')                          # Esc in the mode list: back as well
    api.snap('mode_list_esc', {'screen': 1, 'list_sel': 2})
    api.key('down')
    api.key('enter')
    api.snap('help_page', {'screen': 3})
    api.save('HELP.BIN')
    api.key('left')                         # any key leaves the help page
    api.snap('help_any_key', {'screen': 1, 'list_sel': 3})
    api.key('up')
    api.key('enter')
    api.key('enter')                        # 双人对弈
    api.snap('two_players_started', {'screen': 0, 'game_on': 1, 'game_mode': 0, 'visible': 1,
                                     'fen': xqref.START_FEN, 'ply': 0, 'cursor': sq('h2')})
    api.save('OPEN.BIN')
    mate_fen = '3k5/R8/1R7/9/9/9/9/9/9/4K4 w'
    api.load_fen(mate_fen)
    api.snap('mate_setup', {'fen': mate_fen, 'state': 0, 'ply': 0})
    api.goto('b7')
    api.key('enter')
    b, s = xqref.parse_fen(mate_fen)
    rook_targets = sorted(sq(xqref.iccs(m)[2:]) for m in xqref.legal_moves(b, s) if xqref.iccs(m)[:2] == 'b7')
    api.snap('selected', {'sel': sq('b7'), 'hints': rook_targets})
    api.save('SELECT.BIN')
    api.key('esc')
    api.snap('deselected', {'sel': 0, 'hints': []})
    api.key('enter')
    api.goto('b9')
    api.key('enter')
    note = xqref.chinese(b, (1, 7, 1, 9))
    xqref.make(b, (1, 7, 1, 9))
    api.snap('mated', {'state': 2, 'check': sq('d9'), 'last': (sq('b7'), sq('b9')), 'note': note,
                       'fen': xqref.to_fen(b, 'b'), 'ply': 1})
    api.save('MATE.BIN')
    api.goto('d9')
    api.key('enter')
    api.snap('no_move_after_mate', {'ply': 1, 'sel': 0})
    api.key('u')
    api.snap('undo_mate', {'state': 0, 'ply': 0, 'fen': mate_fen, 'last': (0, 0), 'cursor': sq('b7')})
    api.cursor = sq('b7')
    api.goto('a8')
    api.key('enter')
    api.goto('b6')
    api.key('enter')
    api.snap('illegal_target', {'ply': 0, 'sel': sq('a8'), 'fen': mate_fen})
    check_fen = '3k5/9/9/9/9/9/9/9/9/r3K4 w'
    api.load_fen(check_fen)
    api.snap('check', {'state': 1, 'check': sq('e0')})
    api.save('CHECK.BIN')
    api.goto('e0')
    api.key('enter')
    api.snap('king_escape', {'sel': sq('e0'), 'hints': [sq('e1')]})
    stale_fen = '3k5/R8/9/9/9/9/9/9/9/4K4 b'
    api.load_fen(stale_fen)
    api.snap('stalemate', {'state': 3, 'check': 0})
    api.save('STALE.BIN')
    # Three complete cycles. The last move may be an evasion or a check.
    loops = [
        ('red', '3k5/9/4R4/9/9/9/9/9/9/5K3 w', 'e7d7 d9e9 d7e7 e9d9', 4),
        ('black', '5k3/9/9/9/9/9/9/3r5/9/3K5 w', 'd0e0 d2e2 e0d0 e2d2', 5),
        ('quiet', xqref.START_FEN, 'b0c2 b9c7 c2b0 c7b9', 0),
    ]
    for label, fen, sequence, outcome in loops:
        api.load_fen(fen)
        b, s = xqref.parse_fen(fen)
        for i, mv in enumerate(sequence.split() * 3, 1):
            m = parse_move(mv)
            assert m in xqref.legal_moves(b, s)
            xqref.make(b, m)
            s = 'b' if s == 'r' else 'r'
            api.move(mv)
            if i in (8, 11, 12):
                api.snap('cycle_%s_%d' % (label, i), {
                    'state': outcome if i == 12 else STATUS_CODE[xqref.status(b, s)],
                    'ply': i, 'fen': xqref.to_fen(b, s)})
        if label == 'red':
            api.save('LONG.BIN')
            api.key('enter')
            api.snap('perpetual_stops_play', {'state': 4, 'ply': 12, 'sel': 0})
            api.key('u')
            api.cursor = sq('e9')
            api.snap('undo_perpetual', {'state': 1, 'ply': 11, 'cursor': api.cursor})
            api.key('t')
            api.move('e9d9')
            api.snap('trial_perpetual', {'sandbox': 1, 'state': 4, 'ply': 12})
            api.key('t')
            api.snap('leave_trial_perpetual', {'sandbox': 0, 'state': 1, 'ply': 11})
            api.cursor = sq('e9')
    api.load_fen(stale_fen)
    api.key('n')
    api.snap('new_game_asks', {'confirm': 1})
    api.key('n')
    api.cursor = sq('h2')
    api.snap('new_game', {'confirm': 0, 'fen': xqref.START_FEN, 'ply': 0, 'cursor': sq('h2'), 'clock': (0, 0)})
    opening = ['h2e2', 'h9g7', 'h0g2', 'i9h9', 'i0h0', 'b9c7', 'c3c4', 'c6c5']
    b, s = xqref.parse_fen(xqref.START_FEN)
    boards = []
    for i, mv in enumerate(opening):
        m = (ord(mv[0]) - 97, int(mv[1]), ord(mv[2]) - 97, int(mv[3]))
        if m not in xqref.legal_moves(b, s):
            raise SystemExit('illegal test move ' + mv)
        note = xqref.chinese(b, m)
        xqref.make(b, m)
        s = 'b' if s == 'r' else 'r'
        boards.append(([row[:] for row in b], s, note, mv))
        api.move(mv)
        api.snap('opening_%d_%s' % (i + 1, mv), {'fen': xqref.to_fen(b, s), 'note': note, 'ply': i + 1,
                                                 'last': (sq(mv[:2]), sq(mv[2:])), 'state': 0})
    api.save('OPENING.BIN')
    api.key('u')
    api.key('backspace')
    pb, ps, pnote, pmv = boards[-3]
    api.cursor = sq(opening[-2][:2])
    api.snap('undo_two', {'fen': xqref.to_fen(pb, ps), 'note': pnote, 'ply': 6,
                          'last': (sq(pmv[:2]), sq(pmv[2:])), 'cursor': sq(opening[-2][:2])})
    api.save('INC.BIN')
    api.call(4)
    api.save('FULL.BIN')
    # --- sandbox from this position (move 6): trial moves for both sides,
    # undo down to the start and no further, R back to the start, and T
    # leaves it with the game exactly as it was
    game_fen, game_last = xqref.to_fen(pb, ps), (sq(pmv[:2]), sq(pmv[2:]))
    api.key('t')
    api.snap('sandbox_opened', {'sandbox': 1, 'sb_start': 6, 'ply': 6, 'fen': game_fen, 'sel': 0,
                                'last': game_last, 'note': pnote})
    sb, side, trial = [row[:] for row in pb], ps, []
    for mv in ('e2e6', 'g7e6'):             # cannon takes the pawn, the horse takes back
        m = (ord(mv[0]) - 97, int(mv[1]), ord(mv[2]) - 97, int(mv[3]))
        if m not in xqref.legal_moves(sb, side):
            raise SystemExit('illegal sandbox move ' + mv)
        note = xqref.chinese(sb, m)
        xqref.make(sb, m)
        side = 'b' if side == 'r' else 'r'
        trial.append((xqref.to_fen(sb, side), note))
        api.move(mv)
        if mv == 'e2e6':
            # Black is to move on the sandbox board, but the game waits for
            # Red: thinking in the sandbox is on Red's clock
            api.snap('sandbox_one_trial', {'sandbox': 1, 'ply': 7, 'fen': trial[0][0]})
            api.wait()
            api.snap('sandbox_thinking_on_game_clock', {'red_clock_moved_from': 'sandbox_one_trial',
                                                        'black_clock_as': 'sandbox_one_trial'})
    api.snap('sandbox_two_trials', {'sandbox': 1, 'ply': 8, 'fen': trial[1][0], 'note': trial[1][1],
                                    'last': (sq('g7'), sq('e6'))})
    api.save('SANDBOX.BIN')
    api.save('SBINC.BIN')
    api.call(4)
    api.save('SBFULL.BIN')
    api.key('n')
    api.snap('sandbox_refuses_new_game', {'confirm': 0, 'ply': 8, 'sandbox': 1})
    api.key('u')
    api.snap('sandbox_undo_trial', {'ply': 7, 'fen': trial[0][0], 'note': trial[0][1]})
    api.key('u')
    api.key('u')                            # nothing below the start of the sandbox
    api.snap('sandbox_undo_stops_at_start', {'ply': 6, 'fen': game_fen, 'sandbox': 1, 'last': game_last})
    api.cursor = sq('e2')
    api.move('e2e6')
    api.key('r')
    api.snap('sandbox_back_to_start', {'ply': 6, 'fen': game_fen, 'sandbox': 1, 'cursor': sq('c3'),
                                       'last': game_last, 'note': pnote})
    api.cursor = sq('c3')
    api.move('e2e6')
    api.key('m')
    api.snap('sandbox_menu', {'screen': 1, 'sandbox': 1, 'ply': 7})
    api.key('esc')
    api.snap('sandbox_resumed', {'screen': 0, 'sandbox': 1, 'ply': 7, 'fen': trial[0][0]})
    api.key('t')
    api.snap('sandbox_left', {'sandbox': 0, 'ply': 6, 'fen': game_fen, 'last': game_last, 'note': pnote,
                              'cursor': sq('c3'), 'state': 0, 'sel': 0})
    api.save('SBLEFT.BIN')
    api.key('f12')
    api.snap('hidden', {'visible': 0, 'mode': 3})
    api.save('TXTB.BIN', vga=False)
    api.key('f12')
    api.lines.append('g=3A0')
    api.snap('reshown', {'visible': 1, 'fen': xqref.to_fen(pb, ps), 'ply': 6})
    api.save('REOPEN.BIN')
    api.key('f12')
    for _ in range(10):                     # ten more show / hide cycles
        api.key('f12')
        api.key('f12')
    api.snap('after_10_toggles', {'visible': 0, 'mode': 3, 'fen': xqref.to_fen(pb, ps), 'ply': 6})
    api.save('TXTC.BIN', vga=False)
    # --- the menu during a game: F12 goes straight to the board, M opens the
    # menu (clock stopped), Esc goes back (clock running again)
    api.key('f12')
    api.snap('f12_back_to_game', {'visible': 1, 'screen': 0, 'ply': 6})
    api.key('m')
    api.snap('menu_from_game', {'screen': 1, 'list_sel': 1, 'ply': 6, 'game_on': 1})
    api.save('MENUG.BIN')
    api.wait()
    api.snap('menu_stops_clock', {'screen': 1, 'clock_as': 'menu_from_game'})
    api.key('esc')
    api.snap('esc_resumes_game', {'screen': 0, 'ply': 6, 'fen': xqref.to_fen(pb, ps)})
    api.wait()
    api.snap('clock_runs_on_board', {'screen': 0, 'clock_moved_from': 'esc_resumes_game'})
    api.key('m')
    api.key('down')
    api.key('enter')
    api.key('enter')                        # 双人对弈 during a game: asks first
    api.snap('two_players_asks', {'screen': 2, 'menu_msg': 1, 'menu_confirm': 1, 'ply': 6})
    api.key('enter')
    api.snap('two_players_restarts', {'screen': 0, 'ply': 0, 'fen': xqref.START_FEN, 'menu_confirm': 0,
                                      'clock': (0, 0), 'cursor': sq('h2')})
    api.key('m')
    api.key('up')                           # round to 收起
    api.key('enter')
    api.snap('menu_hide_item', {'visible': 0, 'mode': 3, 'screen': 1})
    api.save('TXTD.BIN', vga=False)
    api.lines.append('q')
    dos_text(sc / 'API.IN', '\n'.join(api.lines) + '\n')
    # Lost key release: F12 pressed but its release never arrives.  After
    # about a second without repeats the guard must let the next F12 through.
    for name in ('GUARD1', 'GUARD2'):
        g = ApiScript(syms)
        g.call(1, KEY['f12'])               # press only, no release
        g.lines += ['d es:%X l 1' % syms['VISIBLE'], 'q']
        dos_text(sc / (name + '.IN'), '\n'.join(g.lines) + '\n')
    run2 = ['cls', 'YIJIAN > nul', 'if errorlevel 1 goto fail',
            'debug < %sAPI.IN > %sAPI.OUT' % (y, y),
            'debug < %sGUARD1.IN > %sGUARD1.OUT' % (y, y), 'TWAIT 40 > nul',
            'debug < %sGUARD2.IN > %sGUARD2.OUT' % (y, y),
            'YIJIAN /U > nul', 'if errorlevel 1 goto fail']
    checks['run2_finished'] = dos.run_retry('T2', run2, timeout=240)
    checks['api_stub_assembled'] = 'error' not in read(sc / 'API.OUT').split('-r cx')[0].lower()
    scenario_rows = []
    scenario_checks(syms, api, read(sc / 'API.OUT'), checks, scenario_rows, 'scenario')
    full, inc = (sc / 'FULL.BIN').read_bytes(), (sc / 'INC.BIN').read_bytes()
    checks['incremental_redraw_equals_full_redraw'] = len(full) == 64000 and same_outside_clocks(full, inc)
    checks['reopened_board_identical'] = same_outside_clocks(full, (sc / 'REOPEN.BIN').read_bytes())
    checks['api_text_screen_restored'] = (sc / 'TXTA.BIN').read_bytes() == (sc / 'TXTB.BIN').read_bytes()
    checks['api_text_screen_restored_after_10_toggles'] = ((sc / 'TXTA.BIN').read_bytes() ==
                                                          (sc / 'TXTC.BIN').read_bytes())
    checks['text_screen_restored_after_menu_hide'] = (sc / 'TXTA.BIN').read_bytes() == (sc / 'TXTD.BIN').read_bytes()
    mn_inc, mn_full = (sc / 'MNINC.BIN').read_bytes(), (sc / 'MNFULL.BIN').read_bytes()
    checks['menu_incremental_redraw_equals_full'] = len(mn_full) == 64000 and mn_inc == mn_full
    checks['sandbox_incremental_redraw_equals_full'] = same_outside_clocks((sc / 'SBINC.BIN').read_bytes(),
                                                                           (sc / 'SBFULL.BIN').read_bytes())
    checks['sandbox_left_board_as_before'] = same_outside_clocks(full, (sc / 'SBLEFT.BIN').read_bytes())

    def visible_after(name):
        for cmd, resp in debug_blocks(read(sc / name)):
            if cmd == 'd es:%X l 1' % syms['VISIBLE']:
                return parse_dump(resp).get(syms['VISIBLE'])
    checks['lost_f12_release_shows_board'] = visible_after('GUARD1.OUT') == 1
    checks['lost_f12_release_does_not_lock_hotkey'] = visible_after('GUARD2.OUT') == 0

    # ---------- run 3: the mouse ----------
    # MOUSE_EVENT is called exactly the way the driver calls it.  Before the
    # board comes up, DEBUG plays a foreground program with a mouse handler
    # of its own (a RETF at 3F0H) and a pointer position; both, and the whole
    # driver state, must be back once the board is hidden.
    ms = ApiScript(syms)
    ms.mouse_stub()
    ms.stub(0x300, 'push es', 'push cs', 'pop es', 'mov ax,c', 'mov cx,1f', 'mov dx,3f0', 'int 33',
            'mov ax,4', 'mov cx,c8', 'mov dx,40', 'int 33', 'pop es')       # handler, position 200,64
    ms.stub(0x340, 'mov ax,3', 'int 33')                                   # position -> CX, DX
    ms.stub(0x360, 'push es', 'push cs', 'pop es', 'mov dx,600', 'mov ax,16', 'int 33', 'pop es')
    ms.stub(0x380, 'push es', 'xor cx,cx', 'xor dx,dx', 'mov es,dx', 'mov ax,c', 'int 33', 'pop es')
    ms.stub(0x3A0, 'mov ax,4', 'int 33')                                   # pointer to CX, DX
    ms.stub(0x3C0, 'xor ax,ax', 'mov ds,ax', 'mov bx,[0026]', 'push cs', 'pop ds', 'mov ax,14',
            'xor cx,cx', 'xor dx,dx', 'mov es,dx', 'int 33', 'push es', 'push dx', 'push cx',
            'mov ax,14', 'int 33', 'pop cx', 'pop dx', 'pop es')          # handler -> CX, ES:DX
    ms.lines += ['e 3f0 cb']
    ms.save('TXTM0.BIN', vga=False)
    # Let pending INT 33h events settle before each full 576-byte snapshot.
    # Keep 3F0h free for the foreground callback.
    ms.stub(0x400, 'push ds', 'mov ax,40', 'mov ds,ax', 'mov cx,3', 'mov bx,[6c]',
            'cmp bx,[6c]', 'je 40d', 'loop 409', 'pop ds')
    ms.lines += ['g=300', 'g=400', 'g=340', 'g=360', 'd 600 l 240']
    ms.key('f12')
    ms.snap('shown', {'visible': 1, 'mode': 0x13, 'mouse_ok': 1, 'mouse_on': 1, 'hover': 0, 'screen': 1,
                      'list_sel': 2})
    ms.lines.append('g=3C0')
    # the menus by mouse: the pointer selects, the left button runs, the right
    # button goes back; main menu items at y 88, 110, 132, 154 (18 high)
    ms.mouse(1, 160, 140)
    ms.snap('menu_pointer_selects', {'screen': 1, 'list_sel': 3})
    ms.mouse(1, 20, 20)
    ms.snap('menu_pointer_off_items', {'screen': 1, 'list_sel': 3})
    ms.click(160, 140)
    ms.snap('menu_click_help', {'screen': 3})
    ms.click(40, 40)
    ms.snap('help_click_anywhere', {'screen': 1, 'list_sel': 3})
    ms.click(160, 118)
    ms.snap('menu_click_new_game', {'screen': 2, 'list_sel': 1})
    ms.click(160, 82)
    ms.snap('mode_click_computer', {'screen': 4, 'list_sel': 2, 'game_on': 0})
    ms.mouse(1, 125, 97)
    ms.snap('computer_pointer_selects', {'screen': 4, 'list_sel': 4})
    ms.mouse(8, 160, 126)
    ms.snap('computer_right_button_back', {'screen': 2, 'list_sel': 2})
    ms.click(160, 104)
    ms.snap('mouse_record_list', {'screen': 5, 'list_sel': 1, 'game_on': 0})
    ms.mouse(8, 160, 104)                   # back to the mode list
    ms.click(160, 126)
    ms.snap('mouse_puzzle_list', {'screen': 7, 'list_sel': 1, 'game_on': 0})
    ms.mouse(8, 160, 126)                   # back to the mode list
    ms.mouse(8, 160, 126)                   # and to the main menu
    ms.snap('mode_right_button_back', {'screen': 1, 'list_sel': 2})
    ms.click(160, 118)
    ms.click(160, 60)
    ms.snap('mode_click_two_players', {'screen': 0, 'game_on': 1, 'ply': 0, 'cursor': sq('h2'), 'hover': 0})
    ms.mouse(1, 40, 190)
    ms.snap('move_to_b0', {'cursor': sq('b0'), 'sel': 0})
    b, s = xqref.parse_fen(xqref.START_FEN)
    cannon = sorted(sq(xqref.iccs(m)[2:]) for m in xqref.legal_moves(b, s) if xqref.iccs(m)[:2] == 'h2')
    ms.click(160, 150)
    ms.snap('click_h2_selects', {'cursor': sq('h2'), 'sel': sq('h2'), 'hints': cannon})
    ms.lines += ['r cx', '%04X' % 330, 'r dx', '%04X' % 156, 'g=3A0']   # pointer onto the cannon
    ms.save('MOUSE.BIN')
    note1 = xqref.chinese(b, (7, 2, 4, 2))
    xqref.make(b, (7, 2, 4, 2))
    fen1 = xqref.to_fen(b, 'b')
    ms.click(100, 150)
    ms.snap('click_e2_moves', {'ply': 1, 'sel': 0, 'last': (sq('h2'), sq('e2')), 'note': note1, 'fen': fen1})
    note2 = xqref.chinese(b, (7, 9, 6, 7))
    xqref.make(b, (7, 9, 6, 7))
    fen2 = xqref.to_fen(b, 'r')
    ms.click(160, 10)
    ms.click(140, 50)
    ms.snap('click_h9_g7', {'ply': 2, 'last': (sq('h9'), sq('g7')), 'note': note2, 'fen': fen2})
    ms.mouse(1, 230, 125)
    ms.snap('hover_undo_button', {'hover': 1, 'cursor': sq('g7')})
    ms.save('MINC.BIN')
    ms.call(4)
    ms.save('MFULL.BIN')
    ms.click(230, 125)
    ms.snap('undo_button', {'ply': 1, 'fen': fen1, 'note': note1, 'last': (sq('h2'), sq('e2')), 'hover': 1})
    ms.click(290, 125)                      # button 菜单
    ms.snap('menu_button', {'screen': 1, 'list_sel': 1, 'hover': 0, 'ply': 1})
    ms.click(160, 118)
    ms.click(160, 60)
    ms.snap('menu_new_game_asks', {'screen': 2, 'menu_confirm': 1, 'menu_msg': 1, 'ply': 1})
    ms.click(160, 60)
    ms.snap('menu_new_game', {'screen': 0, 'confirm': 0, 'ply': 0, 'fen': xqref.START_FEN, 'cursor': sq('h2')})
    ms.click(260, 145)                      # button 推演沙盘
    ms.snap('sandbox_button_opens', {'sandbox': 1, 'sb_start': 0, 'hover': 3})
    ms.click(160, 150)
    ms.click(100, 150)
    ms.snap('sandbox_trial_by_mouse', {'sandbox': 1, 'ply': 1, 'last': (sq('h2'), sq('e2'))})
    ms.click(260, 145)                      # now 退出推演
    ms.snap('sandbox_button_leaves', {'sandbox': 0, 'ply': 0, 'fen': xqref.START_FEN, 'last': (0, 0)})
    ms.click(160, 150)
    ms.click(260, 165)
    ms.snap('cancel_button', {'sel': 0, 'hover': 4, 'ply': 0})
    ms.click(160, 150)
    ms.mouse(8, 160, 150)
    ms.snap('right_button_cancels', {'sel': 0, 'hover': 0, 'cursor': sq('h2')})
    ms.click(100, 90)
    ms.snap('click_empty_point', {'sel': 0, 'ply': 0, 'cursor': sq('e5')})
    ms.mouse(1, 0, 0)
    ms.snap('corner_to_a9', {'cursor': sq('a9')})
    ms.mouse(1, 199, 199)
    ms.snap('corner_to_i0', {'cursor': sq('i0')})
    ms.click(260, 100)
    ms.snap('panel_background', {'hover': 0, 'sel': 0, 'ply': 0, 'cursor': sq('i0')})
    ms.lines += ['e es:%X 1' % syms['BUSY']]
    ms.click(160, 150)                      # arrives while another handler of ours is busy
    ms.lines += ['e es:%X 0' % syms['BUSY']]
    ms.snap('ignored_while_busy', {'sel': 0, 'cursor': sq('i0'), 'busy': 0})
    ms.click(260, 185)
    ms.snap('hide_button', {'visible': 0, 'mode': 3, 'mouse_on': 0, 'ply': 0})
    ms.save('TXTM1.BIN', vga=False)
    ms.lines += ['g=400', 'g=3C0', 'g=340', 'g=360', 'd 600 l 240']
    ms.click(160, 150)                      # a late event after the board is gone
    ms.snap('ignored_while_hidden', {'visible': 0, 'sel': 0, 'mode': 3})
    ms.lines += ['g=380', 'q']               # no handler left behind in DEBUG's memory
    dos_text(sc / 'MOUSE.IN', '\n'.join(ms.lines) + '\n')
    run3 = ['cls', 'YIJIAN > nul', 'if errorlevel 1 goto fail',
            'debug < %sMOUSE.IN > %sMOUSE.OUT' % (y, y),
            'YIJIAN /U > nul', 'if errorlevel 1 goto fail']
    checks['run3_finished'] = dos.run_retry('T3', run3, timeout=240)
    mo = read(sc / 'MOUSE.OUT')
    scenario_checks(syms, ms, mo, checks, scenario_rows, 'mouse')
    hd = registers_after(mo, 'g=3C0')
    checks['mouse_handler_installed_while_shown'] = (len(hd) == 2 and hd[0].get('CX') == 0x0B and
                                                     hd[0].get('DX') == syms['MOUSE_EVENT'] and
                                                     hd[0].get('ES') == hd[0].get('BX'))
    checks['mouse_handler_given_back_after_hide'] = (len(hd) == 2 and hd[1].get('CX') == 0x1F and
                                                     hd[1].get('DX') == 0x3F0 and hd[1].get('ES') == hd[1].get('CS'))
    pos = registers_after(mo, 'g=340')
    checks['mouse_position_given_back'] = (len(pos) == 2 and
                                           (pos[0].get('CX'), pos[0].get('DX')) == (pos[1].get('CX'), pos[1].get('DX')))
    states = [parse_dump(resp) for cmd, resp in debug_blocks(mo) if cmd == 'd 600 l 240']
    checks['mouse_driver_state_given_back'] = len(states) == 2 and len(states[0]) == 0x240 and states[0] == states[1]
    if len(states) == 2 and states[0] != states[1]:
        print('driver state differs at', sorted('%X' % k for k in states[0] if states[0][k] != states[1].get(k))[:20])
    checks['mouse_text_screen_restored'] = (sc / 'TXTM0.BIN').read_bytes() == (sc / 'TXTM1.BIN').read_bytes()
    checks['mouse_incremental_redraw_equals_full'] = same_outside_clocks((sc / 'MINC.BIN').read_bytes(),
                                                                         (sc / 'MFULL.BIN').read_bytes())

    # ---------- run 4: no mouse driver at all (DOSBox-X int33=false) ----------
    nd = ApiScript(syms)
    nd.key('f12')
    nd.snap('menu', {'visible': 1, 'mode': 0x13, 'mouse_ok': 0, 'mouse_on': 0, 'screen': 1})
    nd.key('enter')
    nd.key('enter')
    nd.snap('shown', {'visible': 1, 'screen': 0, 'game_on': 1, 'mouse_on': 0})
    nd.move('h2e2')
    nd.snap('keyboard_move', {'ply': 1, 'last': (sq('h2'), sq('e2'))})
    nd.key('f12')
    nd.snap('hidden', {'visible': 0, 'mode': 3})
    nd.lines.append('q')
    dos_text(sc / 'NODRV.IN', '\n'.join(nd.lines) + '\n')
    run4 = ['cls', 'YIJIAN > nul', 'if errorlevel 1 goto fail', 'YIJIAN /S > %sSTATN.OUT' % y,
            'debug < %sNODRV.IN > %sNODRV.OUT' % (y, y), 'YIJIAN /U > nul', 'if errorlevel 1 goto fail']
    dos.extra = b'[dos]\r\nint33=false\r\n\r\n'
    try:
        checks['run4_finished'] = dos.run_retry('T4', run4, timeout=120)
    finally:
        dos.extra = b''
    scenario_checks(syms, nd, read(sc / 'NODRV.OUT'), checks, scenario_rows, 'no_mouse_driver')
    checks['status_reports_no_mouse_driver'] = 'no INT 33H driver' in read(sc / 'STATN.OUT')

    # ---------- run 5: YIJIAN /P opens the main menu by itself ----------
    run5 = ['cls', 'YIJIAN /P > %sINSTP.OUT' % y, 'if errorlevel 1 goto fail', 'TWAIT 30 > nul',
            'debug < %sMODE.IN > %sMODEP.OUT' % (y, y), 'YIJIAN /S > %sSTATP.OUT' % y,
            'YIJIAN /U > nul', 'if errorlevel 1 goto fail', 'debug < %sMODE.IN > %sMODEQ.OUT' % (y, y)]
    for name in ('MODEP.OUT', 'MODEQ.OUT', 'STATP.OUT'):
        (sc / name).unlink(missing_ok=True)
    checks['run5_finished'] = dos.run_retry('T5', run5, timeout=120)

    def mode_in(name):
        p = sc / name
        return parse_dump(read(p).splitlines()).get(0x49) if p.exists() else None
    stp = read(sc / 'STATP.OUT') if (sc / 'STATP.OUT').exists() else ''
    board_line = re.search(r'^Board\s*: (.*)$', stp, re.M)
    mode_line = re.search(r'^Mode\s*: (.*)$', stp, re.M)
    checks['popup_option_opens_main_menu'] = (mode_in('MODEP.OUT') == 0x13 and board_line is not None and
                                             board_line.group(1).strip() == 'shown, main menu' and
                                             mode_line is not None and mode_line.group(1).startswith('no game'))
    checks['popup_option_removed_cleanly'] = mode_in('MODEQ.OUT') == 3

    # ---------- run 6: the sandbox lives on while DOS works (the acceptance
    # test of PROJECT_PLAN.md): capture in the sandbox, hide, DIR at the DOS
    # prompt, show again, take the capture back, leave the sandbox ----------
    b6, s6 = xqref.parse_fen(xqref.START_FEN)
    for mv in ('h2e2', 'h9g7'):
        xqref.make(b6, (ord(mv[0]) - 97, int(mv[1]), ord(mv[2]) - 97, int(mv[3])))
    fen_game = xqref.to_fen(b6, 'r')
    xqref.make(b6, (4, 2, 4, 6))            # e2e6: the cannon takes the pawn
    fen_trial = xqref.to_fen(b6, 'b')
    s1 = ApiScript(syms)
    s1.stub(0x3A0, 'mov ax,2', 'int 33')
    s1.key('f12')
    s1.key('enter')
    s1.key('enter')
    s1.move('h2e2')
    s1.move('h9g7')
    s1.key('t')
    s1.move('e2e6')
    s1.snap('capture_in_sandbox', {'sandbox': 1, 'sb_start': 2, 'ply': 3, 'fen': fen_trial})
    s1.key('f12')
    s1.snap('hidden_with_sandbox', {'visible': 0, 'mode': 3, 'sandbox': 1, 'ply': 3})
    s1.lines.append('q')
    s2 = ApiScript(syms)
    s2.stub(0x3A0, 'mov ax,2', 'int 33')
    s2.key('f12')
    s2.lines.append('g=3A0')
    s2.snap('shown_again_in_sandbox', {'visible': 1, 'screen': 0, 'sandbox': 1, 'ply': 3, 'fen': fen_trial})
    s2.key('u')
    s2.snap('capture_taken_back', {'sandbox': 1, 'ply': 2, 'fen': fen_game, 'last': (sq('h9'), sq('g7'))})
    s2.key('t')
    s2.snap('sandbox_left_game_kept', {'sandbox': 0, 'ply': 2, 'fen': fen_game, 'last': (sq('h9'), sq('g7'))})
    s2.key('f12')
    s2.lines.append('q')
    dos_text(sc / 'SB1.IN', '\n'.join(s1.lines) + '\n')
    dos_text(sc / 'SB2.IN', '\n'.join(s2.lines) + '\n')
    for name in ('SB1.OUT', 'SB2.OUT', 'STATSB.OUT', 'DIRSB.OUT'):
        (sc / name).unlink(missing_ok=True)
    run6 = ['cls', 'YIJIAN > nul', 'if errorlevel 1 goto fail',
            'debug < %sSB1.IN > %sSB1.OUT' % (y, y),
            'dir', 'dir > %sDIRSB.OUT' % y, 'YIJIAN /S > %sSTATSB.OUT' % y,
            'debug < %sSB2.IN > %sSB2.OUT' % (y, y),
            'YIJIAN /U > nul', 'if errorlevel 1 goto fail']
    checks['run6_finished'] = dos.run_retry('T6', run6, timeout=120)
    sbout = read(sc / 'SB1.OUT') if (sc / 'SB1.OUT').exists() else ''
    scenario_checks(syms, s1, sbout, checks, scenario_rows, 'sandbox_dos')
    sbout = read(sc / 'SB2.OUT') if (sc / 'SB2.OUT').exists() else ''
    scenario_checks(syms, s2, sbout, checks, scenario_rows, 'sandbox_dos')
    stsb = read(sc / 'STATSB.OUT') if (sc / 'STATSB.OUT').exists() else ''
    checks['dir_ran_while_sandbox_hidden'] = (sc / 'DIRSB.OUT').exists() and 'YIJIAN' in read(sc / 'DIRSB.OUT')
    checks['status_reports_sandbox'] = (re.search(r'^Sandbox\s*: yes, trial moves: 1\s*$', stsb, re.M) is not None
                                        and re.search(r'^Moves\s*: 3\s*$', stsb, re.M) is not None
                                        and re.search(r'^Board\s*: hidden\s*$', stsb, re.M) is not None)

    # ---------- run 7: against the computer.  From the menu, the player
    # (Red) moves, the computer answers half a second later with one of
    # its best moves (tests/xqai.py); undo takes back both.  On the
    # computer's turn no piece can be picked and the sandbox stays shut;
    # the menu and the hidden board make it wait.  It finds a mate; with
    # the player taking Black it opens the game ----------
    def position_after(fen, move):
        b, s = xqref.parse_fen(fen)
        xqref.make(b, parse_move(move))
        return xqref.to_fen(b, 'b' if s == 'r' else 'r')

    def answers(fen, level):
        """The positions after each of the computer's best moves."""
        b, s = xqref.parse_fen(fen)
        return sorted(position_after(fen, mv) for mv in xqai.best_moves(b, s, level)[1])
    start = xqref.START_FEN
    fen1 = position_after(start, 'h2e2')
    replies1 = answers(fen1, 0)
    mate_fen = dict(AI_POSITIONS)['mate_in_one']
    cp = ApiScript(syms)
    cp.stub(0x3A0, 'mov ax,2', 'int 33')
    cp.wait_stub()
    cp.key('f12')
    cp.lines.append('g=3A0')
    cp.keys('enter', 'down', 'enter')       # 新的对局, 人机对弈
    cp.keys('left', 'enter')                # 初级 执红先走
    cp.snap('computer_game_started', {'screen': 0, 'game_on': 1, 'game_mode': 1, 'ai_level': 0, 'ai_side': 8,
                                      'ply': 0, 'fen': start})
    cp.move('h2e2')
    cp.snap('player_moved', {'ply': 1, 'fen': fen1})
    cp.save('AITHINK.BIN')
    cp.wait()
    cp.wait()
    cp.snap('computer_answered', {'ply': 2, 'fen_in': replies1, 'state': 0})
    cp.save('AIGAME.BIN')
    cp.key('u')
    cp.snap('undo_takes_back_both', {'ply': 0, 'fen': start, 'last': (0, 0), 'cursor': sq('h2')})
    cp.cursor = sq('h2')
    cp.move('h2e2')
    cp.hold_computer()
    cp.goto('b7')                           # Black's cannon: Black is to move, but Black is the computer
    cp.key('enter')
    cp.key('t')
    cp.snap('computer_turn_refuses_input', {'ply': 1, 'sel': 0, 'sandbox': 0, 'fen': fen1})
    cp.key('u')
    cp.snap('undo_on_computer_turn', {'ply': 0, 'fen': start, 'cursor': sq('h2')})
    cp.cursor = sq('h2')
    cp.move('h2e2')
    cp.hold_computer()
    cp.key('m')
    cp.wait()
    cp.wait()
    cp.snap('computer_waits_behind_menu', {'screen': 1, 'ply': 1})
    cp.key('esc')
    cp.wait()
    cp.wait()
    cp.snap('computer_moves_after_menu', {'screen': 0, 'ply': 2, 'fen_in': replies1})
    cp.load_fen(mate_fen)                   # Red to move, a mate in one
    cp.computer(1, 0, 0x1234)               # the computer takes Red, intermediate
    cp.key('f12')
    cp.snap('hidden_on_computer_turn', {'visible': 0, 'ply': 0, 'game_mode': 1, 'ai_level': 1, 'ai_side': 0})
    cp.wait()
    cp.wait()
    cp.snap('computer_waits_while_hidden', {'visible': 0, 'ply': 0, 'fen': mate_fen})
    cp.key('f12')
    cp.wait()
    cp.wait()
    cp.snap('computer_mates', {'visible': 1, 'ply': 1, 'fen_in': answers(mate_fen, 1), 'state': 2})
    cp.keys('m', 'down', 'enter', 'down', 'enter', 'right', 'down', 'right')
    cp.key('enter')                         # 中级 执黑后走
    cp.snap('player_takes_black', {'screen': 0, 'game_mode': 1, 'ai_level': 1, 'ai_side': 0, 'ply': 0})
    cp.wait()
    cp.wait()
    cp.snap('computer_opens_as_red', {'ply': 1, 'fen_in': answers(start, 1)})
    cp.mouse_stub()
    cp.keys('m', 'down', 'enter', 'down', 'enter')
    cp.click(250, 58)
    cp.click(125, 96)
    cp.snap('settings_leave_game_intact', {'screen': 4, 'list_sel': 4, 'ai_level': 1, 'ai_side': 0, 'ply': 1})
    cp.click(95, 145)
    cp.snap('advanced_confirm', {'screen': 4, 'menu_confirm': 1})
    cp.click(95, 145)
    cp.snap('advanced_player_red', {'screen': 0, 'ai_level': 2, 'ai_side': 8, 'ply': 0, 'fen': start})
    cp.keys('m', 'down', 'enter', 'down', 'enter', 'down', 'right', 'enter')
    cp.snap('advanced_player_black', {'screen': 0, 'ai_level': 2, 'ai_side': 0, 'ply': 0})
    cp.wait()
    cp.wait()
    cp.snap('advanced_opening', {'ply': 1, 'state': 0})
    cp.key('f12')
    cp.lines.append('q')
    dos_text(sc / 'COMP.IN', '\n'.join(cp.lines) + '\n')
    for name in ('COMP.OUT', 'STATAI.OUT'):
        (sc / name).unlink(missing_ok=True)
    run7 = ['cls', 'YIJIAN > nul', 'if errorlevel 1 goto fail',
            'debug < %sCOMP.IN > %sCOMP.OUT' % (y, y),
            'YIJIAN /S > %sSTATAI.OUT' % y,
            'YIJIAN /U > nul', 'if errorlevel 1 goto fail']
    checks['run7_finished'] = dos.run_retry('T7', run7, timeout=240)
    cpout = read(sc / 'COMP.OUT') if (sc / 'COMP.OUT').exists() else ''
    scenario_checks(syms, cp, cpout, checks, scenario_rows, 'computer')
    stai = read(sc / 'STATAI.OUT') if (sc / 'STATAI.OUT').exists() else ''
    checks['status_reports_computer_level_and_side'] = re.search(
        r'^Mode\s*: against the computer, advanced, computer plays Red\s*$', stai, re.M) is not None

    # ---------- run 9: endgame challenges.  From the menu: level 1 solved
    # with the stored mate; R retries it, a wrong move fails it (the
    # computer stops, no more input), undo and the mate pass it.  Level 4,
    # a mate in two: the computer (advanced) answers, the second move mates.
    # /S reports the level and the levels passed ----------
    levels = xqpuzzle.LEVELS
    pz = ApiScript(syms)
    pz.stub(0x3A0, 'mov ax,2', 'int 33')
    pz.wait_stub()
    pz.key('f12')
    pz.lines.append('g=3A0')
    pz.keys('enter', 'down', 'down', 'down', 'enter')     # 新的对局, 残局闯关
    pz.snap('list', {'screen': 7, 'list_sel': 1, 'game_on': 0})
    pz.key('enter')                                     # 第1关
    pz.snap('level1', {'screen': 0, 'game_mode': 3, 'ply': 0, 'fen': levels[0][0], 'ai_level': 2, 'ai_side': 8})
    pz.move(levels[0][2])
    pz.snap('level1_mated', {'ply': 1, 'state': 2})
    pz.key('r')
    pz.cursor = sq('h2')
    pz.snap('retry', {'ply': 0, 'fen': levels[0][0], 'state': 0})
    pz.move('a3a4')                                     # not the mate: the one move is used up
    pz.wait()
    pz.snap('failed_computer_stops', {'ply': 1, 'state': 0})
    pz.save('PZFAIL.BIN')
    pz.goto('d7')
    pz.key('enter')
    pz.snap('failed_no_input', {'ply': 1, 'sel': 0})
    pz.key('u')
    pz.cursor = sq('a3')
    pz.snap('undo_after_failure', {'ply': 0, 'fen': levels[0][0]})
    pz.move(levels[0][2])
    pz.snap('passed_after_undo', {'ply': 1, 'state': 2})
    pz.keys('m', 'down', 'enter', 'down', 'down', 'down', 'enter')
    pz.snap('list_after_pass', {'screen': 7, 'list_sel': 2})
    pz.save('PZLIST.BIN')
    pz.keys('down', 'down', 'enter')                   # 第4关
    pz.cursor = sq('h2')
    pz.snap('level4', {'screen': 0, 'ply': 0, 'fen': levels[3][0]})
    b4, _ = xqref.parse_fen(levels[3][0])
    xqref.make(b4, parse_move(levels[3][2]))
    replies = xqref.legal_moves(b4, 'b')               # forced: one legal reply
    pz.move(levels[3][2])
    pz.wait()
    pz.wait()
    pz.wait()
    checks['endgame.level4_reply_is_forced'] = len(replies) == 1
    xqref.make(b4, replies[0])
    mate = [m for m in xqref.legal_moves(b4, 'r') if leaves_no_reply(b4, m)][0]
    pz.snap('level4_answered', {'ply': 2, 'fen': xqref.to_fen(b4, 'r')})
    pz.move(xqref.iccs(mate))
    pz.snap('level4_mated', {'ply': 3, 'state': 2})
    pz.save('PZWON.BIN')
    pz.key('f12')
    pz.lines.append('q')
    dos_text(sc / 'PUZ.IN', '\n'.join(pz.lines) + '\n')
    for name in ('PUZ.OUT', 'STATPZ.OUT'):
        (sc / name).unlink(missing_ok=True)
    run9 = ['cls', 'YIJIAN > nul', 'if errorlevel 1 goto fail',
            'debug < %sPUZ.IN > %sPUZ.OUT' % (y, y),
            'YIJIAN /S > %sSTATPZ.OUT' % y,
            'YIJIAN /U > nul', 'if errorlevel 1 goto fail']
    checks['run9_finished'] = dos.run_retry('T9', run9, timeout=240)
    pzout = read(sc / 'PUZ.OUT') if (sc / 'PUZ.OUT').exists() else ''
    scenario_checks(syms, pz, pzout, checks, scenario_rows, 'endgame')
    stpz = read(sc / 'STATPZ.OUT') if (sc / 'STATPZ.OUT').exists() else ''
    checks['status_reports_endgame_level'] = re.search(r'^Mode\s*: endgame challenge, level 4\s*$', stpz, re.M) is not None
    checks['status_reports_levels_passed'] = re.search(r'^Endgames\s*: passed 1 4\s*$', stpz, re.M) is not None

    # ---------- run 8: saved games (tests/replay_io.py), in a directory of
    # their own: save a game in a slot, YIJIAN /W writes it to disk, a new
    # installation reads it back, replay by hand and automatically, the
    # live game comes back, a deletion is written as a new generation ----------
    import replay_io
    saved_extra = dos.extra
    try:
        for k, v in replay_io.run(dos).items():
            checks['records.' + k] = v
        checks['records.finished'] = True
    except AssertionError as exc:                # a DOSBox-X run did not finish
        print('saved-game round did not finish:', exc)
        checks['records.finished'] = False
    finally:
        dos.extra = saved_extra

    (logs / '场景检查.json').write_text(json.dumps(scenario_rows, ensure_ascii=False, indent=1), encoding='utf-8')
    for name in ('PUZ.IN', 'PUZ.OUT', 'STATPZ.OUT',
                 'API.IN', 'API.OUT', 'MOUSE.IN', 'MOUSE.OUT', 'STAT2.OUT', 'STAT3.OUT', 'STAT5.OUT', 'UN2.OUT',
                 'MEM0.OUT', 'MEM1.OUT', 'MEM2.OUT', 'HELP.OUT', 'STATP.OUT', 'SB1.IN', 'SB1.OUT', 'SB2.IN',
                 'SB2.OUT', 'STATSB.OUT', 'COMP.IN', 'COMP.OUT', 'STATAI.OUT'):
        shutil.copyfile(sc / name, logs / name)
    render_images(sc, images)
    return checks


def render_images(sc, images):
    from PIL import Image
    images.mkdir(exist_ok=True)
    pal = []
    text = (HERE / 'src/YJDRAW.ASM').read_text(encoding='ascii')
    block = text[text.index('\nPALETTE '):text.index('\nPAL_COUNT')]
    for ln in block.splitlines():
        part = ln.split(';')[0]
        part = part[part.index('DB') + 2:] if 'DB' in part else ''
        pal += [int(v) for v in re.findall(r'\d+', part)]
    rgb = [0] * 768
    for i, v in enumerate(pal):
        rgb[i] = v * 255 // 63
    for c in range(32, 64):
        rgb[c * 3:c * 3 + 3] = [10 * 255 // 63, 255, 50 * 255 // 63]
    sand_line = text[text.index('\nSAND_RGB') + 1:].splitlines()[0]
    sand = [int(v) * 255 // 63 for v in re.findall(r'\d+', sand_line.split(';')[0].split('DB')[1])]
    sand_rgb = rgb[:3] + sand + rgb[9:]          # C_WOOD and C_LINE as SET_PALETTE sets them
    for name, out in (('MENU.BIN', '1_主菜单.png'), ('MODES.BIN', '2_选择模式.png'), ('HELP.BIN', '3_操作说明.png'),
                      ('OPEN.BIN', '4_开局.png'), ('SELECT.BIN', '5_选子提示.png'),
                      ('OPENING.BIN', '6_对局与记谱.png'), ('CHECK.BIN', '7_将军.png'),
                      ('MATE.BIN', '8_绝杀.png'), ('STALE.BIN', '9_困毙.png'), ('MOUSE.BIN', '10_鼠标点选.png'),
                      ('MENUG.BIN', '11_对局中打开菜单.png'), ('SANDBOX.BIN', '12_推演沙盘.png'),
                      ('AILIST.BIN', '14_人机对弈.png'), ('AITHINK.BIN', '15_电脑思考.png'),
                      ('AIGAME.BIN', '16_电脑应着.png'), ('LONG.BIN', '17_长将判负.png'),
                      ('SHELF.BIN', '18_棋谱架.png'), ('REPLAY.BIN', '19_棋谱复盘.png'),
                      ('PZLIST.BIN', '20_残局闯关.png'), ('PZFAIL.BIN', '21_闯关失败.png'),
                      ('PZWON.BIN', '22_闯关成功.png')):
        data = (sc / name).read_bytes()
        img = Image.frombytes('P', (320, 200), data)
        img.putpalette(sand_rgb if name == 'SANDBOX.BIN' else rgb)
        img.convert('RGB').resize((960, 600), Image.NEAREST).save(images / out)
    font = (sc / 'FONT.BIN').read_bytes()
    ega = [0x000000, 0x0000AA, 0x00AA00, 0x00AAAA, 0xAA0000, 0xAA00AA, 0xAA5500, 0xAAAAAA,
           0x555555, 0x5555FF, 0x55FF55, 0x55FFFF, 0xFF5555, 0xFF55FF, 0xFFFF55, 0xFFFFFF]
    for name, out in (('TXT0.BIN', '0_安装后回到DOS.png'), ('TXT1.BIN', '13_收起后恢复原屏.png')):
        scr = (sc / name).read_bytes()
        img = Image.new('RGB', (640, 400))
        px = img.load()
        for row in range(25):
            for col in range(80):
                ch, at = scr[(row * 80 + col) * 2], scr[(row * 80 + col) * 2 + 1]
                fg, bg = ega[at & 15], ega[(at >> 4) & 7]
                for yy in range(16):
                    bits = font[ch * 16 + yy]
                    for xx in range(8):
                        c = fg if bits & (0x80 >> xx) else bg
                        px[col * 8 + xx, row * 16 + yy] = (c >> 16, (c >> 8) & 255, c & 255)
        img.save(images / out)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--course-root', type=Path, default=HERE.parents[1])
    ap.add_argument('--stage', action='append', choices=('build', 'rules', 'ai', 'tsr'))
    args = ap.parse_args()
    stages = args.stage or ['build', 'rules', 'ai', 'tsr']
    dos = Dos(args.course_root.resolve())
    results = {}
    logs = HERE / 'logs'
    logs.mkdir(exist_ok=True)
    if 'build' in stages:
        results['build'] = build(dos, logs)
        print('build ok')
    if 'rules' in stages:
        results['rules'] = rules(dos, logs)
        bad = [k for k, v in results['rules'].items() if not v]
        print('rules: %d checks, %d failed %s' % (len(results['rules']), len(bad), bad[:20]))
    if 'ai' in stages:
        results['ai'] = ai(dos, logs)
        bad = [k for k, v in results['ai'].items() if not v]
        print('ai: %d checks, %d failed %s' % (len(results['ai']), len(bad), bad[:20]))
    if 'tsr' in stages:
        results['tsr'] = tsr(dos, logs, HERE / 'images')
        bad = [k for k, v in results['tsr'].items() if not v]
        print('tsr: %d checks, %d failed %s' % (len(results['tsr']), len(bad), bad[:40]))
    if stages == ['build', 'rules', 'ai', 'tsr']:
        flat = {'%s.%s' % (st, k): bool(v) for st, d in results.items() for k, v in d.items()}
        exe = HERE / 'bin/YIJIAN.EXE'
        summary = {'passed': sum(flat.values()), 'total': len(flat),
                   'yijian_exe_sha256': hashlib.sha256(exe.read_bytes()).hexdigest(),
                   'yijian_exe_bytes': exe.stat().st_size, 'dosbox_attempts': ATTEMPTS,
                   'keyboard_rounds': KEYBOARD_ROUNDS, 'checks': flat}
        (HERE / '验证结果.json').write_text(json.dumps(summary, ensure_ascii=False, indent=1), encoding='utf-8')
        print('total: %d/%d' % (summary['passed'], summary['total']))


if __name__ == '__main__':
    main()
