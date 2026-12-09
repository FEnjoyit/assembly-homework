"""Stress test used to track down the occasional freeze of the key-driven tests.

Three times: 30 F12 presses (show / hide the board 15 times) and a short game
(two moves, two take-backs) typed by DOSBox-X AUTOTYPE while TWAIT keeps the
foreground busy.  A round that does not finish within 90 s counts as a hang.

usage: python stress.py VARIANT ROUNDS
  plain    YIJIAN as built
  nosound  assembled with /DNOSOUND   (no PC-speaker sounds)
  noclock  assembled with /DNOCLOCK   (no chess-clock redraw in INT 1CH)
  novideo  assembled with /DNOVIDEO   (no mode switch, no drawing)
  bare     all three switches
  nospk    YIJIAN as built, DOSBox-X [speaker] pcspeaker=false
  minwin   YIJIAN as built, DOSBox-X window minimised instead of hidden
  mini     MINIKEY.ASM instead of YIJIAN: only hooks INT 09H and swallows keys
  none     no resident program at all
"""
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(HERE / 'tests'))
import verify  # noqa: E402


def main():
    variant, rounds = sys.argv[1], int(sys.argv[2])
    dos = verify.Dos(HERE.parents[1])
    defs = {'nosound': '/DNOSOUND ', 'noclock': '/DNOCLOCK ', 'novideo': '/DNOVIDEO ',
            'bare': '/DNOVIDEO /DNOSOUND /DNOCLOCK '}.get(variant, '')
    for p in ('src/YJKEY.ASM', 'src/YJMOUSE.ASM', 'src/YJMENU.ASM', 'src/YJDRAW.ASM', 'tests/MINIKEY.ASM'):
        verify.dos_text(dos.work / Path(p).name, (HERE / p).read_text(encoding='ascii'))
    build = ['masm %sYJKEY.ASM,YJKEY.OBJ; > nul' % defs, 'if errorlevel 1 goto fail',
             'masm %sYJMOUSE.ASM,YJMOUSE.OBJ; > nul' % defs, 'if errorlevel 1 goto fail',
             'masm %sYJMENU.ASM,YJMENU.OBJ; > nul' % defs, 'if errorlevel 1 goto fail',
             'masm %sYJDRAW.ASM,YJDRAW.OBJ; > nul' % defs, 'if errorlevel 1 goto fail',
             'link YJMAIN+YJKEY+YJMOUSE+YJMENU+YJRULE+YJDRAW+YJFONT,YJSTRESS.EXE; > nul',
             'if errorlevel 1 goto fail',
             'masm MINIKEY.ASM; > nul', 'if errorlevel 1 goto fail', 'link MINIKEY; > nul',
             'if errorlevel 1 goto fail']
    if not dos.run('SB', build):
        raise SystemExit('build failed')
    moves = 'enter left left left enter right right right up up up up up up up enter left down down enter u u'
    tsr = {'mini': 'MINIKEY', 'none': None}.get(variant, 'YJSTRESS')
    body = ['cls'] + (['%s > nul' % tsr] if tsr else [])
    for k in range(3):
        start = 'enter enter ' if k == 0 else ''   # first time: main menu, New game, Two players
        body += ['autotype -w 0.2 -p 0.15 ' + ' '.join(['f12'] * 30), 'TWAIT 120 > nul',
                 'autotype -w 0.2 -p 0.12 f12 ' + start + moves + ' f12', 'TWAIT 80 > nul', 'TWAIT 0 F > nul']
    if tsr:
        body += ['%s /U > nul' % tsr]
    if variant == 'nospk':
        dos.extra = b'[speaker]\r\npcspeaker=false\r\n\r\n'
    if variant == 'minwin':
        verify.SHOW = 7                     # SW_SHOWMINNOACTIVE
    hangs = 0
    for i in range(rounds):
        ok = dos.run('S%d' % i, body, timeout=90)
        hangs += not ok
        print(variant, 'round', i, 'ok' if ok else 'HANG', flush=True)
    print(variant, 'hangs %d/%d' % (hangs, rounds))


if __name__ == '__main__':
    main()
