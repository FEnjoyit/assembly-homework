"""Saved games and endgame progress on disk, in isolated DOS directories.

Session 1 saves two games, replays one, passes endgame level 1 and writes everything with
YIJIAN /W.  Session 2 installs again: the records and the progress are read back, a record
plays to its end automatically, one is deleted and written as a new generation.  The last
part is the launcher's writer: YIJIAN /P, then YIJIAN /A in the foreground while a game is
saved by real key presses (DOSBox-X AUTOTYPE), the file must be on disk once /A returns.
"""
from pathlib import Path
import shutil
import verify as v


def run(d):
    syms = v.map_symbols(d.work / 'YIJIAN.MAP')
    d.extra = b"[ipx]\r\nipx=false\r\n[ne2000]\r\nne2000=false\r\n[serial]\r\nserial1=disabled\r\nserial2=disabled\r\n"
    checks = {}
    v.KEY.update(s=0x1f, d=0x20)
    import uuid
    root = d.scratch / ('R' + uuid.uuid4().hex[:7].upper())
    root.mkdir()
    dest = 'd:\\tests\\yj\\' + root.name
    try:
        shutil.copyfile(d.work / 'YIJIAN.EXE', root / 'YIJIAN.EXE')
        def session(tag, commands):
            ok = d.run(tag, ['cd ' + dest, *commands], fast=True, timeout=60)
            assert ok, tag
        def script(tag, api):
            name = tag + '.IN'
            v.dos_text(root/name, '\n'.join(api.lines + ['q']) + '\n')
            return 'debug < ' + name + ' > ' + tag + '.OUT'
        def check(tag, api):
            v.scenario_checks(syms, api, v.read(root/(tag+'.OUT')), checks, [], tag)
        start = v.xqref.START_FEN
        board, side = v.xqref.parse_fen(start)
        pos = [start]
        for mv in ('h2e2', 'h9g7'):
            v.xqref.make(board, v.parse_move(mv))
            side = 'b' if side == 'r' else 'r'
            pos.append(v.xqref.to_fen(board, side))
        a = v.ApiScript(syms)
        a.stub(0x3A0, 'mov ax,2', 'int 33')     # screenshots without the mouse pointer
        a.keys('f12','enter','enter')
        a.lines.append('g=3A0')
        a.move('h2e2')
        a.move('h9g7')
        a.keys('s','s')
        a.save('SHELF.BIN')                      # the shelf with the game just saved
        a.keys('enter','enter')
        a.snap('opened',dict(screen=0,game_mode=2,ply=0,fen=start))
        a.key('right')
        a.snap('next',dict(ply=1,fen=pos[1]))
        a.save('REPLAY.BIN')                     # replaying, one move in
        a.key('t')
        a.cursor=v.sq('e2')
        a.move('b9c7')
        a.key('t')
        a.snap('trial_returns',dict(sandbox=0,ply=1,fen=pos[1]))
        a.keys('right','left','esc')
        a.snap('live_returns',dict(game_mode=0,ply=2,fen=pos[2]))
        a.keys('s','down','s','esc','f12')
        # endgame level 1 passed in the same installation (the live game asks first)
        level1 = v.xqpuzzle.LEVELS[0]
        z = v.ApiScript(syms)
        z.keys('f12','m','down','enter','down','down','down','enter','enter','enter')
        z.cursor = v.sq('h2')
        z.snap('endgame_started',dict(game_mode=3,ply=0,fen=level1[0]))
        z.move(level1[2])
        z.snap('endgame_passed',dict(game_mode=3,ply=1,state=2))
        z.key('f12')
        session('RBWR',['YIJIAN > nul',script('RBWR',a),script('RBPZ',z),'YIJIAN /W > WRITE.OUT',
                           'if errorlevel 1 goto fail','YIJIAN /U > nul'])
        check('RBWR',a)
        check('RBPZ',z)
        files=list(root.glob('*.YJR'))
        checks['disk_extent']=len(files)==1 and files[0].stat().st_size==2416
        a=v.ApiScript(syms)
        a.keys('f12','enter','down','down','enter','down','enter','enter')
        a.snap('reload',dict(game_mode=2,ply=0))
        a.wait_stub()
        a.key('space')
        a.wait()
        a.wait()
        a.snap('auto_end',dict(ply=2,fen=pos[2]))
        a.keys('esc','enter','down','down','enter','d')
        a.snap('delete_asks',dict(screen=6,menu_confirm=1))
        a.keys('d','f12')
        session('RBRD',['YIJIAN > nul','YIJIAN /S > PZS.OUT',script('RBRD',a),'YIJIAN /U > nul',
                        'if errorlevel 1 goto fail'])
        check('RBRD',a)
        checks['progress_read_back']='Endgames   : passed 1' in v.read(root/'PZS.OUT')
        files=sorted(root.glob('*.YJR'))
        checks['two_generations']=len(files)==2
        if len(files)==2:
            contents=sorted([f.read_bytes() for f in files],key=lambda b:int.from_bytes(b[4:6],'little'))
            checks['delete_persisted']=(contents[-1][8:10]==b'\x02\0' and contents[-1][810:812]==b'\0\0')
            checks['progress_persisted']=contents[-1][2414:2416]==b'\x01\0'
        checks['launcher_writer'] = launcher_writer(d, root, dest)
        checks.update(sample_records(d, root, dest, syms))
        return checks
    finally:
        shutil.rmtree(root)


def sample_records(d, root, dest, syms):
    """samples/YIJIAN0.YJR next to YIJIAN.EXE: the installation reads it, the
    shelf lists three games, and the first replays move by move to its mate."""
    import make_samples
    games = make_samples.build()
    sub = root / 'SAMPLE'
    sub.mkdir()
    shutil.copyfile(d.work / 'YIJIAN.EXE', sub / 'YIJIAN.EXE')
    shutil.copyfile(v.HERE / 'samples/YIJIAN0.YJR', sub / 'YIJIAN0.YJR')
    board, side = v.xqref.parse_fen(v.xqref.START_FEN)
    for mv in games[0]:
        v.xqref.make(board, v.parse_move(mv))
        side = 'b' if side == 'r' else 'r'
    a = v.ApiScript(syms)
    a.keys('f12', 'enter', 'down', 'down', 'enter')      # main menu, mode list, saved games
    a.snap('sample_shelf', dict(screen=5, list_sel=1))
    a.keys('enter', 'enter')                              # slot 1, replay
    a.snap('sample_opened', dict(game_mode=2, ply=0))
    a.keys(*['right'] * len(games[0]))
    a.snap('sample_end', dict(game_mode=2, ply=len(games[0]), state=2, fen=v.xqref.to_fen(board, side)))
    a.keys('esc', 'f12')
    v.dos_text(sub / 'SAMPLE.IN', '\n'.join(a.lines + ['q']) + '\n')
    ok = d.run('RBSM', ['cd %s\\%s' % (dest, sub.name), 'YIJIAN > nul', 'debug < SAMPLE.IN > SAMPLE.OUT',
                        'YIJIAN /U > nul'], fast=True, timeout=120)
    checks = {'sample_finished': ok}
    if (sub / 'SAMPLE.OUT').exists():
        v.scenario_checks(syms, a, v.read(sub / 'SAMPLE.OUT'), checks, [], 'sample')
    return checks


def launcher_writer(d, root, dest, tries=3):
    """YIJIAN /P then YIJIAN /A, as the launcher runs them.  While /A waits in the
    foreground, AUTOTYPE starts a game, plays h2e2, saves it in slot 1 and hides
    the board; /A must have written the record by the time it returns.  AUTOTYPE
    loses keys now and then, so each try runs in a fresh directory."""
    for n in range(1, tries + 1):
        sub = root / ('A%d' % n)
        sub.mkdir()
        shutil.copyfile(d.work / 'YIJIAN.EXE', sub / 'YIJIAN.EXE')
        ok = d.run('RBAW', ['cd %s\\%s' % (dest, sub.name), 'YIJIAN /P > nul',
                            'autotype -w 3 -p 0.4 enter enter enter left left left enter s s f12',
                            'YIJIAN /A', 'md AFTER', 'copy YIJIAN?.YJR AFTER > nul', 'YIJIAN /U > nul'],
                   fast=True, timeout=60)
        files = list((sub / 'AFTER').glob('*.YJR')) if (sub / 'AFTER').exists() else []
        if ok and len(files) == 1 and files[0].read_bytes()[8:12] == bytes([1, 0, 0x49, 0x46]):
            return True                          # one record, its first move h2e2
        print('launcher writer try %d: finished %s, files %s' % (n, ok, [f.name for f in files]))
    return False


if __name__=='__main__':
    checks=run(v.Dos(v.HERE.parents[1]))
    failed=[k for k,x in checks.items() if not x]
    print(len(checks),failed)
    raise SystemExit(bool(failed))
