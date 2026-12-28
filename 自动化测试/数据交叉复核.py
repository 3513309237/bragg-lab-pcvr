"""独立复核 V1.9 报告中的个人读数、扫描曲线、自动标峰、归还与提交记录。仅使用 Python 3.9+ 标准库。"""
from argparse import ArgumentParser
import csv
import hashlib
import io
import json
import math
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

sys.dont_write_bytecode = True
DEG = math.degrees
SIN = lambda angle: math.sin(math.radians(angle))
BOM = b"\xef\xbb\xbf"


def require(ok, message):
    if not ok:
        raise ValueError(message)


def power(theta, d, wavelength, n):
    """等间距、等振幅的 N 层几何级数模平方，以 N² 归一化。"""
    half = math.pi * (2 * d * math.sin(math.radians(theta)) / wavelength - 1)
    if abs(half) < 1e-14:
        return 100.
    return 100. * (math.sin(n * half) / (n * math.sin(half))) ** 2


def _evidence(md, section):
    """分开读实验、标记历史和扫描表，避免在别处碰巧找到同一个数字。"""
    pieces = re.split(r"^#{2,4} (.+?)\s*$", md, flags=re.M)
    require(pieces[1::2].count(section) == 1, f"报告章节缺失或重复 {section}")
    part = pieces[2::2][pieces[1::2].index(section)]
    rows = [[v.strip() for v in line[1:-1].split("|")] for line in part.splitlines() if line.startswith("| ")]
    require(len(rows) > 1, f"{section} 无数据")
    return part, rows[1:]


def _relative_angles(md):
    main, values = _evidence(md, "实验一 · 布拉格衍射原理")
    account, phases = _evidence(md, "从角度到光强")
    require([r[0] for r in values] == ["亮峰","首个高角暗点","手动复亮"], "三条主测量")
    require([r[0] for r in phases] == ["标记亮峰时","标记暗点时","复亮时"], "三个时刻光程与相位")
    require("第 2、10 层最小相位差" in account and "从第 2 层到第 10 层" in account,
            "报告应保留第 2、10 层的参考关系")
    angles = []
    for reading, detail in zip(values, phases):
        theta, arm, intensity = (float(v.rstrip("°%")) for v in reading[1:])
        delta = float(detail[1].removesuffix(" nm"))
        adjacent, pair_angle = (float(v.removesuffix("°")) for v in detail[2:])
        require(15 <= theta <= 27 and abs(arm-2*theta) <= 1.51e-6, "晶体角与探测角")
        # 两个角独立舍入，2θ 除以二的误差至多是 0.25 微度。
        t = arm/2
        path = .4*SIN(t)
        phi = 360*(path/.154-1)
        require(abs(delta-path) < 7.e-9, "相邻层光程差")
        require(abs(adjacent-phi) < .000010 and abs(pair_angle-abs(math.remainder(8*phi,360))) < .00004, "晶面相位差")
        level = power(t,.2,.154,16)
        require(abs(level-intensity) < 1.e-5, "主实验光强")
        if reading[0] == "首个高角暗点":
            require(intensity <= .1 and abs(t-DEG(math.asin(.154*17/16/.4))) <= .040001, "第一暗点")
            pair = re.search(r"相对光强仍有 ([\d.]+)%。计入全部 16 层，相对光强降至 ([\d.]+)%", account)
            residual = re.search(r"合振幅只剩 ([\d.]+)（", account)
            require(pair and residual and abs(float(pair[1])-power(t,.2,.154,2)) < .000051
                    and float(pair[2]) == intensity and abs(float(residual[1])-16*math.sqrt(level/100)) < 4.e-6,
                    "暗点处两层、十六层光强及残差")
        else:
            require(intensity >= 99, "亮峰与复亮阈值")
        angles.append(t)
    change = re.search(r"多转了 \*\*([\d.]+)°\*\*", main)
    require(change and abs(float(change[1])-angles[1]+angles[0]) < 1.01e-6 and angles[2]<angles[1], "个人转角")
    return {"theta_deg": angles, "rotation_deg": float(change[1])}


def _peak_indices(rows, column):
    """按 CSV 横坐标复算离散局部峰，忽略六位小数舍入后的基线。"""
    return [i for i in range(1, len(rows)-1)
            if rows[i][column] > .001 and rows[i-1][column] < rows[i][column] >= rows[i+1][column]]


def _matched(md, rows):
    part, phases = _evidence(md, "实验二 · XRD 物相鉴别")
    require("样品 X 同时含有石英和方解石" in part and "39.4°" in part and "0.15406 nm" in part
            and "6801 个采样点" in part and "质量分数" in part, "物相结论、扫描条件或适用范围")
    safety=[]
    # 本节先列三份归还记录，再列两种候选物质的匹配峰。按完整表头分开核对。
    keys=["参考晶相","第一处匹配 2θ","第二处匹配 2θ","匹配方式"]
    require(part.count("| 样品 | 已归架 | 归还确认时的柜门 | 开机 / 关机次数 |")==1
            and phases.count(keys)==1 and phases.index(keys)==3, "三份安全记录或峰位表头")
    for i,(entry,name) in enumerate(zip(phases[:3],("石英","方解石","X"))):
        require(len(entry)==4 and entry[:2]==[name,"是"], "三次操作须按顺序归还样品")
        require(entry[2] in ("保持开启","已关闭") and (i<2 or entry[2]=="已关闭"), "未知样品归还后须关闭空柜门")
        counts=re.fullmatch(r"([1-9][0-9]*) / ([1-9][0-9]*)",entry[3])
        require(counts and counts[1]==counts[2], "开关机次数不平衡")
        safety.append(dict(sample=name,returned=True,shut=entry[2]=="已关闭",power_cycles=int(counts[1])))
    phases=phases[4:]
    require(len(phases)==2 and phases[0][:3]==["石英","26.65°","20.85°"] and phases[1][0]=="方解石"
            and set(phases[1][1:3])=={"23.02°","29.41°"}, "四个匹配峰")
    _, answers = _evidence(md, "实验二 · 提交判断")
    require(bool(answers) and all(len(r)==3 and r[0]==str(i)
            and (r[1:] == ["石英、方解石","通过"] if i==len(answers)
                 else r[1] in ("未选择","石英","方解石") and r[2]=="未通过")
            for i,r in enumerate(answers,1)), "鉴别提交记录")
    require(all(r[3:]==["自动标峰"] for r in phases) and "自主选峰" not in md,
            "匹配方式应为自动标峰")
    require(all(v in part for v in ("18°","52°","0.005°","15 秒","0.054°","11 个峰")),
            "扫描区间、步长、用时或重叠峰解释")
    _, scans = _evidence(md, "实验二 · 自动标峰")
    require(len(scans)==3, "三轮扫描记录")
    measured = []
    # _powder 的第 1、2、3 列按 SVG 顺序为 X、石英、方解石。
    for i,(scan,name,n,col) in enumerate(zip(scans,("石英","方解石","X"),(5,7,11),(2,3,1)),1):
        require(len(scan)==5 and scan[:3]==[str(i),name,str(n)], "三轮样品顺序与峰数")
        require(re.fullmatch(r"0|[1-9][0-9]*",scan[4]), "扫描中断次数")
        positions = [rows[k][0] for k in _peak_indices(rows,col)]
        require(len(positions)==n and scan[3]=="、".join(f"{a:.3f}°" for a in positions),
                f"{name} 自动峰位与 CSV 不符")
        if safety:
            require(safety[i-1]["power_cycles"]==1+int(scan[4]), "续扫与开关机记录不一致")
        measured.append({"sample":name,"peaks":positions,"interruptions":int(scan[4]),"safety":safety[i-1] if safety else {}})
    return {"calcite":phases[1][1:3],"scans":measured,"submissions":len(answers)}


def _powder(data):
    # 独立使用答辩材料所列手册原始晶面间距（Å）与主线强度，逐点重算。
    materials = (((3.342,100),(4.257,22),(1.8179,14),(1.5418,9),(2.457,8),(2.282,8),(1.3718,8)),
                 ((3.035,100),(2.285,18),(2.095,18),(1.913,17),(1.875,17),(2.495,14),(3.86,12)))
    lines = [[(2*DEG(math.asin(1.5406/(2*d))),h) for d,h in items] for items in materials]
    require(data.startswith(BOM) and data.count(BOM)==1, "粉末衍射谱文件头应有且只有一个 EF BB BF")
    reader = csv.reader(io.StringIO(data.decode("utf-8-sig"),newline=""), strict=True)
    require(next(reader,None)==["two_theta_deg","quartz_reference","calcite_reference","sample_X_simulated"],
            "粉末数据表头")
    rows = []
    worst = 0.
    for i,row in enumerate(reader):
        require(len(row)==4, f"粉末数据列数 第 {i+1} 点")
        require(re.fullmatch(r"[0-9]+[.][0-9]{3}",row[0]) and
                all(re.fullmatch(r"[0-9]+[.][0-9]{6}",v) for v in row[1:]),
                f"粉末数据小数位数 第 {i+1} 点")
        angle,q,c,x = map(float,row)
        require(angle==(18000+5*i)/1000, f"粉末扫描角度 第 {i+1} 点")
        quartz,calcite = (sum(h*2**(-4*((angle-center)/.22)**2) for center,h in peaks) for peaks in lines)
        for actual,expected in ((q,quartz),(c,calcite),(x,.65*quartz+.85*calcite)):
            error = abs(actual-expected)
            require(error<=5.01e-7, f"粉末谱强度 第 {i+1} 点")
            worst = max(worst,error)
        rows.append((angle,x,q,c))
    require(len(rows)==6801, "粉末扫描点数")
    return rows, worst


def _verify_svg(data, rows):
    try:
        root = ET.fromstring(data)
    except ET.ParseError as exc:
        raise ValueError("粉末 SVG 无法解析") from exc
    ns = "{http://www.w3.org/2000/svg}"
    curves = root.findall(ns+"polyline")
    labels = [t.text for t in root.findall(ns+"text")]
    require(len(curves)==3 and all(labels.count(v)==1 for v in ["20.85°","26.65°","23.02°","29.41°"]),
            "粉末图的三条曲线与四个峰位")
    circles = root.findall(ns+"circle")
    expected = [(110+1040*i/6800,276+(col-1)*204-1.25*rows[i][col])
                for col in (1,2,3) for i in _peak_indices(rows,col)]
    require(len(circles)==len(expected)==23, "SVG 自动标峰数量")
    for circle,(x,y) in zip(circles,expected):
        require(abs(float(circle.attrib.get("cx","nan"))-x)<.0051 and
                abs(float(circle.attrib.get("cy","nan"))-y)<.000502, "SVG 自动标峰与 CSV 不符")
    for series,curve in enumerate(curves,1):
        hits = set()
        for point in curve.attrib.get("points","").split():
            x,y = map(float,point.split(","))
            idx = round((x-110)/1040*6800)
            require(0<=idx<len(rows) and abs(x-(110+1040*idx/6800))<.0051 and idx not in hits,
                    "SVG 横轴与数据网格")
            require(abs(y-(276+(series-1)*204-1.25*rows[idx][series]))<.000502, "SVG 曲线与 CSV 强度不符")
            hits.add(idx)
        require(all(i in hits for i,r in enumerate(rows) if i%20==0 or r[series]>.000006), "SVG 采样点缺失")


def audit(path):
    payload = path.read_bytes()
    body = payload.decode("utf-8-sig")
    require(re.search(r"\bV1\.9\b", body), "需要 V1.9 双实验报告")
    require(re.findall(r"^## (.+)$", body, re.M) == ["实验一 · 布拉格衍射原理","实验二 · XRD 物相鉴别","标记记录"], "应只包含两次实验及标记记录")
    result = {"file":path.name, "experiment_1":_relative_angles(body),
              "hashes":{path.name:hashlib.sha256(payload).hexdigest().upper()}}
    parts = {}
    for ext in ("csv","svg"):
        file = path.with_name(path.stem+"-粉末衍射谱."+ext)
        require(body.count("]("+file.name+")")==1, f"粉末附件相对链接 {ext}")
        parts[ext] = file.read_bytes()
        result["hashes"][file.name] = hashlib.sha256(parts[ext]).hexdigest().upper()
    rows,error = _powder(parts["csv"])
    result["experiment_2"] = _matched(body,rows)
    _verify_svg(parts["svg"],rows)
    result["experiment_2"].update(rows=len(rows), max_abs_error=error)
    result["passed"] = True
    return result


if __name__ == "__main__":
    p = ArgumentParser(description=__doc__)
    p.add_argument("files",type=Path,nargs="+")
    p.add_argument("--json",type=Path)
    args = p.parse_args()
    try:
        summary=[audit(f) for f in args.files]
        if args.json:
            if args.json.suffix.lower()!=".json":
                raise ValueError("结果文件需以 .json 结束")
            args.json.parent.mkdir(parents=True, exist_ok=True)
            args.json.write_text(json.dumps(summary,ensure_ascii=False,indent=2,allow_nan=False)+"\n",encoding="utf8")
        for f,r in zip(args.files,summary):
            print(f"{f}  三份图谱共用 {r['experiment_2']['rows']} 个角度，最大强度误差 {r['experiment_2']['max_abs_error']:.3g}，复核通过。")
    except (KeyError, IndexError, ValueError, OSError, csv.Error) as exc:
        sys.exit(f"复核失败 {exc}")
