"""《晶面之间》V1.6 单变量自动扫描独立复核。仅使用 Python 3.9+ 标准库。

python -X utf8 自动化测试/自动对照复核.py --reference
python -X utf8 自动化测试/自动对照复核.py --self-test
python -X utf8 自动化测试/自动对照复核.py 任务-自动对照.csv --expect-counts 1201,87

每轮未完成的记录必须是从 θ=15° 开始的连续前缀，不能报告整峰和宽度。
单靠静态文件无法证明停止的时刻。可用独立事件日志的轮次点数核对实际停止位置。
"""
import argparse
import codecs
import csv
import hashlib
import io
import json
import math
import sys
from pathlib import Path

HEADER = ("run,status,variable,preset,d_nm,wavelength_nm,N,sample_index,"
          "theta_deg,two_theta_deg,intensity_pct").split(",")
PRESETS = {"d": (.200, .240), "wavelength": (.135, .154, .168), "n": (8, 16, 32)}
BASE = {"d": .200, "wavelength": .154, "n": 16}
ALL = [(key, val) for key, values in PRESETS.items() for val in values]
SIZE = 1201


def require(ok, message):
    if not ok:
        raise ValueError(message)


def settings(key, val):
    params = {**BASE, key: val}
    return params["d"], params["wavelength"], int(params["n"])


def angle(index):
    return (1500 + index) / 100


def power(theta, d, wavelength, n):
    """等间距、等振幅的 N 层几何级数模平方，以 N² 归一化。"""
    half = math.pi * (2 * d * math.sin(math.radians(theta)) / wavelength - 1)
    if abs(half) < 1e-14:
        return 100.
    return 100. * (math.sin(n * half) / (n * math.sin(half))) ** 2


def theory(d, wavelength, n):
    def theta(order):
        return math.degrees(math.asin(order * wavelength / (2 * d)))

    # 在相邻层相位差的半角上求半高点，随后分别转换左右角，避免近似对称主峰。
    lo, hi = 0., math.pi / n
    for _ in range(55):
        mid = (lo + hi) / 2
        if math.sin(n * mid) / (n * math.sin(mid)) > math.sqrt(.5):
            lo = mid
        else:
            hi = mid
    shift = (lo + hi) / (2 * math.pi)
    left, peak, right = theta(1 - 1/n), theta(1), theta(1 + 1/n)
    require(15 < left < peak < right < 27, "扫描范围未覆盖两侧首暗点")
    return {"peak_theta_deg": peak, "left_dark_theta_deg": left, "right_dark_theta_deg": right,
            "width_2theta_deg": 2 * (theta(1 + shift) - theta(1 - shift))}


def summarize(key, val, data):
    params = settings(key, val)
    ref = theory(*params)
    best = max(range(len(data)), key=data.__getitem__)
    row = {"variable": key, "preset": val, "d_nm": params[0], "wavelength_nm": params[1],
           "N": params[2], "points": len(data), "last_theta_deg": angle(len(data) - 1),
           "highest_theta_deg": angle(best), "highest_intensity_pct": data[best],
           "theory": ref, "grid_peak_theta_deg": None, "grid_width_2theta_deg": None}
    if len(data) < SIZE:
        return row
    edges = [angle(i) + .01 * (50 - a) / (b - a)
             for i, (a, b) in enumerate(zip(data, data[1:])) if (a > 50) != (b > 50)]
    require(len(edges) == 2 and edges[0] < angle(best) < edges[1], "主峰两侧缺少唯一的 50% 交点")
    width = 2 * (edges[1] - edges[0])
    require(abs(angle(best) - ref["peak_theta_deg"]) <= .005, "峰位偏差大于半个 θ 步长")
    # 八个预设下，0.01° 网格插值引起的最大已知宽度偏差约为 0.000022°。
    require(abs(width - ref["width_2theta_deg"]) < .00003, "2θ 宽度与解析结果相差超过 0.00003°")
    row.update(grid_peak_theta_deg=angle(best), grid_width_2theta_deg=width)
    return row


def reference():
    rows = []
    for key, val in ALL:
        params = settings(key, val)
        rows.append(summarize(key, val, [power(angle(i), *params) for i in range(SIZE)]))
    # 用户计划中给出的独立验收目标，均保留 3 位小数。
    for row, expected in zip(rows, (22.644, 18.713, 19.725, 22.644, 24.835, 5.330, 2.651, 1.324)):
        field = "width_2theta_deg" if row["variable"] == "n" else "peak_theta_deg"
        require(abs(row["theory"][field] - expected) < .0005, f"{field} 未达到计划值 {expected}")
    return {"source": "独立解析预计算，未读取工程输出", "presets": rows,
            "distinct_conditions": len({settings(k, v) for k, v in ALL})}


def validate(raw, all_presets=False, counts=None):
    require(raw.startswith(codecs.BOM_UTF8), "文件缺少 UTF-8 BOM")
    reader = csv.reader(io.StringIO(raw.decode("utf-8-sig"), newline=""), strict=True)
    require(next(reader, []) == HEADER, "首行应为 " + ",".join(HEADER))
    runs = []
    current = None
    data = []
    worst = 0.

    def finish():
        run, state, key, val = current
        complete = len(data) == SIZE
        require((state == "done") == complete,
                f"第 {run} 轮状态 {state} 与点数 {len(data)} 不符，完整轮须有 {SIZE} 点，中断轮必须少于该数")
        if counts is not None:
            require(len(counts) >= run, f"记录多出第 {run} 轮")
            require(len(data) == counts[run - 1],
                    f"第 {run} 轮导出 {len(data)} 点，与外部记录的 {counts[run - 1]} 点不符")
        try:
            runs.append({"run": run, "status": state, **summarize(key, val, data)})
        except ValueError as exc:
            raise ValueError(f"第 {run} 轮，{exc}") from exc

    for row in reader:
        where = f"第 {reader.line_num} 行"
        require(len(row) == len(HEADER), f"{where} 列数为 {len(row)}，应为 {len(HEADER)}")
        try:
            run, state, key, val = int(row[0]), row[1], row[2], float(row[3])
            params = float(row[4]), float(row[5]), int(row[6])
            index = int(row[7])
            theta, arm, intensity = map(float, row[8:])
        except ValueError as exc:
            raise ValueError(f"{where} 数值格式错误，{exc}") from exc
        where += f"（轮 {run}，序号 {index}）"
        require(state in ("done", "stop", "pause", "run"), f"{where} 状态 {state} 无效")
        require(key in PRESETS and val in PRESETS[key], f"{where} 未定义的预设 {key}={val}")
        require(params == settings(key, val), f"{where} 实验条件 {params} 与单变量预设 {key}={val} 不符")
        if current is None or run != current[0]:
            if current is not None:
                finish()
                require(current[1] in ("done", "stop"), f"{where} 上一轮未结束就开始新一轮")
            require(run == len(runs) + 1, f"{where} 轮次跳号或倒序，预期第 {len(runs) + 1} 轮")
            current = run, state, key, val
            data = []
        require(current == (run, state, key, val), f"{where} 同轮状态或预设发生变化")
        require(index == len(data) < SIZE, f"{where} 采样序号错误，预期 {len(data)} 且至多为 1200")
        target = angle(index)
        require(abs(theta - target) < 1e-9, f"{where} θ={theta}°，应为 {target:.2f}°")
        require(abs(arm - 2 * target) < 1e-9, f"{where} 2θ={arm}°，应为 {2 * target:.2f}°")
        expected = power(target, *params)
        error = abs(intensity - expected)
        require(0 <= intensity <= 100 and error <= 1e-8,
                f"{where} 强度为 {intensity}%，解析值为 {expected:.12f}%")
        worst = max(worst, error)
        data.append(intensity)

    require(current is not None, "表头后没有任何采样点")
    finish()
    require(counts is None or len(counts) == len(runs), "导出的轮数少于外部记录")
    completed = {(r["variable"], r["preset"]) for r in runs if r["status"] == "done"}
    missing = [f"{k}={v}" for k, v in ALL if (k, v) not in completed]
    require(not all_presets or not missing, "缺少完整预设 " + "、".join(missing))
    return {"rows": sum(r["points"] for r in runs), "runs": runs, "max_abs_error_pct_points": worst,
            "completed_presets": len(completed), "missing_presets": missing, "expected_counts": counts}


def self_test():
    """用复数逐层相加构造模拟输入，独立于验算使用的几何级数公式。"""
    import cmath

    def fixture(number, key, value, state, size):
        d, wave, n = settings(key, value)
        rows = []
        for j in range(size):
            t = 15. + j / 100
            phase = 4 * math.pi * d * math.sin(math.radians(t)) / wave
            intensity = 100 * abs(sum(cmath.exp(1j * phase * k) for k in range(n)) / n) ** 2
            rows.append([number, state, key, value, d, wave, n, j, f"{t:.2f}", f"{2*t:.2f}",
                         f"{intensity:.12f}"])
        return rows

    def encode(rows):
        file = io.StringIO(newline="")
        csv.writer(file).writerows([HEADER, *rows])
        return file.getvalue().encode("utf-8-sig")

    complete = [r for i, (k, v) in enumerate(ALL, 1) for r in fixture(i, k, v, "done", SIZE)]
    partial = fixture(9, "d", .240, "stop", 87)
    valid = encode(complete + partial)
    checked = validate(valid, True, [SIZE] * 8 + [87])
    require(checked["rows"] == 9695 and checked["runs"][-1]["grid_width_2theta_deg"] is None,
            "自检未正确区分完整轮与中断轮")
    for state in ("pause", "run"):
        result = validate(encode(fixture(1, "n", 32, state, 2)), counts=[2])
        require(result["runs"][0]["grid_peak_theta_deg"] is None, "未采完的轮次报告了整峰")
    rejected = {}

    def reject(name, raw, reason, **options):
        try:
            validate(raw, **options)
        except ValueError as exc:
            require(reason in str(exc), f"自检 {name} 返回了意外错误 {exc}")
            rejected[name] = str(exc)
        else:
            raise ValueError(f"自检未能拦截 {name}")

    short = fixture(1, "d", .2, "stop", 3)
    sample = encode(short)
    reject("缺少 BOM", sample[3:], "BOM")
    reject("表头错误", sample.replace(b"theta_deg", b"theta"), "首行")
    reject("无数据", encode([]), "没有任何采样点")
    reject("中间缺行", encode(short[::2]), "采样序号")
    reject("重复采样点", encode(short + short[-1:]), "采样序号")
    reject("倒序", encode(short[::-1]), "采样序号")
    reject("轮次跳号", encode(partial), "轮次")
    reject("未采完就标完成", encode(complete[:2]), "点数")
    reject("停止后被补齐", encode(complete[:SIZE]).replace(b"done", b"stop"), "点数")
    reject("停止后多写一个点", sample, "外部记录", counts=[2])
    reject("未覆盖全部条件", sample, "缺少完整预设", all_presets=True)
    reject("暂停时另开一轮", encode(fixture(1, "n", 8, "pause", 1) + fixture(2, "n", 16, "run", 1)),
           "上一轮未结束")
    for field, value, reason in (("status", "oops", "状态"), ("status", "run", "同轮"),
                                 ("variable", "z", "预设"), ("preset", .25, "预设"),
                                 ("wavelength_nm", .168, "单变量"), ("N", 32, "单变量"),
                                 ("theta_deg", 17, "θ="), ("two_theta_deg", 30., "2θ="),
                                 ("intensity_pct", 0, "强度"), ("intensity_pct", "NaN", "强度"),
                                 ("sample_index", "1.5", "数值格式")):
        broken = [row.copy() for row in short]
        broken[1][HEADER.index(field)] = value
        reject(f"{field}={value}", encode(broken), reason)
    return {"source": "脚本自检，使用合成数据，未读取工程输出", "rows": checked["rows"],
            "completed_presets": checked["completed_presets"], "stopped_points": 87,
            "max_abs_error_pct_points": checked["max_abs_error_pct_points"], "negative_tests": rejected}


def show(rows):
    for row in rows:
        title = f'第 {row["run"]} 轮 {row["status"]} ' if "run" in row else ""
        title += f'{row["variable"]}={row["preset"]:g}，{row["points"]} 点'
        if row["points"] < SIZE:
            print(f'{title}，止于 θ={row["last_theta_deg"]:.2f}°，不列整峰或峰宽')
            continue
        ref = row["theory"]
        print(f'{title}，θ 峰位（理论 / 网格）{ref["peak_theta_deg"]:.6f}° / '
              f'{row["grid_peak_theta_deg"]:.2f}°，2θ 半高全宽（理论 / 内插）'
              f'{ref["width_2theta_deg"]:.6f}° / {row["grid_width_2theta_deg"]:.6f}°')


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("csv", type=Path, nargs="?", help="工程导出的 *-自动对照.csv")
    mode.add_argument("--reference", action="store_true", help="仅复算理论值和理想采样网格")
    mode.add_argument("--self-test", action="store_true", help="用合成数据检查脚本")
    parser.add_argument("--all-presets", action="store_true", help="须包含三项实验全部八个完整预设")
    parser.add_argument("--expect-counts", help="按轮次给出外部记录的点数，用英文逗号分隔")
    parser.add_argument("--json", type=Path, help="另存 JSON 验收结果")
    args = parser.parse_args()
    if not args.csv and (args.all_presets or args.expect_counts is not None):
        parser.error("只有检查 CSV 时才可指定 --all-presets 或 --expect-counts")
    if args.csv:
        counts = None
        if args.expect_counts is not None:
            counts = [int(v) for v in args.expect_counts.split(",")]
            require(all(1 <= n <= SIZE for n in counts), "每轮预期点数须在 1 至 1201 之内")
        require(not args.json or args.json.resolve() != args.csv.resolve(), "不可覆盖输入文件")
        raw = args.csv.read_bytes()
        result = validate(raw, args.all_presets, counts)
        result.update(source="输入 CSV 逐点复核", filename=args.csv.name,
                      sha256=hashlib.sha256(raw).hexdigest())
        print(f'{args.csv.name} 通过，共 {result["rows"]} 点，完整预设 {result["completed_presets"]}/8，'
              f'最大强度误差 {result["max_abs_error_pct_points"]:.3g} 个百分点。')
        show(result["runs"])
        if counts is None and any(r["status"] != "done" for r in result["runs"]):
            print("未提供 --expect-counts，仅验证未完成轮次为连续前缀，未核对实际停止时刻。")
    elif args.self_test:
        result = self_test()
        print(f'{result["source"]}。已验证 {result["rows"]} 点，已拦截 {len(result["negative_tests"])} 个异常样例。')
    else:
        result = reference()
        print(result["source"])
        show(result["presets"])
    if args.json:
        require(args.json.suffix.lower() == ".json", "结果路径必须以 .json 结尾")
        args.json.parent.mkdir(parents=True, exist_ok=True)
        args.json.write_text(json.dumps(result, ensure_ascii=False, indent=2, allow_nan=False) + "\n",
                             encoding="utf-8")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, csv.Error) as exc:
        sys.exit(f"复核失败，{exc}")
