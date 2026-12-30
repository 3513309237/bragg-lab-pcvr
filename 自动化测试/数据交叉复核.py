"""V1.8 双实验报告复核。Python 3.9+ 标准库，兼容 V1.6 手动选峰和 V1.5 四份研究 CSV。
例：python -X utf8 自动化测试/数据交叉复核.py 电脑验收/某次复测/自动验收.md --json 输出.json
只验证两次实验、图谱和粉末数据时加 --main-only。默认另核查七项探索的完整自动操作。
双手模拟的路径只做了部分预设，需显式加 --stereo。
"""
from argparse import ArgumentParser
from collections import defaultdict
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
from 自动对照复核 import HEADER, PRESETS, power, require, settings, validate

MANUAL = HEADER + ["peak_mark", "dark_mark"]
SAMPLE = "run,status,step_theta_deg,N,sample_index,theta_deg,two_theta_deg,intensity_pct".split(",")
COUNT = "measurement,position,theta_deg,two_theta_deg,ideal_pct,duration_s,expected_counts,counts,rate_per_s,seed".split(",")
DEG = math.degrees
SIN = lambda angle: math.sin(math.radians(angle))
BOM = b"\xef\xbb\xbf"


def _evidence(md, section):
    """分开读实验、标记历史和研究表，避免在别处碰巧找到同一个数字。"""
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
    if "V1.8" in md:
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
    if "V1.8" in md:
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
    if "V1.8" in md or "V1.7" in md:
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
    # 保留上一版已导出报告的独立选峰审计。
    _, clicks = _evidence(md, "实验二 · 自主选峰")
    found = []
    for i,(order,cursor,hit,status) in enumerate(clicks,1):
        pos = float(cursor.removesuffix("°"))
        require(int(order)==i and math.isfinite(pos), "自主选峰顺序或角度")
        if status == "未匹配":
            require(hit=="—", "误选不能计入有效峰")
            continue
        require(hit in phases[1][1:3] and 20 <= pos <= 30 and abs(pos-float(hit[:-1]))<=28*34/1040+.00051,
                "射线与匹配峰不符")
        require(status == ("重复选中" if hit in found else "匹配"), "重复点选标记")
        if hit not in found:
            found.append(hit)
    require(found==phases[1][1:3], "自主选峰与报告顺序不符")
    return {"calcite":found,"clicks":len(clicks),"submissions":len(answers)}


def _powder(data, check_precision=False):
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
        if check_precision:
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


def _verify_svg(data, rows, check_peaks=False):
    try:
        root = ET.fromstring(data)
    except ET.ParseError as exc:
        raise ValueError("粉末 SVG 无法解析") from exc
    ns = "{http://www.w3.org/2000/svg}"
    curves = root.findall(ns+"polyline")
    labels = [t.text for t in root.findall(ns+"text")]
    require(len(curves)==3 and all(labels.count(v)==1 for v in ["20.85°","26.65°","23.02°","29.41°"]),
            "粉末图的三条曲线与四个峰位")
    if check_peaks:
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


def audit_dual(path, body):
    """由两份自动验收入口共用。只读取同目录同名前缀的两份粉末附件。"""
    current = "V1.8" in body or "V1.7" in body
    require(current or "V1.6" in body, "需要 V1.6 至 V1.8 双实验报告")
    result = {"experiment_1":_relative_angles(body), "files":{}}
    parts = {}
    for ext in ("csv","svg"):
        file = path.with_name(path.stem+"-粉末衍射谱."+ext)
        require(body.count("]("+file.name+")")==1, f"粉末附件相对链接 {ext}")
        parts[ext] = file.read_bytes()
        result["files"][file.name] = {"sha256":hashlib.sha256(parts[ext]).hexdigest(),"bytes":len(parts[ext])}
    rows, error = _powder(parts["csv"],current)
    result["experiment_2"] = _matched(body,rows)
    _verify_svg(parts["svg"],rows,current)
    result["experiment_2"].update(rows=len(rows),max_abs_error=error)
    return result


def audit(path, stereo=False, main_only=False):
    report = {"file": path.name, "simulated_stereo": stereo, "hashes": {}, "rows": {}, "checks": 0}
    worst = 0.

    def require(ok, note):
        if not ok:
            raise ValueError(f"{path}  {note}")
        report["checks"] += 1

    def close(a, b, note, tol=1e-8):
        require(math.isfinite(a) and math.isfinite(b) and abs(a-b) <= tol, f"{note}  {a} 与 {b} 不符")

    def raw(file):
        content = file.read_bytes()
        report["hashes"][file.name] = hashlib.sha256(content).hexdigest().upper()
        return content

    def table(key, columns):
        data = raw(path.with_name(path.stem + "-" + key + ".csv"))
        require(data.startswith(BOM) and data.count(BOM) == 1, key + " 文件头应有且只有一个 EF BB BF")
        read = csv.DictReader(io.StringIO(data.decode("utf-8-sig"), newline=""), strict=True)
        require(read.fieldnames == columns, key + " 字段")
        rows = list(read)
        require(bool(rows) and all(None not in r and all(v is not None and v.strip() for v in r.values()) for r in rows),
                key + " 记录为空、缺列或多列")
        report["rows"][key] = len(rows)
        return data, rows

    def optical(row, params, label, col="intensity_pct"):
        nonlocal worst
        t = float(row["theta_deg"])
        require(15 <= t <= 27, label + " 测角范围")
        close(float(row["two_theta_deg"]), 2*t, label + " 2θ")
        y = power(t, *params)
        close(float(row[col]), y, label + " 强度")
        worst = max(worst, abs(float(row[col])-y))
        return t, y

    def runs(rows):
        groups = defaultdict(list)
        for r in rows:
            n = int(r["run"])
            require(n > 0 and n in (len(groups), len(groups)+1), "采集轮次顺序")
            require(int(r["sample_index"]) == len(groups[n]), "采样点编号")
            groups[n].append(r)
        return list(groups.values())

    require(path.suffix.lower() == ".md", "需传入 Markdown 文件")
    body = raw(path).decode("utf-8-sig")
    require(main_only or ("自动验证" in body and any(v in body for v in ("V1.5","V1.6","V1.7","V1.8"))), "仅复核 V1.5 至 V1.8 自动测试样本")
    if main_only or any(v in body for v in ("V1.6","V1.7","V1.8")):
        dual = audit_dual(path,body)
        report["hashes"].update({n:d["sha256"].upper() for n,d in dual.pop("files").items()})
        report.update(dual)
        report["rows"]["粉末衍射谱"] = dual["experiment_2"]["rows"]
        worst = dual["experiment_2"]["max_abs_error"]
        if main_only:
            report.update(max_csv_error_pct_points=worst,passed=True)
            return report
    rows = [[c.strip() for c in line.strip("|").split("|")] for line in body.splitlines() if line.startswith("| ")]

    def number(value):
        return float(value.rstrip("°%"))

    main = [r for r in rows if r[0] in ("亮峰", "首个高角暗点", "手动复亮")]
    require(len(main) == 3, "三条主测量")
    for i, r in enumerate(main):
        t, arm, level = map(number, r[1:])
        close(arm, 2*t, r[0]+" 角度", 1.6e-6)
        close(level, power(t, .2, .154, 16), r[0]+" 强度", 5e-5)
        if i == 1:
            require(level <= .1 and abs(t-DEG(math.asin(.154*17/16/.4))) <= .04, "主线第一暗点")
        else:
            require(level >= 99, "主线亮峰与复亮")
    require(number(main[2][1]) < number(main[1][1]), "反向复亮")
    darks = [r for r in rows if re.fullmatch(r"第 [12] 个", r[0])]
    require(len(darks) == 2, "两个高角暗点")
    for i, r in enumerate(darks, 1):
        t, arm, level, phase, pair, amplitude, eight, total = map(number, r[1:])
        require(abs(t-DEG(math.asin(.154*(1+i/16)/.4))) <= .04 and level <= .1, "暗点判定")
        phi = 360*(.4*SIN(t)/.154-1)
        close(arm, 2*t, "暗点 2θ", 1.6e-6)
        close(level, power(t,.2,.154,16), "暗点强度", 3e-6)
        close(phase, phi, "相邻偏差", .00007)
        close(pair, abs(math.remainder(phi*8, 360)), "1、9 层偏差", .00013)
        close(amplitude, 2*abs(math.cos(math.radians(phi*4))), "两层振幅", 3e-6)
        for n, value in [(8,eight),(16,total)]:
            close(value, n*math.sqrt(power(t,.2,.154,n)/100), f"{n} 层残差", 9e-6)
    report["dark_amplitude_16"] = [number(r[-1]) for r in darks]
    unknown = [r for r in rows if re.fullmatch(r"U-0[123]",r[0])]
    require({r[0] for r in unknown} == ({"U-03"} if stereo else {"U-01","U-02","U-03"}), "未知样品覆盖")
    for r in unknown:
        a, t, d, ref, err = map(number, r[1:6])
        close(a, 2*t, "未知样品 2θ", 1.6e-6)
        close(ref, .2 + int(r[0][-1])*.01, "样品编号")
        close(d, .154/(2*SIN(a/2)), "反求间距", 6e-8)
        close(err, abs(d-ref), "间距误差", 1.1e-7)
        require(err <= .001 and power(t,ref,.154,16)>=99, "未知样品标峰")
    report["unknown_error_nm"] = {r[0]:number(r[5]) for r in unknown}
    automatic, _ = table("自动对照", HEADER)
    result = validate(automatic, all_presets=not stereo)
    worst = max(worst,result["max_abs_error_pct_points"])
    require(len(result["runs"]) == (6 if stereo else 9), "自动对照轮数")
    report["comparison"] = result["runs"]
    auto_rows = [r for r in rows if len(r)==9 and r[2] in ("已完成","已停止")]
    require(len(auto_rows) == len(result["runs"]), "对照表轮数")
    for run, r in zip(result["runs"], auto_rows):
        require(int(r[0]) == run["run"] and int(r[3]) == run["points"], "Markdown 对照轮次和点数")
        close(float(r[1].split()[0]), run["preset"], "Markdown 单变量预设")
        close(number(r[4]),run["last_theta_deg"],"末点")
        close(number(r[5]),run["highest_intensity_pct"],"最高强度",.00000051)
        if run["status"] == "done":
            require(r[2]=="已完成", "完成标志")
            close(number(r[6]),run["theory"]["peak_theta_deg"],"理论峰角",.00051)
            close(number(r[7]),run["grid_peak_theta_deg"],"实测峰角")
            close(number(r[8]),run["grid_width_2theta_deg"],"网格半高全宽",.000051)
        else:
            require(r[2]=="已停止" and r[6:]==["—"]*3, "中断记录不能显示完整峰位与宽度")

    _, manual = table("手动复测", MANUAL)
    manual_runs = runs(manual)
    manual_rows = [r for r in rows if len(r)==8 and r[2] in ("已完成","已停止")]
    require(len(manual_runs)==len(manual_rows)==1, "手动复测轮数")
    for group, ref in zip(manual_runs,manual_rows):
        marks = []
        angles = []
        require(int(ref[0])==int(group[0]["run"]) and int(ref[3])==len(group) and ref[2]=="已完成", "手动轮次或记录数")
        first = group[0]
        symbol = {"d":"d", "n":"N", "wavelength":"λ"}[first["variable"]]
        require(ref[1].startswith(symbol+" = "), "手动变量名称")
        close(float(ref[1].split()[2]),float(first["preset"]),"手动变量值")
        for r in group:
            var, val = r["variable"],float(r["preset"])
            require((var, val)==(first["variable"],float(first["preset"])), "手动同轮条件发生变化")
            require(var in PRESETS and val in PRESETS[var] and r["status"]=="done", "手动条件")
            params = (float(r["d_nm"]),float(r["wavelength_nm"]),int(r["N"]))
            require(params==settings(var,val), "手动对照仅改变单一变量")
            t, y = optical(r, params, "手动复测")
            tag = r["peak_mark"]+r["dark_mark"]
            require(tag in ("00","10","01"), "标记格式")
            if tag=="10":
                require(y>=99, "标峰阈值")
                marks.append("peak")
                angles.append(t)
            if tag=="01":
                d, wl, n = params
                require(y<=.1 and abs(t-DEG(math.asin(wl*(1+1/n)/(2*d))))<=.04, "标暗阈值")
                marks.append("dark")
                angles.append(t)
        require(marks==["peak","dark"], "手动标记顺序")
        best=max(group,key=lambda row:float(row["intensity_pct"]))
        for cell,value in zip(ref[4:], [float(best["theta_deg"]),float(best["intensity_pct"]),*angles]):
            close(number(cell),value,"手动报告与实际停点",.00000051)

    _, samples = table("采样", SAMPLE)
    maxima = {}
    sample_rows = [r for r in rows if len(r)==7 and r[-1] in ("已完成","已停止")]
    groups = runs(samples)
    require(len(groups)==len(sample_rows)==(2 if stereo else 5), "步长扫描轮次")
    for group, ref in zip(groups,sample_rows):
        h = float(group[0]["step_theta_deg"])
        require(int(ref[0])==int(group[0]["run"]), "步长扫描轮次编号")
        close(number(ref[1]),h,"步长扫描报告的步长")
        require(h in (.5,.1,.05,.01), "允许的步长")
        complete = len(group)==round(9/h)+1
        require(len(group)<=round(9/h)+1 and int(ref[2])==len(group), "采样长度")
        require(ref[-1]==("已完成" if complete else "已停止"), "采样状态")
        values=[]
        for j,r in enumerate(group):
            require(int(r["N"])==32 and float(r["step_theta_deg"])==h and r["status"]==("done" if complete else "stop"), "同轮采样设置")
            t,y = optical(r,(.2,.154,32),"步长")
            close(t,18+h*j,"离散采样点")
            values.append((y,t))
        peak, angle = max(values)
        close(number(ref[3]),2*values[-1][1],"末点 2θ")
        close(number(ref[4]),peak,"采样最高值",.00000051)
        close(number(ref[5]),2*angle,"采样峰位")
        if complete:
            maxima[h]=peak
    require(set(maxima)==({.5} if stereo else {.5,.1,.05,.01}), "四个步长覆盖")
    report["sample_maxima_pct"]=maxima
    _, counts = table("计数",COUNT)
    require(len(counts)==(10 if stereo else 20), "计数测量数量")
    by_time = defaultdict(list)
    for j,r in enumerate(counts,1):
        t,y = optical(r,(.2,.154,16),"计数","ideal_pct")
        require((r["position"]=="亮峰" and y>=99.) or (r["position"]=="暗点" and y<=.1),"固定计数位置")
        dt = float(r["duration_s"])
        amount = int(r["counts"])
        require(dt in (.1,1.,10.) and int(r["measurement"])==j and amount>=0 and 0<=int(r["seed"])<2**32,"计数设置")
        close(float(r["expected_counts"]),(10*y+10)*dt,"泊松均值",1e-7)
        close(float(r["rate_per_s"]),amount/dt,"计数率")
        by_time[round(t,6),dt].append(amount)
    stats = [r for r in rows if len(r)==6 and r[0].endswith("°") and r[-1].endswith("%")]
    require(len(stats)==len(by_time),"计数组数")
    seen=set()
    for r in stats:
        t,dt,n,mean,rate,rel = map(number,r)
        require((t,dt) not in seen,"计数分组重复")
        seen.add((t,dt))
        vals=by_time[t,dt]
        require(len(vals)==n>0,"每组计数次数")
        close(mean,sum(vals)/n,"平均计数",.00051)
        close(rate,sum(vals)/n/dt,"平均计数率",.00051)
        close(rel,100/math.sqrt((10*power(t,.2,.154,16)+10)*dt),"理论波动",.00051)
    report.update(max_csv_error_pct_points=worst, passed=True)
    return report


if __name__ == "__main__":
    p = ArgumentParser(description=__doc__)
    p.add_argument("files",type=Path,nargs="+")
    p.add_argument("--stereo",action="store_true")
    p.add_argument("--main-only",action="store_true",help="只复核 V1.6 至 V1.8 两次主实验和粉末图谱")
    p.add_argument("--json",type=Path)
    args = p.parse_args()
    try:
        summary=[audit(f,args.stereo,args.main_only) for f in args.files]
        if args.json:
            if args.json.suffix.lower()!=".json":
                raise ValueError("结果文件需以 .json 结束")
            args.json.parent.mkdir(parents=True, exist_ok=True)
            args.json.write_text(json.dumps(summary,ensure_ascii=False,indent=2,allow_nan=False)+"\n",encoding="utf8")
        for f,r in zip(args.files,summary):
            print(f"{f}  {len(r['rows'])} 个 CSV 共 {sum(r['rows'].values())} 行，最大强度数值误差 {r['max_csv_error_pct_points']:.3g}，复核通过。")
    except (KeyError, IndexError, ValueError, OSError, csv.Error) as exc:
        sys.exit(f"复核失败 {exc}")
