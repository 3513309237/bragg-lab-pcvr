"""《晶面之间》V1.8 桌面及解压成品 --research-test 报告复核，Python 3.9+ 标准库。

python -B -X utf8 自动化测试/研究导出复核.py "路径/自动验收.md" --json 桌面复核.json
新版完整流程可追加 --require-confirmations，核对六条确认依据及其对应结论。
也可传同一组文件的前缀。V1.6 至 V1.8 输入含 Markdown、粉末 SVG 及五份 CSV。兼容 V1.5 的四份研究 CSV。
面向跑完七项的自动验收，普通学生未做完的个人报告不适用。静态文件可证明
中断轮是连续前缀并与报告相符，不能单凭导出文件证明中断时间或随机数来源。
"""
import argparse
import codecs
import csv
import hashlib
import io
import json
import math
import re
import sys
from collections import defaultdict
from itertools import groupby
from pathlib import Path

sys.dont_write_bytecode = True
from 自动对照复核 import HEADER, power, require, theory, validate
from 数据交叉复核 import audit_dual

SUFFIXES = (".md", "-自动对照.csv", "-手动复测.csv", "-采样.csv", "-计数.csv")
GRID = "run,status,step_theta_deg,N,sample_index,theta_deg,two_theta_deg,intensity_pct".split(",")
COUNTS = ("measurement,position,theta_deg,two_theta_deg,ideal_pct,duration_s,"
          "expected_counts,counts,rate_per_s,seed").split(",")
TITLES = {"d": "晶面间距", "wavelength": "X 射线波长", "n": "晶面层数"}
STATUS = {"done": "已完成", "stop": "已停止"}


def number(s, where):
    require(re.fullmatch(r"[0-9]+(?:\.[0-9]+)?", s), f"{where} 数值格式无效 {s!r}")
    value = float(s)
    require(math.isfinite(value), f"{where} 数值必须有限")
    return value


def integer(s, where):
    require(re.fullmatch(r"0|[1-9][0-9]*", s), f"{where} 期望非负整数，收到 {s!r}")
    return int(s)


def near(value, expected, tolerance, where):
    delta = abs(value - expected)
    require(math.isfinite(delta) and delta <= tolerance, f"{where} 得到 {value}，预期 {expected} ± {tolerance}")
    return delta


def printed(s, expected, digits, where, unit=""):
    """报告先用精确值运算再舍入，按所显示的末位检查。"""
    pattern = rf"[0-9]+\.[0-9]{{{digits}}}" + re.escape(unit)
    require(re.fullmatch(pattern, s), f"{where} 印刷精度或单位错误 {s!r}")
    return near(number(s.removesuffix(unit), where), expected, .5 * 10**(-digits) + 1e-10, where)


def csv_rows(raw, fields, name):
    require(raw.startswith(codecs.BOM_UTF8), f"{name} 缺少 UTF-8 BOM")
    data = csv.reader(io.StringIO(raw.decode("utf-8-sig"), newline=""), strict=True)
    require(next(data, None) == fields, f"{name} 表头不符")
    rows = []
    for row in data:
        require(len(row) == len(fields), f"{name} 第 {data.line_num} 行列数不符")
        rows.append(row)
    require(rows, f"{name} 无有效读数")
    return rows


def section(md, title):
    """只在指定小节中查找表格和确认依据，不能借用其他小节的记录。"""
    sections = re.split(r"^#{2,4} (.+?)\s*$", md, flags=re.M)
    names = sections[1::2]
    require(names.count(title) == 1, f"章节 {title} 缺失或重复")
    return sections[2::2][names.index(title)].splitlines()


def table(md, title, columns):
    lines = [s for s in section(md, title) if s.startswith("|")]
    require(len(lines) >= 3 and all(s.count("|") == columns + 1 and s.endswith("|") for s in lines),
            f"{title} 表格结构有误")
    return [[c.strip() for c in s[1:-1].split("|")] for s in lines[2:]]


def automatic(raw, md):
    # 复用现有独立解析检查，附加 Markdown、CSV 交叉核对。
    result = validate(raw, all_presets=True)
    runs = result["runs"]
    require(len(runs) == 9 and sum(r["status"] == "stop" for r in runs) == 1, "应有八轮完整自动对照和一轮停止")
    for key, title in TITLES.items():
        source = [r for r in runs if r["variable"] == key]
        rows = table(md, title, 9)
        require(len(rows) == len(source), f"{title} 轮次与 CSV 不符")
        for cells, run in zip(rows, source):
            label = f'{title}第 {run["run"]} 轮'
            unit = f'{int(run["preset"])} 层' if key == "n" else f'{run["preset"]:.3f} nm'
            require(cells[:4] == [str(run["run"]), unit, STATUS[run["status"]], str(run["points"])],
                    f"{label} 条件、状态或点数不符")
            printed(cells[4], run["last_theta_deg"], 2, label+"末点", "°")
            printed(cells[5], run["highest_intensity_pct"], 6, label+"最高强度", "%")
            if run["status"] == "stop":
                require(cells[6:] == ["—"] * 3, f"{label} 中断轮误报完整结果")
                continue
            printed(cells[6], run["theory"]["peak_theta_deg"], 3, label+"理论峰角", "°")
            printed(cells[7], run["grid_peak_theta_deg"], 2, label+"网格峰角", "°")
            printed(cells[8], run["grid_width_2theta_deg"], 4, label+"半高全宽", "°")
    return {"rows": result["rows"], "presets": result["completed_presets"],
            "points_by_run": [r["points"] for r in runs],
            "max_abs_error_pct_points": result["max_abs_error_pct_points"]}


def manual(raw, md):
    rows = csv_rows(raw, HEADER + ["peak_mark", "dark_mark"], "手动复测")
    angles, values, peaks, darks = [], [], [], []
    angle_error = intensity_error = 0.
    for i, row in enumerate(rows):
        label = f"手动复测点 {i}"
        require(row[:3] == ["1", "done", "n"] and row[7] == str(i), label+"轮次、条件或序号错误")
        require(tuple(number(s, label) for s in row[3:7]) == (32, .2, .154, 32), label+"须为 N=32 组")
        require(all(re.fullmatch(r"[0-9]+\.[0-9]{12}", v) for v in row[8:11]), label+"须保留 12 位小数")
        theta, arm, intensity = (number(s, label) for s in row[8:11])
        require(15 <= theta <= 27 and (i != 0 or theta == 15), label+"角度或初始位置错误")
        # 两个角分别舍入为十二位小数，2θ 与已舍入 θ 的两倍至多相差末位一个单位。
        angle_error = max(angle_error, near(arm, 2 * theta, 1.51e-12, label+"探测臂角"))
        actual = power(theta, .2, .154, 32)
        intensity_error = max(intensity_error, near(intensity, actual, 1e-8, label+"强度"))
        require(row[11:] in (["0", "0"], ["1", "0"], ["0", "1"]), label+"标记格式错误")
        if row[11] == "1":
            peaks.append(i)
        if row[12] == "1":
            darks.append(i)
        angles.append(theta)
        values.append(intensity)
    require(len(peaks) == len(darks) == 1 and peaks[0] < darks[0] == len(rows)-1, "亮暗点必须各标一次，按序完成后锁定")
    peak, dark = peaks[0], darks[0]
    require(values[peak] >= 99 and values[dark] <= .1, "手动亮峰或暗点未达阈值")
    ref = theory(.2, .154, 32)
    near(angles[dark], ref["right_dark_theta_deg"], .04, "手动标记必须是高角侧首暗点")
    summary = table(md, "手动复测", 8)
    require(len(summary) == 1 and summary[0][:4] == ["1", "N = 32 层", "已完成", str(len(rows))],
            "手动复测摘要与 CSV 不符")
    best = values.index(max(values))
    for cell, value, unit in zip(summary[0][4:], (angles[best], values[best], angles[peak], angles[dark]), "°%°°"):
        printed(cell, value, 6, "手动摘要", unit)
    attempts = table(md, "手动标记尝试", 7)
    require(len(attempts) == 2, "标准验收应有两次手动标记尝试")
    for cells, idx, kind in zip(attempts, (peak, dark), ("亮峰", "暗点")):
        require(cells[:3] == ["1", str(idx), kind] and cells[-1] == "通过", "手动标记与采样点未对齐")
        for s, value, unit in zip(cells[3:6], rows[idx][8:11], "°°%"):
            printed(s, float(value), 6, "手动标记读数", unit)
    return {"rows": len(rows), "peak_index": peak, "dark_index": dark,
            "peak_theta_deg": angles[peak], "dark_theta_deg": angles[dark],
            "max_arm_error_deg": angle_error, "max_abs_error_pct_points": intensity_error}


def sampling(raw, md):
    rows = csv_rows(raw, GRID, "采样")
    report = table(md, "采样步长", 7)
    sizes = {"0.50": 19, "0.10": 91, "0.05": 181, "0.01": 901}
    runs, completed = [], set()
    worst = 0.
    for run, (key, sequence) in enumerate(groupby(rows, lambda r: r[0]), 1):
        label = f"采样第 {run} 轮"
        require(key == str(run) and run <= len(report), label+"轮次跳号、倒序或摘要缺失")
        points = list(sequence)
        state, step = points[0][1:3]
        require(step in sizes and state in STATUS, label+"步长或状态错误")
        size = len(points)
        require(size <= sizes[step] and (state == "done") == (size == sizes[step]),
                label+"采样数与状态矛盾")
        if state == "done":
            completed.add(step)
        data = []
        # 用百分之一度为单位计算网格，避免反复累加小数步长。
        stride = round(100 * float(step))
        for j, row in enumerate(points):
            where = f"{label}第 {j} 点"
            require(row[1:5] == [state, step, "32", str(j)], where+"设置变化或点号不连续")
            theta = (1800 + j * stride) / 100
            require(row[5:7] == [f"{theta:.2f}", f"{2*theta:.2f}"], where+"θ 或 2θ 不在网格上")
            require(re.fullmatch(r"[0-9]+\.[0-9]{12}", row[7]), where+"强度须保留 12 位小数")
            intensity = number(row[7], where)
            require(intensity <= 100, where+"强度超过 100%")
            worst = max(worst, near(intensity, power(theta, .2, .154, 32), 1e-8, where+"强度"))
            data.append((2*theta, intensity))
        arm, maximum = max(data, key=lambda point: point[1])
        cells = report[run-1]
        require(cells[:3] == [key, step+"°", str(size)] and cells[6] == STATUS[state],
                label+"步长、点数或状态与摘要不符")
        printed(cells[3], data[-1][0], 2, label+"末点", "°")
        printed(cells[4], maximum, 6, label+"已采最高强度", "%")
        printed(cells[5], arm, 2, label+"最高点对应角", "°")
        runs.append({"run": run, "status": state, "step_theta_deg": float(step), "points": size,
                     "highest_intensity_pct": maximum, "highest_two_theta_deg": arm})
    require(len(report) == len(runs) == 5 and completed == set(sizes)
            and sum(r["status"] == "stop" for r in runs) == 1,
            "采样应有四种完整步长和一轮停止记录")
    return {"rows": len(rows), "runs": runs, "max_abs_error_pct_points": worst}


def counting(raw, md):
    rows = csv_rows(raw, COUNTS, "计数")
    report = table(md, "计数时间", 6)
    ref = theory(.2, .154, 16)
    positions = {"亮峰": ref["peak_theta_deg"], "暗点": ref["right_dark_theta_deg"]}
    required = {("亮峰", "0.1"), ("亮峰", "1.0"), ("亮峰", "10.0"), ("暗点", "0.1")}
    samples = defaultdict(list)
    ideal_error = expected_error = rate_error = 0.
    for i, row in enumerate(rows, 1):
        label = f"计数第 {i} 次"
        key = row[1], row[5]
        require(row[0] == str(i) and key in required, label+"序号、位置或计时错误")
        theta, arm, ideal, dt, expected = (number(s, label) for s in row[2:7])
        count = integer(row[7], label+"计数")
        rate = number(row[8], label+"计数率")
        require(integer(row[9], label+"随机种子") < 2**32, label+"随机种子越界")
        target = positions[row[1]]
        near(theta, target, 5.1e-13, label+"晶面角")
        near(arm, 2*target, 5.1e-13, label+"探测臂角")
        actual = power(target, .2, .154, 16)
        ideal_error = max(ideal_error, near(ideal, actual, 1e-10, label+"理想强度"))
        expected_error = max(expected_error, near(expected, (10*actual + 10)*dt, 1e-8, label+"期望计数"))
        rate_error = max(rate_error, near(rate, count/dt, 5.1e-9, label+"计数率"))
        samples[key].append(count)
    require(set(samples) == required and len(report) == len(required)
            and all(len(vals) == 5 for vals in samples.values()), "应有四组计数，每组重复五次")
    groups = []
    for cells, ((position, duration), values) in zip(report, samples.items()):
        label = f"计数摘要 {position} {duration} s"
        theta, dt = positions[position], float(duration)
        mean = sum(values) / len(values)
        mu = (10*power(theta, .2, .154, 16) + 10)*dt
        printed(cells[0], theta, 6, label+"晶面角", "°")
        require(cells[1:3] == [duration, str(len(values))], label+"计时或次数错误")
        printed(cells[3], mean, 3, label+"平均计数")
        printed(cells[4], mean/dt, 3, label+"平均计数率")
        printed(cells[5], 100/math.sqrt(mu), 3, label+"理论相对标准差", "%")
        groups.append({"position": position, "duration_s": dt, "measurements": len(values),
                       "mean_counts": mean, "mean_rate_per_s": mean/dt, "expected_counts": mu,
                       "theoretical_rsd_pct": 100/math.sqrt(mu)})
    return {"rows": len(rows), "groups": groups, "max_abs_error_pct_points": ideal_error,
            "max_expected_counts_error": expected_error, "max_rate_error_per_s": rate_error}


def unknowns(md):
    rows = table(md, "未知样品鉴定", 7)
    references = {"U-01": .210, "U-02": .220, "U-03": .230}
    require(len(rows) == 3 and {r[0] for r in rows} == set(references), "三个样品须各核对一次")
    result = {}
    for name, arm_cell, theta_cell, d_cell, ref_cell, err_cell, status in rows:
        ref = references[name]
        arm = number(arm_cell.removesuffix("°"), name)
        theta = number(theta_cell.removesuffix("°"), name)
        require(15 <= theta <= 27, name+"测量角度越界")
        printed(arm_cell, arm, 6, name+"探测臂角", "°")
        printed(theta_cell, theta, 6, name+"晶面角", "°")
        near(arm, 2*theta, 1.51e-6, name+"两角关系")
        printed(ref_cell, ref, 3, name+"真值")
        estimate = .154/(2*math.sin(math.radians(arm/2)))
        error = abs(estimate-ref)
        require(error <= .001 and status == "在容差内" and power(arm/2, ref, .154, 16) >= 99,
                name+"一级峰、容差或核对结果有误")
        # 角度和 d 各自独立舍入。用两个角的显示区间交集限制可反求的 d。
        lo = max(arm-.5e-6, 2*theta-1e-6)
        hi = min(arm+.5e-6, 2*theta+1e-6)
        d_min = .154/(2*math.sin(math.radians(hi/2)))
        d_max = .154/(2*math.sin(math.radians(lo/2)))
        value = number(d_cell, name+"反算间距")
        printed(d_cell, value, 7, name+"反算间距")
        require(d_min-5.01e-8 <= value <= d_max+5.01e-8, name+"反求间距与测得角度不符")
        printed(err_cell, abs(value-ref), 7, name+"绝对误差")
        result[name] = {"two_theta_deg": arm, "reported_spacing_nm": value, "reference_nm": ref,
                        "recalculated_spacing_nm": estimate, "recalculated_error_nm": error}
    return result


def confirmations(md, counts, result):
    """按 research_test.gd 的操作顺序核对最后一次确认，避免引用较早的有效记录。"""
    def check(title, expected):
        lines = [s.strip() for s in section(md, title) if s.strip()]
        refs = [i for i, s in enumerate(lines) if "最近一次" in s]
        require(len(refs) == 1, f"{title} 确认依据缺失或重复")
        i = refs[0]
        require(lines[i] == expected, f"{title} 确认依据错误，应为「{expected}」")
        conclusions = [j for j, s in enumerate(lines) if s.startswith("**已确认的结论**")]
        require(conclusions == [i+1] and lines[i+1].removeprefix("**已确认的结论**").strip()
                and not any(s.startswith("|") for s in lines[i:]), f"{title} 确认依据应位于表格之后、结论之前")

    # automatic 已核对每轮的条件、状态和 CSV。标准流程首轮暂停后停止，
    # 波长、层数分别做过两次对照，最近一次确认应选后一组。
    orders = {
        "d": (1, ["0.200 nm", "0.200 nm", "0.240 nm"]),
        "wavelength": (4, ["0.154 nm", "0.135 nm", "0.168 nm"]),
        "n": (7, ["16 层", "8 层", "32 层"]),
    }
    verified = {}
    for key, (start, presets) in orders.items():
        title = TITLES[key]
        rows = table(md, title, 9)
        expected = [[str(i), value, "已停止" if i == 1 else "已完成"]
                    for i, value in enumerate(presets, start)]
        require([r[:3] for r in rows] == expected, title+"所列轮次、条件或状态不符合标准操作顺序")
        base, run = int(rows[1 if key == "d" else 0][0]), int(rows[-1][0])
        check(title, f"最近一次确认比较的是第 {base} 轮基准与第 {run} 轮对照。")
        verified[key] = {"base": base, "run": run}

    scans = result["sampling"]["runs"]
    require([(r["status"], r["step_theta_deg"]) for r in scans] ==
            [("stop", .50), ("done", .50), ("done", .10), ("done", .05), ("done", .01)],
            "采样轮次或步长不符合标准操作顺序")
    run = scans[-1]["run"]
    check("采样步长", f"最近一次确认时查看的是第 {run} 轮与理论线的对照。")
    verified["scan"] = {"run": run}

    # 完成三组亮峰计数后确认，再解锁、换到暗点追加五次。只看组均值无法验证先后顺序。
    rows = csv_rows(counts, COUNTS, "计数")
    sequence = [("亮峰", "0.1"), ("亮峰", "1.0"), ("亮峰", "10.0"), ("暗点", "0.1")]
    require([(r[1], r[5]) for r in rows] == [group for group in sequence for _ in range(5)],
            "计数位置或时长不符合标准操作顺序")
    through = sum(r[1] == "亮峰" for r in rows)
    theta = f"{float(rows[through-1][2]):.6f}"
    require(all(f"{float(r[2]):.6f}" == theta for r in rows[:through]), "确认前的计数位置不同")
    check("计数时间", f"最近一次确认比较的位置为 θ = {theta}°，使用计数表中截至第 {through} 次测量的同位置记录。")
    verified["count"] = {"theta_deg": float(theta), "through": through}

    samples = list(result["unknowns"])
    require(samples == ["U-01", "U-02", "U-03"], "样品核对记录不符合标准操作顺序")
    row, sample = len(samples), samples[-1]
    check("未知样品鉴定", f"最近一次安全收尾对应第 {row} 条核对记录，样品 {sample}。")
    verified["unknown"] = {"row": row, "sample": sample}
    require(md.count("最近一次") == len(verified), "报告中出现多余的确认依据")
    return verified


def audit(prefix, require_confirmations=False):
    base = str(prefix).removesuffix(".md")
    blobs = [Path(base + suffix).read_bytes() for suffix in SUFFIXES]
    md, auto, hand, grid, counts = blobs
    text = md.decode("utf-8-sig")
    require("自动验证" in text and any(v in text for v in ("V1.5","V1.6","V1.7","V1.8")), "需要 V1.5 至 V1.8 自动验收报告")
    for suffix, raw in zip(SUFFIXES[1:], blobs[1:]):
        require(raw.startswith(codecs.BOM_UTF8) and raw.count(codecs.BOM_UTF8) == 1,
                f"{suffix} 需要且仅允许一个文件头 UTF-8 BOM")
    files = {Path(base + s).name: {"sha256": hashlib.sha256(b).hexdigest(), "bytes": len(b)}
             for s, b in zip(SUFFIXES, blobs)}
    result = {"source": Path(base + ".md").name, "files": files,
              "automatic": automatic(auto, text),
              "manual": manual(hand, text), "sampling": sampling(grid, text),
              "counting": counting(counts, text), "unknowns": unknowns(text), "passed": True}
    if any(v in text for v in ("V1.6","V1.7","V1.8")):
        dual = audit_dual(Path(base+".md"), text)
        files.update(dual.pop("files"))
        result.update(dual)
    if require_confirmations:
        result["confirmations"] = confirmations(text, counts, result)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("prefix", type=Path, help="验收报告 .md 或同组文件的前缀")
    parser.add_argument("--require-confirmations", action="store_true",
                        help="严格核对新版完整桌面流程的最近一次确认依据，旧版报告默认不检查")
    parser.add_argument("--json", type=Path, help="另存到新 JSON 文件，不覆盖已有结果")
    args = parser.parse_args()
    result = audit(args.prefix, args.require_confirmations)
    encoded = json.dumps(result, indent=2, ensure_ascii=False, allow_nan=False)
    if args.json:
        require(args.json.suffix.lower() == ".json", "复核结果须为 .json")
        with args.json.open("x", encoding="utf-8", newline="\n") as f:
            f.write(encoded + "\n")
    print(encoded)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, csv.Error, OverflowError) as exc:
        sys.exit(f"复核失败，{exc}")
