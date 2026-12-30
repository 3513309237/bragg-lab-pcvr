"""用已经通过的桌面自动验收报告制作临时错误副本。仅写临时目录和指定 JSON。"""
from pathlib import Path
import argparse
import csv
import hashlib
import io
import json
import re
import sys
import tempfile

sys.dont_write_bytecode = True
from 数据交叉复核 import audit, BOM


def negative(source):
    valid=audit(source)
    inputs={name:(source.parent/name).read_bytes() for name in valid['hashes']}
    results=[]
    with tempfile.TemporaryDirectory(prefix="Bragg18-check-") as temp:
        root=Path(temp)
        for name,raw in inputs.items():
            (root/name).write_bytes(raw)

        def reject(test,name,corrupt,reason):
            target=root/name
            if inputs[name]==corrupt:
                raise AssertionError("未能生成异常副本 "+test)
            target.write_bytes(corrupt)
            try:
                audit(root/source.name)
            except ValueError as exc:
                detail=str(exc).replace(str(root/source.name),'').strip()
                if reason not in detail:
                    raise AssertionError(f"预期原因 {reason}，实际 {detail}") from exc
                results.append(dict(case=test, file=name, rejected=detail))
            else:
                raise AssertionError("未识别错误 "+test)
            finally:
                target.write_bytes(inputs[name])

        for label in ['自动对照','手动复测','采样','计数']+(['粉末衍射谱'] if 'experiment_2' in valid else []):
            name=source.stem+'-'+label+'.csv'
            reject(label+'缺少文件头',name,inputs[name][3:],"EF BB BF")
            reject(label+'重复文件头',name,BOM+inputs[name],"EF BB BF")

        def cell(label,column,value,reason):
            name=source.stem+'-'+label+'.csv'
            data=list(csv.reader(io.StringIO(inputs[name].decode('utf-8-sig'),newline='')))
            col=data[0].index(column)
            data[2][col]=value
            out=io.StringIO(newline='')
            csv.writer(out).writerows(data)
            reject(label+' '+column,name,out.getvalue().encode('utf-8-sig'),reason)

        cell('自动对照','d_nm','0.201','实验条件')
        cell('自动对照','sample_index','55','采样序号错误')
        cell('自动对照','intensity_pct','12.345','解析值')
        cell('手动复测','run','5','采集轮次顺序')
        cell('手动复测','preset','8','手动同轮条件')
        cell('手动复测','peak_mark','1','标峰阈值')
        cell('采样','two_theta_deg','3','2θ')
        cell('采样','intensity_pct','nan','强度')
        cell('采样','sample_index','7','采样点编号')
        cell('计数','expected_counts','1.77','泊松均值')
        cell('计数','rate_per_s','-2','计数率')
        cell('计数','position','暗点','固定计数位置')
        cell('计数','seed','-1','计数设置')
        body=inputs[source.name].decode('utf8')
        if 'experiment_2' in valid:
            cell('粉末衍射谱','sample_X_simulated','44.001000','粉末谱强度')
            cell('粉末衍射谱','two_theta_deg','13.000','粉末扫描角度')
            reject('错误相对路径',source.name,body.replace('-粉末衍射谱.csv','-混合谱.csv',1).encode(),'粉末附件相对链接')
            reject('改错匹配峰位',source.name,body.replace('23.02°','23.90°',1).encode(),'四个匹配峰')
            if 'V1.8' in body:
                reject('样品漏归还',source.name,body.replace('| 方解石 | 是 |','| 方解石 | 否 |',1).encode(),'按顺序归还样品')
                reject('末轮未关门',source.name,body.replace('| X | 是 | 已关闭 |','| X | 是 | 保持开启 |',1).encode(),'关闭空柜门')
                reject('错误相位参照',source.name,body.replace('第 2、10 层最小相位差','第 1、9 层最小相位差',1).encode(),'参考关系')
                bad=re.sub(r'(\| 石英 \| 是 \| [^|]+ \| )\d+ / \d+',r'\g<1>2 / 1',body,count=1)
                reject('开机后未关机',source.name,bad.encode(),'开关机次数不平衡')
                bad=re.sub(r'(\| 石英 \| 是 \| [^|]+ \| )\d+ / \d+',r'\g<1>7 / 7',body,count=1)
                reject('续扫次数不符',source.name,bad.encode(),'续扫与开关机记录不一致')
                reject('自动标峰误写为自主选择',source.name,body.replace('| 自动标峰 |','| 自主选峰 |',1).encode(),'匹配方式')
                reject('三轮峰数不符',source.name,body.replace('| 3 | X | 11 |','| 3 | X | 12 |',1).encode(),'三轮样品顺序与峰数')
                reject('调换样品顺序',source.name,body.replace('| 1 | 石英 | 5 |','| 1 | 方解石 | 5 |',1).encode(),'三轮样品顺序与峰数')
                reject('修改自动峰位',source.name,body.replace('39.415°','39.420°',1).encode(),'自动峰位与 CSV')
                bad=re.sub(r'(\| 2 \| 方解石 \| 7 \| [^|]+ \| )\d+',r'\g<1>-1',body,count=1)
                reject('非法扫描中断次数',source.name,bad.encode(),'扫描中断次数')
                reject('错误判断却写作通过',source.name,body.replace('| 石英、方解石 | 通过 |','| 石英 | 通过 |',1).encode(),'鉴别提交记录')
                cell('粉末衍射谱','quartz_reference','0.0','小数位数')
                cell('粉末衍射谱','calcite_reference','0.100000','粉末谱强度')
                cell('粉末衍射谱','two_theta_deg','18.0050','小数位数')
            bad=re.sub(r'(\| 标记暗点时 \| )[\d.]+',r'\g<1>0.18000000',body,count=1)
            reject('错误光程差',source.name,bad.encode(),'相邻层光程差')
            bad=re.sub(r'(\| 复亮时 \| [\d.]+ nm \| )[-\d.]+',r'\g<1>100.00000',body,count=1)
            reject('错误相位差',source.name,bad.encode(),'晶面相位差')
            svg=source.stem+'-粉末衍射谱.svg'
            reject('错误峰位标注',svg,inputs[svg].replace(b'26.65\xc2\xb0',b'26.95\xc2\xb0',1),'三条曲线与四个峰位')
            bad=re.sub(rb'(<polyline points="[\d.]+,)[\d.]+',rb'\g<1>12.000',inputs[svg],count=1)
            reject('错误图谱曲线',svg,bad,'SVG 曲线与 CSV')
            if 'V1.8' in body:
                bad=re.sub(rb'<circle [^>]+/>',b'',inputs[svg],count=1)
                reject('漏标一个自动峰',svg,bad,'SVG 自动标峰数量')
                bad=re.sub(rb'<circle cx="[\d.]+"',b'<circle cx="2.00"',inputs[svg],count=1)
                reject('移动自动标记',svg,bad,'SVG 自动标峰与 CSV')
        for test,match,change,reason in [
            ('错误理论峰角','22.644°','23.999°','理论峰角'),
            ('错用样品值','0.230 |','0.260 |','样品编号'),
            ('缺失首暗点','| 第 1 个 |','| 第 7 个 |','两个高角暗点'),
            ('错误步长','| 0.50° | 19 |','| 0.01° | 19 |','报告的步长')
        ]:
            reject(test,source.name,body.replace(match,change,1).encode('utf8'),reason)
    for name,digest in valid['hashes'].items():
        if hashlib.sha256((source.parent/name).read_bytes()).hexdigest().upper()!=digest:
            raise AssertionError('原件变化 '+name)
    return dict(passed=True, input_files=valid['hashes'],original_unchanged=True, rejected=len(results),cases=results)

if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('source',type=Path)
    p.add_argument('--json',type=Path)
    args=p.parse_args()
    res=negative(args.source.resolve())
    if args.json:
        if args.json.suffix!='.json':p.error("验收输出必须为 JSON")
        args.json.parent.mkdir(exist_ok=True,parents=True)
        args.json.write_text(json.dumps(res,ensure_ascii=False,indent=2),encoding='utf-8')
    print('已拒绝',res['rejected'],'个异常副本，',len(res['input_files']),'份原件保持不变。')

