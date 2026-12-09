"""Key-delivery comparison: does DOSBox-X AUTOTYPE deliver every key?

Ten batches of "a b c d e" are typed while TWAIT keeps the foreground busy;
after each batch DEBUG reads the BIOS keyboard buffer.  A session that does
not finish within 120 s counts as a freeze.

usage: python keyloss.py MODE SESSIONS
  none     no resident program
  minikey  MINIKEY.ASM: hooks INT 09H, reads port 60H, passes keys on
  mini15   MINI15.ASM: hooks INT 15H, passes keys on (never reads port 60H)
  yijian   YIJIAN with the board hidden (keys pass straight to DOS)
"""
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(HERE / 'tests'))
import verify  # noqa: E402


def buffer_text(path):
    mem = verify.parse_dump(verify.read(path).splitlines())
    head, tail = mem[0x1A] | mem[0x1B] << 8, mem[0x1C] | mem[0x1D] << 8
    chars, q = '', head
    while q != tail and len(chars) < 16:
        chars += chr(mem[q])
        q = q + 2 if q + 2 < 0x3E else 0x1E
    return chars


def main():
    mode, sessions = sys.argv[1], int(sys.argv[2])
    dos = verify.Dos(HERE.parents[1])
    y = 'd:\\tests\\yj\\'
    prog = {'yijian': 'YIJIAN', 'minikey': 'MINIKEY', 'mini15': 'MINI15'}.get(mode)
    if prog in ('MINIKEY', 'MINI15'):
        verify.dos_text(dos.work / (prog + '.ASM'), (HERE / 'tests' / (prog + '.ASM')).read_text(encoding='ascii'))
        if not dos.run('KB', ['masm %s.ASM; > nul' % prog, 'if errorlevel 1 goto fail',
                              'link %s; > nul' % prog, 'if errorlevel 1 goto fail']):
            raise SystemExit('build failed')
    verify.dos_text(dos.scratch / 'KBUF.IN', 'd 40:1a l 24\nq\n')
    frozen = 0
    for s in range(sessions):
        lines = ['cls'] + (['%s > nul' % prog] if prog else [])
        for b in range(10):
            lines += ['autotype -w 0.2 -p 0.15 a b c d e', 'TWAIT 30 > nul',
                      'debug < %sKBUF.IN > %sKL%d.OUT' % (y, y, b), 'TWAIT 0 F > nul']
        if prog:
            lines += ['%s /U > nul' % prog]
        for f in dos.scratch.glob('KL*.OUT'):
            f.unlink()
        ok = dos.run('KL', lines, timeout=120)
        frozen += not ok
        bad = sum(1 for b in range(10) if not (dos.scratch / ('KL%d.OUT' % b)).exists()
                  or buffer_text(dos.scratch / ('KL%d.OUT' % b)) != 'abcde')
        print(mode, 'session', s, 'finished' if ok else 'FROZE', 'batches missing keys:', bad, flush=True)
    print(mode, 'froze %d/%d' % (frozen, sessions))


if __name__ == '__main__':
    main()
