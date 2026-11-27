"""Assemble five modules, link one EXE, and verify calendars and CALL/RET traces."""
import argparse
import calendar
import csv
import hashlib
import io
import json
import os
from pathlib import Path
import re
import shutil
import struct
import subprocess

HERE=Path(__file__).resolve().parents[1]
MODULES=('H7MAIN','H7DATA','H7INPUT','H7OUT','H7CALC')

def dos_text(path,text):
    path.write_bytes(text.replace('\r\n','\n').replace('\n','\r\n').encode('ascii'))

def expected(year,month):
    weeks=calendar.Calendar(firstweekday=6).monthdayscalendar(year,month)
    lines=[f'{year}  {calendar.month_name[month]}','Su Mo Tu We Th Fr Sa']
    lines += [' '.join(f'{d:2d}' if d else '  ' for d in week).rstrip() for week in weeks]
    return '\n'.join(lines)+'\n'

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--course-root',type=Path,default=HERE.parents[1])
    parser.add_argument('--build-only',action='store_true')
    args=parser.parse_args()
    course=args.course_root.resolve()
    work,scratch=course/'dos/work',course/'dos/tests/H7'
    scratch.mkdir(parents=True,exist_ok=True)
    for name in ('logs','bin','output'):
        (HERE/name).mkdir(exist_ok=True)
    for p in (HERE/'src').iterdir():
        dos_text(work/p.name,p.read_text(encoding='ascii'))

    def read(p):
        return p.read_text(encoding='cp437')

    def launch(tag,lines):
        marker=scratch/(tag+'.OK')
        marker.unlink(missing_ok=True)
        batch='H7'+tag+'.BAT'
        dos_text(scratch/batch,'\n'.join(['@echo off','cd \\work',*lines,
            f'echo PASS > d:\\tests\\h7\\{marker.name}','goto end',':fail',':end'])+'\n')
        conf=course/'tmp'/('H7'+tag+'.conf')
        conf.write_bytes((course/'dosbox-course.conf').read_bytes()+
            f'\r\ncall d:\\tests\\h7\\{batch}\r\nexit\r\n'.encode('ascii'))
        env=os.environ.copy()
        env.pop('SDL_VIDEODRIVER',None)
        env.pop('SDL_AUDIODRIVER',None)
        startup=subprocess.STARTUPINFO()
        startup.dwFlags |= subprocess.STARTF_USESHOWWINDOW
        startup.wShowWindow=subprocess.SW_HIDE
        proc=subprocess.run([str(course/'tools/dosbox-x/dosbox-x.exe'),'-noconsole','-conf',str(conf)],
            cwd=scratch,env=env,startupinfo=startup,creationflags=subprocess.CREATE_NO_WINDOW,
            stdout=subprocess.PIPE,stderr=subprocess.STDOUT,timeout=60)
        if proc.returncode or not marker.exists() or read(marker).strip()!='PASS':
            raise RuntimeError(f'DOS {tag} failed: {scratch}')

    checks={}
    lines=[]
    for module in MODULES:
        lines += [f'masm {module}.ASM,{module}.OBJ,{module}.LST; > d:\\tests\\h7\\{module}.LOG',
                  'if errorlevel 1 goto fail']
    lines += ['link H7MAIN+H7DATA+H7INPUT+H7OUT+H7CALC,H7CAL.EXE,H7CAL.MAP /MAP; > d:\\tests\\h7\\LINK.LOG',
              'if errorlevel 1 goto fail']
    launch('BUILD',lines)
    for module in MODULES:
        checks[module+'_clean']=all(re.search(r'0\s+'+kind,read(scratch/(module+'.LOG')))
            for kind in ('Warning Errors',r'Severe\s+Errors'))
    checks['link_clean']=not re.search(r'\b(error|warning)\b',read(scratch/'LINK.LOG'),re.I)
    if not all(checks.values()):
        raise RuntimeError(f'Build diagnostics: {checks}')
    mapping=read(work/'H7CAL.MAP')
    def symbol(name):
        match=re.search(r'\b([0-9A-F]{4}):([0-9A-F]{4})\s+'+name+r'\b',mapping,re.I)
        if not match:
            raise RuntimeError('Missing public symbol '+name)
        return tuple(int(v,16) for v in match.groups())
    names=('START','YEAR','MONTH','DAYS','WEEKDAY','DATA_CALL','STACK_CALL','STACK_RETURN',
           'NEAR_CALL','NEAR_RETURN','GET_DAYS','FIRST_DAY','PRINT_CAL','PRINT_CAL_RET',
           'LOCAL_CALL','LOCAL_RETURN','MONTH_DAYS','MONTH_DAYS_RET','FIRST_DAY_RET',
           'MACRO_START','MACRO_END','PRINT_CHAR','READ_NUM')
    symbols={name:symbol(name) for name in names}
    exe=(work/'H7CAL.EXE').read_bytes()
    header=struct.unpack_from('<H',exe,8)[0]*16
    def code(name,size):
        seg,off=symbols[name]
        pos=header+seg*16+off
        return exe[pos:pos+size]
    calls=[]
    for site,target,ret,kind in [('LOCAL_CALL','MONTH_DAYS','MONTH_DAYS_RET','near'),
                                ('NEAR_CALL','PRINT_CAL','PRINT_CAL_RET','near'),
                                ('STACK_CALL','FIRST_DAY','FIRST_DAY_RET','far')]:
        size=3 if kind=='near' else 5
        raw=code(site,size)
        if kind=='near':
            decoded=(symbols[site][0],(symbols[site][1]+3+struct.unpack('<h',raw[1:])[0])&65535)
            ok=raw[0]==0xe8 and decoded==symbols[target] and code(ret,1)==b'\xc3'
        else:
            off,seg=struct.unpack('<HH',raw[1:])
            ok=raw[0]==0x9a and (seg,off)==symbols[target] and code(ret,3)==b'\xca\x04\x00'
        checks[site+'_machine_code']=ok
        calls.append({'site':site,'target':target,'type':kind,'bytes':raw.hex(' ').upper(),
                      'address':f'{symbols[site][0]:04X}:{symbols[site][1]:04X}'})
    checks['combined_mainseg']=symbols['START'][0]==symbols['READ_NUM'][0]==symbols['PRINT_CAL'][0]
    checks['separate_calcseg']=symbols['FIRST_DAY'][0]!=symbols['START'][0]
    # OMF externals/fixups document the separate assembly and link stages.
    objects={}
    for module in MODULES:
        blob=(work/(module+'.OBJ')).read_bytes()
        pos=0; counts={}
        while pos<len(blob):
            tag=blob[pos]; size=struct.unpack_from('<H',blob,pos+1)[0]
            record=blob[pos:pos+3+size]
            assert len(record)==3+size
            counts[f'{tag:02X}']=counts.get(f'{tag:02X}',0)+1
            pos+=3+size
        objects[module]={'bytes':len(blob),'record_counts':counts,'sha256':hashlib.sha256(blob).hexdigest()}
    checks['main_has_external_and_fixup_records']=all(key in objects['H7MAIN']['record_counts'] for key in ('8C','9C'))
    print('Five modules assembled and linked; near/far opcodes checked.',flush=True)
    if args.build_only:
        print(mapping,flush=True)
        return

    cases=[(f'M{(y-1900)*12+m:04d}',f'{y}\n{m}\n',y,m,0)
           for y in range(1900,2100) for m in range(1,13)]
    extra=[('\n2026\n11\n',2026,11,1),('1899\n1900\n2\n',1900,2,1),
        ('2100\n2099\n12\n',2099,12,1),('-1\n2000\n2\n',2000,2,1),
        ('20a6\n2026\n11\n',2026,11,1),('02026\n2026\n11\n',2026,11,1),
        (' 2026\n2026\n11\n',2026,11,1),('2026 \n2026\n11\n',2026,11,1),
        ('2026\n\n11\n',2026,11,1),('2026\n0\n11\n',2026,11,1),
        ('2026\n13\n11\n',2026,11,1),('2026\n-1\n11\n',2026,11,1),
        ('2026\na\n11\n',2026,11,1),('2026\n001\n1\n',2026,1,1),
        ('2026\n 1\n1\n',2026,1,1),('2026\n1 \n1\n',2026,1,1),
        ('2026\n01\n',2026,1,0),('0\n2100\n2000\n0\n13\n2\n',2000,2,4),
        ('9999999999\n2026\n99\n11\n',2026,11,2)]
    cases += [(f'B{i:03d}',*case) for i,case in enumerate(extra)]
    rows=[]
    def body(out):
        match=re.search(r'^\d{4}  [A-Z][a-z]+\nSu Mo Tu We Th Fr Sa\n',out,re.M)
        return out[match.start():] if match else ''
    for start in range(0,len(cases),200):
        part=cases[start:start+200]; batch=[]
        for name,stdin,y,m,errors in part:
            dos_text(scratch/(name+'.IN'),stdin)
            batch += [f'H7CAL < d:\\tests\\h7\\{name}.IN > d:\\tests\\h7\\{name}.OUT',
                      'if errorlevel 1 goto fail']
        launch(f'R{start//200:02d}',batch)
        for name,stdin,y,m,errors in part:
            out=read(scratch/(name+'.OUT'))
            ok=body(out)==expected(y,m) and out.count('Invalid input.')==errors
            checks[name]=ok; rows.append((name,y,m,errors,ok))
            if not ok: raise RuntimeError(f'Calendar mismatch: {name}: {out!r}')
        print(f'Input cases: {min(start+200,len(cases))}/{len(cases)}',flush=True)

    def off(name): return f'{symbols[name][1]:x}'
    def setup(y=2026,m=11):
        raw=struct.pack('<HH',y,m).hex(' ')
        return ['tm 1','t','t',f'e ds:{off("YEAR")} {raw}','r bx','1234','r cx','5678',
                'r si','1357','r di','2468','r bp','369c','r ip',off('DATA_CALL')]
    dump=['r','d ss:sp lc']
    near=setup()+['g '+off('NEAR_CALL'),'u cs:ip l3',*dump,'t',*dump,
          'g '+off('PRINT_CAL_RET'),*dump,'t',*dump,'g','q']
    far=setup(2000,2)+['g '+off('STACK_CALL'),'u cs:ip l5',*dump,'t',*dump,
          't','t','r','d ss:bp la','g '+off('FIRST_DAY_RET'),*dump,'t',*dump,'g','q']
    local=setup()+['t','g '+off('LOCAL_CALL'),'u cs:ip l3',*dump,'t',*dump,
          'g '+off('MONTH_DAYS_RET'),*dump,'t',*dump,'g','q']
    macro_len=symbols['MACRO_END'][1]-symbols['MACRO_START'][1]
    macro=setup()+['g '+off('MACRO_START'),f'u cs:ip l{macro_len:x}',*dump,
                  't','t','t',*dump,'g '+off('MACRO_END'),*dump,'g','q']
    scripts={'NEAR':near,'FAR':far,'LOCAL':local,'MACRO':macro}
    batch=[]
    for name,lines in scripts.items():
        dos_text(scratch/(name+'.IN'),'\n'.join(lines)+'\n')
        batch.append(f'debug H7CAL.EXE < d:\\tests\\h7\\{name}.IN > d:\\tests\\h7\\{name}.DBG')
    selected=[(1900,1),(1900,2),(2000,2),(2026,11),(2099,12)]
    shutil.copy2(HERE.parent/'homework6/bin/H6CAL.EXE',scratch/'H6REF.EXE')
    for i,(y,m) in enumerate(selected):
        name=f'M{(y-1900)*12+m:04d}'
        batch += [f'd:\\tests\\h7\\H6REF < d:\\tests\\h7\\{name}.IN > d:\\tests\\h7\\REF{i}.OUT',
                  'if errorlevel 1 goto fail']
    launch('TRACE',batch)
    traces={}
    event_rows=[]
    for name in scripts:
        log=read(scratch/(name+'.DBG'))
        snapshots=[{k:int(v,16) for k,v in re.findall(r'([A-Z]{2})=([0-9A-F]{4})',block)}
            for block in re.findall(r'^-r\n(.*?)(?=^-|\Z)',log,re.M|re.S)]
        traces[name]=snapshots
        checks[name+'_normal_exit']='Program terminated normally (0000)' in log
        checks[name+'_no_debug_errors']=not re.search(r'\^\s*error|file not found|syntax error',log,re.I)
        for i,s in enumerate(snapshots):
            event_rows.append((name,i+1,*[f'{s[r]:04X}' for r in ('CS','IP','SP','BP','AX','BX','CX','DX','SI','DI')]))
    for name,site,entry,ret,after in [('NEAR','NEAR_CALL','PRINT_CAL','PRINT_CAL_RET','NEAR_RETURN'),
                                    ('LOCAL','LOCAL_CALL','MONTH_DAYS','MONTH_DAYS_RET','LOCAL_RETURN')]:
        states=traces[name]
        checks[name+'_four_stops']=len(states)==4
        if len(states)==4:
            b,e,r,a=states
            checks[name+'_ip']=all(s['IP']==symbols[label][1] for s,label in zip(states,(site,entry,ret,after)))
            checks[name+'_cs']=len({s['CS'] for s in states})==1
            checks[name+'_sp']=e['SP']==b['SP']-2 and r['SP']==e['SP'] and a['SP']==b['SP']
            checks[name+'_registers']=all(a[k]==b[k] for k in ('BX','CX','DX','SI','DI','BP','DS'))
    f=traces['FAR']; checks['far_five_stops']=len(f)==5
    if len(f)==5:
        b,e,frame,r,a=f
        checks['far_cs_ip']=(b['IP']==symbols['STACK_CALL'][1] and e['IP']==symbols['FIRST_DAY'][1]
            and e['CS']!=b['CS'] and a['CS']==b['CS'] and a['IP']==symbols['STACK_RETURN'][1])
        checks['far_sp_and_cleanup']=(b['SP']==0x1fc and e['SP']==0x1f8 and frame['BP']==0x1f6
            and r['SP']==0x1f8 and a['SP']==0x200)
        checks['far_result_and_registers']=a['AX']==2 and all(a[k]==b[k] for k in ('BX','CX','DX','SI','DI','BP','DS'))
    m=traces['MACRO']; checks['macro_three_stops']=len(m)==3
    if len(m)==3:
        b,inside,a=m
        checks['macro_explicit_push_only']=inside['SP']==b['SP']-4 and inside['CX']==2
        checks['macro_restores_state']=all(a[k]==b[k] for k in ('CS','SP','CX','DX'))
    # Stack dumps independently check the saved IP, CS and parameter order.
    def dump_bytes(log):
        blocks=re.findall(r'^-d [^\n]+\n(.*?)(?=^-|\Z)',log,re.M|re.S)
        result=[]
        for block in blocks:
            data=[]
            for line in block.splitlines():
                match=re.match(r'^[0-9A-F]{4}:[0-9A-F]{4}  (.*)',line)
                if match:
                    data += [int(v,16) for v in re.findall(r'\b[0-9A-F]{2}\b',match[1][:48].replace('-',' '))]
            result.append(bytes(data))
        return result
    for name,return_label in [('NEAR','NEAR_RETURN'),('LOCAL','LOCAL_RETURN')]:
        dumps=dump_bytes(read(scratch/(name+'.DBG')))
        checks[name+'_saved_return_ip']=len(dumps)==4 and dumps[1][:2]==struct.pack('<H',symbols[return_label][1])
    dumps=dump_bytes(read(scratch/'FAR.DBG'))
    checks['far_stack_words']=(len(dumps)==5 and dumps[0][:4]==struct.pack('<HH',2000,2)
        and dumps[1][:8]==struct.pack('<HHHH',symbols['STACK_RETURN'][1],f[0]['CS'],2000,2)
        and dumps[2][:10]==struct.pack('<HHHHH',0x369c,symbols['STACK_RETURN'][1],f[0]['CS'],2000,2))
    out_listing=read(work/'H7OUT.LST')
    checks['macro_local_labels_unique']=all(label in out_listing for label in ('??0000','??0001','??0002','??0003'))
    for i,(y,m) in enumerate(selected):
        name=f'M{(y-1900)*12+m:04d}'
        checks[f'homework6_same_{y}_{m}']=read(scratch/f'REF{i}.OUT')==read(scratch/(name+'.OUT'))
        shutil.copy2(scratch/(name+'.OUT'),HERE/'output'/f'{y}_{m:02d}.txt')
    shutil.copy2(scratch/'B017.OUT',HERE/'output/retry.txt')
    shutil.copy2(work/'H7CAL.EXE',HERE/'bin/H7CAL.EXE')
    for p in [*scratch.glob('*.LOG'),*scratch.glob('*.DBG'),
              *(scratch/(name+'.IN') for name in scripts),work/'H7CAL.MAP',
              *(work/(module+'.LST') for module in MODULES)]:
        shutil.copy2(p,HERE/'logs'/p.name)
    (HERE/'logs/OBJECTS.json').write_text(json.dumps(objects,indent=2)+'\n',encoding='utf-8')
    def csv_file(name,header,rows):
        buf=io.StringIO(newline=''); writer=csv.writer(buf,lineterminator='\n')
        writer.writerow(header); writer.writerows(rows)
        (HERE/'logs'/name).write_text(buf.getvalue(),encoding='utf-8')
    csv_file('输入测试.csv',('case','year','month','invalid_lines','pass'),rows)
    csv_file('调用跟踪.csv',('trace','stop','CS','IP','SP','BP','AX','BX','CX','DX','SI','DI'),event_rows)
    failed=[k for k,v in checks.items() if not v]
    summary={'status':'FAIL' if failed else 'PASS','passed':sum(bool(v) for v in checks.values()),
        'total':len(checks),'failed':failed,'asm_modules':list(MODULES),'input_runs':len(rows),
        'calendar_months':2400,'trace_stops':len(event_rows),'calls':calls,
        'symbols':{k:f'{v[0]:04X}:{v[1]:04X}' for k,v in symbols.items()},
        'traces':{k:[{r:f'{n:04X}' for r,n in s.items()} for s in v] for k,v in traces.items()},
        'checks':checks,'sha256':{str(p.relative_to(HERE)).replace('\\','/'):hashlib.sha256(p.read_bytes()).hexdigest()
            for folder in ('src','bin') for p in (HERE/folder).iterdir()}}
    (HERE/'验证结果.json').write_text(json.dumps(summary,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
    print(json.dumps({k:v for k,v in summary.items() if k not in ('checks','sha256','traces')},ensure_ascii=False,indent=2),flush=True)
    if failed: raise RuntimeError(str(failed))

if __name__=='__main__':
    main()
