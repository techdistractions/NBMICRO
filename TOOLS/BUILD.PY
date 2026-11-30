"""Build native NE images from 8086 assembly. Host Python is build-time only.
Primary Windows assembler: JWASM flat binary; GNU binutils backend for Linux.
The small NE packer deliberately keeps NOWN16's early-loader header profile.
"""
from pathlib import Path
from sizereport import report as size_report, emit as size_emit
from hostcompress import pack_host, pack_host_v2, pack_host_v3
import argparse, os, re, shutil, struct, subprocess, sys, json, hashlib
ROOT=Path(__file__).resolve().parents[1]
BUILD=ROOT/'BUILD'; DIST=ROOT/'DIST'
NATIVE_EDIT_ONLY=False
MOD={'KERNEL':1,'GDI':2,'USER':3}
# Named imports prevent confusing adjacent USER ordinal entries.
USER_API={'GetWindowText':36,'SetWindowText':37,'GetWindowTextLength':38,'CreateMenu':151,'ChangeMenu':153,'GetClientRect':33,'MoveWindow':56,'SendMessage':111,'CheckMenuItem':154,'LoadCursor':173,'SetCursor':69,'GetKeyState':106}

def u16(b, off, v): struct.pack_into('<H',b,off,v)
def u32(b, off, v): struct.pack_into('<I',b,off,v)
def align(v,n=16): return (v+n-1)&-n

def icon_payload():
    b=(ROOT/'SRC'/'NBWIN1.ICO').read_bytes()
    assert len(b)==1038 and b[:14]==bytes.fromhex('0100000000004000400008000000')
    # NOWN16 OWNGEN/G22: old NE RT_ICON header is 0101h, not standalone ICO 0001h.
    return b[:1]+b'\x01'+b[2:]+b'\0\0'

def pack_icon(b):
    # Each 8-byte bitmap row is preceded by its repeat count. 128 rows total.
    out=bytearray(b[:14]); rows=[b[i:i+8] for i in range(14,1038,8)]
    i=0
    while i<len(rows):
        j=i+1
        while j<len(rows) and rows[j]==rows[i]:j+=1
        out.append(j-i);out.extend(rows[i]);i=j
    out.append(0)
    return bytes(out)

def pack_runs(data):
    # 1..127 literal bytes, 128+n repeated bytes (n=1..127), zero terminator.
    out=bytearray();i=0
    while i<len(data):
        j=i+1
        while j<len(data) and j-i<127 and data[j]==data[i]:j+=1
        if j-i>=3:out.extend((128+j-i,data[i]));i=j;continue
        start=i;i+=1
        while i<len(data) and i-start<127:
            if i+2<len(data) and data[i]==data[i+1]==data[i+2]:break
            i+=1
        out.append(i-start);out.extend(data[start:i])
    return bytes(out)+b'\0'

def pack_fragment(data):
    """Host-only LZ, 1..127 literal run or 0x80+length, 1-byte distance.
    Optimal token selection; references cannot precede the fragment.
    No decompression in emitted programs. Zero terminates the stream.
    """
    n=len(data);cost=[0]*(n+1);choice=[None]*n
    for i in range(n-1,-1,-1):
        best=min((1+l+cost[i+l],l,0) for l in range(1,min(127,n-i)+1))
        for distance in range(1,min(i,255)+1):
            length=0
            while length<min(127,n-i) and data[i+length]==data[i+length-distance]:length+=1
            for l in range(3,length+1):
                candidate=(2+cost[i+l],l,distance)
                if candidate<best:best=candidate
        cost[i],length,distance=best;choice[i]=(length,distance)
    out=bytearray();i=0
    while i<n:
        l,d=choice[i]
        if d:out.extend((128+l,d))
        else:out.append(l);out.extend(data[i:i+l])
        i+=l
    out.append(0)
    return bytes(out)

def picker_template():
    # Native modal file picker: separate drive/directory/file lists, editable filter.
    b=bytearray(struct.pack('<IB4H',0x80c80000,9,6,6,238,113)+b'\0\0File\0')
    for x,y,w,h,i,style,cls,text in [
        (6,6,158,12,200,0x50810080,0x81,b''),
        (6,21,78,12,207,0x50810080,0x81,b''),
        (90,21,40,12,208,0x50010000,0x80,b'Filter'),
        (6,36,226,10,205,0x50000000,0x82,b''),
        (6,48,34,59,206,0x50a10003,0x83,b''),
        (44,48,83,59,204,0x50a10003,0x83,b''),
        (131,48,101,59,203,0x50a10003,0x83,b''),
        (172,6,60,14,1,0x50010001,0x80,b'OK'),
        (172,22,60,14,2,0x50010000,0x80,b'Cancel')]:
        b+=struct.pack('<5HIB',x,y,w,h,i,style,cls)+text+b'\0\0'
    return bytes(b)

def quickhelp_template():
    # Host-only Win16 native modal dialog. ES_MULTILINE | ES_AUTOVSCROLL |
    # ES_NOHIDESEL, WS_VSCROLL | WS_BORDER | WS_TABSTOP; editable, wraps.
    b=bytearray(struct.pack('<IB4H',0x80c80000,4,6,6,218,96)+b'\0\0QuickHelp\0')
    for x,y,w,h,i,style,cls,text in [
        (6,6,206,66,200,0x50a10144,0x81,b''),
        (6,76,64,14,201,0x50010000,0x80,b'Select All'),
        (76,76,64,14,202,0x50010000,0x80,b'Copy'),
        (146,76,66,14,1,0x50010001,0x80,b'Close')]:
        b+=struct.pack('<5HIB',x,y,w,h,i,style,cls)+text+b'\0\0'
    return bytes(b)

def input_template():
    # Win16 native dialog, static prompt, edit, OK/Cancel.
    b=bytearray(struct.pack('<IB4H',0x80c80000,4,6,6,172,58)+b'\0\0Input\0')
    for x,y,w,h,i,style,cls,text in [(6,5,160,12,201,0x50000000,0x82,b''),(6,19,160,12,200,0x50810080,0x81,b''),(54,37,52,14,1,0x50010001,0x80,b'OK'),(114,37,52,14,2,0x50010000,0x80,b'Cancel')]:
        b+=struct.pack('<5HIB',x,y,w,h,i,style,cls)+text+b'\0\0'
    return bytes(b)+bytes((-len(b))%16)

def ne_image(code, data, name, alloc, legacy=False, stack=0x800, dialog=False, chain_fixups=False):
    """Imported ordinal FAR fixups, separate CODE and automatic DATA; no runtime linker."""
    code=bytearray(code); fixes=[]
    for m in re.finditer(rb'\x9a\xff\xff([\x01-\xff])([\x01-\x03])',code):
        i=m.start()+1; ordinal=code[i+2]; mod=code[i+3]
        code[i+2:i+4]=b'\0\0'; fixes.append((i,mod,ordinal))
    assert fixes and len(code)<65536 and len(data)<=alloc<0xf600
    sites=len(fixes)
    if chain_fixups:
        # Standard non-additive NE imported-ordinal chains, host only.
        groups={}
        for i,m,o in fixes:groups.setdefault((m,o),[]).append(i)
        fixes=[]
        for (m,o),positions in groups.items():
            for i,next_i in zip(positions,positions[1:]+[0xffff]):u16(code,i,next_i)
            fixes.append((positions[0],m,o))
    rel=struct.pack('<H',len(fixes))+b''.join(struct.pack('<BBHHH',3,1,i,m,o) for i,m,o in fixes)
    codeoff=0x540
    dataoff=align(codeoff+len(code)+len(rel))
    if legacy: dataoff=max(dataoff,0x1600)
    dialogoff=align(dataoff+len(data)); dlg=picker_template() if dialog else b''; dlg+=bytes((-len(dlg))%16)
    qhoff=dialogoff+len(dlg); qh=quickhelp_template() if dialog else b''; qh+=bytes((-len(qh))%16)
    iconoff=qhoff+len(qh); icon=icon_payload(); size=iconoff+len(icon)
    h=bytearray(codeoff)
    # Original NOWN16 NBNEGEN.INC early-loader envelope (0x400 NE offset).
    # A normal DOS stub exits cleanly with a readable message.
    h[:2]=b'MZ'; u16(h,2,size%512);u16(h,4,(size+511)//512)
    u16(h,8,0x20);u16(h,0x0c,0xffff);u16(h,0x12,0x1d38);u16(h,0x18,0x40);u32(h,0x3c,0x400)
    stub=bytes.fromhex('8cc88ed8ba1000b409cd21b8014ccd21')+b'Requires Microsoft Windows.\r\n$'
    h[0x200:0x200+len(stub)]=stub
    n=0x400;h[n:n+4]=b'NE\x05\0'
    for p,v in {4:0x126,6:1,0x0c:2,0x0e:2,0x10:0x200,0x12:stack,
                0x14:0,0x16:1,0x18:0,0x1a:2,0x1c:2,0x1e:3,
                0x20:10,0x22:0x40,0x24:0x50,0x26:0x104,0x28:0x10f,
                0x2a:0x115,0x32:4,0x3e:0}.items(): u16(h,n+p,v)
    u32(h,n+0x2c,0x536)
    # IDE only: Win2.03 USER enables ampersand mnemonics for 0201h.
    # Leave emitted guest templates unchanged in this focused repair.
    if dialog: u16(h,n+0x3e,0x0201)
    struct.pack_into('<HHHHHHHH',h,n+0x40,codeoff//16,len(code),0x1d70,len(code),dataoff//16,len(data),0x0c51,alloc)
    # Only legacy RT_ICON #1; no Win3 DIB or group resource.
    struct.pack_into('<12H',h,n+0x50,4,0x8003,1,0,0,iconoff//16,len(icon)//16,0xf030,0x8001,0,0,0)
    if dialog:
        struct.pack_into('<16H',h,n+0x50+22,0x8005,2,0,0,dialogoff//16,len(dlg)//16,0x30,0x8001,0,0,qhoff//16,len(qh)//16,0x30,0x8003,0,0)
    rn=bytes([len(name)])+name.encode('ascii')+b'\0\0\0'; assert len(rn)<=11
    h[n+0x104:n+0x104+len(rn)]=rn
    struct.pack_into('<HHH',h,n+0x10f,1,8,12)
    imports=b'\0\x06KERNEL\x03GDI\x04USER\0';h[n+0x115:n+0x115+len(imports)]=imports
    h[0x536:0x540]=b'\x06NATIVE\0\0\0'
    result=bytes(h)+bytes(code)+rel
    result+=bytes(dataoff-len(result))+data
    result+=bytes(dialogoff-len(result))+dlg+qh+icon
    assert len(result)==size
    return result, {'code_bytes':len(code),'data_bytes':len(data),'data_offset':dataoff,'data_minalloc':alloc,'fixups':len(fixes),'fixup_sites':sites,'chained_fixups':chain_fixups,'file_bytes':size,'stack_bytes':stack,'icon_bytes':len(icon),'icon_offset':iconoff}

def win30_host_image(early, font_offset):
    """Repackage shared host CODE/DATA as a Win3.0 real-mode NE.
    This is a separate deployment binary, not a second compiler in DGROUP.
    Keep the early host and guest Win3.0 export unchanged.
    """
    n=struct.unpack_from('<I',early,0x3c)[0]
    p=n+struct.unpack_from('<H',early,n+0x24)[0]
    ico=struct.unpack_from('<H',early,p+10)[0]*16
    assert early[ico:]==icon_payload()
    b=bytearray(early[:ico]);dib=(ROOT/'SRC'/'NBWIN3.BIN').read_bytes()+bytes(8)
    group=bytes.fromhex('0000010001002020100001000400e80200000200')+bytes(12)
    assert len(dib)==752 and len(group)==32
    dialog_record=early[p+22:p+54]
    assert struct.unpack_from('<H',dialog_record)[0]==0x8005
    b[p:p+76]=bytes(76)
    struct.pack_into('<22H',b,p,4,0x8003,1,0,0,ico//16,47,0x30,0x8002,0,0,
                     0x800e,1,0,0,ico//16+47,2,0x30,0x8001,0,0,0)
    b[p+42:p+74]=dialog_record
    b[n+0x36:n+0x38]=b'\x02\x00'
    u16(b,n+0x3e,0x0300)
    # Distinct resident module identifier; fits the existing 11-byte table.
    assert b[n+0x104:n+0x10c]==b'\x07NBMICRO'
    b[n+0x105:n+0x10c]=b'NBMICR3'
    dataoff=struct.unpack_from('<H',b,n+0x48)[0]*16
    assert b[dataoff+font_offset]==0
    b[dataoff+font_offset]=1
    b+=dib+group
    u16(b,2,len(b)%512);u16(b,4,(len(b)+511)//512)
    return bytes(b)

# Host-only packing: retain the existing NE table formats and segment flags,
# but remove the legacy MZ and NE table padding. Guest exports stay unchanged.
def compact_host_image(legacy):
    n=struct.unpack_from('<I',legacy,60)[0]; assert n==0x400
    new_n=0x80; old_res=struct.unpack_from('<H',legacy,n+0x26)[0]
    new_res=0xa0; table_delta=old_res-new_res
    old_code=struct.unpack_from('<H',legacy,n+0x40)[0]*16
    new_code=align(new_n+old_code-n-table_delta)
    removed=old_code-new_code; assert removed%16==0
    h=bytearray(new_code)
    h[:0x40]=legacy[:0x40]
    # 64-byte DOS header, followed by the original DOS stub and text.
    stub=legacy[0x200:0x200+46]
    assert stub.startswith(bytes.fromhex('8cc88ed8ba1000')) and b'$' in stub
    h[0x40:0x40+len(stub)]=stub
    u16(h,8,4);u16(h,0x0a,16);u16(h,0x0e,0);u16(h,0x10,0x100)
    u32(h,0x3c,new_n)
    h[new_n:new_n+new_res]=legacy[n:n+new_res]
    tail=legacy[n+old_res:old_code]
    h[new_n+new_res:new_n+new_res+len(tail)]=tail
    for off in (4,0x26,0x28,0x2a):
        u16(h,new_n+off,struct.unpack_from('<H',legacy,n+off)[0]-table_delta)
    u32(h,new_n+0x2c,struct.unpack_from('<I',legacy,n+0x2c)[0]-(n-new_n)-table_delta)
    for off in (0x40,0x48):
        u16(h,new_n+off,struct.unpack_from('<H',legacy,n+off)[0]-removed//16)
    # Relocate every native resource record (icon, group, dialog).
    p=new_n+0x50; assert struct.unpack_from('<H',h,p)[0]==4;p+=2
    while struct.unpack_from('<H',h,p)[0]:
        count=struct.unpack_from('<H',h,p+2)[0];p+=8
        for _ in range(count):
            u16(h,p,struct.unpack_from('<H',h,p)[0]-removed//16);p+=12
    assert p+2<=new_n+new_res
    result=h+legacy[old_code:]
    u16(result,2,len(result)%512);u16(result,4,(len(result)+511)//512)
    return bytes(result)

def compact_metrics(h, image):
    n=struct.unpack_from('<I',image,60)[0]
    delta=0x540-struct.unpack_from('<H',image,n+0x40)[0]*16
    return dict(h, file_bytes=len(image),data_offset=h['data_offset']-delta,icon_offset=h['icon_offset']-delta)

class Data:
    def __init__(self): self.b=bytearray(struct.pack('<8H',0,0,5,0,0,0,0,0));self.symbols={}
    def add(self,name,b): self.symbols[name]=len(self.b);self.b.extend(b);return self.symbols[name]
    def z(self,name,n): return self.add(name,bytes(n))
    def s(self,name,s):return self.add(name,s.encode('ascii')+b'\0')
    def const(self,name,n):self.symbols[name]=n
    def keyword_pool(self, words):
        # Longest first: a keyword may point into a longer immutable keyword.
        # No runtime decompressor or additional RAM. Matching stops at NUL.
        stored=[]
        for name,value in sorted(words.items(),key=lambda kv:-len(kv[1])):
            raw=value.encode('ascii')+b'\0'
            for prev,off in stored:
                if prev.endswith(raw):
                    self.const(name,off+len(prev)-len(raw));break
            else:stored.append((raw,self.add(name,raw)))


# Build-only assembler-resolved offsets, stripped from the assembled code.
EXPORTS = {'CMDAPP': ('nb_patch_cmd',), 'INPUTRT': ('nb_patch_input', 'nb_patch_state', 'input_proc'), 'ERRORRT': ('nb_patch_error',), 'TEMPRT': ('temp_leave',), 'DYNGUI': ('gui_list_entry', 'gui_selected_entry'), 'APP': ('nb_cmd_start', 'nb_cmd_end', 'nb_msg_text', 'body'), 'FORMRT': ('form_set_text', 'form_set_check', 'form_send', 'form_get_text', 'form_get_selection', 'form_set_selection', 'form_move', 'form_visible', 'form_enable', 'form_get_state', 'form_list_selected', 'form_scroll', 'form_list_add', 'form_timer', 'form_geometry', 'nb_pic_hook', 'create_control', 'form_default', 'nb_default_resume', 'form_notify_gate', 'nb_notify_resume', 'form_exit'), 'PICRT': ('pic_native', 'nb_pic_proc_patch', 'pic_load', 'pic_clear', 'pic_wndproc'), 'GRAPHRT': ('nb_gfx_patch', 'gfx_draw', 'gfx_refresh', 'gfx_setcolor'), 'FSENUMG': ('fs_path_write',), 'FSNOTIFY': ('fs_notify_command', 'fs_notify_default'), 'FSMEMBER': ('fs_drive_write', 'fs_pattern_write', 'nb_fsm_patch')}
SYMBOLS = {}
def sym(name, label):return SYMBOLS[name][label]
def patch_operand(raw, pos, opcode, delta=1):
    if raw[pos:pos+len(opcode)] != opcode:
        raise ValueError(f'Patch at {pos:#x}: expected {opcode.hex()}, got {raw[pos:pos+len(opcode)].hex()}')
    return pos+delta

def expand(src, constants, backend, diagnostic=False):
    lines=[]
    if backend=='gnu':
        lines+=['.intel_syntax noprefix','.code16','.arch i8086','.text','.global start']
        lines += [f'.equ {k}, {v}' for k,v in constants.items()]
        lines += ['.byte '+','.join(['144']*8)]
    else:
        lines+=['.8086','.model tiny','.code','org 0']
        lines += [f'{k} EQU {v}' for k,v in constants.items()]
        lines += ['db '+','.join(['144']*8)]
    diag_only=False
    source=src.read_text().replace("@INCLUDE FSENUM", (ROOT/"SRC"/"FSENUM.ASM").read_text())
    source=source.replace("@INCLUDE CMDTAIL",(ROOT/"SRC"/"CMDTAIL.ASM").read_text())
    source=source.replace("@INCLUDE QUICKHELP",(ROOT/"SRC"/"QUICKHELP.ASM").read_text())
    source=source.replace("@INCLUDE DESIGN",(ROOT/"SRC"/"DESIGN.ASM").read_text())
    source=source.replace("@INCLUDE FONTS",(ROOT/"SRC"/"FONTS.ASM").read_text())
    source=source.replace("@INCLUDE SYNTAX", "hl_toggle:\nhl_arm:\nhl_idle:\nhl_event:\nhl_notify:\n    ret" if NATIVE_EDIT_ONLY else (ROOT/"SRC"/"SYNTAX.ASM").read_text())
    source=source.replace("@INCLUDE FPCOMP",(ROOT/"SRC"/"FPCOMP.ASM").read_text())
    source=source.replace("@INCLUDE SINGLERT",(ROOT/"SRC"/"SINGLERT.ASM").read_text())
    source=source.replace("@INCLUDE ERRORCOMP",(ROOT/"SRC"/"ERRORCOMP.ASM").read_text())
    if src.stem=="MICRO":
        d=".byte" if backend=="gnu" else "db"
        def enc(b):return "\n".join(d+" "+",".join(map(str,b[i:i+24])) for i in range(0,len(b),24))
        picblob=bytearray((BUILD/"PICRT.BIN").read_bytes()[8:])
        for m in re.finditer(rb"\x9a\xff\xff([\x01-\xff])([\x01-\x03])",picblob):
            picblob[m.start()+3:m.start()+5]=b"\0\0"
        source=source.replace("@PICBLOB","picrt_blob:\n"+enc(pack_fragment(picblob)))
    if src.stem=="FSENUM":source="start:\n"+source
    for raw in source.splitlines():
        line=raw.split(';',1)[0].strip()
        if not line:continue
        if line=='@DIAG_BEGIN':
            diag_only=True;continue
        if line=='@DIAG_END':
            diag_only=False;continue
        if diag_only and not diagnostic:continue
        if line.startswith('@TRACE '):
            if diagnostic:
                # Preserve caller's DX before loading the message offset.
                lines+=['push dx',f'mov dx,{line.split()[1]}','call trace_box','pop dx']
        elif line.startswith("db ") and backend=="gnu":
            lines.append(".byte "+line[3:])
        elif line.startswith('@NEAR '):
            label=line.split()[1]
            if backend=='gnu':lines+=['.byte 233',f'.word {label} - . - 2']
            else:lines+=['db 233',f'dw {label} - $ - 2']
        elif line=='@JMPPATCH':
            lines.append(('.byte' if backend=='gnu' else 'db')+' 233,52,18')
        elif line.startswith('@MARK '):
            directive='.byte' if backend=='gnu' else 'db'
            lines.append(f'{directive} 222,173,190,239,{line.split()[1]}')
        elif line.startswith('@CALL '):
            _,module,ordinal=line.split(); directive='.byte' if backend=='gnu' else 'db'
            number=USER_API[ordinal] if module=='USER' and ordinal in USER_API else int(ordinal)
            lines.append(f'{directive} 154,255,255,{number},{MOD[module]}')
        elif line.startswith('@PUSH '):
            v=line.split(maxsplit=1)[1];lines+=['xor ax,ax' if v=='0' else f'mov ax,{v}','push ax']
        elif line.startswith('@PTR '):
            v=line.split(maxsplit=1)[1];lines+=['push ds',f'mov ax,{v}','push ax']
        else:
            if backend=='jwasm':
                # MASM/JWASM treat bracketed pure EQU expressions as constants
                # unless an explicit segment forces a memory reference. These
                # offsets are in the separately packed DGROUP, not assembler
                # data labels. Leave register-indexed/explicit segment refs alone.
                def force_ds(m):
                    expr=m.group(1)
                    if re.search(r'\b(?:bx|bp|si|di)\b',expr,re.I):return m.group(0)
                    return 'ds:['+expr+']'
                line=re.sub(r'(?<!:)\[([^\]]+)\]',force_ds,line)
            lines.append(line)
    labels=EXPORTS.get(src.stem,())
    if labels:
        lines.append(('.byte' if backend=='gnu' else 'db')+' 78,66,83,89,77')
        for label in labels:lines.append(('.word ' if backend=='gnu' else 'dw OFFSET ')+label)
    if backend!='gnu':lines+=['end']
    # TITLE is a MASM/JWASM directive, not a legal EQU identifier.
    # Rename only the generated JWASM token (including its EQU definition).
    # GNU and shared source keep the original data symbol.
    if backend=='jwasm' and 'TITLE' in constants:
        assert 'NB_DATA_TITLE' not in constants
        lines=[re.sub(r'\bTITLE\b','NB_DATA_TITLE',line) for line in lines]
    return '\n'.join(lines)+'\n'

def run(args):
    print(' '.join(map(str,args)),flush=True);subprocess.run([str(a) for a in args],check=True)

def assemble(name, d, backend, jwasm, diagnostic=False):
    source=ROOT/'SRC'/f'{name}.ASM';name='DIAG' if diagnostic else name;raw=BUILD/f'{name}.BIN'
    # Always retain both generated assembler dialects for audit and reproduction.
    masm=BUILD/f'{name}_JW.ASM'; masm.write_text(expand(source,d.symbols,'jwasm',diagnostic))
    gas=BUILD/f'{name}.S';gas.write_text(expand(source,d.symbols,'gnu',diagnostic))
    if raw.exists():raw.unlink()
    if backend=='gnu':
        obj=BUILD/f'{name}.O';elf=BUILD/f'{name}.ELF'
        run([shutil.which('as') or 'as','--32','-o',obj,gas]);run([shutil.which('ld') or 'ld','-m','elf_i386','-Ttext','0','-e','start','-o',elf,obj]);run([shutil.which('objcopy') or 'objcopy','-O','binary','-j','.text',elf,raw])
    else:
        run([jwasm,'-q','-bin',f'-Fo{raw}',masm])
    b=raw.read_bytes();assert b[:8]==b'\x90'*8,'unexpected assembler origin/padding'
    labels=EXPORTS.get(source.stem,())
    if labels:
        pos=len(b)-5-2*len(labels)
        if pos<8 or b[pos:pos+5]!=b'NBSYM':raise ValueError(name+' missing symbol trailer')
        values=struct.unpack_from('<'+'H'*len(labels),b,pos+5)
        if not all(8<=v<pos for v in values):raise ValueError(name+' invalid symbol offsets: '+repr(values))
        SYMBOLS[source.stem]=dict(zip(labels,(v-8 for v in values)))
        (BUILD/f'{name}_SYMBOLS.JSON').write_text(json.dumps(SYMBOLS[source.stem],indent=2)+'\n')
        b=b[:pos];raw.write_bytes(b)
    return b

def local_jwasm():
    config=ROOT/'MAKE.LOCAL'
    for line in config.read_text().splitlines() if config.exists() else []:
        if line.startswith('JWASM_EXE='): return line.split('=',1)[1].strip().strip(chr(34))
    return r'C:\Retro\DosBox-X\CDrive\TOOLS\JWASM.EXE'

def main():
    global NATIVE_EDIT_ONLY
    p=argparse.ArgumentParser();p.add_argument('--backend',choices=['gnu','jwasm'],default='jwasm' if os.name=='nt' else 'gnu');p.add_argument('--jwasm',default=os.environ.get('JWASM_EXE',local_jwasm()));p.add_argument('--unpacked-host-data',action='store_true',help='Native compatibility fallback: retain full initialized host DATA');p.add_argument('--file-backed-source',action='store_true',help='Fallback: initialize editor scratch on disk');p.add_argument('--legacy-layout',action='store_true');p.add_argument('--legacy-host-header',action='store_true',help='Keep the previous 0x400 NE host envelope for native compatibility fallback');p.add_argument('--file-backed-workspace',action='store_true',help='Diagnostic fallback: store output scratch in file');p.add_argument('--flat-host-fixups',action='store_true');p.add_argument('--legacy-host-pack',action='store_true');p.add_argument('--native-edit-only',action='store_true',help='Omit experimental highlighter code, menu and extra imports');a=p.parse_args()
    NATIVE_EDIT_ONLY=a.native_edit_only
    if a.backend=='jwasm' and not (Path(a.jwasm).is_file() or shutil.which(a.jwasm)): p.error('JWASM not found: '+a.jwasm+' (override JWASM_EXE)')
    BUILD.mkdir(exist_ok=True);DIST.mkdir(exist_ok=True)
    shutil.copyfile(ROOT/'DOCS'/'MICROINTRO.TXT',DIST/'README.TXT')
    shutil.copyfile(ROOT/'DOCS'/'MICROREF.TXT',DIST/'HELP.TXT')
    # Distribute source examples, not compiled test outputs. Leave user-created
    # files in the destination alone; copy only known shipped fixtures.
    from distnames import sync_examples
    sync_examples(ROOT)
    app=Data();app.z('APPINST',2);app.s('APPTITLE','NowBasic Micro');app.z('APPTEXT',1)
    cmdraw=assemble("CMDAPP",app,a.backend,a.jwasm)[8:]
    cmdpatch=patch_operand(cmdraw,sym('CMDAPP','nb_patch_cmd'),bytes.fromhex('bf3412'))
    shellraw=bytearray(assemble('SHELLRT',Data(),a.backend,a.jwasm)[8:]);shellfix=bytearray()
    for match in re.finditer(rb'\x9a\xff\xff([\x01-\xff])([\x01-\x03])',shellraw):
        pos=match.start()+1;shellfix+=struct.pack('<HBB',pos,shellraw[pos+3],shellraw[pos+2]);shellraw[pos+2:pos+4]=b'\0\0'
    idata=Data();idata.z('APPINST',2)
    inputraw=bytearray(assemble('INPUTRT',idata,a.backend,a.jwasm)[8:]);inputfix=bytearray()
    inputpatch=patch_operand(inputraw,sym('INPUTRT','nb_patch_input'),bytes.fromhex('b87856'))
    inputstatepatch=patch_operand(inputraw,sym('INPUTRT','nb_patch_state'),bytes.fromhex('bb3412'))
    inputproc=sym('INPUTRT','input_proc')
    for match in re.finditer(rb'\x9a\xff\xff([\x01-\xff])([\x01-\x03])',inputraw):
        pos=match.start()+1;inputfix+=struct.pack('<HBB',pos,inputraw[pos+3],inputraw[pos+2]);inputraw[pos+2:pos+4]=b'\0\0'
    errorraw=assemble('ERRORRT',Data(),a.backend,a.jwasm)[8:]; errorfix=patch_operand(errorraw,sym('ERRORRT','nb_patch_error'),bytes.fromhex('9affff0103'))
    fioraw=assemble('FIORT',Data(),a.backend,a.jwasm)[8:]
    fioxraw=assemble('FIOXRT',Data(),a.backend,a.jwasm)[8:]
    futilraw=assemble('FILEUTIL',Data(),a.backend,a.jwasm)[8:]
    binraw=assemble('BINRT',Data(),a.backend,a.jwasm)[8:]
    sysraw=bytearray(assemble('SYSRT',Data(),a.backend,a.jwasm)[8:]);sysfix=bytearray()
    for match in re.finditer(rb'\x9a\xff\xff([\x01-\xff])([\x01-\x03])',sysraw):
        pos=match.start()+1;sysfix+=struct.pack('<HBB',pos,sysraw[pos+3],sysraw[pos+2]);sysraw[pos+2:pos+4]=b'\0\0'
    utilraw=assemble('UTILRT',Data(),a.backend,a.jwasm)
    utils=[utilraw.split(bytes.fromhex('deadbeef')+bytes([i]))[1].split(bytes.fromhex('deadbeef')+bytes([i+1]))[0] for i in range(1,10)]
    strraw=assemble('STRRT',Data(),a.backend,a.jwasm)
    fragments=[]
    for i in range(1,9):
        fragments.append(strraw.split(bytes.fromhex('deadbeef')+bytes([i]))[1].split(bytes.fromhex('deadbeef')+bytes([i+1]))[0])
    longraw=assemble('LONGRT',Data(),a.backend,a.jwasm)
    longfragments=[longraw.split(bytes.fromhex('deadbeef')+bytes([i]))[1].split(bytes.fromhex('deadbeef')+bytes([i+1]))[0] for i in range(1,5)]
    temprt=assemble('TEMPRT',Data(),a.backend,a.jwasm).split(bytes.fromhex('deadbeef01'))[1]
    assert temprt.endswith(bytes.fromhex('e93412'))
    templeave=sym('TEMPRT','temp_leave')-5
    dyngui=bytearray(assemble('DYNGUI',Data(),a.backend,a.jwasm)[8:]);dynguifix=bytearray()
    assert dyngui.endswith(bytes.fromhex('e93412'))
    listgui=sym('DYNGUI','gui_list_entry')
    selectedgui=sym('DYNGUI','gui_selected_entry')
    for match in re.finditer(rb'\x9a\xff\xff([\x01-\xff])([\x01-\x03])',dyngui):
        pos=match.start()+1;dynguifix+=struct.pack('<HBB',pos,dyngui[pos+3],dyngui[pos+2]);dyngui[pos+2:pos+4]=b'\0\0'
    dynfio=assemble('DYNFIO',Data(),a.backend,a.jwasm)[8:]
    assert dynfio.endswith(bytes.fromhex('e93412'))
    dynparts=assemble('DYNRT',Data(),a.backend,a.jwasm).split(bytes.fromhex('deadbeef01'))[1]
    dynresize,rest=dynparts.split(bytes.fromhex('deadbeef02'));dynindex=rest.split(bytes.fromhex('deadbeef03'))[0]
    dynraw=bytearray(dynresize+dynindex);dynfix=bytearray()
    for match in re.finditer(rb'\x9a\xff\xff([\x01-\xff])([\x01-\x03])',dynraw):
        pos=match.start()+1;dynfix+=struct.pack('<HBB',pos,dynraw[pos+3],dynraw[pos+2]);dynraw[pos+2:pos+4]=b'\0\0'
    raw=assemble('APP',app,a.backend,a.jwasm)
    prefix,rest=raw.split(bytes.fromhex('deadbeef01'));stmt,tail=rest.split(bytes.fromhex('deadbeef02'))
    ac=prefix+stmt+tail
    template,am=ne_image(ac,app.b,'MICROAP',len(app.b),a.legacy_layout)
    assert not a.legacy_layout, 'dynamic exporter requires compact layout'
    app_payload=am['data_offset']+app.symbols['APPTEXT']
    (BUILD/'REFERENCE.EXE').write_bytes(template)
    # Keep the tested NOWN16 NE envelope and three startup fixups. The guest
    # appends one native instruction fragment per statement, not a patched EXE.
    co=0x540; cl=len(ac); fix=template[co+cl+2:co+cl+2+32]
    assert len(fix)==32 and am['fixups']==4
    startfix=fix[:24]; msgfix=struct.unpack_from('<H',fix,26)[0]-len(prefix)
    codeprefix=template[co:co+len(prefix)]
    stmt=template[co+len(prefix):co+len(prefix)+len(stmt)]
    ptrpos=patch_operand(stmt,sym('APP','nb_msg_text')-sym('APP','body')-5+1,b'\xb8'+struct.pack('<H',app.symbols['APPTEXT']))
    assert (sym('APP','nb_cmd_start')+8,sym('APP','nb_cmd_end')+8)==(17,21), 'APP Command$ patch layout changed'
    data_prefix=bytes(app.b[:-1])
    # Form-only native startup fragment and data defaults; console programs
    # retain exactly the existing prefix, imports and data layout.
    fd=Data();fd.b=bytearray(app.b[:-1]);fd.symbols.update(app.symbols)
    wc=fd.z('FWCLASS',26);fd.z('FHWND',2);fd.z('FID',2);fd.z('FPENDING',2);fd.z('FMSG',18)
    cn=fd.s('FCLASS','NBForm');fd.s('FBUTTON','BUTTON');fd.s('FLABEL','STATIC');fd.s('FEDIT','EDIT');fd.s('FEMPTY','');fd.const('FTIMER',65535);fd.s('FLIST','LISTBOX');fd.s('FSCROLL','SCROLLBAR');fd.s('FPICT','NBPic')
    u16(fd.b,wc+16,6);u16(fd.b,wc+22,cn)
    fd.add('FROOT',struct.pack('<9H',cn,0x10cf,0,fd.symbols['FEMPTY'],8,0,240,140,0))
    fd.z('FRESIZE',2);fd.z('FRESIZEPENDING',2);fd.z('FRECT',8);fd.z('FMOUSEPOS',6);fd.z('FMOUSEEVENT',8);fd.z('FMOUSECAP',2);fd.z('FBACK',4)
    fd.z('FMENUCOUNT',2);fd.z('FMENU',12*6)
    fd.z('FEXTRA',2);fd.z('FEXCOUNT',2);fd.z('FCHILDCOUNT',2);fd.z('FOWNERS',2);fd.const('FCHILD',len(fd.b))
    fd.const('FORMBASE',len(prefix)-8)
    formraw=bytearray(assemble('FORMRT',fd,a.backend,a.jwasm)[8:]);formfix=bytearray()
    for match in re.finditer(rb'\x9a\xff\xff([\x01-\xff])([\x01-\x03])',formraw):
        pos=match.start()+1;formfix+=struct.pack('<BBHHH',3,1,len(prefix)+pos,formraw[pos+3],formraw[pos+2]);formraw[pos+2:pos+4]=b'\0\0'
    formdata=fd.b[len(app.b)-1:]
    # Descriptor tail is zeroed by reserve_text, not stored in the compiler.
    formstored=formdata.rstrip(b"\0")
    def formoff(label):return len(prefix)+sym('FORMRT',label)
    formset=formoff('form_set_text')
    # Helper addresses come from the assembler, not instruction patterns.
    formcheck=formoff('form_set_check')
    formget=formoff('form_get_text')


    formgetsel=formoff('form_get_selection')
    formsetsel=formoff('form_set_selection')
    formmove=formoff('form_move')
    formvisible=formoff('form_visible')
    formenable=formoff('form_enable')
    formgetstate=formoff('form_get_state')
    formlistsel=formoff('form_list_selected')
    formscroll=formoff('form_scroll')
    formlistadd=formoff('form_list_add')
    formtimer=formoff('form_timer')
    formgeometry=formoff('form_geometry')
    # Optional PICTUREBOX: patch only the ordinary-child CreateWindow call.
    formpichook=len(prefix)+patch_operand(formraw,sym('FORMRT','nb_pic_hook'),b'\xe8')
    formpicnative=formoff('create_control')
    assert formpichook+2+struct.unpack_from('<h',formraw,formpichook-len(prefix))[0]==formpicnative
    picraw=bytearray(assemble('PICRT',fd,a.backend,a.jwasm)[8:]);picfix=bytearray()
    picback=patch_operand(picraw,sym('PICRT','pic_native'),bytes.fromhex('e93412'))
    picprocpatch=patch_operand(picraw,sym('PICRT','nb_pic_proc_patch'),b'\xc7\x06'+struct.pack('<H',fd.symbols['FWCLASS']+2)+b'\x34\x12',4)
    picload=sym('PICRT','pic_load')
    picclear=sym('PICRT','pic_clear')
    picwnd=sym('PICRT','pic_wndproc')
    for match in re.finditer(rb'\x9a\xff\xff([\x01-\xff])([\x01-\x03])',picraw):
        pos=match.start()+1;picfix+=struct.pack('<HBB',pos,picraw[pos+3],picraw[pos+2]);picraw[pos+2:pos+4]=b'\0\0'
    # Optional graphics fragment is appended immediately before Paint body.
    # A patched near jump from form_default redirects WM_PAINT only; all
    # other messages resume the unmodified native default path.
    formdefault=formoff('form_default')
    gfxraw=bytearray(assemble('GRAPHRT',fd,a.backend,a.jwasm)[8:]);gfxfix=bytearray()
    gfxback=patch_operand(gfxraw,sym('GRAPHRT','nb_gfx_patch'),bytes.fromhex('e93412'))
    gfxdraw=sym('GRAPHRT','gfx_draw')
    gfxrefresh=sym('GRAPHRT','gfx_refresh')
    gfxcolor=sym('GRAPHRT','gfx_setcolor')
    for match in re.finditer(rb'\x9a\xff\xff([\x01-\xff])([\x01-\x03])',gfxraw):
        pos=match.start()+1;gfxfix+=struct.pack('<HBB',pos,gfxraw[pos+3],gfxraw[pos+2]);gfxraw[pos+2:pos+4]=b'\0\0'
    fsraw=bytearray(assemble('FSENUMG',fd,a.backend,a.jwasm)[8:]);fsfix=bytearray()
    for match in re.finditer(rb'\x9a\xff\xff([\x01-\xff])([\x01-\x03])',fsraw):
        pos=match.start()+1;fsfix+=struct.pack('<HBB',pos,fsraw[pos+3],fsraw[pos+2]);fsraw[pos+2:pos+4]=b'\0\0'
    assert len(fsfix)==4
    fspathwrite=sym('FSENUMG','fs_path_write')
    formnotify=formoff('form_notify_gate')
    assert formoff('nb_notify_resume')-formnotify==6, 'FORM notification patch size changed'
    assert formoff('nb_default_resume')-formdefault==3, 'FORM default patch size changed'
    notifyraw=assemble('FSNOTIFY',fd,a.backend,a.jwasm)[8:]
    fsnotify=len(fsraw)
    fsback=fsnotify+patch_operand(notifyraw,sym('FSNOTIFY','fs_notify_command'),bytes.fromhex('e93412'))
    fsdefault=fsnotify+patch_operand(notifyraw,sym('FSNOTIFY','fs_notify_default'),bytes.fromhex('e93412'))
    fsraw+=notifyraw
    fsmraw=bytearray(assemble('FSMEMBER',fd,a.backend,a.jwasm)[8:]);fsmfix=bytearray()
    fsmdrive=sym('FSMEMBER','fs_drive_write')
    fsmpattern=sym('FSMEMBER','fs_pattern_write')
    fsmpatch=patch_operand(fsmraw,sym('FSMEMBER','nb_fsm_patch'),bytes.fromhex('e93412'))
    for match in re.finditer(rb'\x9a\xff\xff([\x01-\xff])([\x01-\x03])',fsmraw):
        pos=match.start()+1;fsmfix+=struct.pack('<HBB',pos,fsmraw[pos+3],fsmraw[pos+2]);fsmraw[pos+2:pos+4]=b'\0\0'
    assert len(fsmfix)==12
    # Fixed-address staging, shared final image workspace. Move DATA
    # before fixups can overwrite the staging region.
    code_cap=15360
    pool_bytes=2048
    child_slots=(pool_bytes-len(formdata)-2)//20
    assert 0<child_slots<100  # existing WM_COMMAND menu-ID boundary
    max_out=19456
    text_offset=co+code_cap+256
    assert text_offset+pool_bytes<=max_out
    def build_host(diagnostic=False):
        host=Data()
        # Only the loader header, startup HINST and NE3 profile flag must remain on disk unpacked.
        host.z('HINST',2);host.z('FONTNE3',1)
        for k in ('HWNDMAIN','HWNDEDIT','PENDING','WRITEPATH','WRITESRC','WRITELEN','CODEEND','TEXTEND','MSGCOUNT','HMENUROOT','HMENUPOP','SIZEPENDING','MINIMIZED','WIN3PROFILE','BUSY','OLDCURSOR','SELECT3','PICKTITLE','PICKWND'):host.z(k,2)
        host.add('SELECT12',struct.pack('<H',8));host.z('HOSTMAJOR',1);host.z('DIRTY',1);host.z('PREVIEWMODE',1);host.z('PREVIEWCLASSREADY',1);host.z('PREVIEWWND',2);host.z('PREVIEWCOLOR',4);host.z('PREVIEWRECT',8);host.z('PREVIEWPLACEDINDEX',2);host.z('PREVIEWDECLPOS',4);host.z('PREVIEWPLACE',8)
        for k in ('STAGEWND','STAGELEN','STAGEBACKUP','PROPSELECT','PROPCUR','PROPOLDSTART','PROPOLDEND','PROPNEWEND','PROPOLDCOUNT','PROPNATIVECOUNT','PROPNEWLEN','PROPSRCLEN','INSERTWND','INSERTLIST','INSERTBUTTON','PALETTEPARENT','PALETTEEND','INSERTAT','INSERTTYPE','INSERTDIGIT','INSERTNUMBER'):host.z(k,2)
        for k in ('STAGEDIRTY','STAGEBAD','STAGEOLDDIRTY','STAGESWAPPED','CODECHANGED','SYNCNEED','SYNCCACHED','PROPSTALE','PROPSILENT','PROPBUILDING','PROPMODE','INSERTMODE'):host.z(k,1)
        host.z('PROPCHILDREN',2*child_slots);host.z('PROPTIMER',child_slots);host.z('TIMERRECT',8);host.z('TIMERLIMIT',2);host.z('DRAGCHILD',2)
        for k in ('HVIEWMENU','HUIFONTMENU','PREVIEWINDEX','PREVIEWFORMS','PREVIEWROOT','PREVIEWFIRST','PREVIEWLOCAL','PREVIEWCHILD','LASTFORMEND','AUXSYMBOL'):host.z(k,2)
        host.z('PROPDUMMY',8);host.z('DESIGNCHECK',1);host.z('SHOWGRID',1);host.add('SNAPGRID',b'\x01')
        if not NATIVE_EDIT_ONLY:
            host.s('HLLBL','S&yntax Highlighting');host.add('HLCOLORS',struct.pack('<4I',0,0x800000,0x000080,0x008000))
            for k,n in [('HLON',1),('HLREQUEST',1),('HLARMED',1),('HLANCHOR',1),('HLMODE',1)]:host.z(k,n)
        for k,v in {'NEXTFORMLBL':'&Next Form','GRIDLBL':'Show &Grid','SNAPLBL':'&Snap to Grid','REMOVEFORMLBL':'Remove F&orm','FORMWINDOWLBL':'FORM WINDOW','FORMDIALOGLBL':'FORM DIALOG','FORMPOPUPLBL':'FORM POPUP','FORMCHILDLBL':'FORM CHILD','NEWFORMHEADER':'\r\nFORM ','NEWFORMSTYLE':'\r\n    Style = ','NEWFORMOWNER':'\r\n    Owner = ','NEWFORMEND':'\r\nEND FORM\r\n'}.items():host.s(k,v)
        host.add('GRIDBITS',bytes([0x77,0,0xff,0,0xff,0,0xff,0])*2)
        host.s('INSERTLBL','&Insert...');host.s('REMOVELBL','&Remove Control');host.s('INSERTTITLE','Insert');host.s('INSERTBTN','&Insert');host.s('INSERTFAIL','Cannot create Insert window.');host.s('INSERTNAMEFAIL','No unused control name.');host.s('REMOVEROOTMSG','Select a child control first.');host.s('REMOVEREFMSG','Control name is used outside its declaration.\r\nRemove references in Code first.');host.s('INSERTCAPTION','\r\n        Caption = "');host.s('INSERTLINE','\r\n    ');host.s('PROPLBL','Form -> &Code');host.s('STAGECONFLICTMSG','Code changed since the last sync.\r\nReplace all code with the layout draft?');host.s('ABOUTLBL','&About');host.s('CONFIGLBL','Con&fig');host.s('STAGEFAILMSG','Cannot allocate layout draft.');host.s('STAGELENGTHMSG','Invalid layout draft length.');host.s('STAGECONTENTMSG','Sync failed; original code restored.');host.s('STAGERESTOREMSG','Code restore failed. Retry Sync to recover original code. Do not save.');host.s('STAGEEXITMSG','Restore failed. Discard code and layout and exit?');host.s('STAGEEMPTY','');host.s('STAGEPENDINGMSG','Layout changes pending.\r\nUse Sync > Form -> Code, or Code -> Form to discard.');host.s('STAGEDISCARDMSG','Discard unsynchronised layout changes?');host.s('PROPERR','Property change rejected. Source unchanged.');host.s('PROPSTALEMSG','Source changed.\r\nReload designer first.');host.s('PROPLIMIT','Property block too large or split.\r\nEdit in Code.');
        host.z('HFONTMENU',2);host.z('EDITORFONT',4);host.z('UIFONT',4)
        host.s('FONTLBL','&Editor Font');host.s('UIFONTLBL','&UI Font')
        for k,label in enumerate(('&OEM fixed','&ANSI fixed','&Proportional','&System','&OEM fixed','&ANSI fixed','&Proportional','&System'),115):host.s('FONT'+str(k),label)
        host.add('FONTITEMS',b''.join(struct.pack('<HH',k,host.symbols['FONT'+str(k)]) for k in range(115,119))+b'\0\0');host.add('UIFONTITEMS',b''.join(struct.pack('<HH',k,host.symbols['FONT'+str(k)]) for k in range(119,123))+b'\0\0')
        host.s('TABSPACES','    ');host.const('INSERTINDENT',host.symbols['TABSPACES'])
        host.s('FIRSTFORMLBL','Add First Form')
        host.s('FIRSTFORMFAIL','Insert requires a STARTUP SUB Main or STARTUP FORM directive.')
        host.s('FIRSTFORMTEXT','STARTUP FORM Form1\r\nFORM Form1\r\n    Caption = "Form1"\r\nEND FORM\r\nSUB Form1.Load()\r\n    Main()\r\nEND SUB\r\n')
        host.s('EDITLOADFAIL','Native EDIT could not load the full source.\r\nOriginal file unchanged.\r\nEditor copy is untitled.')
        host.s('PREVIEWCLASS','NBDesign');host.s('DESIGNPREFIX','[DESIGN] ');host.s('VIEWLBL','&Sync');host.s('VIEWFORMLBL','&Code -> Form');host.s('NOFORMMSG','No STARTUP FORM to preview.\r\nUse Edit > Insert... > Add First Form.');host.s('PREVIEWREGFAIL','Preview: RegisterClass failed.');host.s('PREVIEWROOTFAIL','Preview: CreateWindow (form) failed.');host.s('PREVIEWCHILDFAIL','Preview: CreateWindow failed: ');host.s('PREVIEWCLOSEFAIL','Preview: DestroyWindow failed.');host.z('MSGREC',18);host.z('CLIENTRECT',8);wc=host.z('WCLASS',26)
        cn=host.s('CLASSNAME','NBMicro');u16(host.b,wc+16,6);u16(host.b,wc+22,cn)
        dwc=host.z('DESIGNWCLASS',26);u16(host.b,dwc+16,6);u16(host.b,dwc+22,host.symbols['PREVIEWCLASS'])
        strings={'TITLE':'NBMicro b124'+(' DIAG' if diagnostic else ''),'UNTITLED':'UNTITLED.NBS','EDITCLASS':'EDIT','EDITLBL':'&Edit','CUTLBL':'Cu&t\tCtrl+X','COPYLBL':'&Copy\tCtrl+C','PASTELBL':'&Paste\tCtrl+V','FILELBL':'&File','BUILDLBL':'&Build','OPENLBL':'&Open\tCtrl+O','SAVELBL':'&Save\tCtrl+S','COMPILELBL':'&Build\tF5','PROFILE12LBL':'Win&1/2 NE','COMPILE3LBL':'Win&3 NE','NOTARGETS':'Select at least one NE output in Build.','PROGRESS':'NBMicro b124 - Building ','ANDTEXT':' and ','EXEEXT':'.EXE','NEWLBL':'&New\tCtrl+N','EXITLBL':'E&xit','SRCNAME':'UNTITLED.NBS','EXENAME':'UNTITLED.EXE','EXE3NAME':'UNTITLE3.EXE','CONFIRMDIRTY':'Save changes before continuing?','OPENPATH':'Open NowBasic source','SAVEPATH':'Save NowBasic source as','SAVEASLBL':'Save &As...','PICKPAT':'*.NBS','PATHERR':'Invalid or unavailable DOS path.','TOOLONG':'Source is limited to 16383 bytes.','READFAIL':'Cannot read selected source.','EXISTSMSG':'File already exists.\r\nRename or remove it in MS-DOS Executive first.','WRITEFAIL':'Disk write failed. No successful export.','SAVED':'Source saved.','CONFIRMSAVE':'Replace the existing source file?','TEMPBASE':'NBMICRO.$$$','BACKBASE':'NBMICRO.BAK','STAGEBUSY':'NBMICRO.BAK already exists in source directory. Recover or remove it first.','RECOVERMSG':'Save failed. Check NBMICRO.BAK and NBMICRO.$$$ in source directory before retrying.','BACKWARN':'Source saved; NBMICRO.BAK could not be removed.','COMPILED':'Compiled ','TARGETERR':'Expected TARGET MICROWIN.','SYNTAXERR':'Invalid or unsupported MICROWIN statement.','LITERALERR':'String literal exceeds 127 characters.','ERRPREFIX':'Line ','UNKNOWNERR':'Unknown variable.','IMMUTABLEERR':'Cannot assign to CONST.','NUMERR':'Numeric literal or INTEGER range exceeded.','FLOWERR':'Compiler name workspace exhausted.','ERRSCOPEMSG':'Structured error workspace exhausted.','DUPFLOWERR':'Duplicate procedure or label.','CONTROLERR':'Control descriptor workspace exhausted.','EXPRERR':'Expression nested too deeply.','CODEERR':'Application code staging exhausted.','QUOTEERR':'Missing closing quote.','DUPERR':'Duplicate variable or constant.','SYMLIMITERR':'Compiler name workspace exhausted.','POOLERR':'Application data staging exhausted.','LARGEERR':'Application data segment exhausted.','OUTPUTERR':'Combined EXE workspace exhausted.','NESTERR':'Limit: 8 nested blocks.','BLOCKERR':'Close IF or DO block before ending procedure.','EOFERR':'Unexpected end of source; expected END SUB or END FUNCTION.','UNRESERR':'Undefined procedure or label.','DISKFULL':'Short write: disk may be full. Incomplete file removed.','CLEANFAIL':'Write failed; incomplete file may remain. Remove it before retrying.','TARGETKW':'TARGET MICROWIN','STARTKW':'STARTUP SUB MAIN','SUBKW':'SUB MAIN()','MSGKW':'MSGBOX','ENDKW':'END SUB','GLOBKW':'GLOBAL','DIMKW':'DIM','ASKW':'AS INTEGER','BYVALKW':'BYVAL','BYREFKW':'BYREF','LOCALKW':'LOCAL','ARITYERR':'Incorrect procedure argument count.','IFKW':'IF','THENKW':'THEN','ELSEKW':'ELSE','ELSEIFKW':'ELSEIF','FORKW':'FOR','TOKW':'TO','STEPKW':'STEP','NEXTKW':'NEXT','EXITFORKW':'EXIT FOR','EXITDOKW':'EXIT DO','SELECTCASEKW':'SELECT CASE','CASEKW':'CASE','ENDSELECTKW':'END SELECT','ENDIFKW':'END IF','DOKW':'DO','WHILEKW':'WHILE','UNTILKW':'UNTIL','LOOPKW':'LOOP','MODKW':'MOD','ANDKW':'AND','ORKW':'OR','XORKW':'XOR','NOTKW':'NOT','STRKW':'AS STRING','CONSTKW':'CONST','STRFUN':'STR$','VALFUN':'VAL','ASCFUN':'ASC','UBOUNDFUN':'UBOUND','LBOUNDFUN':'LBOUND','CHRFUN':'CHR$','LTRIMFUN':'LTRIM$','RTRIMFUN':'RTRIM$','TRIMFUN':'TRIM$','UCASEFUN':'UCASE$','LCASEFUN':'LCASE$','LEFTFUN':'LEFT$','RIGHTFUN':'RIGHT$','MIDFUN':'MID$','GOTOKW':'GOTO','SUBHEAD':'SUB','FUNHEAD':'FUNCTION','ENDFUNKW':'END FUNCTION','STARTFORMKW':'STARTUP FORM','FORMKW':'FORM','END_FORM':'END FORM','CHECKBOXKW':'CHECKBOX','RADIOKW':'RADIO','END_CHECKBOX':'END CHECKBOX','END_RADIO':'END RADIO','VALUEKW':'VALUE','BUTTONKW':'BUTTON','LABELKW':'LABEL','TEXTBOXKW':'TEXTBOX','END_BUTTON':'END BUTTON','END_LABEL':'END LABEL','END_TEXTBOX':'END TEXTBOX','CAPTIONKW':'CAPTION','TEXTKW':'TEXT','LEFTKW':'LEFT','TOPKW':'TOP','WIDTHKW':'WIDTH','HEIGHTKW':'HEIGHT','CLICKKW':'CLICK','LOADKW':'LOAD','MULTILINEKW':'MULTILINE','VSCROLLKW':'VSCROLL','HSCROLLKW':'HSCROLL','WORDWRAPKW':'WORDWRAP','TRUEKW':'TRUE','FALSEKW':'FALSE','CLEARKW':'CLEAR','CUTKW':'CUT','COPYKW':'COPY','PASTEKW':'PASTE','LENFUN':'LEN','INSTRFUN':'INSTR','SELSTARTKW':'SELSTART','SELLENGTHKW':'SELLENGTH','RESIZEKW':'RESIZE','MOVEKW':'MOVE','NOHIDESELKW':'NOHIDESEL','MAXLENGTHKW':'MAXLENGTH','SCROLLCARETKW':'SCROLLTOCARET','CLIENTWKW':'CLIENTWIDTH','CLIENTHKW':'CLIENTHEIGHT','VISIBLEKW':'VISIBLE','ENABLEDKW':'ENABLED','TABSTOPKW':'TABSTOP','BACKCOLORKW':'BACKCOLOR','DEFAULTKW':'DEFAULT','RGBKW':'RGB','RESIZABLEKW':'RESIZABLE','SYSTEMMENUKW':'SYSTEMMENU','MINBUTTONKW':'MINBUTTON','MAXBUTTONKW':'MAXBUTTON','STYLEKW':'STYLE','OWNERKW':'OWNER','WINDOWKW':'WINDOW','DIALOGSTYLEKW':'DIALOG','POPUPKW':'POPUP','CHILDSTYLEKW':'CHILD'}
        strings.update({'HELPLBL':'&Help','QHLBL':'&QuickHelp\tF1','QHFILE':'HELP.TXT','QHGUIDE':'Place the caret on a keyword or member and press F1. See HELP.TXT for the full reference.','QHUNKNOWN':'No matching topic. Try a language keyword or member name. See HELP.TXT.','QHERROR':'Cannot read HELP.TXT in the startup directory.'})
        words={k:v for k,v in strings.items() if k.endswith(('KW','FUN')) or k.startswith('END_') or k in ('SUBHEAD','FUNHEAD')}
        for k,v in strings.items():
            if k == "SYMLIMITERR":host.const(k,host.symbols["FLOWERR"])
            elif k not in words:host.s(k,v)
        words.update({'MENUKEY':'MENU','SUBMENUKEY':'SUBMENU','ITEMKEY':'MENUITEM','SEPARATORKEY':'SEPARATOR','ENDMENUKEY':'END MENU','ENDSUBMENUKEY':'END SUBMENU'})
        words.update({'PAINTKW':'PAINT','FORECOLORKW':'FORECOLOR','REFRESHKW':'REFRESH','MOUSEDOWNKW':'MOUSEDOWN','MOUSEXKW':'MOUSEX','MOUSEYKW':'MOUSEY','MOUSEBUTTONSKW':'MOUSEBUTTONS','PSETKW':'PSET','LINEKW':'LINE','RECTKW':'RECTANGLE','ELLIPSEKW':'ELLIPSE','CIRCLEKW':'CIRCLE'})
        for name,items in [('FILEITEMS',[(104,'NEWLBL'),(101,'OPENLBL'),(102,'SAVELBL'),(111,'SAVEASLBL'),(65535,None),(105,'EXITLBL')]),('EDITITEMS',[(108,'CUTLBL'),(109,'COPYLBL'),(110,'PASTELBL'),(65535,None),(128,'INSERTLBL'),(129,'REMOVELBL'),(134,'REMOVEFORMLBL')]),('BUILDITEMS',[(103,'COMPILELBL'),(65535,None),(106,'PROFILE12LBL'),(107,'COMPILE3LBL')]),('VIEWITEMS',[(114,'VIEWFORMLBL'),(123,'PROPLBL'),(65535,None),(131,'NEXTFORMLBL')]),('CONFIGITEMS',[(132,'GRIDLBL'),(133,'SNAPLBL')]+([] if NATIVE_EDIT_ONLY else [(65535,None),(138,'HLLBL')])),('HELPITEMS',[(112,'QHLBL'),(137,'ABOUTLBL')])]:
            host.add(name,b''.join(struct.pack('<HH',cmd,host.symbols[label] if label else 0) for cmd,label in items)+b'\0\0')
        host.add('SHORTCUTS',bytes([88,1,108,67,1,109,86,1,110,45,2,110,46,2,108,45,1,109,78,1,104,79,1,101,83,1,102,116,0,103,112,0,112,0]))
        words.update({'DRIVELISTKW':'DRIVELIST','DIRLISTKW':'DIRLIST','FILELISTKW':'FILELIST',
                    'END_DRIVELIST':'END DRIVELIST','END_DIRLIST':'END DIRLIST','END_FILELIST':'END FILELIST',
                    'PATTERNKW':'PATTERN','DRIVEKW':'DRIVE','FSPATHKW':'PATH','SELECTPATHKW':'SELECTEDPATH','FILEEXISTSFUN':'FILEEXISTS'})
        host.s('LISTCLASS','LISTBOX');host.s('ALLPAT','*.*')
        host.s('PROPBTNCLASS','BUTTON');host.s('PROPEMPTY','')
        words.update({'OPENKW':'OPEN','CLOSEKW':'CLOSE','PRINTKW':'PRINT','LINEINPUTKW':'LINE INPUT','RAWINPUTFUN':'INPUT$','FIOINPUTKW':'FOR INPUT AS','FIOOUTPUTKW':'FOR OUTPUT AS','FIOAPPENDKW':'FOR APPEND AS','EOFFUN':'EOF','ERRKW':'ERR','ERRNUMBERKW':'ERR.NUMBER','ERRORKW':'ERROR','ONERRORNEXTKW':'ON ERROR RESUME NEXT','ONERROROFFKW':'ON ERROR GOTO 0','ONERRORLABELKW':'ON ERROR GOTO','RESUMEKW':'RESUME','RESUMENEXTKW':'RESUME NEXT'})
        host.add('INSERTCONTROLS',b''.join(struct.pack('<9H',host.symbols[cls],host.symbols[txt],hi,lo,x,y,w,h,i) for cls,txt,hi,lo,x,y,w,h,i in [('LISTCLASS','PROPEMPTY',0x50a1,1,4,4,134,112,204),('PROPBTNCLASS','INSERTBTN',0x5001,0,78,118,60,19,205)]))
        words.update({'REDIMKW':'REDIM','ERASEKW':'ERASE','PRESERVEKW':'PRESERVE'})
        words.update({'FIOBINKW':'FOR BINARY AS','GETKW':'GET','PUTKW':'PUT','SEEKKW':'SEEK','LOFFUN':'LOF','LOCFUN':'LOC','CHDIRFUN':'CHDIR','MKDIRFUN':'MKDIR','RMDIRFUN':'RMDIR','CURDIRFUN':'CURDIR$','DIRFUN':'DIR$','FILECOPYFUN':'FILECOPY','FILEKILLFUN':'FILEKILL','FILERENAMEFUN':'FILERENAME'})
        words.update({'ABSFUN':'ABS','SGNFUN':'SGN','MINFUN':'MIN','MAXFUN':'MAX','RNDFUN':'RND','RANDOMIZEKW':'RANDOMIZE','DATEFUN':'DATE$','TIMEFUN':'TIME$'})
        words.update({'SYSVER':'WINVER','SYSWIDTH':'SCREENWIDTH','SYSHEIGHT':'SCREENHEIGHT','SYSDEPTH':'SCREENDEPTH','SYSMEM':'FREEMEM'})
        words.update({'TIMERKW':'TIMER','END_TIMER':'END TIMER','INTERVALKW':'INTERVAL','TICKKW':'TICK','LISTBOXKW':'LISTBOX','END_LISTBOX':'END LISTBOX','ITEMSKW':'ITEMS','SORTEDKW':'SORTED','COUNTKW':'COUNT','ADDITEMKW':'ADDITEM','REMOVEITEMKW':'REMOVEITEM','INSERTITEMKW':'INSERTITEM','ITEMFUN':'ITEM$','MULTISELECTKW':'MULTISELECT','SELECTEDKW':'SELECTED','SCROLLBARKW':'SCROLLBAR','END_SCROLLBAR':'END SCROLLBAR','ORIENTKW':'ORIENTATION','HORIZONTALKW':'HORIZONTAL','VERTICALKW':'VERTICAL','MAXIMUMKW':'MAXIMUM','SMALLCHANGEKW':'SMALLCHANGE','LARGECHANGEKW':'LARGECHANGE'})
        words.update({'PICTUREBOXKW':'PICTUREBOX','END_PICTUREBOX':'END PICTUREBOX','PICTUREKW':'PICTURE','LOADPICTUREKW':'LOADPICTURE','PICTUREWKW':'PICTUREWIDTH','PICTUREHKW':'PICTUREHEIGHT'})
        # Canonical device declaration metadata. Device records share the existing symbol arena.
        # Highlight structural words and common types; no semantic analysis.
        if not NATIVE_EDIT_ONLY:
            for k,v in {'HKTARGET':'TARGET','HKSTARTUP':'STARTUP','HKEND':'END','HKAS':'AS','HKINTEGER':'INTEGER','HKLONG':'LONG','HKSINGLE':'SINGLE','HKSTRING':'STRING','HKSELECT':'SELECT','HKEXIT':'EXIT','HKON':'ON','HKINPUT':'INPUT','HKOUTPUT':'OUTPUT','HKAPPEND':'APPEND','HKBINARY':'BINARY'}.items():words[k]=v
        host.keyword_pool(words)
        if not NATIVE_EDIT_ONLY:
            hlkeys=('HKTARGET','HKSTARTUP','HKEND','HKAS','HKINTEGER','HKLONG','HKSINGLE','HKSTRING','HKSELECT','HKEXIT','HKON','HKINPUT','HKOUTPUT','HKAPPEND','HKBINARY','SUBHEAD','FUNHEAD','FORMKW','BUTTONKW','LABELKW','TEXTBOXKW','CHECKBOXKW','RADIOKW','DRIVELISTKW','DIRLISTKW','FILELISTKW','TIMERKW','LISTBOXKW','SCROLLBARKW','PICTUREBOXKW','DIMKW','GLOBKW','LOCALKW','CONSTKW','BYVALKW','BYREFKW','IFKW','THENKW','ELSEKW','ELSEIFKW','FORKW','TOKW','STEPKW','NEXTKW','CASEKW','DOKW','WHILEKW','UNTILKW','LOOPKW','GOTOKW','MODKW','ANDKW','ORKW','XORKW','NOTKW','TRUEKW','FALSEKW','OPENKW','CLOSEKW','PRINTKW','GETKW','PUTKW','SEEKKW','REDIMKW','ERASEKW','PRESERVEKW','ERRKW','ERRORKW','RESUMEKW','MSGKW','MENUKEY','SUBMENUKEY','ITEMKEY','SEPARATORKEY')
            # A-Z buckets: no full keyword-table scan for every identifier.
            buckets=[]
            for ch in 'ABCDEFGHIJKLMNOPQRSTUVWXYZ':
                members=[host.symbols[k] for k in hlkeys if words[k][0]==ch]
                buckets.append(host.add('HLBUCKET_'+ch,b''.join(struct.pack('<H',off) for off in members)+b'\0\0') if members else 0)
            host.add('HLKEYS',struct.pack('<26H',*buckets))
        host.add('ERRSCANKEYS',b''.join(struct.pack('<H',host.symbols[k]) for k in ('ERRKW','ERRORKW','RESUMEKW','OPENKW','CLOSEKW','PRINTKW','LINEINPUTKW','RAWINPUTFUN','EOFFUN','GETKW','PUTKW','SEEKKW','LOCFUN','LOFFUN'))+b'\0\0')
        host.add('DRAGKEYS',b''.join(struct.pack('<H',host.symbols[k]) for k in ('LEFTKW','TOPKW','WIDTHKW','HEIGHTKW')))
        host.add('INSERTTYPES',b''.join(struct.pack('<HH',host.symbols[k+'KW'],host.symbols['END_'+k]) for k in ('BUTTON','LABEL','TEXTBOX','CHECKBOX','RADIO','DRIVELIST','DIRLIST','FILELIST','TIMER','LISTBOX','SCROLLBAR','PICTUREBOX'))+b''.join(struct.pack('<HH',host.symbols[label],host.symbols[style]) for label,style in [('FORMWINDOWLBL','WINDOWKW'),('FORMDIALOGLBL','DIALOGSTYLEKW'),('FORMPOPUPLBL','POPUPKW'),('FORMCHILDLBL','CHILDSTYLEKW')]))
        host.z('BATCHMODE',1);host.z('LOGFAILED',1);host.z('LOGHANDLE',2);host.s('NBS_EXT','NBS');host.s('LOGCRLF','\r\n');host.s('COMMANDKW','COMMAND$');host.add('CMDBYTES',cmdraw);host.const('CMDLEN',len(cmdraw));host.const('CMDPATCH',cmdpatch)
        host.s('INPUTKW','INPUTBOX$');host.add('INPUTBYTES',inputraw);host.add('INPUTFIX',inputfix);host.add('INPUTDLG',input_template());host.const('INPUTLEN',len(inputraw));host.const('INPUTCOUNT',len(inputfix)//4);host.const('INPUTPATCH',inputpatch);host.const('INPUTSTATEPATCH',inputstatepatch);host.const('INPUTPROC',inputproc);host.const('INPUTDLGLEN',len(input_template()));host.s('FOCUSKW','SETFOCUS');host.add('FOCUSBYTES',bytes.fromhex('ff379affff0000161fc3'));host.const('FOCUSLEN',10);host.add('FOCUSFIX',struct.pack('<HBB',3,3,22));host.s('SHELLKW','SHELL');host.s('SHELLWAITKW','SHELLWAIT');host.s('SHELLERRORFUN','SHELLERROR');host.add('SHELLBYTES',shellraw);host.add('SHELLFIX',shellfix);host.const('SHELLLEN',len(shellraw));host.const('SHELLCOUNT',len(shellfix)//4)
        host.add('FIOBYTES',fioraw);host.const('FIOLEN',len(fioraw));host.add('FIOXBYTES',fioxraw);host.const('FIOXLEN',len(fioxraw));host.add('BINBYTES',binraw);host.const('BINLEN',len(binraw));host.add('FUTILBYTES',futilraw);host.const('FUTILLEN',len(futilraw))
        host.const('FORMEXITOFF',formoff('form_exit'));host.add('SYSBYTES',sysraw);host.add('SYSFIX',sysfix);host.const('SYSLEN',len(sysraw));host.const('SYSCOUNT',len(sysfix)//4)
        for i,fragment in enumerate(utils):host.add('UTIL'+str(i),fragment);host.const('UTIL'+str(i)+'LEN',len(fragment))
        host.add('UNARYTABLE',b''.join(struct.pack('<HH',host.symbols['UTIL'+str(i)],len(utils[i])) for i in range(6)))
        host.s('CHANGEKW','CHANGE');host.const('FORMNOTIFY',formnotify);host.const('FSNOTIFY',fsnotify);host.const('FSNOTIFYBACK',fsback);host.const('FSNOTIFYDEFAULT',fsdefault)
        host.add('FSBYTES',fsraw);host.add('FSFIX',fsfix);host.const('FSLEN',len(fsraw));host.const('FSPATHWRITE',fspathwrite);host.const('FSCOUNT',len(fsfix)//4)
        host.add('FSMBYTES',fsmraw);host.add('FSMFIX',fsmfix);host.const('FSMLEN',len(fsmraw));host.const('FSMCOUNT',len(fsmfix)//4);host.const('FSMDRIVE',fsmdrive);host.const('FSMPATTERN',fsmpattern);host.const('FSMPATCH',fsmpatch)
        host.s('SAMPLE',(ROOT/'EXAMPLES'/'HELLO.NBS').read_text().replace('\n','\r\n'))
        # Pack nonzero runs of the invariant header/startup. Skip short zero
        # gaps only when it saves space versus a new run record.
        seed=template[:co]+codeprefix
        packed=bytearray(); i=0
        while i<len(seed):
            if not seed[i]: i+=1; continue
            start=i; end=i+1
            while end<len(seed) and end-start<255:
                if seed[end] or any(seed[end:min(end+4,len(seed))]): end+=1
                else: break
            packed+=struct.pack('<HB',start,end-start)+seed[start:end]; i=end
        packed+=b'\0\0\0'
        for k,v in {'SINGLEKW':'AS SINGLE','CSNGKW':'CSNG','CLNGKW':'CLNG','CINTKW':'CINT','LONGKW':'AS LONG','LOWORDK':'LOWORD','HIWORDK':'HIWORD','MAKELONGK':'MAKELONG'}.items():host.s(k,v)
        for name,fragment in zip(('LONGMUL','LONGDIV','LONGCMP','LONGSTR'),longfragments):
            host.add(name+'BYTES',fragment);host.const(name+'LEN',len(fragment))
        host.add('TEMPRTBYTES',temprt[:-2]);host.const('TEMPRTLEN',len(temprt)-2);host.const('TEMPLEAVEOFF',templeave)
        host.add('DYNGUIBYTES',dyngui[:-2]);host.const('DYNGUILEN',len(dyngui)-2);host.add('DYNGUIFIX',dynguifix);host.const('DYNGUICOUNT',len(dynguifix)//4);host.const('LISTGUIOFF',listgui);host.const('SELECTEDGUIOFF',selectedgui)
        host.add('DYNFIOBYTES',dynfio[:-2]);host.const('DYNFIOLEN',len(dynfio)-2)
        host.add('DYNBYTES',dynraw);host.add('DYNFIX',dynfix);host.const('DYNLEN',len(dynraw));host.const('DYNINDEXOFF',len(dynresize));host.const('DYNCOUNT',len(dynfix)//4)
        host.add('DIVBYTES',bytes.fromhex('9331d209db770e83fbff7504f7d8eb0799f7fbeb0231c0'));host.const('DIVLEN',23)
        host.add('ERRORBYTES',errorraw);host.const('ERRORLEN',len(errorraw));host.const('ERRORFIX',errorfix)
        for name,fragment in zip(('COPYSTR','STR','VAL','LEN','INSTR','EXISTS','CMPSTR','STROP'),fragments):
            host.add(name+'BYTES',fragment);host.const(name+'LEN',len(fragment))
        host.add('REVEAL0',bytes.fromhex('568b37e80200eb0d56ba1904525031c05050'));host.const('REVEALLEN0',18);host.add('REVEAL1',bytes.fromhex('50e80200eb1076b8150150b806005031c05050'));host.const('REVEALLEN1',19);host.add('REVEAL2',bytes.fromhex('58e80200eb0d56ba06045231d2525250'));host.const('REVEALLEN2',16);host.add('REVEAL3',bytes.fromhex('5e'));host.const('REVEALLEN3',1);host.add('FORMBYTES',formraw);host.add('FORMFIX',b''.join(struct.pack('<HBB',off,mod,ordn) for _,_,off,mod,ordn in struct.iter_unpack('<BBHHH',formfix)));host.add('FORMDATA',formstored)
        host.add('PICFIX',picfix)
        for k,v in {'PICLEN':len(picraw),'PICCOUNT':len(picfix)//4,'PICBACK':picback,'PICPROCPATCH':picprocpatch,'PICLOAD':picload,'PICCLEAR':picclear,'PICWND':picwnd,'FORMPICHOOK':formpichook,'FORMPICNATIVE':formpicnative}.items():host.const(k,v)
        host.add('GFXBYTES',gfxraw);host.add('GFXFIX',gfxfix)
        for k,v in {'GFXLEN':len(gfxraw),'GFXCOUNT':len(gfxfix)//4,'GFXBACK':gfxback,'GFXDRAW':gfxdraw,'GFXCOLOR':gfxcolor,'GFXREFRESH':gfxrefresh,'FORMDEFAULT':formdefault}.items():host.const(k,v)
        for k,v in fd.symbols.items():
            if k.startswith('F') and k!='FORMBASE':host.const(k,v)
        for k,v in {'FORMRTLEN':len(formraw),'FORMFIXLEN':len(formfix),'FORMFIXCOUNT':len(formfix)//8,'FORMDATALEN':len(formdata),'FORMSTOREDLEN':len(formstored),'FORMSETTEXT':formset,'FORMSETCHECK':formcheck,'FORMSEND':formoff('form_send'),'FORMGETTEXT':formget,'FORMGETSEL':formgetsel,'FORMSETSEL':formsetsel,'FORMMOVE':formmove,'FORMVISIBLE':formvisible,'FORMENABLE':formenable,'FORMGETSTATE':formgetstate,'FORMGEOMETRY':formgeometry,'FORMTIMER':formtimer,'FORMLISTADD':formlistadd,'FORMSCROLL':formscroll,'FORMLISTSEL':formlistsel}.items():host.const(k,v)
        host.add('COLORPACK',pack_runs((ROOT/'SRC'/'NBWIN3.BIN').read_bytes()+bytes(8)));
        # Win3 uses one DIB image #2 and group #1; group payload padded to 32.
        host.add('GROUP3',bytes.fromhex('0000010001002020100001000400e80200000200')+bytes(12))
        host.add('HEADERPACK',packed);host.const('SEEDLEN',len(seed))
        host.add('STMTBYTES',stmt);host.add('TAILBYTES',tail);host.add('STARTFIX',startfix);host.add('DATAPREFIX',data_prefix);host.add('ICONPACK',pack_icon(icon_payload()))
        for k,v in {'CODEOFF':co,'PREFIXLEN':len(prefix),'STMTLEN':len(stmt),'TAILLEN':len(tail),'MSGPTR':ptrpos,'MSGFIX':msgfix,'DATAPREFIXLEN':len(data_prefix),'MAXOUT':max_out,'CODECAP':code_cap,'POOLCAP':pool_bytes,'ICONLEN':len(icon_payload())}.items():host.const(k,v)
        if diagnostic:
            for k,v in {'TR_SAVE':'S0','TR_COMPILE':'C0','TR_READ':'R1','TR_READOK':'R2','TR_PROBE':'F1','TR_PROBEOK':'F2','TR_CREATE':'F3','TR_CREATEOK':'F4','TR_WRITE':'F5','TR_WRITEOK':'F6','TR_CLOSE':'F7','TR_CLOSEOK':'F8','TR_RESULT':'F9'}.items():host.s(k,v)
        # During early Win2 qualification keep scratch within initialized DATA.
        # This costs 8195 raw bytes but compresses very well; revisit after UAT.
        if diagnostic or a.file_backed_source:
            host.z('SOURCEBUF',16385);host.z('GUARD',2)
        # Output workspace follows all initialized data. NE minalloc reserves
        # it without disk bytes; init_output explicitly writes the seed, and
        # the emitter initializes every remaining byte that reaches disk.
        # Explicitly initialized compiler metadata in NE reserved memory.
        pos=len(host.b)
        if not (diagnostic or a.file_backed_source):
            host.const('SOURCEBUF',pos);pos+=16385
            host.const('GUARD',pos);pos+=2
        for k,n in [('QHTEXT',2),('QHRESULT',2),('QHPATH',128),('CMDBUF',128),('CMDSTATE',2),('SHELLBASE',2),('SHELLSTATE',2),('FOCUSBASE',2),('INPUTBASE',2),('INPUTSTATE',2),('INPUTDEPTH',2),('CAPBUF',160),('PROJECTPATH',128),('FILEPATH',128),('OUTPUTPATH',128),('PATHINPUT',129),('PICKBUF',256),('PICKORIGIN',128),('PICKFILTER',14),('FSCONTROL',2),('FSCLASS',2),('FSBASE',2),('FSMBASE',2),('FSLOADPATCH',2),('FIOBASE',2),('FIOXBASE',2),('BINBASE',2),('SYSBASE',2),('FUTILBASE',2),('DIRSTATE',2),('FIOSTATE',2),('FIOHEAD',2),('FIOSELECT',2),('FIOERRPTR',2),('ERRSTATE',2),('ERRBASE',2),('ERRUSED',2),('ERRNEXT',2),('ERREXIT',2),('ERRRETRY',2),('RNDBASE',2),('RNDSTATE',2),('CLOCKBASE',2),('LARGEND',2),('FSFLAGS',2*child_slots),('FSDECL',2*child_slots),('LINESTART',2),('ERRREASON',2),('ERRBUF',96),('VARCOUNT',2),('BLOCKPTR',2),('BLOCKS',96),('DEPTH',2),('BOOLTAIL',2),('BOOLJCC',1),('FIXLIST',2),('FLOWEND',2),('GLOBALCOUNT',2),('PROCID',2),('PROCKIND',2),('PROCFRAME',2),('PROCLOCALS',2),('PARAMCOUNT',2),('PROCRET',2),('STROPBASE',2),('NUMWIDE',2),('FPBASE',2),('DYNBASE',2),('DYNFIOBASE',2),('DYNGUIBASE',2),('TEMPRTBASE',2),('TEMPCOUNT',2),('TEMPTOTAL',2),('TEMPDYN',2),('PROCCALLS',2),('TEMPLEAVEPATCH',2),('TEMPEVENTJUMP',2),('TEMPCLEANPARAMS',2),('TEMPSTATE',2),('TEMPTABLE',2),('DYNEMPTY',2),('DYNSTRUSED',2),('LONGMULBASE',2),('LONGDIVBASE',2),('LONGCMPBASE',2),('LONGSTRBASE',2),('CMPSTRBASE',2),('MAINJUMP',2),('FLOWKIND',2),('FLOWCOUNT',2),('FLOWTABLE',2048),('FORMMODE',2),('FORMREC',2),('FORMENDKW',2),('FORMCOUNT',2),('FORMROOTREC',2),('CURRENTROOT',2),('FORMTYPE',2),('EDITFLAGS',2),('GFXBASE',2),('PICBASE',2),('GFXACTIVE',2)]:
            host.const(k,pos);pos+=n
        # Syntax scratch is written before use and occupies no disk bytes.
        if not NATIVE_EDIT_ONLY:
            for k,n in [('HLPREVHEIGHT',2),('HLPREVLINE',2),('HLPREVY',2),('HLPITCH',2),('HLACTIVE',2),('HLROWPTR',2),('HLROWIDX',2),('HLDC',2),('HLSEL',2),('HLCOL',2),('HLLINE',2),('HLCOUNT',2),('HLWIDTH',2),('HLHEIGHT',2),('HLY',2),('HLRECT',8),('HLPOINT',4),('HLMETRIC',40)]:
                host.const(k,pos);pos+=n
        host.const('INDENTCRLF',pos);pos+=2
        host.const('HLLINEBUF',pos);pos+=257
        # All geometry scratch is written before use; only DRAGCHILD needs an initialized zero.
        for k,n in [('OUTLINERECT',8),('PROPRECTS',8*child_slots),('DRAGCANDIDATE',2),('DRAGMODE',2),('DRAGNOSNAP',2),('DRAGXY',4),('DRAGORIG',8),('DRAGNEW',8),('DRAGLAST',8),('DRAGSPANS',8)]:
            host.const(k,pos);pos+=n
        host.const('VARTABLE',host.symbols['FLOWTABLE']+2048-8);host.const('SYMARENAEND',host.symbols['FLOWTABLE']+2048);host.const('CHILDSLOTS',child_slots)
        host.const('PROPRANGES',pos);pos+=8*(child_slots+1);host.const('PROPBUF',pos);pos+=1027;host.const('PROPBASENAME',pos);pos+=32;host.const('TEMPLATE',pos);host.const('TEXTPOOL',pos+text_offset)
        alloc=pos+max_out
        assert alloc+0x1000+0x200<65536, "DGROUP, stack and local heap exceed segment"
        if a.file_backed_workspace:host.b.extend(bytes(alloc-len(host.b)))
        # Keep the loader's automatic DATA header, state and Win3 profile flag
        # intact. Compress only the remaining initialized bytes, and expand
        # once using the already allocated output scratch before startup.
        packstart=host.symbols['FONTNE3']+1
        raw=bytes(host.b); payload=raw
        packed=b'';packver=0
        if not (diagnostic or a.unpacked_host_data or a.file_backed_source or a.file_backed_workspace):
            packver=1 if a.legacy_host_pack else 3
            packed=(pack_host if packver==1 else pack_host_v3)(raw[packstart:])
            assert len(packed)<=max_out and len(packed)+8<len(raw)-packstart
            payload=raw[:packstart]+(b'NBP1' if packver==1 else b'NBP3')+struct.pack('<HH',len(packed),len(raw)-packstart)+packed
        host.const('HOSTPACKSTART',packstart)
        host.const('HOSTPACKLEN',len(packed))
        hc=assemble('MICRO',host,a.backend,a.jwasm,diagnostic);exe,hm=ne_image(hc,payload,'NBDIAG' if diagnostic else 'NBMICRO',alloc,a.legacy_layout,stack=0x1000,dialog=True,chain_fixups=not a.flat_host_fixups)
        (DIST/('NBDIAG.EXE' if diagnostic else 'NBMICRO.EXE')).write_bytes(exe)
        hm.update(expanded_data_bytes=len(raw),host_data_pack_bytes=len(packed),host_data_pack_start=packstart,host_data_pack_saved=len(raw)-len(payload),host_data_pack_version=packver)
        return host,exe,hm
    host,exe,hm=build_host();_,diag,dm=build_host(True)
    host3=win30_host_image(exe,host.symbols['FONTNE3'])
    if not a.legacy_host_header:
        for name,old in (("NBMICRO",exe),("NBDIAG",diag),("NBMICRO3",host3)):
            (BUILD/(name+".LEGACY")).write_bytes(old)
        exe=compact_host_image(exe);diag=compact_host_image(diag);host3=compact_host_image(host3)
        hm=compact_metrics(hm,exe);dm=compact_metrics(dm,diag)
    (DIST/'NBMICRO.EXE').write_bytes(exe);(DIST/'NBDIAG.EXE').write_bytes(diag);(DIST/'NBMICRO3.EXE').write_bytes(host3)
    metrics={'font_ne3_data_offset':host.symbols['FONTNE3'],'version':'0.0.124','native_edit_only':a.native_edit_only,'legacy_host_header':a.legacy_host_header,'host3':{'file_bytes':len(host3),'sha256':hashlib.sha256(host3).hexdigest(),'expected_windows_version':'3.00','resident_module':'NBMICR3','icon_bytes':784,'native_status':'NOT RUN'},'assembler':a.backend,'legacy_layout':a.legacy_layout,'host':hm,'generated_template':am,'diagnostic':dm,'diagnostic_sha256':hashlib.sha256(diag).hexdigest(),'native_status':'NOT RUN','host_sha256':hashlib.sha256(exe).hexdigest(),'reference_sha256':hashlib.sha256(template).hexdigest(),'template_payload_file_offset':app_payload,'host_template_data_offset':host.symbols['TEMPLATE'],'export_kind':'dynamic','workspace_file_backed':a.file_backed_workspace,'source_file_backed':a.file_backed_source,'packed_header_bytes':host.symbols['STMTBYTES']-host.symbols['HEADERPACK'],'packed_icon_bytes':len(pack_icon(icon_payload())),'export_constants':{k:host.symbols[k] for k in ('CODEOFF','PREFIXLEN','STMTLEN','TAILLEN','MSGPTR','MSGFIX','DATAPREFIXLEN','MAXOUT','CODECAP','POOLCAP','STMTBYTES','TAILBYTES','STARTFIX','DATAPREFIX','TEXTPOOL','HEADERPACK','SEEDLEN','TEMPLATE','ICONPACK','ICONLEN')}}
    metrics['raw_fragments']={name:{'raw_bytes':len(raw),'raw_sha256':hashlib.sha256(raw).hexdigest()} for name,raw in [('FORM',formraw),('GFX',gfxraw),('FIO',fioraw),('SHELL',shellraw),('BIN',binraw)]}
    metrics['packed_fragments']={'PIC':{'raw_bytes':len(picraw),'packed_bytes':len(pack_fragment(picraw)),'raw_sha256':hashlib.sha256(picraw).hexdigest(),'packed_sha256':hashlib.sha256(pack_fragment(picraw)).hexdigest()}}
    (BUILD/'METRICS.JSON').write_text(json.dumps(metrics,indent=2)+'\n');print(json.dumps(metrics,indent=2));size_emit(size_report(metrics))
if __name__=='__main__':main()
