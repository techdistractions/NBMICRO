"""Measure raw sizes; historical release snapshots remain immutable.
Host-side tool only. No guest code or runtime dependency.
"""
from pathlib import Path
import argparse, csv, hashlib, json
R=Path(__file__).resolve().parents[1]
LIMIT=32768

def digest(b): return hashlib.sha256(b).hexdigest()

def report(m, guest=None):
    binary=(R/'DIST'/'NBMICRO.EXE').read_bytes()
    if digest(binary)!=m['host_sha256']:
        raise ValueError('NBMICRO.EXE does not match build metrics')
    src={p.relative_to(R).as_posix():p.stat().st_size for p in sorted((R/'SRC').rglob('*')) if p.is_file()}
    examples={p.name:p.stat().st_size for p in sorted((R/'EXAMPLES').glob('*.NBS'))}
    h=m['host']; t=m['generated_template']; size=len(binary)
    dynamic=m.get('export_kind')=='dynamic'
    if not dynamic:
        start=h['data_offset']+m['host_template_data_offset']
        template=binary[start:start+t['file_bytes']]
        if len(template)!=t['file_bytes'] or template[:2]!=b'MZ':raise ValueError('Invalid embedded template range')
    else:template=None
    history=R/'DOCS'/'SIZEHISTORY.CSV'
    rows=list(csv.DictReader(history.open(newline=''))) if history.is_file() else []
    previous=next((x for x in reversed(rows) if tuple(map(int,x['version'].split('.')))<tuple(map(int,m['version'].split('.')))),None)
    source=sum(src.values())
    result={'version':m['version'],'assembler':m['assembler'],'legacy_layout':m['legacy_layout'],
        'source_bytes':source,'assembly_source_bytes':sum(v for k,v in src.items() if k.upper().endswith('.ASM')),'source_asset_bytes':sum(v for k,v in src.items() if not k.upper().endswith('.ASM')),'source_files':src,'host_exe_bytes':size,'host_sha256':digest(binary),
        'host_code_bytes':h['code_bytes'],'host_initialized_data_bytes':h['data_bytes'],
        'host_file_overhead_bytes':size-h['code_bytes']-h['data_bytes'],
        'host_data_minalloc_bytes':h['data_minalloc'],'host_uninitialized_data_bytes':h['data_minalloc']-h['data_bytes'],'packed_header_bytes':m.get('packed_header_bytes'),'packed_icon_bytes':m.get('packed_icon_bytes'),'host_icon_bytes':h.get('icon_bytes'), 'workspace_file_backed':m.get('workspace_file_backed'),'host_stack_bytes':h.get('stack_bytes'),
        'host_fat12_1k_allocated_bytes':((size+1023)//1024)*1024,
        'diagnostic_excluded_bytes':m.get('diagnostic',{}).get('file_bytes'),
        'embedded_template_bytes':len(template) if template is not None else None,'embedded_template_sha256':digest(template) if template is not None else None,'reference_fixture_bytes':t['file_bytes'],'reference_fixture_sha256':m['reference_sha256'],
        'example_source_bytes':examples,'guest_output_bytes':None,'guest_output_sha256':None,
        'ceiling_bytes':LIMIT,'remaining_bytes':LIMIT-size,'within_ceiling':size<LIMIT,
        'previous_release':previous['version'] if previous else None,
        'source_delta_bytes':source-int(previous['source_bytes']) if previous else None,
        'host_delta_bytes':size-int(previous['host_exe_bytes']) if previous else None,
        'template_delta_bytes':t['file_bytes']-int(previous['template_bytes']) if previous else None,
        'notes':'Raw source means files under SRC, excluding host tools/docs. FAT12 estimate assumes 1024-byte clusters; excludes other disk overhead. Historical template column becomes empty-message reference fixture at 0.0.4. Reference is not measured guest output. No CMPFDD or runtime free-memory claim.'}
    if 'host3' in m:
        binary3=(R/'DIST'/'NBMICRO3.EXE').read_bytes()
        assert digest(binary3)==m['host3']['sha256'] and len(binary3)==m['host3']['file_bytes']
        result.update(host3_exe_bytes=len(binary3),host3_sha256=digest(binary3),host3_remaining_bytes=LIMIT-len(binary3),host3_fat12_1k_allocated_bytes=((len(binary3)+1023)//1024)*1024)
    if guest is not None:
        result.update(guest_output_bytes=len(guest),guest_output_sha256=digest(guest))
    return result

def emit(result):
    out=R/'BUILD'/'SIZE_REPORT.JSON';out.parent.mkdir(exist_ok=True)
    out.write_text(json.dumps(result,indent=2)+'\n')
    print('SIZE:',result['version'],'| SRC',result['source_bytes'],'B | EXE',result['host_exe_bytes'],'B | TEMPLATE',result['embedded_template_bytes'],'B | REMAINING',result['remaining_bytes'],'B')
    if 'host3_exe_bytes' in result:print('WIN3.0 HOST:',result['host3_exe_bytes'],'B | REMAINING',result['host3_remaining_bytes'],'B')
    print('SIZE DELTAS:',result['source_delta_bytes'],result['host_delta_bytes'],result['template_delta_bytes'],'B (SRC / EXE / TEMPLATE; previous release)')
    return out

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--metrics',type=Path);a=p.parse_args()
    f=a.metrics or R/'DOCS'/'BUILDINFO.JSON'
    emit(report(json.loads(f.read_text())))
