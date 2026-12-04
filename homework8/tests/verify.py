"""Build the modular DOS payroll table and verify bytes, divisions and output."""
import argparse
import csv
import hashlib
import io
import json
import os
from pathlib import Path
import random
import re
import shutil
import struct
import subprocess

HERE=Path(__file__).resolve().parents[1]
MODULES=('H8MAIN','H8DATA','H8BUILD','H8OUT','H8MATH')
INCOMES=[16,22,382,1356,2390,8000,16000,24486,50065,97479,140417,
         197514,345980,590827,803530,1183000,1843000,2759000,3753000,4649000,5937000]
STAFF=[3,7,9,13,28,38,130,220,476,778,1001,1442,2258,2793,4037,5635,8226,11542,14430,15257,17800]
ERROR='Error: employee count is zero or average exceeds 65535.\n'

def dos_text(path,text):
    path.write_bytes(text.replace('\r\n','\n').replace('\n','\r\n').encode('ascii'))

def text_row(year,income,staff,average):
    return f'{year:<16}{income:<16}{staff:<16}{average}\n'

def expected_output(incomes=INCOMES,staff=STAFF):
    return ''.join(text_row(1975+i,n,d,n//d) for i,(n,d) in enumerate(zip(incomes,staff)))

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--course-root',type=Path,default=HERE.parents[1])
    parser.add_argument('--build-only',action='store_true')
    args=parser.parse_args(); course=args.course_root.resolve()
    work,scratch=course/'dos/work',course/'dos/tests/H8'
    scratch.mkdir(parents=True,exist_ok=True)
    for name in ('bin','logs','output'):(HERE/name).mkdir(exist_ok=True)
    for p in (HERE/'src').iterdir():dos_text(work/p.name,p.read_text(encoding='ascii'))
    def read(path):return path.read_text(encoding='cp437')
    def launch(tag,lines):
        marker=scratch/(tag+'.OK'); marker.unlink(missing_ok=True)
        script='H8'+tag+'.BAT'
        dos_text(scratch/script,'\n'.join(['@echo off','cd \\work',*lines,
            f'echo PASS > d:\\tests\\h8\\{marker.name}','goto end',':fail',':end'])+'\n')
        config=course/'tmp'/('H8'+tag+'.conf')
        config.write_bytes((course/'dosbox-course.conf').read_bytes()+
            f'\r\ncall d:\\tests\\h8\\{script}\r\nexit\r\n'.encode('ascii'))
        env=os.environ.copy(); env.pop('SDL_VIDEODRIVER',None);env.pop('SDL_AUDIODRIVER',None)
        startup=subprocess.STARTUPINFO();startup.dwFlags|=subprocess.STARTF_USESHOWWINDOW
        startup.wShowWindow=subprocess.SW_HIDE
        p=subprocess.run([str(course/'tools/dosbox-x/dosbox-x.exe'),'-noconsole','-conf',str(config)],
            cwd=scratch,env=env,startupinfo=startup,creationflags=subprocess.CREATE_NO_WINDOW,
            stdout=subprocess.PIPE,stderr=subprocess.STDOUT,timeout=60)
        if p.returncode or not marker.exists() or read(marker).strip()!='PASS':
            raise RuntimeError(f'DOS {tag} failed: inspect {scratch}')
    checks={}; commands=[]
    for module in MODULES:
        commands += [f'masm {module}.ASM,{module}.OBJ,{module}.LST; > d:\\tests\\h8\\{module}.LOG',
                     'if errorlevel 1 goto fail']
    commands += ['link H8MAIN+H8DATA+H8BUILD+H8OUT+H8MATH,H8PAY.EXE,H8PAY.MAP /MAP; > d:\\tests\\h8\\LINK.LOG',
                 'if errorlevel 1 goto fail']
    launch('BUILD',commands)
    for module in MODULES:
        checks[module+'_clean']=all(re.search(r'0\s+'+kind,read(scratch/(module+'.LOG')))
            for kind in ('Warning Errors',r'Severe\s+Errors'))
    checks['link_clean']=not re.search(r'\b(error|warning)\b',read(scratch/'LINK.LOG'),re.I)
    if not all(checks.values()):raise RuntimeError(str(checks))
    mapping=read(work/'H8PAY.MAP')
    def symbol(name):
        m=re.search(r'\b([0-9A-F]{4}):([0-9A-F]{4})\s+'+name+r'\b',mapping,re.I)
        if not m:raise RuntimeError('Missing symbol '+name)
        return tuple(int(v,16) for v in m.groups())
    names=('START','YEARS','INCOME','STAFF','ROWS','BUILD_CALL','TABLE_DONE','PRINT_CALL','PRINT_DONE',
           'BUILD_DIV','BUILD_DIV_RETURN','STORE_AVG','DIV32','DIV_HIGH','DIV_LOW','DIV_RETURN',
           'FORMAT_CALL','FORMAT_RETURN','PRINT_DIV','PRINT_DIV_RETURN','PRINT_U32')
    symbols={n:symbol(n) for n in names}
    def off(n):return f'{symbols[n][1]:x}'
    exe=(work/'H8PAY.EXE').read_bytes(); header=struct.unpack_from('<H',exe,8)[0]*16
    def filepos(n):return header+symbols[n][0]*16+symbols[n][1]
    checks['source_years']=exe[filepos('YEARS'):filepos('YEARS')+84]==''.join(str(y) for y in range(1975,1996)).encode()
    checks['source_incomes']=list(struct.unpack_from('<21I',exe,filepos('INCOME')))==INCOMES
    checks['source_staff']=list(struct.unpack_from('<21H',exe,filepos('STAFF')))==STAFF
    checks['table_initializer']=exe[filepos('ROWS'):filepos('ROWS')+336]==b'year summ ne ?? '*21
    checks['separate_source_table_segments']=symbols['ROWS'][0]!=symbols['YEARS'][0]
    print('Five modules compiled; source arrays and 336-byte table initializer verified.',flush=True)
    if args.build_only:
        print(mapping,flush=True);return
    setup=['tm 1','t','t','t','t']
    # Fill once, save the exact memory image, then run the normal printer.
    fill=setup+['g '+off('TABLE_DONE'),'r','d es:0 l20','d es:140 l10',
        'n d:\\tests\\h8\\TABLE.BIN','r bx','0','r cx','150','w es:0','g','q']
    # Two real divisions while converting the largest supplied income by base 10.
    trace=setup+['r ax','9768','r dx','5a','r bx','a','r ip',off('BUILD_DIV'),
        'r','t','g '+off('DIV_HIGH'),'r','t','r','g '+off('DIV_LOW'),'r','t','r',
        'g '+off('BUILD_DIV_RETURN'),'r','q']
    # The output module must use the destination table, not the original arrays.
    mutation=setup+['g '+off('TABLE_DONE'),'e es:0 32 30 34 30','e es:5 40 e2 01 00',
        'e es:a 0c 00','e es:d 28 23','r ip',off('PRINT_CALL'),'g','q']
    rng=random.Random(20261204)
    divcases=[(0,1),(1,1),(65535,1),(65536,1),(655359,10),(655360,10),(5937000,17800),
        (5937000,10),(0xffffffff,10),(0xffffffff,1),(0xffffffff,65535),
        (4294836225,65535),(0,0),(1,0),(0xffffffff,0)]
    divcases += [(rng.randrange(2**32),rng.randrange(1,65536)) for _ in range(256)]
    divlines=setup+['r si','1357','r di','2468','r bp','369c']
    for n,d in divcases:
        divlines += ['r ax',f'{n&65535:x}','r dx',f'{n>>16:x}','r bx',f'{d:x}',
                     'r ip',off('BUILD_DIV'),'g '+off('BUILD_DIV_RETURN'),'r']
    divlines+=['q']
    numbers=sorted({0,1,65535,65536,655359,655360,5937000,2147483647,4294836225,4294967295,
                    *(10**i+j for i in range(1,10) for j in (-1,0,1))})
    fmtlines=setup+['r bx','1234','r si','1357','r di','2468','r bp','369c']
    for n in numbers:
        fmtlines += ['r ax',f'{n&65535:x}','r dx',f'{n>>16:x}','r ip',off('FORMAT_CALL'),
                     'g '+off('FORMAT_RETURN'),'r']
    fmtlines+=['q']
    scripts={'TABLE':fill,'TRACE32':trace,'TABONLY':mutation,'DIVTEST':divlines,'FMTTEST':fmtlines}
    commands=['H8PAY > d:\\tests\\h8\\NORMAL.OUT','if errorlevel 1 goto fail']
    for name,lines in scripts.items():
        dos_text(scratch/(name+'.IN'),'\n'.join(lines)+'\n')
        commands.append(f'debug H8PAY.EXE < d:\\tests\\h8\\{name}.IN > d:\\tests\\h8\\{name}.DBG')
    variants=[(0,1),(65535,1),(65536,1),(4294836225,65535),(0xffffffff,65535),
              (1,0),(0,0),(655360,10),(655359,10),(0xffffffff,1),(65536,2),(5937000,17800)]
    for i,(n,d) in enumerate(variants):
        blob=bytearray(exe);struct.pack_into('<I',blob,filepos('INCOME'),n);struct.pack_into('<H',blob,filepos('STAFF'),d)
        name=f'V{i:02d}';(scratch/(name+'.EXE')).write_bytes(blob)
        valid=d!=0 and n//d<=65535
        commands += [f'd:\\tests\\h8\\{name} > d:\\tests\\h8\\{name}.OUT',
                     'if errorlevel 2 goto fail',
                     'if errorlevel 1 goto fail' if valid else 'if not errorlevel 1 goto fail']
    launch('RUN',commands)
    checks['normal_output_exact']=read(scratch/'NORMAL.OUT')==expected_output()
    checks['normal_21_rows']=len(read(scratch/'NORMAL.OUT').splitlines())==21
    raw=(scratch/'TABLE.BIN').read_bytes()
    checks['table_336_bytes']=len(raw)==336
    table_rows=[]
    for i,(n,d) in enumerate(zip(INCOMES,STAFF)):
        row=raw[i*16:(i+1)*16];year=str(1975+i).encode()
        checks[f'row_{i+1:02d}_year']=row[:4]==year
        checks[f'row_{i+1:02d}_income']=row[5:9]==struct.pack('<I',n)
        checks[f'row_{i+1:02d}_staff']=row[10:12]==struct.pack('<H',d)
        checks[f'row_{i+1:02d}_average']=row[13:15]==struct.pack('<H',n//d)
        checks[f'row_{i+1:02d}_spaces']=bytes(row[p] for p in (4,9,12,15))==b'    '
        table_rows.append((1975+i,n,d,n//d,n%d,f'{i*16:04X}',row.hex(' ').upper()))
    def states(log):
        result=[]
        for block in re.findall(r'^-r\n(.*?)(?=^-|\Z)',log,re.M|re.S):
            regs={k:int(v,16) for k,v in re.findall(r'([A-Z]{2})=([0-9A-F]{4})',block)}
            regs['CF']=bool(re.search(r'\bCY\b',block));result.append(regs)
        return result
    dregs=states(read(scratch/'DIVTEST.DBG'))
    checks['division_cases_recorded']=len(dregs)==len(divcases)
    division_rows=[]
    for i,((n,d),r) in enumerate(zip(divcases,dregs)):
        q=(r['DX']<<16)|r['AX'];rem=r['CX']
        arithmetic=(r['CF'] and q==n) if d==0 else (not r['CF'] and q==n//d and rem==n%d)
        saved=r['SP']==0x200 and r['BX']==d and r['SI']==0x1357 and r['DI']==0x2468 and r['BP']==0x369c
        checks[f'division_{i:03d}']=arithmetic and saved
        division_rows.append((n,d,'' if d==0 else n//d,'' if d==0 else n%d,q,rem,r['CF'],arithmetic and saved))
    flog=read(scratch/'FMTTEST.DBG');fregs=states(flog)
    printed=re.findall(r'^-g [^\n]+\n([0-9]+)AX=',flog,re.M)
    checks['format_cases_recorded']=len(printed)==len(fregs)==len(numbers)
    format_rows=[]
    for n,text,r in zip(numbers,printed,fregs):
        ok=(text==str(n) and r['CX']==len(str(n)) and r['SP']==0x200
            and ((r['DX']<<16)|r['AX'])==n and r['BX']==0x1234 and r['SI']==0x1357
            and r['DI']==0x2468 and r['BP']==0x369c)
        checks[f'format_{n}']=ok;format_rows.append((n,text,r['CX'],ok))
    changed=text_row(2040,123456,12,9000)+''.join(expected_output().splitlines(keepends=True)[1:])
    checks['printer_reads_table_only']=changed in read(scratch/'TABONLY.DBG')
    for i,(n,d) in enumerate(variants):
        valid=d!=0 and n//d<=65535
        wanted=expected_output([n]+INCOMES[1:],[d]+STAFF[1:]) if valid else ERROR
        checks[f'variant_{i:02d}']=read(scratch/f'V{i:02d}.OUT')==wanted
    trace_states=states(read(scratch/'TRACE32.DBG'))
    checks['trace32_six_stops']=len(trace_states)==6
    if len(trace_states)==6:
        before,high_before,high_after,low_before,low_after,after=trace_states
        checks['trace32_high_division']=high_before['DX']==0 and high_before['AX']==90 and high_after['AX']==9 and high_after['DX']==0
        checks['trace32_low_division']=low_before['AX']==0x9768 and low_before['DX']==0 and low_after['AX']==3876 and low_after['DX']==0
        checks['trace32_final_quotient']=(after['DX']<<16|after['AX'])==593700 and after['CX']==0 and after['SP']==before['SP']
    for name in scripts:
        checks[name+'_debug_no_errors']=not re.search(r'\^\s*error|file not found|divide error|division overflow|syntax error',read(scratch/(name+'.DBG')),re.I)
    checks['table_program_normal_exit']='Program terminated normally (0000)' in read(scratch/'TABLE.DBG')
    checks['table_print_program_normal_exit']='Program terminated normally (0000)' in read(scratch/'TABONLY.DBG')
    for p in [*scratch.glob('*.LOG'),*scratch.glob('*.DBG'),*(scratch/(n+'.IN') for n in scripts),
              *(work/(m+'.LST') for m in MODULES),work/'H8PAY.MAP',scratch/'TABLE.BIN']:
        shutil.copy2(p,HERE/'logs'/p.name)
    shutil.copy2(work/'H8PAY.EXE',HERE/'bin/H8PAY.EXE')
    shutil.copy2(scratch/'NORMAL.OUT',HERE/'output/H8PAY.txt')
    for i in (2,3,5):shutil.copy2(scratch/f'V{i:02d}.OUT',HERE/'output'/f'boundary_{i:02d}.txt')
    def csv_file(name,header,rows):
        buf=io.StringIO(newline='');w=csv.writer(buf,lineterminator='\n');w.writerow(header);w.writerows(rows)
        (HERE/'logs'/name).write_text(buf.getvalue(),encoding='utf-8')
    csv_file('逐年结果.csv',('year','income','staff','average','remainder','offset','hex'),table_rows)
    csv_file('除法测试.csv',('dividend','divisor','expected_q','expected_r','actual_q','actual_r','CF','pass'),division_rows)
    csv_file('十进制输出测试.csv',('value','printed','digits','pass'),format_rows)
    failed=[k for k,v in checks.items() if not v]
    summary={'status':'FAIL' if failed else 'PASS','passed':sum(bool(v) for v in checks.values()),'total':len(checks),
        'failed':failed,'asm_modules':list(MODULES),'table_bytes':len(raw),'rows':21,
        'division_cases':len(divcases),'format_cases':len(numbers),'program_boundary_cases':len(variants),
        'symbols':{k:f'{v[0]:04X}:{v[1]:04X}' for k,v in symbols.items()},
        'trace32':[{k:(int(v) if k=='CF' else f'{v:04X}') for k,v in r.items()} for r in trace_states],
        'checks':checks,'sha256':{str(p.relative_to(HERE)).replace('\\','/'):hashlib.sha256(p.read_bytes()).hexdigest()
            for folder in ('src','bin') for p in (HERE/folder).iterdir()}}
    (HERE/'验证结果.json').write_text(json.dumps(summary,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
    print(json.dumps({k:v for k,v in summary.items() if k not in ('checks','sha256')},ensure_ascii=False,indent=2),flush=True)
    if failed:raise RuntimeError(str(failed))

if __name__=='__main__':main()
