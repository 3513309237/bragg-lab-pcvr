# 晶面之间 · 布拉格衍射与 XRD 物相鉴别

转动手轮，找到最亮的光斑。再转约 1.5°，光斑为什么就几乎消失了？跟随第 2 层波峰进入晶体，观察 16 层散射波如何错开，再亲手把光斑调亮。第二个实验将同一原理用于三份白色粉末的衍射图谱判读。

**[下载 V1.9 Windows 体验包](https://github.com/3513309237/bragg-lab-pcvr/releases/download/v1.9/BraggLab-1.9-Windows.zip)**　·　[发布页与校验文件](https://github.com/3513309237/bragg-lab-pcvr/releases/tag/v1.9)　·　[下载可编辑源码](https://github.com/3513309237/bragg-lab-pcvr/releases/download/v1.9/BraggLab-1.9-Source.zip)　·　[通用 PCVR 起步工程](https://github.com/3513309237/godot-pcvr-lab-starter)

![实验一第二幕的俯视画面。青色第 2 层与紫色第 10 层相差接近半个周期。](docs/phase.webp)

## 第一次体验

使用 Windows x64 电脑，建议配备支持 Vulkan 的显卡。将 **Windows 体验包完整解压**，直接双击以下入口。无需安装 Godot。PICO 使用电脑串流和 OpenXR，需要先让电脑识别头显与两只手柄。

| 目标 | 电脑 | PICO 串流 |
|---|---|---|
| 完成两个实验并导出个人报告 | `1-电脑体验.cmd` | `2-PICO体验.cmd` |
| 先看四幕和手动复亮 | `7-电脑直达第四步.cmd` | `8-PICO直达第四步.cmd` |
| 单独查看 14 个场景 | `6-快速预览.cmd`，按 F2 回目录 | 可用 8 号直达 |

**第一次建议用 7 号。** 确认正前方后，点「开始播放」。第一幕看右侧先转弯的白点，第二幕看前方逐层错开的波峰，第三幕向左找第 10 层的近波谷，第四幕看八对波相消。最后反向转动手轮，在相对光强达到 99% 后主动松手。直达与预览采用示例数据。

- 电脑用鼠标左键操作，右键按住环视。R 看右，L 看左，空格回正，F1 打开辅助菜单。
- PICO 用右手扳机操作，左手扳机拖动模型，右摇杆缩放。右手 B 返回或复位，左手 Y 打开辅助菜单。若感到不适，请暂停或停止。
- 只看演示时，打开体验包里的 `电脑验收/晶面之间-电脑操作演示.html`。96 秒的无声影片附带字幕。也可用 `电脑验收/主线图览/index.html` 翻看 59 张图。

[快速体验指南](开发与操作说明/快速体验指南.md)　·　[学生实验手册，含记录页](开发与操作说明/学生实验手册.md)　·　[头显连接与排查](开发与操作说明/头显试戴与排查.md)　·　[教师用完整流程，含判读结果](01-V1.9全实验流程与反馈.md)

## 两次实验，一份报告

**实验一共六步。** 先装入样品 A，测量亮峰和第一暗点。然后观察两段额外光程如何拼出布拉格方程，跟随波峰理解多层相消，手动复亮。最后关闭射线、归还样品并关闭空柜门。

**实验二共五步。** 分别扫描石英、方解石和未知样品 X，每次约 15 秒。前两轮关机、开门并归还旧样品后，可直接换样。第三轮归还后关好空柜门。比较三份图谱中多个峰的角度，再独立提交判断。图谱来自教学模拟，峰高不能直接给出纯度或质量分数。

![实验二扫描未知样品，左板实时绘制图谱，右板提示当前操作。](docs/scan.webp)

**V1.9 移除了自由探索。** 完成两个实验后，报告页提供「导出个人报告」和「结束实验」。导出时，请将 Markdown 报告、SVG 图谱及 CSV 数据放在一起。默认目录为 `试戴记录/个人报告`，目录不可写时程序会尝试使用 `%APPDATA%\BraggLabPCVR_v19\个人报告`。预览不会写入个人报告。

## 运行源码或开发新实验

用 **Godot 4.7.2 标准版**导入 [工程/project.godot](工程/project.godot)，等首次资源导入完成。也可在源码根目录用 PowerShell 7 指定本机编辑器并启动桌面版。

```powershell
$env:BRAGG_GODOT = 'D:\Godot\Godot_v4.7.2-stable_win64.exe'
& '.\4-电脑运行源码.cmd'
```

| 修改目标 | 入口 |
|---|---|
| 编辑器、桌面和 PICO 源码运行 | [源码使用说明](00-从这里开始.md)，使用 3、4、5 号入口 |
| 教学步骤、联锁和自动扫描 | [教学步骤](工程/experiment/ExperimentGuide.gd)、[安全条件](工程/experiment/InstrumentSafety.gd)、[模拟谱](工程/experiment/Powder.gd) |
| 四幕动画、相位计算与俯视模型 | [动画时序](工程/experiment/OpticalTour.gd)、[波峰位置](工程/physics/CrestJourney.gd)、[俯视晶格](工程/scenes/CrestOverhead.gd) |
| 实验室模型 | [Blender 源文件和导出脚本](Blender源文件) |
| 复测、录制和 Windows 打包 | [自动化测试说明](自动化测试/说明.md) · [本版验收范围](docs/verification.md) |

**要做另一个课题**，可以从[独立的起步工程](https://github.com/3513309237/godot-pcvr-lab-starter)开始。[按步骤替换物理模型和教学内容](https://github.com/3513309237/godot-pcvr-lab-starter/blob/main/docs/new-project.md)，沿用 [Windows 与 PICO 配置](https://github.com/3513309237/godot-pcvr-lab-starter/blob/main/docs/setup.md)及[测试发布流程](https://github.com/3513309237/godot-pcvr-lab-starter/blob/main/docs/workflow.md)。

## 使用范围与许可

本项目用于衍射教学模拟。发布前完成了桌面、模拟双眼和手柄回放，PICO 真机串流、手感与佩戴舒适度仍需实机确认。请将填写过的试戴表、校准文件和学生报告保存在仓库外。

[Godot 及所含依赖许可](Windows成品/Godot-LICENSE.txt)和[字体许可](Windows成品/OFL.txt)分别适用于对应组件。仓库未为其余代码和素材另行指定开源许可证。
