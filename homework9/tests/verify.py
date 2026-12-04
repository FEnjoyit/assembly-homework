"""Build C16 INTO example, test arithmetic, and trace real INT 4/IRET/IVT."""
import hashlib
import json
import os
from pathlib import Path
import random
import re
import shutil
import subprocess

HERE = Path(__file__).resolve().parents[1]
COURSE = HERE.parents[1]
WORK = COURSE/'dos/work'
SCRATCH = COURSE/'dos/tests/H9'


def write_dos(path, text):
    path.write_bytes(text.replace('\r\n','\n').replace('\n','\r\n').encode('ascii'))


def read(path):
    return path.read_text(encoding='cp437')


def launch(tag, commands):
    marker=SCRATCH/(tag+'.OK');marker.unlink(missing_ok=True)
    batch=SCRATCH/('H9'+tag+'.BAT')
    write_dos(batch,'\n'.join(['@echo off','cd \\work',*commands,
        f'echo PASS > d:\\tests\\h9\\{marker.name}','goto end',':fail',':end'])+'\n')
    conf=COURSE/'tmp'/('H9'+tag+'.conf')
    conf.write_bytes((COURSE/'dosbox-course.conf').read_bytes()+
        f'\r\ncall d:\\tests\\h9\\{batch.name}\r\nexit\r\n'.encode())
    startup=subprocess.STARTUPINFO();startup.dwFlags|=subprocess.STARTF_USESHOWWINDOW;startup.wShowWindow=0
    env=os.environ.copy();env.pop('SDL_VIDEODRIVER',None);env.pop('SDL_AUDIODRIVER',None)
    subprocess.run([str(COURSE/'tools/dosbox-x/dosbox-x.exe'),'-noconsole','-conf',str(conf)],
        cwd=SCRATCH,env=env,startupinfo=startup,creationflags=subprocess.CREATE_NO_WINDOW,
        stdout=subprocess.PIPE,stderr=subprocess.STDOUT,timeout=60,check=True)
    if not marker.exists():raise RuntimeError('DOS batch failed: '+tag)


def states(log):
    result=[]
    for block in re.findall(r'^-r\n(.*?)(?=^-|\Z)',log,re.M|re.S):
        r={k:int(v,16) for k,v in re.findall(r'([A-Z]{2})=([0-9A-F]{4})',block)}
        for name,word in [('OF','OV'),('CF','CY'),('IF','EI')]:r[name]=bool(re.search(r'\b'+word+r'\b',block))
        result.append(r)
    return result


def main():
    SCRATCH.mkdir(parents=True,exist_ok=True)
    for folder in ('bin','logs','output'):(HERE/folder).mkdir(exist_ok=True)
    for p in (HERE/'src').iterdir():
        write_dos(p,p.read_text(encoding='ascii'));shutil.copy2(p,WORK/p.name)
    watcom=COURSE/'tools/watcom'
    env={**os.environ,'WATCOM':str(watcom),'INCLUDE':str(watcom/'h'),
         'PATH':str(watcom/'binnt')+os.pathsep+os.environ['PATH']}
    cc=subprocess.run([str(watcom/'binnt/wcl.exe'),'-0','-ms','-bt=dos','-l=dos','-od','-d2','-s',
        '-k2048','-w=4','-we','-fe=H9INTO.EXE','-fo=H9INTO.OBJ','-fm=H9INTO.MAP','H9INTO.C'],
        cwd=WORK,env=env,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,timeout=40,check=True)
    (SCRATCH/'BUILD.LOG').write_bytes(cc.stdout)
    subprocess.run([str(watcom/'binnt/wdis.exe'),'-s=H9INTO.C','-l=H9INTO.TXT','H9INTO.OBJ'],
        cwd=WORK,env=env,stdout=subprocess.PIPE,check=True,timeout=30)
    dis=read(WORK/'H9INTO.TXT');mapping=read(WORK/'H9INTO.MAP')
    symbols={n:(int(s,16),int(o,16)) for s,o,n in re.findall(r'^([0-9a-f]{4}):([0-9a-f]{4})[+* ]+\s*(\w+)',mapping,re.M|re.I)}
    base=symbols['overflow_handler_'][1]
    into=[int(x,16)+base for x in re.findall(r'^([0-9A-F]{4})\s+CE\s+into',dis,re.M)]
    iret=int(re.search(r'^([0-9A-F]{4})\s+CF\s+iret',dis,re.M)[1],16)+base
    checks={'build_clean':b'0 warnings, 0 errors' in cc.stdout,
        'two_into':len(into)==2,'no_jo_jno':not re.search(r'\s(j[oO]|jn[oO])\s',dis),
        'handler_iret':iret>base}
    for n,address,args in [('ADDOV',into[0],'add 32767 1'),('SUBOV',into[1],'sub -32768 1')]:
        cmds=['d 0:10 l4',f'g {symbols["installed_marker_"][1]:x}','r','d 0:10 l4',
            f'g {address:x}','r',f'g {base:x}','r','d ss:sp l6',f'g {iret:x}','r','d ss:sp l6',
            't','r',f'g {symbols["restored_marker_"][1]:x}','r','d 0:10 l4','g','q']
        write_dos(SCRATCH/(n+'.IN'),'\n'.join(cmds)+'\n')
    normal=['d 0:10 l4',f'g {symbols["installed_marker_"][1]:x}',f'g {into[0]:x}','r',
        f'g {base:x} {into[0]+1:x}','r',f'g {symbols["restored_marker_"][1]:x}','d 0:10 l4','g','q']
    write_dos(SCRATCH/'NOOV.IN','\n'.join(normal)+'\n')
    rng=random.Random(20261204)
    edges=[-32768,-32767,-1,0,1,32766,32767]
    cases=[(op,a,b) for op in ('add','sub') for a in edges for b in edges]
    cases += [(rng.choice(('add','sub')),rng.randrange(-32768,32768),rng.randrange(-32768,32768)) for _ in range(64)]
    commands=['H9INTO > d:\\tests\\h9\\DEMO.OUT','if errorlevel 1 goto fail']
    for i,(op,a,b) in enumerate(cases):
        commands += [f'H9INTO {op} {a} {b} > d:\\tests\\h9\\C{i:03d}.OUT','if errorlevel 1 goto fail']
    invalid=['add 32768 0','sub -32769 0','mul 1 2','add 1x 2','add 9999999999999 1','add 1','add 1 2 3']
    for i,arg in enumerate(invalid):
        commands += [f'H9INTO {arg} > d:\\tests\\h9\\B{i:02d}.OUT','if not errorlevel 1 goto fail']
    for n,args in [('ADDOV','add 32767 1'),('SUBOV','sub -32768 1'),('NOOV','add -1 1')]:
        commands += [f'debug H9INTO.EXE {args} < d:\\tests\\h9\\{n}.IN > d:\\tests\\h9\\{n}.DBG']
    launch('TEST',commands)
    rows=[]
    for i,(op,a,b) in enumerate(cases):
        exact=a+b if op=='add' else a-b; of=not -32768<=exact<=32767
        cf=((a&65535)+(b&65535)>65535) if op=='add' else ((a&65535)<(b&65535))
        wanted=f'{a} {"+" if op=="add" else "-"} {b}: bits={exact&65535:04X} CF={int(cf)} OF={int(of)} traps={int(of)} '
        wanted+=f'OVERFLOW; exact={exact} (outside signed 16-bit range)' if of else f'OK; result={exact}'
        output=read(SCRATCH/f'C{i:03d}.OUT')
        ok=wanted+'\n' in output and f'INT 4 restored: yes; total traps={int(of)}\n' in output
        checks[f'arithmetic_{i:03d}']=ok;rows.append({'op':op,'a':a,'b':b,'exact':exact,'CF':int(cf),'OF':int(of),'pass':ok})
    for i in range(len(invalid)):
        text=read(SCRATCH/f'B{i:02d}.OUT');checks[f'invalid_{i}']=text.startswith('Usage:') and 'custom INT 4' not in text
    traces={}
    for n in ('ADDOV','SUBOV'):
        log=read(SCRATCH/(n+'.DBG'));r=states(log);traces[n]=r
        checks[n+'_trace_count']=len(r)==6
        installed,before,entry,ret,after,restored=r
        checks[n+'_overflow']=before['OF'] and entry['IP']==base
        checks[n+'_hardware_stack']=entry['SP']==before['SP']-6 and not entry['IF']
        checks[n+'_iret_stack']=ret['SP']==entry['SP'] and after['SP']==before['SP']
        checks[n+'_iret_state']=all(after[k]==before[k] for k in ('AX','BX','CX','DX','SI','DI','BP','DS','ES','CS','OF','CF','IF')) and after['IP']==before['IP']+1
        dumps=re.findall(r'0000:0010\s+((?:[0-9A-F]{2} ){3}[0-9A-F]{2})',log)
        checks[n+'_ivt_restore']=len(dumps)==3 and dumps[0]==dumps[2] and dumps[1]!=dumps[0]
        expected=bytes((base&255,base>>8,entry['CS']&255,entry['CS']>>8)).hex(' ').upper()
        checks[n+'_ivt_target']=len(dumps)==3 and dumps[1]==expected
        checks[n+'_normal_exit']='Program terminated normally (0000)' in log
        checks[n+'_debug_clean']=not re.search(r'\^\s*error|syntax error',log,re.I)
    log=read(SCRATCH/'NOOV.DBG');r=states(log);traces['NOOV']=r
    checks['no_overflow_skips_handler']=len(r)==2 and not r[0]['OF'] and r[0]['CF'] and r[1]['IP']==into[0]+1 and r[1]['SP']==r[0]['SP']
    checks['demo_six_traps']='INT 4 restored: yes; total traps=6' in read(SCRATCH/'DEMO.OUT')
    for p in [SCRATCH/'BUILD.LOG',WORK/'H9INTO.MAP',WORK/'H9INTO.TXT',*SCRATCH.glob('*.DBG'),*SCRATCH.glob('*.IN')]:
        shutil.copy2(p,HERE/'logs'/p.name)
    shutil.copy2(WORK/'H9INTO.EXE',HERE/'bin/H9INTO.EXE')
    shutil.copy2(SCRATCH/'DEMO.OUT',HERE/'output/DEMO.txt')
    (HERE/'logs/算术用例.json').write_bytes((json.dumps(rows,ensure_ascii=False,indent=2)+'\n').encode('utf-8'))
    failed=[k for k,v in checks.items() if not v]
    result={'status':'FAIL' if failed else 'PASS','passed':sum(bool(v) for v in checks.values()),'total':len(checks),'failed':failed,
        'arithmetic_cases':len(cases),'invalid_cases':len(invalid),'symbols':{k:f'{v[0]:04X}:{v[1]:04X}' for k,v in symbols.items() if k in ('overflow_handler_','installed_marker_','restored_marker_','checked_add_','checked_sub_')},
        'into_offsets':into,'iret_offset':iret,'traces':traces,'checks':checks,
        'sha256':{str(p.relative_to(HERE)).replace('\\','/'):hashlib.sha256(p.read_bytes()).hexdigest() for folder in ('src','bin') for p in (HERE/folder).iterdir()}}
    (HERE/'验证结果.json').write_bytes((json.dumps(result,ensure_ascii=False,indent=2)+'\n').encode('utf-8'))
    print({k:result[k] for k in ('status','passed','total','failed')},flush=True)
    if failed:raise RuntimeError(str(failed))


if __name__=='__main__':main()
