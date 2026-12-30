# V1.8.1 验收与文件校验

[版本首页](../README.md) · [复测步骤](../自动化测试/说明.md) · [发布附件](https://github.com/3513309237/bragg-lab-pcvr/releases/tag/v1.8.1)

发布前在独立目录中运行 Godot 4.7.2，并解压 Windows 包复测。下表统计自动化断言，包含重复测试。

| 检查范围 | 结果 |
|---|---|
| 工程 | 32 组无窗口回归通过。270 个 Godot 工程文件与原始 V1.8.1 快照逐字节一致。 |
| 模型 | Blender 4.5.18 成功读取 491 个对象和 458 个网格。公开副本已去掉本机文档目录。 |
| 启动 | 3、4、5 号源码入口通过完整性检查。发行包 5 个入口均通过试启动，10 项缺件提示检查通过。 |
| Windows 完整流程 | 双实验主线 2,257 项、18 个预览场景 525 项、七项自由探索 10,392 项通过。再次启动恢复初始状态。 |
| 下载包 | 源码包含 354 个文件。Windows 包含 20 个文件，包内清单所列 19 个文件均通过 SHA-256 核对。 |

PICO 入口检查覆盖参数和未建立 XR 会话时的回退。真人佩戴的画面、手感与舒适度仍需实机确认。

## 自行核对

在下载目录打开 PowerShell，运行以下命令，将结果与 [SHA256SUMS.txt](https://github.com/3513309237/bragg-lab-pcvr/releases/download/v1.8.1/SHA256SUMS.txt) 中的同名文件比较。

~~~powershell
Get-FileHash -Algorithm SHA256 -LiteralPath .\BraggLab-1.8.1-Windows.zip
Get-FileHash -Algorithm SHA256 -LiteralPath .\BraggLab-1.8.1-Source.zip
~~~

公开源码包调整了编辑器查找路径及配套说明，清除了 Blender 文件中的本地用户目录。Windows 体验包沿用原版文件。GitHub 自动生成的 Source code 压缩包另含仓库首页、截图等文件，校验清单仅对应上面两个具名附件。
