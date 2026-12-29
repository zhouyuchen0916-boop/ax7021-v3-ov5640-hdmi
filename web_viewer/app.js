'use strict';
const $=id=>document.getElementById(id);
let stream=null,serialConnected=false,lastLog=0,frames=0,frameStart=0,frameHandle=null;
const notice=(text,error=false)=>{$('notice').textContent=text;$('notice').classList.toggle('error',error)};
async function api(path,body){const r=await fetch(path,body?{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(body)}:{cache:'no-store'});const d=await r.json();if(!r.ok)throw Error(d.error||'请求失败');return d}
async function refreshDevices(){
 try{
  if(!navigator.mediaDevices?.enumerateDevices)throw Error('请使用 Chrome / Edge 打开本机 http://127.0.0.1:8765，浏览器不支持当前视频接口。');
  const devices=(await navigator.mediaDevices.enumerateDevices()).filter(d=>d.kind==='videoinput');
  const old=$('camera').value;$('camera').replaceChildren(new Option('请选择视频源',''));
  devices.forEach((d,i)=>$('camera').add(new Option(d.label||`视频设备 ${i+1}（允许访问后显示名称）`,d.deviceId)));
  if(devices.some(d=>d.deviceId===old))$('camera').value=old;
  else{const best=devices.find(d=>/OBS Virtual Camera/i.test(d.label))||devices.find(d=>/USB Video/i.test(d.label));if(best)$('camera').value=best.deviceId}
  const p=await api('/api/ports');const port=$('port').value;$('port').replaceChildren();
  p.ports.forEach(d=>$('port').add(new Option(d.device,d.device)));
  if(!p.ports.length)$('port').add(new Option('未发现串口',''));
  if(p.ports.some(d=>d.device===port))$('port').value=port;
  $('connect').disabled=!p.serial_available||(!p.ports.length&&!serialConnected);
 }catch(e){notice(e.message,true)}
}
function endPreview(){
 if(frameHandle!==null&&$('video').cancelVideoFrameCallback)$('video').cancelVideoFrameCallback(frameHandle);
 frameHandle=null;if(stream)stream.getTracks().forEach(t=>t.stop());stream=null;
 $('video').srcObject=null;$('video').classList.remove('live');$('empty').hidden=false;
 $('stop').disabled=true;$('shot').disabled=true;$('start').disabled=false;$('video-fps').textContent='—';
}
function countFrame(now){if(!stream)return;frames++;if(!frameStart)frameStart=now;if(now-frameStart>=1000){$('video-fps').textContent=(frames*1000/(now-frameStart)).toFixed(1)+' fps';frames=0;frameStart=now}frameHandle=$('video').requestVideoFrameCallback(countFrame)}
async function startPreview(){
 $('start').disabled=true;
 try{
  if(!navigator.mediaDevices?.getUserMedia)throw Error('浏览器不支持视频访问，请使用 Chrome / Edge 打开本机网页。');
  const selected=$('camera').value;
  if(!selected){
   const permission=await navigator.mediaDevices.getUserMedia({video:true,audio:false});permission.getTracks().forEach(t=>t.stop());
   await refreshDevices();$('start').disabled=false;notice('设备列表已更新。请选择 OBS Virtual Camera 或 USB Video，再点击开始预览。');return;
  }
  if(stream)endPreview();
  stream=await navigator.mediaDevices.getUserMedia({audio:false,video:{deviceId:{exact:selected},width:{ideal:1280},height:{ideal:720},frameRate:{ideal:30}}});
  const track=stream.getVideoTracks()[0];track.addEventListener('ended',()=>{endPreview();notice('视频设备已断开，请重新连接并刷新设备。',true)});
  $('video').srcObject=stream;await $('video').play();$('video').classList.add('live');$('empty').hidden=true;
  $('start').disabled=true;$('stop').disabled=false;$('shot').disabled=false;frames=0;frameStart=0;
  if($('video').requestVideoFrameCallback)frameHandle=$('video').requestVideoFrameCallback(countFrame);
  const name=track.label||$('camera').selectedOptions[0]?.textContent||'视频设备';
  notice(`正在本地预览：${name}。视频不上传服务器。`);await refreshDevices();
 }catch(e){endPreview();const hints={NotAllowedError:'请在浏览器中允许此本地网页访问摄像头。',NotFoundError:'未找到视频设备，请接好采集卡，或在 OBS 启动虚拟摄像机。',NotReadableError:'视频设备可能被占用。如果 OBS 正在使用采集卡，请选择 OBS Virtual Camera 并启动虚拟摄像机。',OverconstrainedError:'所选设备已变化，请刷新设备后重选。'};notice(hints[e.name]||e.message,true)}
}
$('start').addEventListener('click',startPreview);$('stop').addEventListener('click',()=>{endPreview();notice('预览已停止，视频设备已释放。')});$('refresh').addEventListener('click',refreshDevices);
$('shot').addEventListener('click',()=>{const v=$('video');if(!stream||!v.videoWidth)return;const c=$('snapshot');c.width=v.videoWidth;c.height=v.videoHeight;c.getContext('2d').drawImage(v,0,0);c.toBlob(blob=>{if(!blob)return;const u=URL.createObjectURL(blob),a=document.createElement('a');a.href=u;a.download='ax7021_'+new Date().toISOString().replace(/[:.]/g,'-')+'.png';a.click();setTimeout(()=>URL.revokeObjectURL(u),1000)},'image/png')});
$('connect').addEventListener('click',async()=>{try{if(serialConnected)await api('/api/disconnect',{});else await api('/api/connect',{port:$('port').value});await poll()}catch(e){notice(e.message,true)}});
async function poll(){
 try{
  const s=await api('/api/state');serialConnected=s.connected;$('connect').textContent=s.connected?'断开串口':'连接串口';
  $('serial-status').textContent=s.connected?'● 已连接 '+s.port:(s.error?'● '+s.error:'● 未连接');$('serial-status').classList.toggle('live',s.connected);
  const p=s.perf;
  $('board-fps').textContent=p&&s.perf_fresh?(p.fps_milli/1000).toFixed(2)+' fps':'—';
  $('infer-ms').textContent=p&&s.perf_fresh?(p.infer_us/1000).toFixed(1)+' ms':'—';
  const count=s.faces.filter(f=>f.source==='stereo').length;$('stereo').textContent=!s.faces_fresh?'—':(count?count+' 个有效目标':'暂无有效目标');
  $('metric-note').textContent=p?`固件：${p.mode==='optimized'?'优化候选版':'计时基线版'}。双路预处理 ${(p.pre_us/1000).toFixed(1)} ms；预览合成 ${(p.compose_us/1000).toFixed(1)} ms。${s.perf_fresh?'板端帧率为完整双路处理循环的实测值。':'计时数据已过期，等待新数据。'}`:'板端指标取自实时 PERF 日志。预览帧率是浏览器接收速度，与检测速度不同。旧版固件无 PERF 时不推测检测帧率。';
  if(s.logs.length&&s.logs.at(-1).id!==lastLog){lastLog=s.logs.at(-1).id;$('log').textContent=s.logs.map(l=>`[${l.time}] ${l.text}`).join('\n');$('log').scrollTop=$('log').scrollHeight}
  $('log-status').textContent=s.connected?'串口实时接收中':'状态等待中';
 }catch(e){$('serial-status').textContent='● 本地服务连接中断';$('board-fps').textContent='—';$('infer-ms').textContent='—';$('stereo').textContent='—';$('log-status').textContent='服务不可用'}
}
if(navigator.mediaDevices)navigator.mediaDevices.addEventListener('devicechange',refreshDevices);
window.addEventListener('beforeunload',endPreview);refreshDevices();poll();setInterval(poll,700);setInterval(()=>{if(!serialConnected)refreshDevices()},6000);
