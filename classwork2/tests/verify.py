"""Build and exercise the real DOS EXE through BIOS state and DEBUG.

Test inputs are placed in the emulated BIOS keyboard data area. INT 16h and
INT 10h still execute normally. These are controlled tests, not manual typing.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import struct
import subprocess

HERE = Path(__file__).resolve().parents[1]


def dos_text(path, value):
    path.write_bytes(value.replace('\r\n', '\n').replace('\n', '\r\n').encode('ascii'))


def states(log):
    result = []
    for block in re.findall(r'^-r\n(.*?)(?=^-|\Z)', log, re.M | re.S):
        r = {k: int(v, 16) for k, v in re.findall(r'([A-Z]{2})=([0-9A-F]{4})', block)}
        r['ZF'] = bool(re.search(r'\bZR\b', block))
        result.append(r)
    return result


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--course-root', type=Path, default=HERE.parents[1])
    args = ap.parse_args()
    course = args.course_root.resolve()
    work, scratch = course / 'dos/work', course / 'dos/tests/C2'
    scratch.mkdir(parents=True, exist_ok=True)
    for name in ('bin', 'logs', 'output'):
        (HERE / name).mkdir(exist_ok=True)
    for p in (HERE / 'src').iterdir():
        dos_text(p, p.read_text(encoding='ascii'))
        shutil.copy2(p, work / p.name)

    def read(p):
        return p.read_text(encoding='cp437')

    def launch(tag, commands):
        marker = scratch / (tag + '.OK')
        marker.unlink(missing_ok=True)
        batch = scratch / ('C2' + tag + '.BAT')
        dos_text(batch, '\n'.join(['@echo off', 'cd \\work', *commands,
            f'echo PASS > d:\\tests\\c2\\{marker.name}', 'goto end', ':fail', ':end']) + '\n')
        config = course / 'tmp' / ('C2' + tag + '.conf')
        config.write_bytes((course / 'dosbox-course.conf').read_bytes() +
            f'\r\ncall d:\\tests\\c2\\{batch.name}\r\nexit\r\n'.encode('ascii'))
        env = os.environ.copy()
        env.pop('SDL_VIDEODRIVER', None)
        env.pop('SDL_AUDIODRIVER', None)
        startup = subprocess.STARTUPINFO()
        startup.dwFlags |= subprocess.STARTF_USESHOWWINDOW
        startup.wShowWindow = subprocess.SW_HIDE
        subprocess.run([str(course / 'tools/dosbox-x/dosbox-x.exe'), '-noconsole', '-conf', str(config)],
            cwd=scratch, env=env, startupinfo=startup, creationflags=subprocess.CREATE_NO_WINDOW,
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=60, check=True)
        if not marker.exists() or read(marker).strip() != 'PASS':
            raise RuntimeError('DOS batch failed: ' + tag)

    launch('BUILD', [
        'masm C2BIOS.ASM,C2BIOS.OBJ,C2BIOS.LST; > d:\\tests\\c2\\BUILD.LOG',
        'if errorlevel 1 goto fail',
        'link C2BIOS.OBJ,C2BIOS.EXE,C2BIOS.MAP /MAP; > d:\\tests\\c2\\LINK.LOG',
        'if errorlevel 1 goto fail'])
    checks = {}
    checks['assembly_clean'] = all(re.search(r'0\s+' + s, read(scratch / 'BUILD.LOG'))
        for s in ('Warning Errors', r'Severe\s+Errors'))
    checks['link_clean'] = not re.search(r'error|warning', read(scratch / 'LINK.LOG'), re.I)
    mapping = read(work / 'C2BIOS.MAP')
    symbols = {n: (int(s, 16), int(o, 16)) for s, o, n in
        re.findall(r'\b([0-9A-F]{4}):([0-9A-F]{4})\s+(\w+)', mapping)}

    def off(name):
        return f'{symbols[name][1]:x}'

    def queue(word=None):
        return ['e 40:1a 1e 00 ' + ('1e' if word is None else '20') + ' 00'] + (
            [] if word is None else [f'e 40:1e {word & 255:02x} {word >> 8:02x}'])

    def save_screen(name):
        return [f'n d:\\tests\\c2\\{name}.BIN', 'r bx', '0', 'r cx', 'fa0', 'w b800:0']

    setup = ['r', 'g ' + off('POLL_KEY'), 'r', 'e 40:17 00', *queue()]
    flags = [0, 1, 2, 3, 4, 8, 0x10, 0x20, 0x40, 0x80, 0x41, 0x82]
    matrix = setup.copy()
    for flag in flags:
        matrix += ['e 40:17 ' + f'{flag:02x}', 'r ip', off('POLL_KEY'),
            'g ' + off('SHIFT_CHECKED'), 'r',
            'g ' + off('POLL_KEY') + ' ' + off('FINISH'), 'r']
    matrix += ['e 40:17 00', 'q']
    # ASCII/scan pairs: ordinary input, CR, column-zero BS, erase, F1, Up, Ctrl-C.
    keys = [0x1e61, 0x3062, 0x2e63, 0x3920, 0x0231, 0x0332, 0x0433,
            0x1c0d, 0x0e08, 0x2d78, 0x1579, 0x2c7a, 0x0e08, 0x0c2d,
            0x3b00, 0x4800, 0x2e03, 0x1e41]
    echo = setup.copy()
    for i, key in enumerate(keys):
        echo += ['e 40:17 ' + ('40' if i == len(keys)-1 else '00'), *queue(key),
            'g ' + off('KEY_CHECKED'), 'r', 'g ' + off('KEY_READ'), 'r',
            'g ' + off('ECHO_DONE'), 'r']
    echo += save_screen('ECHO') + ['e 40:17 01', 'g ' + off('EXIT_RETF')]
    echo += save_screen('FINISHED') + ['e 40:17 00', 'g', 'q']
    # All 95 printable ASCII bytes run through the polling/read/echo path.
    ascii_script = setup.copy()
    for value in range(32, 127):
        ascii_script += queue(0x1000 | value) + ['g ' + off('KEY_READ'), 'r',
            'g ' + off('ECHO_DONE'), 'r']
    ascii_script += save_screen('ASCII') + ['q']
    scripts = {'FLAGS': matrix, 'ECHO': echo, 'ASCII': ascii_script}
    for name, flag in [('LEFT', 2), ('RIGHT', 1), ('BOTH', 3)]:
        # Empty queue: Shift alone must terminate; trace RETF to PSP:0000.
        scripts[name] = setup + [f'e 40:17 {flag:02x}', 'g ' + off('SHIFT_CHECKED'), 'r',
            'g ' + off('EXIT_RETF'), 'r', 'd ss:fc l4', 'e 40:17 00',
            't', 'r', 'u cs:0 l2', 'g', 'q']
    # Shift takes precedence even when a character is pending.
    scripts['PENDING'] = setup + queue(0x1e61) + ['e 40:17 02',
        'g ' + off('FINISH'), 'r', 'd 40:1a l4', *save_screen('PENDING'),
        'e 40:17 00', 'g', 'q']
    # Shift pressed after reading a key: the second check must suppress echo.
    scripts['LATE'] = setup + queue(0x1e61) + ['g ' + off('KEY_READ'), 'r',
        'e 40:17 01', 'g ' + off('FINISH'), 'r', *save_screen('LATE'),
        'e 40:17 00', 'g', 'q']
    scripts['IDLE'] = setup + ['g ' + off('KEY_CHECKED'), 'r', 'g ' + off('POLL_KEY'), 'r',
        'g ' + off('KEY_CHECKED'), 'r', 'g ' + off('POLL_KEY'), 'r', 'q']
    exe = (work / 'C2BIOS.EXE').read_bytes()
    header = struct.unpack_from('<H', exe, 8)[0]*16
    code = exe[header+symbols['START'][0]*16:]
    checks['no_int21_machine_code'] = b'\xcd\x21' not in code
    checks['bios_keyboard_and_display'] = b'\xcd\x16' in code and b'\xcd\x10' in code
    checks['far_return_exit'] = code[symbols['EXIT_RETF'][1]] == 0xcb
    for name, script in scripts.items():
        dos_text(scratch / (name + '.IN'), '\n'.join(script) + '\n')
    launch('TEST', [f'debug C2BIOS.EXE < d:\\tests\\c2\\{name}.IN > d:\\tests\\c2\\{name}.DBG'
        for name in scripts])
    logs = {n: read(scratch / (n+'.DBG')) for n in scripts}
    records = {n: states(s) for n, s in logs.items()}
    fregs = records['FLAGS'][2:]
    checks['flag_record_count'] = len(fregs) == 2*len(flags)
    for i, flag in enumerate(flags):
        observed, branch = fregs[i*2:i*2+2]
        expected = symbols['FINISH' if flag & 3 else 'POLL_KEY'][1]
        checks[f'flags_{flag:02x}'] = observed['AX'] & 255 == flag and branch['IP'] == expected
    eregs = records['ECHO'][2:]
    checks['echo_record_count'] = len(eregs) == 3*len(keys)
    for i, key in enumerate(keys):
        peek, consumed, echoed = eregs[3*i:3*i+3]
        checks[f'key_{i:02d}'] = (not peek['ZF'] and peek['AX'] == key and consumed['AX'] == key
            and echoed['AX'] == key and all(r['SP'] == 0xfc for r in (peek, consumed, echoed)))
    aregs = records['ASCII'][2:]
    checks['ascii_record_count'] = len(aregs) == 190
    for i, value in enumerate(range(32, 127)):
        received, echoed = aregs[i*2:i*2+2]
        checks[f'ascii_{value:02x}'] = received['AX'] & 255 == value and echoed['SP'] == 0xfc

    def screen(name):
        raw = (scratch / (name+'.BIN')).read_bytes()
        assert len(raw) == 4000
        return [raw[i*160:(i+1)*160:2].decode('cp437') for i in range(25)]

    checks['echo_screen'] = screen('ECHO')[1].rstrip() == 'abc 123' and screen('ECHO')[2].rstrip() == 'xy-A'
    checks['ascii_screen'] = ''.join(screen('ASCII')[1:3])[:95] == ''.join(chr(c) for c in range(32, 127))
    checks['exit_message'] = 'Shift pressed. Bye!' in '\n'.join(screen('FINISHED'))
    checks['pending_no_echo'] = screen('PENDING')[1].strip() == ''
    checks['late_shift_no_echo'] = screen('LATE')[1].strip() == ''
    for name, flag in [('LEFT', 2), ('RIGHT', 1), ('BOTH', 3)]:
        initial, ready, status, before, after = records[name]
        checks[name+'_shift_value'] = status['AX'] & 255 == flag
        checks[name+'_return_stack'] = ready['SP'] == before['SP'] == initial['SP']-4
        checks[name+'_retf_psp'] = after['CS'] == initial['DS'] and after['IP'] == 0 and after['SP'] == initial['SP']
        checks[name+'_psp_int20'] = bool(re.search(r'CD20\s+INT\s+20', logs[name]))
        checks[name+'_terminated'] = 'Program terminated normally (0000)' in logs[name]
    # DEBUG aligns the dump address to 16 bytes and indents the requested field.
    checks['pending_preserved'] = bool(re.search(r'0040:0010[^\n]*1E 00 20 00', logs['PENDING']))
    checks['pending_exit_branch'] = records['PENDING'][-1]['IP'] == symbols['FINISH'][1]
    checks['late_exit_branch'] = records['LATE'][-1]['IP'] == symbols['FINISH'][1]
    idle = records['IDLE'][2:]
    checks['empty_queue_polls_twice'] = len(idle) == 4 and all(idle[i]['ZF'] for i in (0, 2)) and all(
        idle[i]['IP'] == symbols['POLL_KEY'][1] for i in (1, 3))
    for name, log in logs.items():
        checks[name+'_debug_clean'] = not re.search(r'\^\s*error|file not found|syntax error', log, re.I)
    for name in ('ECHO', 'PENDING', 'LATE'):
        checks[name+'_terminated'] = 'Program terminated normally (0000)' in logs[name]
    for name in scripts:
        for ext in ('.IN', '.DBG'):
            shutil.copy2(scratch/(name+ext), HERE/'logs'/(name+ext))
    for p in [scratch/'BUILD.LOG', scratch/'LINK.LOG', work/'C2BIOS.LST', work/'C2BIOS.MAP']:
        shutil.copy2(p, HERE/'logs'/p.name)
    for name in ('ECHO', 'ASCII', 'FINISHED', 'PENDING', 'LATE'):
        shutil.copy2(scratch/(name+'.BIN'), HERE/'logs'/(name+'.BIN'))
        (HERE/'output'/(name+'.txt')).write_bytes(('\n'.join(s.rstrip() for s in screen(name)).rstrip()+'\n').encode('utf-8'))
    shutil.copy2(work/'C2BIOS.EXE', HERE/'bin/C2BIOS.EXE')
    failed = [k for k, v in checks.items() if not v]
    result = {'status': 'FAIL' if failed else 'PASS', 'passed': sum(bool(v) for v in checks.values()),
        'total': len(checks), 'failed': failed, 'method': 'Controlled BIOS data-area inputs; real INT 16h/10h execution; video-memory capture.',
        'symbols': {k: f'{v[0]:04X}:{v[1]:04X}' for k, v in symbols.items()},
        'shift_trace': {n: records[n] for n in ('LEFT', 'RIGHT', 'BOTH')}, 'checks': checks,
        'sha256': {str(p.relative_to(HERE)).replace('\\', '/'): hashlib.sha256(p.read_bytes()).hexdigest()
            for folder in ('src', 'bin') for p in (HERE/folder).iterdir()}}
    (HERE/'验证结果.json').write_bytes((json.dumps(result, ensure_ascii=False, indent=2)+'\n').encode('utf-8'))
    print(json.dumps({k: result[k] for k in ('status', 'passed', 'total', 'failed')}, indent=2), flush=True)
    if failed:
        raise RuntimeError(str(failed))


if __name__ == '__main__':
    main()
