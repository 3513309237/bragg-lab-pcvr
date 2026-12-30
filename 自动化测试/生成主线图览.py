"""从通过完整桌面验收的 Windows 程序生成单文件离线图览。需要 Pillow 的 WebP 支持。"""
from pathlib import Path
from io import BytesIO
import argparse, hashlib, base64, json, re
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
PROOF = ROOT / "电脑验收"
OVERHEAD = {"A4.2":"18a-俯视亮峰", "A4.2a":"18-俯视半程", "A4.2b":"18b-暗点定格"}
CHAPTERS = ["准备与测量","布拉格方程","跟随波峰","复亮与归还","三份粉末","独立判断","双实验报告","自由探索"]
# 图号来自 desktop_test.gd 与 research_test.gd。沿实际体验次序排，避免把结论提前。
STORY = """
0|01|S|确认正前方|自然平视，让仪器出现在舒适的方向。点「确认正前方」后阅读安全须知。
0|02|S.2|先读联锁说明|只有样品到位、柜门关好，才能出束。关机后先确认警示灯熄灭，再开门。
0|03|A1|先向右拉开防护门|抓住把手，向右拉过约三分之一行程后松手，等门滑到位。
0|05|A1.2|把样品放进中央槽|拿起左架发光的样品 A，放入中央槽后松手。等托架送入，再向左关门。
0|06|A1.3|打开射线|门关好后按红色 Power On。留意仪器上的警示灯和左板的光斑。
0|11|A2.1|找到最亮的位置|大轮找峰，小轮微调。达到 99% 后松手点「标记亮峰」。看完原理再继续。
0|13|A2.2|找到第一个谷底|增大角度，松手标记暗点。只转过一个很小的角度，光斑就几乎消失了。
1|14|A3.1|沿入射光进入晶体|看光束穿过仪器。可点「跳过穿梭」直接到达晶体。
1|15|A3.1b|在晶面前停下|先找到两层晶面和两列波。点「继续」进入下一段的预读页。
1|15a|A3.2|从两段路拼出方程|只点一次「开始播放」。先看下层光在入射侧多走的金色光段，接着看出射侧。
1|15a2|A3.2a|看入射一侧的金线|从散射点向入射方向看。下层光到达晶面前多走了一段，长度为 d sin θ。
1|15b|A3.2a2|观察出射侧|入射、出射各高亮 1.5 秒。两束光沿同一方向离开，来自下层的光多走了一段。
1|15b2|A3.2b|找出两段额外光程|看两侧的直角三角形。两段金色边长都是 d sin θ，合计 2d sin θ。
1|15b3|A3.2c|把金线首尾相接|第 4.5 秒起，两段金线的副本自动从光路中移出，接成一条线。
1|15c|A3.2c2|对照一个波长|最后两秒回到亮峰。比较拼好的金线和青色的一段波长。
1|15d|A3.2d|对照布拉格条件|光程差接近一个波长，两列波接近同相。一级条件为 2d sin θ = λ。重播会从第一段金线开始。
1|15e|A3.3a|只拉开晶面|上层固定，下层平行移开再返回。金色光程随间距改变，晶面倾角不变。
1|15f|A3.3a2|看间距对照|波长保持不变。间距从 0.200 nm 增到 0.240 nm 后，一级峰角降至约 18.71°。
1|15g|A3.3b|拉长一个波长|找第一个固定波峰。对比半透明旧波形，后两个波峰向外移动，金色光程长度不变。
1|15h|A3.3b2|看波长对照|间距保持不变。波长从 0.154 nm 增到 0.168 nm，一级峰角升至约 24.83°。
1|15h2|A3.3c|只让光线转向|晶面固定，两侧光线对称转向。从 15° 转到 27°，经过一级亮峰时短暂停留。
1|15h3|A3.3c2|观察光程差如何变化|角度增大，两段金线变长。通过一级亮峰后，两列波又逐渐错开。
1|15i|A3.4|回到刚才的实验|读完静态提示，点「进入完整晶体」。接下来跟随第 2 层的同一个波峰。
2|17b|A4.1|先确认亮峰与方向|沿入射方向看。右边是第 1 层，脚下青色光环是第 2 层。读完右板再点「开始播放」。
2|17c3|A4.1a|向右找同时出发的圆点|白点与光环同速前进。第 1 层的圆点先遇到散射原子，先转弯。电脑上按 R 向右看。
2|17c4|A4.1b|在原子旁看清出射方向|第 2 层光环来到散射原子。先停约 0.8 秒，随后短暂淡出淡入，朝出射方向继续前进。
2|17d2|A4.1c|看同一截面上的两个波峰|白点已经领先约一个波长。与光环几乎对齐的是白点后面的金色菱形，它们是第 1 层相邻的两座波峰。
2|17d|A4.1d|向前看 16 层的波峰|正前方的青色圆环标出第 2 层。各层几乎同相，金色合成波很高，光斑接近最亮。
2|18a|A4.2|俯视 16 列反射波|从下方晶格沿反射波往上看。每一列都标出一个波峰。亮峰时，这些光点几乎排成一条横线。
2|18|A4.2a|比较青色和紫色波峰|镜头不动，反射方向始终朝上。晶格转到一半会停两秒。此时第 2 层与第 10 层的波峰错开约四分之一周期。
2|18b|A4.2b|沿斜线看错位如何累积|到达暗点，光点排成斜线。相邻层只错开约 1/16 周期。看青色和紫色两点，跨过八个间距后，错位接近半个周期。
2|19a|A4.3|到左侧寻找第 10 层|画面回到第 2 层波峰，角度仍在暗点。点击播放后第 1 层淡出，第 10 层从左边远处亮起。
2|19b|A4.3a|把远处的光路移近|晶面、原子和光路一起横向靠近。为便于观察缩短了显示间距，晶面间距、相位和光强都没有改变。
2|19c2|A4.3b|沿白线比较两个振动|在同一传播位置，第 2 层处在波峰，第 10 层接近波谷。两根箭头方向相反、长度几乎相同。
2|19c|A4.3c|转回正前方|看金色两层合成波。两列波仍有起伏，叠加后却接近水平。光柱始终显示完整 16 层的光强。
2|19d|A4.4|从刚才的一对开始|先看 2 与 10，再看 1 与 9、3 与 11。每组层号都相差 8。
2|19e|A4.4b|16 层组成八对|前三组依次出现，其余五组一起出现。每组金色合成波的振幅都很小。
2|19f|A4.4c|合并八组的结果|按实际相位把八组的波相加，仍然保留残余振幅。
2|20|A4.4d|解释光斑变暗|微小错位逐层累积，16 层几乎抵消。点「亲手恢复亮峰」返回外部观察位。
3|21|A5|在外部操作台反转手轮|大轮减小 θ，小轮微调。上方光线对称转动，下方波峰逐渐排齐，合成波变高，光柱上升。
3|22|A5.2|松手确认第三次读数|光强达到 99% 后主动松手。完整实验点「返回实验室」，7、8 号直达可再试一次或结束试戴。
3|24|A6.1|先关闭射线|按绿色 Power Off，等警示灯熄灭，拉开防护门。取出样品 A 并放回原架位，关好空柜门。
3|25a|A6.2|回顾亮峰|核对左板三次读数。相邻层的光程差接近一个波长，16 层散射波几乎同相。
3|25a2|A6.2b|回顾暗点与复亮|比较刚才的转角和光强变化。点「开始实验二」，保留第一项实验的个人读数。
4|25b|B1|准备三轮测量|先测两份已知粉末，再测未知粉末。读完点「先测石英」。
4|25c|B1.1|找到当前发光的样品|开门，拿石英放入中央槽，等托架就位，再关好柜门。
4|25e|B1.2|观察石英扫描|按红色 Power On 就开始扫描。蓝色曲线逐步绘出，光斑变亮时曲线上出现峰。
4|25f|B1.3|收好第一份样品|扫描结束后自动标峰。关机、开门、取出并归还石英，保持柜门打开。
4|25f2|B2.1|直接拿方解石|石英已归架，方解石高亮。门保持打开，直接装入下一份样品。
4|25g|B2.2|换成方解石|第二轮独立装样开机。看橙色曲线，比较它与蓝色曲线的峰位。
4|25h|B2.3|记录第二轮的峰|等自动标峰完成。关闭射线，开门归还方解石。继续保持开门。
4|25h2|B3.1|直接拿未知样品 X|注意架上的高亮。取下 X，送入中央槽，再关门开机。
4|25i|B3.2|扫描未知样品 X|只拿这轮发光的样品。开机后看白色曲线，扫描范围与前两轮相同。
4|25j|B3.3|关好第三轮空柜门|关机、开门、归还 X，关闭空柜门。系统会上下排列三份图谱，进入对照。
5|25k|B4|在同一条横轴上比较|三份谱上下排列。沿已知样品的峰向下看，比较多处峰位。此时 X 的峰保持白色。
5|25m|B5|先独立判断|观察左板，在心里选出有多处匹配证据的晶相。程序允许多选和重试。下一幅会展示正确提交后的解释。
5|25n|B5.1|核对匹配证据|成功提交后，蓝线与橙线标出四个峰位。给定候选中，证据支持 X 同时含有石英和方解石。
5|25l|B5.2|放大 39.4° 附近|两条参考峰只相差约 0.054°，在模拟谱中几乎合并。判断晶相需要综合比较多处峰位。
6|26|R|先导出，再退出|左板汇总双实验。点「导出个人报告」，请把 Markdown、SVG 和 CSV 放在一起，随后可结束或进入自由探索。
7|50|E|选择一项自由探索|以下七项可独立进行。再次导出可保留探索测量，主实验结果保持原样。
7|40|E1|晶面间距|比较 d 不同时的峰位。也可在三维晶体里拖动间距控制点，观察光程变化。
7|41|E2|X 射线波长|比较不同波长的一级峰角。进入三维模型，观察相邻波峰的间距。
7|42|E3|晶面层数|对照 8、16、32 层的峰宽和峰位，留意变窄的峰怎样影响定位。
7|56|E4|两个暗点|观察两处谷底的相位累积，区分一圈和两圈对应的合成结果。
7|58|E5|未知编号晶体|先找一级峰，将探测臂角 2θ 换成 θ，再用布拉格方程反求晶面间距。
7|64|E6|采样步长|比较同一范围内的粗、细采样。步长过大时，最高采样点可能偏离峰顶。
7|65|E7|计数时间|锁定位置，改变计数时间，比较多次计数得到的平均计数率和波动。
"""
PAGE = """<!doctype html><html lang="zh-CN"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; style-src 'unsafe-inline'; script-src 'unsafe-inline'">
<title>晶面之间 · V1.8.1 双实验图览</title>
<style>
:root{color-scheme:dark;--text:#eaf5f7;--muted:#a8bec9;--mint:#89ebd7;--dim:#102a3a;--line:#274353}
*{box-sizing:border-box}body{background:#071927;color:var(--text);font:16px/1.6 "Microsoft YaHei UI","PingFang SC",sans-serif;margin:0}button,select{font:inherit;color:inherit;cursor:pointer;border:1px solid var(--line);border-radius:9px;background:var(--dim);padding:8px 16px}
button:hover,select:hover{border-color:var(--mint)}button:focus-visible,select:focus-visible{outline:3px solid #f4ce72;outline-offset:3px}button:disabled{opacity:.45;cursor:default}
header,main{max-width:1640px;margin:auto;padding-inline:clamp(16px,3vw,52px)}header{display:flex;align-items:center;gap:13px;height:72px}header strong{font-size:21px;letter-spacing:2px}header span,small{color:var(--muted);font-size:14px}
header span{margin-left:auto}header svg{width:38px}header b{font-size:13px;color:var(--mint);font-weight:500;border-left:1px solid var(--line);padding-left:16px}
main{display:grid;grid-template-columns:minmax(0,1fr) clamp(290px,25vw,370px);gap:clamp(22px,2.4vw,45px);padding-top:12px;padding-bottom:25px}
nav{grid-column:1/-1;display:flex;gap:8px;flex-wrap:wrap;border-block:1px solid var(--line);padding:12px 0}nav button{font-size:15px;flex:auto;padding:7px 11px;white-space:nowrap;color:var(--muted);background:transparent;border-color:transparent}
nav button[aria-current=true]{color:var(--mint);background:#133c45;border-color:#2a625f}nav button span{font:13px "Consolas",monospace;opacity:.7;margin-right:7px}
article{min-width:0}figure{margin:0}#focus{display:block;border:0;padding:0;width:100%;background:#041521;cursor:zoom-in;border-radius:12px;overflow:hidden}
#screen{display:block;width:100%;max-height:calc(100svh - 238px);aspect-ratio:8/5;object-fit:contain}
figcaption{display:flex;flex-wrap:wrap;gap:6px 15px;justify-content:space-between;color:var(--muted);font-size:13px;padding:10px 1px}
aside{display:flex;flex-direction:column;gap:18px;min-width:0}#stamp{display:flex;align-items:center;gap:14px}#code{color:var(--mint);font-weight:600;letter-spacing:.04em}#count{font:14px Consolas,monospace;color:var(--muted)}
#rail{height:4px;background:var(--line);overflow:hidden;border-radius:6px;flex:1}#fill{display:block;height:100%;background:var(--mint)}
h1{font-size:clamp(23px,2vw,34px);line-height:1.36;margin:0;letter-spacing:.015em}
p{font-size:clamp(16px,1.25vw,19px);color:#c9dee6;margin:12px 0 0;line-height:1.9}
#moments:not([hidden]){display:grid;grid-template-columns:repeat(3,1fr);gap:8px}
#moments button{font-size:15px;padding:8px 4px;min-height:43px}
#moments [aria-pressed=true]{background:#133c45;color:var(--mint);border-color:var(--mint);font-weight:600}
#bottom{margin-top:auto;display:grid;gap:11px;padding-top:19px;border-top:1px solid var(--line)}
#jump{width:100%;max-width:100%;padding:10px 12px;font-size:15px;text-overflow:ellipsis}
#controls{display:grid;grid-template-columns:1fr 1.45fr;gap:10px}#controls button{min-height:47px;padding:7px 8px}
#next{color:#09292c;background:var(--mint);font-weight:600}#next:hover{background:#b3fff0}#next.warn{background:#ffdc94}
dialog{border:none;max-width:100vw;max-height:100svh;padding:0;margin:auto;background:transparent;overflow:auto;cursor:zoom-out}
dialog::backdrop{background:#010913f7}dialog img{display:block;width:min(1280px,100vw);max-height:100svh;object-fit:contain}
dialog button{position:fixed;top:12px;right:12px;background:#071927ed;border-color:#8db2bf}
@media(max-width:960px){header{height:60px}main{display:flex;flex-flow:column;gap:16px;padding-top:0}nav{flex-wrap:nowrap;overflow-x:auto;scrollbar-width:thin}nav button{padding:6px 10px}aside{gap:13px}#screen{max-height:58svh}h1{font-size:25px}p{line-height:1.75;margin-top:6px}#bottom{padding-top:11px}#controls{order:-1}#bottom label{display:none}dialog img{max-height:none;width:max(100vw,850px)}figcaption span:last-child{display:none}}
@media(max-width:600px){header span{display:none}header strong{font-size:18px}header svg{width:32px}main{gap:12px}figcaption{padding:6px 0}#focus{border-radius:6px}nav{padding-block:8px}#screen{max-height:none}#jump{font-size:14px}h1{font-size:22px}#stamp{gap:10px}}
</style></head>
<body><header><svg viewBox="0 0 48 42" fill="none" stroke="#89ebd7" stroke-width="2.3" aria-hidden="true"><path d="m2 13 22-10 22 10-22 10Z"/><path d="m2 21 22 10 22-10" opacity=".75"/><path d="m2 29 22 10 22-10" opacity=".45"/></svg><strong>晶面之间</strong><b>V1.8.1　双实验图览</b><span>Windows 成品实录　/　桌面视角</span></header>
<main><nav aria-label="按章节跳转" id="chapters"></nav>
<article><figure><button id="focus" aria-label="放大当前画面"><img id="screen" width="1280" alt=""></button>
<figcaption><span>点击图片放大　·　图片来自桌面自动操作</span><span>← → 翻页　　Esc 关闭大图</span></figcaption></figure></article>
<aside><div id="stamp"><span id="code"></span><div id="rail"><i id="fill"></i></div><span id="count"></span></div>
<div id="moments" role="group" aria-label="对照三次波峰位置" hidden>
<button data-id="A4.2">亮峰</button><button data-id="A4.2a">半程</button><button data-id="A4.2b">暗点</button>
</div>
<div aria-live="polite"><h1 id="title"></h1><p id="note"></p></div>
<div id="bottom"><label for="jump"><small>跳到指定画面</small></label><select id="jump" aria-label="选择画面"></select>
<div id="controls"><button id="back">← 上一幅</button><button id="next">下一幅 →</button></div></div></aside></main>
<dialog id="lens" aria-label="放大实验画面"><img alt="" id="original"><button id="close">关闭大图　×</button></dialog>
<script>
const groups=__CHAPTERS__;
const shots=__SHOTS__;
const $=id=>document.getElementById(id), n=shots.length;
let k=0;
const index=()=>Math.max(0,shots.findIndex(s=>s.id===location.hash.slice(1)));
const tabs=groups.map((label,i)=>{
 const b=document.createElement('button'), num=document.createElement('span');
 num.textContent=String(i+1).padStart(2,'0');b.append(num,label);b.onclick=()=>go(shots.findIndex(r=>r.ch===i));$('chapters').append(b);return b;
});
groups.forEach((name,i)=>{
 const group=document.createElement('optgroup');group.label=name;
 shots.forEach((s,j)=>{if(i===s.ch)group.append(new Option(s.id+'　'+s.title,String(j)))});$('jump').append(group);
});
const moments=Array.from($('moments').querySelectorAll('button'));
moments.forEach(b=>b.onclick=()=>go(shots.findIndex(s=>s.id===b.dataset.id)));
function render(){
 k=index();const s=shots[k],button=tabs[s.ch];$('jump').value=String(k);
 $('moments').hidden=!moments.some(b=>s.id===b.dataset.id);
 moments.forEach(b=>b.setAttribute('aria-pressed',String(b.dataset.id===s.id)));
 $('screen').src=s.img;$('screen').alt=s.title;$('code').textContent=s.id;$('title').textContent=s.title;$('note').textContent=s.note;
 $('count').textContent=(k+1)+' / '+n;$('fill').style.width=100*(k+1)/n+'%';$('back').disabled=k===0;
 $('next').textContent=s.id==='B5'?'查看提交结果 →':k===n-1?'回到开头 ↺':'下一幅 →';$('next').classList.toggle('warn',s.id==='B5');
 if($('lens').open){$('original').src=s.img;$('original').alt=s.title}
 tabs.forEach((b,i)=>b.setAttribute('aria-current',String(s.ch===i)));
 const row=$('chapters'); if(row.scrollWidth>row.clientWidth)row.scrollLeft=button.offsetLeft-row.offsetLeft-row.clientWidth/2+button.clientWidth/2;
 document.title=s.id+'　'+s.title+' · 晶面之间 V1.8.1';
}
function go(j){if(j<0||j>=n)return;history.replaceState(null,'','#'+shots[j].id);render()}
$('jump').onchange=e=>go(Number(e.target.value));$('back').onclick=()=>go(k-1);$('next').onclick=()=>go((k+1)%n);
$('focus').onclick=()=>{const s=shots[k];$('original').src=s.img;$('original').alt=s.title;$('lens').showModal();$('lens').scrollLeft=0};
$('lens').onclick=()=>$('lens').close();window.onhashchange=render;
window.addEventListener('keydown',e=>{
 if(e.altKey||e.metaKey||e.ctrlKey||e.target.tagName==='SELECT')return;
 if(e.key==='ArrowLeft'||e.key==='ArrowRight'){e.preventDefault();go(k+(e.key==='ArrowLeft'?-1:1))}
});
render();
</script></body></html>"""

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source",type=Path,help="通过桌面自检的程序截图目录，须位于电脑验收内")
    parser.add_argument("--output",type=Path,default=PROOF/"主线图览")
    args=parser.parse_args()
    if args.source:
        src=args.source.resolve()
        meta=json.loads((src/"体验复测.json").read_text(encoding="utf-8-sig"))
        if meta["version"]!="1.8.1" or not meta["success"] or meta["target"]!="Windows release":
            raise ValueError("需要通过完整验收的 Windows 版")
    else:
        file=PROOF/"成品复测"/"正式发布.json"
        meta=json.loads(file.read_text(encoding="utf-8-sig"))
        if meta["version"]!="1.8.1" or meta["status"]!="passed" or not meta["published"] or not meta["unpacked"]["success"]:
            raise ValueError("需要通过独立解压验收的正式包")
        src=file.parent/meta["evidence"]/"Windows成品"
    source=src.relative_to(PROOF).as_posix()
    folder=args.output
    folder.mkdir(exist_ok=True,parents=True)
    shots, evidence = [], []
    for row in STORY.strip().splitlines():
        chapter,key,ident,title,desc = row.split("|")
        if not re.fullmatch(r"[A-Z0-9.]+[a-z]?\d*",ident) or any(ident==p["id"] for p in shots):raise ValueError(ident)
        files = sorted(src.glob("Godot-"+key+"-*.png"))
        if ident in ("E2","E3"):files = [f for f in files if f.stem.endswith("2")]
        if len(files)!=1:raise ValueError((ident,files))
        origin = files[0]
        if ident in OVERHEAD and origin.stem != "Godot-"+OVERHEAD[ident]:
            raise ValueError(f"{ident} 需要新版晶格与反射波的俯视截图，收到 {origin.name}")
        with Image.open(origin) as im:
            if im.size != (1280,800):raise ValueError(origin)
            box=BytesIO()
            im.convert("RGB").save(box,"WEBP",quality=95,method=5)
        shots.append(dict(ch=int(chapter),id=ident,title=title,note=desc,img="data:image/webp;base64,"+base64.b64encode(box.getvalue()).decode("ascii")))
        evidence.append(dict(id=ident,file=origin.name,sha256=hashlib.sha256(origin.read_bytes()).hexdigest()))
    target = folder / "index.html"
    text = PAGE.replace("__CHAPTERS__",json.dumps(CHAPTERS,ensure_ascii=False)).replace("__SHOTS__",json.dumps(shots,ensure_ascii=False))
    target.write_text(text,encoding="utf-8",newline="\n")
    summary=dict(version="1.8.1",source=source,release=src.parent.name,htmlSHA256=hashlib.sha256(target.read_bytes()).hexdigest(),images=len(shots),chapters=len(CHAPTERS),sources=evidence)
    (folder/"截图清单.json").write_text(json.dumps(summary,ensure_ascii=False,indent=2)+"\n",encoding="utf-8")
    print(len(shots),"幅截图",target.stat().st_size,"bytes")

if __name__=="__main__":
    main()
