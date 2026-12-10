"""Exercise the public replay controls and disk persistence in an isolated DOS directory."""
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
        session('RBWR',['YIJIAN > nul',script('RBWR',a),'YIJIAN /W > WRITE.OUT',
                           'if errorlevel 1 goto fail','YIJIAN /U > nul'])
        check('RBWR',a)
        files=list(root.glob('*.YJR'))
        checks['disk_extent']=len(files)==1 and files[0].stat().st_size==2414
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
        session('RBRD',['YIJIAN > nul',script('RBRD',a),'YIJIAN /U > nul','if errorlevel 1 goto fail'])
        check('RBRD',a)
        files=sorted(root.glob('*.YJR'))
        checks['two_generations']=len(files)==2
        if len(files)==2:
            contents=sorted([f.read_bytes() for f in files],key=lambda b:int.from_bytes(b[4:6],'little'))
            checks['delete_persisted']=(contents[-1][8:10]==b'\x02\0' and contents[-1][810:812]==b'\0\0')
        return checks
    finally:
        shutil.rmtree(root)


if __name__=='__main__':
    checks=run(v.Dos(v.HERE.parents[1]))
    failed=[k for k,x in checks.items() if not x]
    print(len(checks),failed)
    raise SystemExit(bool(failed))
