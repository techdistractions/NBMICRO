"""Host-only b124 local qualification. Never overwrite the qualified DIST."""
from pathlib import Path
import argparse, datetime, hashlib, json, os, platform, shutil, struct, subprocess, sys, traceback, zipfile
from hostdata import host_data
ROOT = Path(__file__).resolve().parents[1]
NAMES = ('NBMICRO.EXE', 'NBMICRO3.EXE', 'NBDIAG.EXE')
SHARED = Path(r'C:\Retro\DosBox-X\CDrive\TOOLS')

def digest(p): return hashlib.sha256(p.read_bytes()).hexdigest()

def resolve_jwasm(explicit=None, log=print):
    config = ROOT / 'MAKE.LOCAL'
    setting = None
    if config.is_file():
        for line in config.read_text(encoding='utf-8-sig').splitlines():
            k, sep, v = line.partition('=')
            if sep and k.strip().upper() == 'JWASM_EXE': setting = v.strip().strip('"')
    override = explicit or os.environ.get('JWASM_EXE')
    if override:
        candidates = [override]
    elif setting and setting.lower() != str(SHARED / 'JWASM.EXE').lower():
        candidates = [setting]
    else:
        candidates = [str(SHARED / 'JWASM.EXE'), str(SHARED / 'HOST' / 'JWASM.EXE'), 'JWASM.EXE', 'jwasm']
    for value in candidates:
        log('JWASM candidate: '+value)
        p = Path(os.path.expandvars(value)).expanduser()
        if not p.is_absolute(): p = ROOT / p
        if p.is_file(): return p.resolve()
        found = shutil.which(os.path.expandvars(value))
        if found: return Path(found).resolve()
    raise FileNotFoundError('JWASM not found. Set JWASM_EXE=full path in MAKE.LOCAL (native Windows assembler).')

def run(args, cwd, log, env):
    log('COMMAND: ' + subprocess.list2cmdline([str(x) for x in args]))
    with subprocess.Popen([str(x) for x in args], cwd=cwd, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT) as p:
        for line in p.stdout:
            log(line.decode(errors='replace').rstrip('\r\n'))
        return p.wait()

def check_exe(path, expected_hash, expected_version, metrics):
    b = path.read_bytes()
    def w(o): return struct.unpack_from('<H',b,o)[0]
    assert b[:2] == b'MZ' and (w(4)-1)*512+(w(2) or 512)==len(b), path.name+' MZ length'
    n=struct.unpack_from('<I',b,60)[0]
    assert b[n:n+2]==b'NE' and w(n+0x1c)==2 and w(n+0x3e)==expected_version, path.name+' NE header'
    assert w(n+0x16)==1 and w(n+0x1a)==2 and w(n+0x0e)==2, path.name+' segment registers'
    s=n+w(n+0x22); shift=w(n+0x32)
    co,cl,cf,ca,do,dl,df,da=struct.unpack_from('<8H',b,s); co<<=shift;do<<=shift
    assert 0<co<do and co+cl<=do and do+dl<=len(b) and ca>=cl and da>=dl
    assert da+w(n+0x10)+w(n+0x12)<=65535 and b[co:co+8]==b'\x90'*8
    assert b[do:do+16]==struct.pack('<8H',0,0,5,0,0,0,0,0)
    p=co+cl; count=w(p);assert p+2+count*8<=do
    seen=set()
    for i in range(count):
        typ,flags,off,mod,ordn=struct.unpack_from('<BBHHH',b,p+2+8*i)
        assert (typ,flags)==(3,1) and mod in (1,2,3) and ordn
        while off!=65535:
            assert 0<off<=cl-4 and off not in seen and b[co+off-1]==0x9a and b[co+off+2:co+off+4]==b'\0\0'
            seen.add(off);off=w(co+off)
    data=host_data(b)
    assert len(data)==metrics['expanded_data_bytes'], path.name+' DATA expansion size'
    h=digest(path);assert h==expected_hash,path.name+' metrics hash'
    return {'bytes':len(b),'sha256':h,'ne_version':hex(expected_version),'code_bytes':cl,'data_bytes':dl,'expanded_data_bytes':len(data),'fixup_sites':len(seen)}

def main():
    p=argparse.ArgumentParser(description='Build b124 locally without modifying DIST. No emulator or audit dependencies.')
    p.add_argument('--backend',choices=['jwasm','gnu'],default='jwasm' if os.name=='nt' else 'gnu')
    p.add_argument('--jwasm'); p.add_argument('--check',action='store_true',help='Resolve tools and assemble probe only')
    argv=['--check' if x.upper()=='/CHECK' else x for x in sys.argv[1:]]
    if any(x in ('--help','-h','/?') for x in argv):
        p.print_help();return 0
    stamp=datetime.datetime.now().strftime('%Y%m%d-%H%M%S-%f')
    work=ROOT/'BUILD'/'LOCAL'/stamp;work.mkdir(parents=True)
    output=ROOT/f'OUTPUT({stamp}).ZIP';logpath=work/'MAKE.LOG'
    status={'status':'FAIL','exit_code':1,'native_windows':'NOT RUN','stage':'arguments','files':{},'reference_dist_unchanged':None}
    rc=1; baseline={}
    with logpath.open('w',encoding='utf-8') as f:
        def log(s):
            f.write(s+'\n');f.flush();print(s,flush=True)
        try:
            a=p.parse_args(argv);status['operation']='CHECK' if a.check else 'MAKE';status['backend']=a.backend
            baseline={name:digest(ROOT/'DIST'/name) for name in NAMES if name!='NBDIAG.EXE' or (ROOT/'DIST'/name).is_file()}
            log('PROJECT: '+str(ROOT));log('PYTHON: '+sys.executable+' '+platform.python_version());log('BACKEND: '+a.backend);log('STAGING: '+str(work))
            status['stage']='tool resolution';env=os.environ.copy()
            for k in list(env):
                if k.upper()=='JWASM': del env[k] # JWASM parses this variable as options
            assembler=None
            if a.backend=='jwasm':
                assembler=resolve_jwasm(a.jwasm,log);log('JWASM: '+str(assembler));status['assembler_path']=str(assembler);status['assembler_sha256']=digest(assembler)
            else:
                for name in ('as','ld','objcopy'):
                    tool=shutil.which(name)
                    if not tool: raise FileNotFoundError(name+' not found on PATH')
                    log(name+': '+tool)
            status['stage']='assembler probe'
            if assembler:
                probe=work/'PROBE.ASM';probe.write_text('.8086\n.model tiny\n.code\norg 0\ndb 144,144,144,144,144,144,144,144\nprobe_entry:\nmov ax,1234h\nprobe_ret:\nret\ndw OFFSET probe_entry\ndw OFFSET probe_ret\nend\n',encoding='ascii')
                ret=run([assembler,'-bin','-Fo'+str(work/'PROBE.BIN'),probe],work,log,env)
                if ret: raise RuntimeError('JWASM probe failed (exit '+str(ret)+')')
                assert (work/'PROBE.BIN').read_bytes()==bytes.fromhex('9090909090909090b83412c308000b00'),'JWASM flat binary or symbol offset probe differs'
            else:
                probe=work/'PROBE.S';probe.write_text('.intel_syntax noprefix\n.code16\n.arch i8086\n.text\n.byte 144,144,144,144,144,144,144,144\nprobe_entry:\nmov ax,0x1234\nprobe_ret:\nret\n.word probe_entry\n.word probe_ret\n',encoding='ascii')
                for command in ([shutil.which('as'),'--32','-o',work/'PROBE.O',probe],[shutil.which('objcopy'),'-O','binary','-j','.text',work/'PROBE.O',work/'PROBE.BIN']):
                    ret=run(command,work,log,env)
                    if ret:raise RuntimeError('GNU probe failed (exit '+str(ret)+')')
                assert (work/'PROBE.BIN').read_bytes()==bytes.fromhex('9090909090909090b83412c308000b00'),'GNU flat binary or symbol offset probe differs'
            if not a.check:
                status['stage']='stage sources'
                for folder in ('SRC','TOOLS','EXAMPLES','DOCS'):
                    shutil.copytree(ROOT/folder,work/folder,ignore=shutil.ignore_patterns('__pycache__','*.pyc'))
                status['stage']='assemble and link NE'
                args=[sys.executable,'-u',work/'TOOLS'/'BUILD.PY','--backend',a.backend]
                if assembler:args+=['--jwasm',assembler]
                ret=run(args,work,log,env)
                if ret: raise RuntimeError('Builder exited '+str(ret)+'; see MAKE.LOG and generated assembler files')
                status['stage']='validate generated binaries'
                m=json.loads((work/'BUILD'/'METRICS.JSON').read_text());assert m['version']=='0.0.124' and m['assembler']==a.backend
                ref=json.loads((ROOT/'DOCS'/'B124_REFERENCE.JSON').read_text())
                for name,hash_,v,me,refhash in [('NBMICRO.EXE',m['host_sha256'],0x0201,m['host'],ref['host_sha256']),('NBMICRO3.EXE',m['host3']['sha256'],0x0300,m['host'],ref['host3']['sha256']),('NBDIAG.EXE',m['diagnostic_sha256'],0x0201,m['diagnostic'],ref['diagnostic_sha256'])]:
                    rec=check_exe(work/'DIST'/name,hash_,v,me);rec['matches_b124_gnu_reference']=rec['sha256']==refhash;status['files'][name]=rec
                    log(name+': '+str(rec['bytes'])+' bytes; GNU reference '+('MATCH' if rec['matches_b124_gnu_reference'] else 'DIFF (requires native qualification)'))
                if a.backend=='gnu' and not all(x['matches_b124_gnu_reference'] for x in status['files'].values()):raise RuntimeError('GNU baseline parity failed')
                status['candidate_dist']=str(work/'DIST')
            status['stage']='complete';rc=0
        except BaseException as e:
            log(traceback.format_exc());status['error']=str(e)
        finally:
            status['reference_dist_unchanged']=all((ROOT/'DIST'/n).is_file() and digest(ROOT/'DIST'/n)==h for n,h in baseline.items()) if baseline else None
            if status['reference_dist_unchanged'] is False:rc=1
            status['exit_code']=rc;status['status']='PASS' if rc==0 else 'FAIL'
            log('RESULT: '+status['status']+' | '+status['stage']);log('OUTPUT: '+str(output))
    with zipfile.ZipFile(output,'x',zipfile.ZIP_DEFLATED) as z:
        z.write(logpath,'MAKE.LOG');z.writestr('MAKE.JSON',json.dumps(status,indent=2))
        for file in work.iterdir():
            if file.is_file() and (file.name.startswith('PROBE.') or file.suffix.upper() in ('.ERR','.LST')):z.write(file,file.name)
        if (work/'BUILD').is_dir():
            for file in sorted((work/'BUILD').iterdir()):
                if file.is_file() and file.suffix.upper() in ('.ASM','.S','.ERR','.LST','.BIN','.JSON','.EXE'):z.write(file,'BUILD/'+file.name)
        if rc==0 and (work/'DIST').is_dir():
            for file in sorted((work/'DIST').rglob('*')):
                if file.is_file(): z.write(file,file.relative_to(work).as_posix())
    with zipfile.ZipFile(output) as z: assert z.testzip() is None
    print('Evidence:',output,flush=True)
    return rc

if __name__=='__main__':sys.exit(main())
