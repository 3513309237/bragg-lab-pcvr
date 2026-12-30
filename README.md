# 晶面之间 V1.8.1 · 双实验与七项自由探索

[下载 Windows 体验包](https://github.com/3513309237/bragg-lab-pcvr/releases/download/v1.8.1/BraggLab-1.8.1-Windows.zip) · [下载可编辑源码](https://github.com/3513309237/bragg-lab-pcvr/releases/download/v1.8.1/BraggLab-1.8.1-Source.zip) · [发布页及校验文件](https://github.com/3513309237/bragg-lab-pcvr/releases/tag/v1.8.1) · [查看 V1.9](https://github.com/3513309237/bragg-lab-pcvr/tree/main)

转动晶体约 1.5°，为什么光斑就几乎消失了？跟随第 2 层波峰，观察 16 层反射波逐层错开，再亲手调回亮峰。第二个实验用同一原理，比较石英、方解石和未知粉末的 XRD 模拟图谱。

**想做自由探索，请使用本版。** 从 1 或 2 号入口完成两次实验，在个人报告页选择「自由探索」。探索时可以改变条件，主实验的三次读数会保留。[V1.9](https://github.com/3513309237/bragg-lab-pcvr/releases/tag/v1.9) 是默认版本，完成双实验后可导出报告并结束。

![V1.8.1 自由探索菜单，右侧列出七项任务](docs/explore.webp)

## 在 Windows 上体验

下载并完整解压 `BraggLab-1.8.1-Windows.zip` 到可写文件夹。使用 Windows x64 和支持 Vulkan 的显卡，无需安装 Godot。PICO 通过电脑串流使用 OpenXR，启动前请确认电脑已识别头显和手柄。

| 想做什么 | 电脑 | PICO 串流 |
|---|---|---|
| 完成双实验，导出报告并进入自由探索 | `1-电脑体验.cmd` | `2-PICO体验.cmd` |
| 从第四步开始体验四幕与手动复亮 | `7-电脑直达第四步.cmd` | `8-PICO直达第四步.cmd` |
| 从 18 个示例场景中选择 | `6-快速预览.cmd`，F2 回目录 | 可用 8 号体验四幕 |

电脑用左键操作，按住右键环视。R 看右，L 看左，空格回正，F1 打开辅助菜单。PICO 用右手扳机确认，左手扳机拖动模型，右摇杆缩放，B 复位或返回，Y 打开辅助菜单。不适时请暂停或停止。

![第二幕俯视晶格。青色第 2 层和紫色第 10 层的波峰相差接近半个周期](docs/phase.webp)

第一次可先用 7 号。第一幕向右看白点先转弯，第二幕比较青色和紫色的波峰，第三幕向左看第 10 层的近波谷，第四幕观察八对波如何相消。回到外部操作台后反向转动手轮，光强达到 99% 再松手。预览和直达使用示例数据，不写入个人报告。

只看演示时，打开体验包内的 `电脑验收/晶面之间-电脑操作演示.html`。影片附有字幕和章节。`电脑验收/主线图览/index.html` 收录 67 幅画面，最后一章可查看七项自由探索。

[快速体验指南](开发与操作说明/快速体验指南.md) · [学生实验手册](开发与操作说明/学生实验手册.md) · [头显试戴与排查](开发与操作说明/头显试戴与排查.md) · [完整流程与判读说明](01-V1.8.1全实验流程与反馈.md)

## 七项自由探索

| 任务 | 可以验证的问题 |
|---|---|
| 晶面间距 | 拉开两个晶面后，一级亮峰角怎样变化？ |
| X 射线波长 | 拉长一个波长，亮峰向哪个方向移动？ |
| 晶面层数 | 从 8 层增加到 16、32 层，峰位和峰宽分别怎样变化？ |
| 两个暗点 | 相位分别累积一圈和两圈时，散射波为何都能相消？ |
| 未知编号晶体 | 如何从测得的 2θ 反推晶面间距？ |
| 采样步长 | 扫描步长过大时，为什么会错过峰顶？ |
| 计数时间 | 延长计数时间，重复测得的计数率波动怎样变化？ |

建议进入探索前导出一次个人报告，完成探索后再导出。将同一批次的 Markdown、SVG 和 CSV 放在一起。默认位置是 `试戴记录/个人报告`，目录不可写时程序会尝试 `%APPDATA%\BraggLabPCVR_v181\个人报告`。两次实验的模拟图谱用于教学，不能凭单个峰高推断物质纯度或质量比例。

## 查看和运行源码

下载上方的源码包，或检出 `exploration-1.8.1` 分支。用 Godot 4.7.2 标准版导入 [工程/project.godot](工程/project.godot)，等待首次导入完成。在 Windows 上也可以用 PowerShell 7 指定本机编辑器路径并启动。

~~~powershell
$env:BRAGG_GODOT = 'D:\Godot\Godot_v4.7.2-stable_win64.exe'
& '.\4-电脑运行源码.cmd'
~~~

3 号打开编辑器，4 号从源码启动桌面版，5 号从源码启动 PICO。1、2、6、7、8 号依赖 Windows 成品。源码压缩包不含可执行文件、导出模板或演示影片。

| 内容 | 对应文件 |
|---|---|
| 教学流程与安全联锁 | [ExperimentGuide.gd](工程/experiment/ExperimentGuide.gd) · [InstrumentSafety.gd](工程/experiment/InstrumentSafety.gd) |
| 物理模型与俯视晶格 | [diffraction.gd](工程/physics/diffraction.gd) · [CrestJourney.gd](工程/physics/CrestJourney.gd) · [CrestOverhead.gd](工程/scenes/CrestOverhead.gd) |
| 粉末模拟谱与实验报告 | [Powder.gd](工程/experiment/Powder.gd) · [PowderReport.gd](工程/experiment/PowderReport.gd) |
| 自由探索与记录 | [任务配置](工程/config/Tasks.gd) · [任务逻辑](工程/experiment/Tasks.gd) · [测量记录](工程/experiment/Study.gd) · [探索报告](工程/experiment/TaskReport.gd) |
| 实验室模型与复测 | [Blender 源文件](Blender源文件) · [源码指南](00-从这里开始.md) · [自动化测试](自动化测试/说明.md) · [验收与校验](docs/verification.md) |

## 公开范围与许可

本版本公开源码供查看。项目原创代码和素材暂未另授使用许可。[Godot 及其依赖许可](Windows成品/Godot-LICENSE.txt)与[字体许可](Windows成品/OFL.txt)分别适用于对应组件。

公开包仅附空白反馈表。请将填写过的试戴表、校准数据及个人报告留在本地。已完成桌面和模拟输入检查，PICO 真机串流、佩戴舒适度和握持体验仍需实机确认。
