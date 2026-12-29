"""Download the selected current ELF and capture real dual-frame PERF telemetry."""
from pathlib import Path
import argparse,subprocess,os,sys,time,threading,json,re,hashlib
import serial
sys.stdout.reconfigure(encoding='utf-8')
ap=argparse.ArgumentParser();ap.add_argument('--mode',required=True);ap.add_argument('--seconds',type=int,default=45);ap.add_argument('--success-marker');args=ap.parse_args()
project=Path(__file__).resolve().parents[1]
output=project/'Vitis/tmp/performance'/('measurement_'+args.mode+'_'+time.strftime('%Y%m%d_%H%M%S'));output.mkdir(parents=True)
uart=serial.Serial('COM3',115200,timeout=.15);uart.reset_input_buffer()
env=dict(os.environ,AX7021_NO_PAUSE='1',AX7021_NO_VIEWER='1')
log=(output/'download.log').open('w',encoding='utf-8')
p=subprocess.Popen([os.environ['ComSpec'],'/d','/c',str(project/'download_all.bat')],cwd=project,env=env,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,encoding='utf-8',errors='replace',creationflags=subprocess.CREATE_NO_WINDOW)
def copy_output():
    for line in p.stdout:log.write(line);log.flush()
thread=threading.Thread(target=copy_output,daemon=True);thread.start()
lines=[];samples=[];start=time.monotonic();started=False
expected_mode='optimized' if args.mode.startswith('optimized') else 'baseline'
try:
    while time.monotonic()-start<args.seconds:
        line=uart.readline().decode('utf-8',errors='replace').strip()
        if not line:continue
        lines.append(line)
        if line.startswith('AX7021 AN5642'):
            started=True;samples.clear()
        if line.startswith('PERF '):
            sample={k:(v if k=='mode' else int(v)) for k,v in re.findall(r'(\w+)=([^\s]+)',line)}
            if started and sample.get('mode')==expected_mode:samples.append(sample)
            print(line,flush=True)
        elif len(lines)<35 or 'ERROR' in line or 'PREPROCESS_' in line:print(line,flush=True)
        if args.success_marker and args.success_marker in line:break
finally:
    uart.close();(output/'uart.log').write_text('\n'.join(lines)+'\n',encoding='utf-8')
rc=p.poll()
if rc is not None:thread.join(timeout=2);log.close()
result={'mode':args.mode,'seconds':args.seconds,'download_exit':rc,'perf_samples':samples,'elf_sha256':hashlib.sha256((project/'Vitis/manual_build/an5642_single.elf').read_bytes()).hexdigest(),'measurement_dir':str(output)}
if samples:
    result['fps_mean']=sum(s['fps_milli']/1000 for s in samples)/len(samples)
    result['mean_us']={k:sum(s[k] for s in samples)/len(samples) for k in ['wait_us','compose_us','pre_us','infer_us','decode_us','total_us']}
(output/'result.json').write_text(json.dumps(result,ensure_ascii=False,indent=2),encoding='utf-8')
print(json.dumps(result,ensure_ascii=False,indent=2),flush=True)
if rc is None:
    try:rc=p.wait(timeout=15);thread.join(timeout=2);log.close()
    except subprocess.TimeoutExpired:pass
success=any(args.success_marker in line for line in lines) if args.success_marker else bool(samples)
raise SystemExit(0 if success and rc==0 else 1)
