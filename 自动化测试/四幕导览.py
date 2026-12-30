"""从四幕空间.gd capture 导出的逐帧记录制作离线章节回放。仅需标准库及本地 ffmpeg。"""
import argparse
import json
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory

CLIP = "晶面之间-电脑操作演示"
CAPTIONS = [
    ("entry", "亮峰时，跟随第 2 层的青色光环。先看右侧与它同时出发的白点。"),
    ("ride", "两列波同时出发，白点先到达第 1 层的散射原子。"),
    ("scatter", "光环到达第 2 层。看金色的两段路，沿出射方向继续前进。"),
    ("lead", "白点已经领先。再找它后面相隔一个波长的金色菱形。"),
    ("aligned", "观察白色截面。你与第 1 层的后一座波峰几乎对齐。"),
    ("front", "光程相差约一个波长，16 层散射波同相增强。"),
    ("turn-ready", "俯视晶格。亮峰时，16 列反射波上的光点几乎排成一条横线。"),
    ("mid", "反射方向始终朝上。晶格转动时，沿着光点看波峰怎样逐层错开。"),
    ("half", "青、紫两点已错开约四分之一周期。"),
    ("second", "继续转动，光点逐渐排成斜线。相邻层的微小错位在逐层累积。"),
    ("turn-hold", "第一暗点处，青色第 2 层和紫色第 10 层已错开近半个周期。"),
    ("look-ready", "回到第 2 层波峰，角度保持在暗点。看前屏标出的两层，再向左看。"),
    ("look", "第 10 层从远处靠近。只缩短显示间距，光强保持不变。"),
    ("follow", "与青色光环一起前进。沿白线看，左边的紫色近波谷始终与你并排。"),
    ("opposed-left", "在同一传播位置，青色和紫色箭头方向相反，长度几乎相同。"),
    ("opposed", "两个振动相加，金色合成波几乎水平。"),
    ("pairs-ready", "再看前屏。第 2 层与第 10 层配对，其他层也可以这样组合。"),
    ("pairs", "先看 2 与 10，再看 1 与 9、3 与 11。16 层可以组成八对。"),
    ("collect", "把八组的合成波再相加，整块晶体的衍射光强接近零。"),
    ("sum", "转角虽小，相位差却会逐层累积。接下来动手验证。"),
    ("restore", "回到外部操作台，反转大轮。看下方的波峰排齐，金色波和光柱升高。"),
    ("fine", "换小轮微调，光强达到 99% 后松手。光程差重新接近一个波长。")
]
CHAPTERS = [
    ("entry","A4.1","跟随第 2 层","同发的圆点与后一个波峰"),
    ("turn-ready","A4.2","俯视波峰错位","16 列反射波上的发光波峰"),
    ("look-ready","A4.3","波峰与波谷","第 2、10 层的同一截面"),
    ("pairs-ready","A4.4","八对波相消","每组的金色合成波"),
    ("restore","A5","亲手复亮","外部操作台与双轮")
]

def stamp(t):
    secs, ms=divmod(round(t*1000),1000)
    minutes, secs=divmod(secs,60)
    hours, minutes=divmod(minutes,60)
    return f"{hours:02}:{minutes:02}:{secs:02}.{ms:03}"

def ffmpeg(program, args):
    return subprocess.run([program,"-nostdin","-hide_banner","-loglevel","error",*map(str,args)],check=True,capture_output=True,text=True,encoding="utf-8",errors="replace")

def main():
    a=argparse.ArgumentParser(description=__doc__)
    a.add_argument("frames",type=Path,help="含 capture.json 和 frame-00000.jpg 等画面的目录")
    a.add_argument("output",type=Path,help="导览成品目录")
    a.add_argument("--ffmpeg",default="ffmpeg")
    a.add_argument("--reuse-mp4",action="store_true",help="已有对应 MP4，只复核并重建 VTT 与章节页")
    args=a.parse_args()
    capture=json.loads((args.frames/"capture.json").read_text(encoding="utf-8-sig"))
    if capture.get("version")!="1.8.1":
        raise ValueError("需要使用 V1.8.1 工程重新录制，避免将新版解说配给旧版画面")
    fps=capture["fps"]
    count=capture["frames"]
    if capture["problems"] or fps<6:raise ValueError("须使用通过校验的逐帧录制")
    pos={}
    cursor=0
    for row in capture["timeline"]:
        if row["name"] in pos or row["first_frame"]!=cursor or row["frames"]<=0:raise ValueError(row)
        pos[row["name"]]=cursor/fps
        cursor+=row["frames"]
    if cursor!=count:raise ValueError("录制帧数与章节不符")
    if abs(pos["turn-hold"]-pos["mid"]-11.)>1./fps:
        raise ValueError("第二幕的 11 秒转角与停顿不完整，无法对齐字幕")
    pos["scatter"]=pos["ride"]+4.48
    pos["lead"]=pos["ride"]+7.45
    pos["follow"]=pos["look"]+3.8
    pos["half"]=pos["mid"]+4.5
    pos["second"]=pos["mid"]+6.5
    captions=[[pos[n],v] for n,v in CAPTIONS]
    chapters=[[pos[n],*v] for n,*v in CHAPTERS]
    args.output.mkdir(exist_ok=True,parents=True)
    target=args.output/(CLIP+".mp4")
    if not args.reuse_mp4:
        ffmpeg(args.ffmpeg,["-n","-framerate",fps,"-i",args.frames/"frame-%05d.jpg","-frames:v",count,"-an","-c:v","libx264","-preset","medium","-crf","16","-pix_fmt","yuv420p","-movflags","+faststart",target])
    # 用本地流复制写入章节，保留原有视频样本，不产生音轨。
    with TemporaryDirectory(dir=args.output) as stage:
        folder=Path(stage)
        metadata=folder/"chapters.txt"
        tagged=folder/"chapters.mp4"
        lines=[";FFMETADATA1","title=晶面之间 V1.8.1 · 跟随波峰与手动复亮"]
        for i,(t,code,title,_) in enumerate(chapters):
            end=chapters[i+1][0] if i+1<len(chapters) else count/fps
            lines.extend(("[CHAPTER]","TIMEBASE=1/1000",f"START={round(t*1000)}",f"END={round(end*1000)}",f"title={code} {title}"))
        metadata.write_text("\n".join(lines)+"\n",encoding="utf-8")
        ffmpeg(args.ffmpeg,["-i",target,"-f","ffmetadata","-i",metadata,"-map","0:v:0","-codec","copy","-map_metadata","1","-map_chapters","1","-movflags","+faststart",tagged])
        check=ffmpeg(args.ffmpeg,["-xerror","-i",tagged,"-map","0:v:0","-progress","pipe:1","-f","null","-"]).stdout
        actual=int(re.findall(r"^frame=(\d+)",check,re.M)[-1])
        seconds=int(re.findall(r"^out_time_us=(\d+)",check,re.M)[-1])/1e6
        if actual!=count or abs(seconds-count/fps)>2/fps:raise ValueError((actual,seconds))
        tagged.replace(target)
    out=["WEBVTT",""]
    for i,(t,s) in enumerate(captions):
        end=captions[i+1][0] if i+1<len(captions) else count/fps
        if end<=t:raise ValueError("字幕时间倒序")
        out.extend([str(i+1),f"{stamp(t)} --> {stamp(end)}",s,""])
    target.with_suffix(".vtt").write_text("\n".join(out)+"\n",encoding="utf-8")
    page=HTML.replace("@END@",str(count/fps)).replace("@FILE@",CLIP).replace("@LABELS@",json.dumps(captions,ensure_ascii=False)).replace("@LIST@",json.dumps(chapters,ensure_ascii=False)).replace("@TIME@",stamp(count/fps)[3:8])
    target.with_suffix(".html").write_text(page,encoding="utf-8")
    print(json.dumps(dict(frames=count,fps=fps,seconds=seconds,captions=len(captions),chapters=len(chapters)),ensure_ascii=False))

HTML="""<!doctype html>
<html lang="zh-CN"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>晶面之间 V1.8.1 · 跟随波峰</title>
<style>
:root{color-scheme:dark;--mint:#94ecd7;--border:#27465c}*{box-sizing:border-box}
body{margin:0;background:#071827;color:#e7f2f7;font:16px/1.55 "Microsoft YaHei UI","PingFang SC",sans-serif}
main{max-width:1520px;margin:auto;padding:clamp(16px,3.4vw,54px)}
header,footer,.bar{display:flex;align-items:center;justify-content:space-between;gap:14px;flex-wrap:wrap}
header{padding-bottom:18px;border-bottom:1px solid var(--border);margin-bottom:22px}
header b{font-size:18px;letter-spacing:2px;color:var(--mint)}
header small,footer, .meta, small{font-size:14px;color:#a4bdd1}
h1{font-size:clamp(25px,2.2vw,36px);letter-spacing:.03em;line-height:1.25;margin:0 0 9px}
p{margin:0}a{color:var(--mint);text-underline-offset:4px}
.grid{display:grid;grid-template-columns:minmax(0,1fr) clamp(245px,21vw,325px);gap:clamp(18px,2vw,32px);margin-top:24px}
video{display:block;aspect-ratio:16/9;width:100%;background:#03111f;border-radius:9px}
video::cue{font:18px "Microsoft YaHei UI";color:white;background:#061929ed}
#cue{font-size:clamp(17px,1.45vw,23px);line-height:1.65;margin:18px 0 0;min-height:3.3em;padding-left:17px;border-left:3px solid var(--mint)}
nav{display:flex;flex-direction:column;gap:9px}
button,select{font:inherit;border:1px solid var(--border);color:inherit;background:#10283c;border-radius:9px;cursor:pointer}
button{text-align:left;padding:clamp(10px,1vw,16px);line-height:1.45}
button b{font-size:18px}button small{display:block;margin-top:4px}
button span{float:right;color:#a6c7da;font-variant-numeric:tabular-nums;font-size:14px}
button i{font-style:normal;font-weight:600;color:var(--mint);display:inline-block;min-width:3.3em}
button:hover{border-color:#699bb1}button[aria-current=true]{background:#153d45;border-color:var(--mint)}
select{padding:6px 10px}button:focus-visible,select:focus-visible,a:focus-visible{outline:3px solid #ffc777;outline-offset:2px}
footer{margin-top:25px;padding-top:18px;border-top:1px solid var(--border)}
#hint{padding:12px 0;color:#ffc777}
@media(max-width:900px){.grid{grid-template-columns:1fr}nav{display:grid;grid-template-columns:1fr 1fr}button span{display:none}}
@media(max-width:540px){nav{grid-template-columns:1fr}button span{display:block}.meta{max-width:100%}#cue{min-height:4.9em}}
</style><main>
<header><b>晶面之间　/　V1.8.1</b><small>实验一　·　第四、五步　 /　 @TIME@　无声</small></header>
<div class="bar"><div><h1>跟随波峰，找出光斑变暗的原因</h1><p class="meta">选择章节播放。第二幕可暂停比较青、紫两个波峰的位置。</p></div>
<label>速度　<select id="speed" aria-label="播放速度"><option value="0.5">0.5×</option><option value="0.75">0.75×</option><option selected value="1">1×</option><option value="1.25">1.25×</option></select></label></div>
<div class="grid"><section><video id="film" controls playsinline preload="auto" src="@FILE@.mp4" aria-label="四幕相消和手动复亮的桌面模拟"></video>
<p id="cue">亮峰时，跟随第 2 层的青色光环。先看右侧与它同时出发的白点。</p><p id="hint" hidden>请完整解压，并将此页和同名 MP4 放在同一目录，也可直接用本机播放器打开 MP4。</p></section>
<nav id="parts" aria-label="章节"></nav></div>
<footer><p>主程序桌面录制，转头和手轮输入由程序模拟。PICO 在正前方显示第二幕的俯视模型。</p>
<p><a href="@FILE@.mp4">打开视频</a>　<a href="@FILE@.vtt" download>下载字幕</a></p></footer></main>
<script>
const movie=document.getElementById('film'),nav=document.getElementById('parts'),cue=document.getElementById('cue'),hint=document.getElementById('hint');
const titles=@LABELS@,parts=@LIST@;
const time=t=>[Math.floor(t/60),Math.floor(t%60)].map(n=>String(n).padStart(2,'0')).join(':');
const find=(rows,t)=>rows.reduce((out,row,i)=>row[0]<=t+.001?i:out,0);
const buttons=parts.map(([t,id,title,tip])=>{
 const b=document.createElement('button');
 b.innerHTML='<span>'+time(t)+'</span><i>'+id+'</i><b>'+title+'</b><small>'+tip+'</small>';
 b.onclick=()=>{movie.currentTime=t;movie.play().catch(()=>{if(movie.error) hint.hidden=false;});refresh()};
 nav.append(b);return b;
});
function refresh(){
 const t=movie.currentTime, n=find(parts,t);
 buttons.forEach((b,i)=>b.setAttribute('aria-current',String(i===n)));
 cue.textContent=titles[find(titles,t)][1];
}
for(const event of ['loadedmetadata','timeupdate','seeked','ended'])movie.addEventListener(event,refresh);
movie.addEventListener('error',()=>{hint.hidden=false});
if(movie.error)hint.hidden=false;
document.getElementById('speed').onchange=e=>{movie.playbackRate=Number(e.target.value)};
if(window.VTTCue&&movie.addTextTrack){
 const sub=movie.addTextTrack('captions','简体中文','zh-CN');
 titles.forEach(([t,s],i)=>sub.addCue(new VTTCue(t,i+1<titles.length?titles[i+1][0]:@END@,s)));
 sub.mode='hidden';
}
// 分享章节链接时，停在该章的预读画面，避开两幕之间的短暂淡变。
function openChapter(){
 const row=parts.find(r=>r[1]===location.hash.slice(1));
 if(!row)return;
 movie.pause();
 movie.currentTime=row[0]+(row[1]==='A4.1'?0:0.75);
 refresh();
}
window.addEventListener('hashchange',openChapter);
if(movie.readyState>=1)openChapter();
else movie.addEventListener('loadedmetadata',openChapter,{once:true});
refresh();
</script></html>"""

if __name__=="__main__":
    main()
