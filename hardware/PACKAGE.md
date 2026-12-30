# OpenCoreBodyTemp 制造与结构资料

此包按用途收录三个不同版本。**不能将它们直接配成一套整机。** 先在本目录运行 `shasum -a 256 -c SHA256SUMS`，再按板号选用。

| 目录 | 用途 |
| --- | --- |
| [pcb/v0.0.6](pcb/v0.0.6/README.md) | 最新首件设计。按交接说明分开使用 Gerber、钢网和贴片文件。首次上电先断开 BT1。 |
| [enclosure/v0.0.5](enclosure/v0.0.5/NOTES.txt) | [结构尺寸](enclosure/v0.0.5/dimensions.pdf)、部件包络和板框参考。v0.0.6 的 R6 面别与 J1 位置有变化。 |
| [enclosure/v0.0.3](enclosure/v0.0.3/) | 旧版紧凑外壳打印件和装配图集。345 上盖替换普通上盖。未验证与 v0.0.6 的配合。 |

[项目与完整的 CAD 源文件](https://github.com/L-X-J/OpenCoreBodyTemp)
