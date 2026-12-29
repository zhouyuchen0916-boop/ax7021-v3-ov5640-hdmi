"""Local-only video-viewer host and optional UART telemetry bridge."""
from __future__ import annotations
from collections import deque
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import argparse,json,mimetypes,re,threading,time,webbrowser
from urllib.parse import urlsplit,unquote
try:
    import serial
    from serial.tools import list_ports
except ImportError:
    serial=None;list_ports=None

ROOT=Path(__file__).resolve().parent
class Telemetry:
    def __init__(self):
        self.lock=threading.RLock();self.port=None;self.stop=threading.Event()
        self.logs=deque(maxlen=100);self.sequence=0;self.perf=None;self.perf_at=0
        self.faces={};self.faces_at=0;self.error='';self.port_name=''
        self.pending_face=None
    def add(self,line):
        with self.lock:
            self.sequence+=1;self.logs.append({'id':self.sequence,'time':time.strftime('%H:%M:%S'),'text':line})
            if line.startswith('PERF '):
                values={k:v for k,v in re.findall(r'(\w+)=([^\s]+)',line)}
                try:
                    self.perf={k:(v if k=='mode' else int(v)) for k,v in values.items()}
                    if 'fps_milli' not in self.perf:self.perf=None
                    else:self.perf_at=time.monotonic()
                except ValueError:self.perf=None
            m=re.match(r'FACE(\d*)\[f\d+\]:\s*(.*)',line)
            if m:
                self.faces_at=time.monotonic()
                if m[2]=='none':self.faces.clear();self.pending_face=None
                else:
                    d=re.search(r'distance=(\d+(?:\.\d+)?)m',m[2])
                    if d:
                        slot=m[1] or '0';self.pending_face=slot
                        source=re.search(r'source=(\w+)',line)
                        self.faces[slot]={'distance_m':float(d[1]),'source':source[1] if source else 'unknown','at':time.monotonic()}
            elif line.startswith('source=') and self.pending_face in self.faces:
                self.faces[self.pending_face]['source']=line.partition('=')[2].strip()
                self.pending_face=None
    def state(self):
        with self.lock:
            now=time.monotonic();age=now-self.perf_at if self.perf_at else None
            return {'connected':bool(self.port and self.port.is_open),'port':self.port_name,'error':self.error,
                'perf':self.perf,'perf_age_s':age,'perf_fresh':age is not None and age<7,
                'faces':[{'slot':k,**{a:b for a,b in v.items() if a!='at'}} for k,v in self.faces.items() if now-v['at']<10],
                'faces_fresh':bool(self.faces_at and now-self.faces_at<10),'logs':list(self.logs)}
    def disconnect(self):
        self.stop.set()
        with self.lock:
            if self.port:
                try:self.port.close()
                except Exception:pass
            self.port=None;self.port_name='';self.perf=None;self.perf_at=0;self.faces.clear();self.faces_at=0;self.pending_face=None
    def connect(self,name):
        if serial is None:raise ValueError('当前 Python 未安装 pyserial；视频预览仍可使用。')
        if name not in [x.device for x in list_ports.comports()]:raise ValueError('串口不存在，请检查 UART 线并刷新设备。')
        self.disconnect();event=threading.Event();self.stop=event
        try:port=serial.Serial(name,115200,timeout=.25)
        except serial.SerialException as e:raise ValueError('无法打开串口，请关闭串口助手等占用程序。 '+str(e)) from e
        with self.lock:self.port=port;self.port_name=name;self.error=''
        def read():
            try:
                while not event.is_set():
                    line=port.readline().decode('utf-8',errors='replace').strip()
                    if line:self.add(line)
            except (serial.SerialException,OSError) as e:
                if not event.is_set():
                    with self.lock:self.error='串口连接中断：'+str(e)
                    self.add(self.error)
            finally:
                port.close()
        threading.Thread(target=read,daemon=True).start()
        self.add('已连接 '+name+' · 115200 8N1')

telemetry=Telemetry()
class Handler(BaseHTTPRequestHandler):
    def log_message(self,*args):pass
    def send(self,data,kind='application/json; charset=utf-8',code=200):
        self.send_response(code);self.send_header('Content-Type',kind);self.send_header('Content-Length',str(len(data)))
        self.send_header('Cache-Control','no-store');self.send_header('X-Content-Type-Options','nosniff')
        self.send_header('Permissions-Policy','camera=(self), microphone=()')
        self.send_header('Content-Security-Policy',"default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' blob: data:; media-src 'self' blob:; connect-src 'self'; object-src 'none'; base-uri 'self'; frame-ancestors 'none'")
        self.end_headers();self.wfile.write(data)
    def json(self,obj,code=200):self.send(json.dumps(obj,ensure_ascii=False).encode(),code=code)
    def do_GET(self):
        name=unquote(urlsplit(self.path).path)
        if name=='/api/health':return self.json({'service':'ax7021_stereo_viewer','ok':True})
        if name=='/api/ports':return self.json({'ports':[{'device':x.device,'description':x.description} for x in list_ports.comports()] if list_ports else [],'serial_available':serial is not None})
        if name=='/api/state':return self.json(telemetry.state())
        files={'/':'index.html','/index.html':'index.html','/app.js':'app.js','/style.css':'style.css'}
        if name not in files:return self.json({'error':'not found'},404)
        p=ROOT/files[name]
        if not p.is_file():return self.json({'error':'not found'},404)
        kind=mimetypes.guess_type(p.name)[0] or 'application/octet-stream'
        self.send(p.read_bytes(),kind+'; charset=utf-8')
    def do_POST(self):
        expected=f'http://{self.headers.get("Host", "")}'
        if self.headers.get('Origin') not in (None,expected) or not self.headers.get('Content-Type','').startswith('application/json'):
            return self.json({'error':'origin or content type rejected'},403)
        try:
            size=int(self.headers.get('Content-Length','0'))
            if size>4096 or size<0:raise ValueError('请求过大')
            body=json.loads(self.rfile.read(size) or b'{}')
            if not isinstance(body,dict):raise ValueError('请求正文必须为 JSON 对象')
            if self.path=='/api/connect':telemetry.connect(str(body.get('port','')))
            elif self.path=='/api/disconnect':telemetry.disconnect()
            else:return self.json({'error':'not found'},404)
            self.json(telemetry.state())
        except (ValueError,OSError) as e:self.json({'error':str(e)},400)

def main():
    p=argparse.ArgumentParser();p.add_argument('--port',type=int,default=8765);p.add_argument('--no-browser',action='store_true');a=p.parse_args()
    url=f'http://127.0.0.1:{a.port}/'
    try:server=ThreadingHTTPServer(('127.0.0.1',a.port),Handler)
    except OSError:
        from urllib.request import urlopen
        try:
            result=json.load(urlopen(url+'api/health',timeout=2))
            if result.get('service')!='ax7021_stereo_viewer':raise ValueError('different service')
            if not a.no_browser:webbrowser.open(url)
            print('Viewer already running:',url);return
        except Exception:raise SystemExit(f'Port {a.port} is occupied by another application.')
    print('AX7021 viewer:',url,flush=True)
    print('Video stays in your browser. UART is opened only when requested.',flush=True)
    if not a.no_browser:threading.Timer(.5,lambda:webbrowser.open(url)).start()
    try:server.serve_forever()
    except KeyboardInterrupt:pass
    finally:telemetry.disconnect();server.server_close()
if __name__=='__main__':main()
