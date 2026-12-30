# 3D 外壳与结构文件

[PCB 选版](../pcb/) · [硬件与装配记录](../README.md) · [整机装配动画（早期样机）](../render/Rider-assembly.mp4)

**目前有完整打印件的紧凑外壳是 v0.0.3。** v0.0.5 目录提供开壳设计所需的零件外形与坐标。v0.0.6 仍需复核底部空间，尚无已验证的同版打印包。

| 版本 | 可以拿到什么 | 使用前核对 |
| --- | --- | --- |
| [v0.0.6](../pcb/v0.0.6/) | [机械坐标表](../pcb/v0.0.6/Rider-v0.0.6-Mechanical-XY.csv)、[贴装位号](../pcb/v0.0.6/Rider-v0.0.6-Assembly.png) | R6 移到底面，J1 左移 0.127 mm，检查电池线根、壳体间隙和天线净空。 |
| [v0.0.5](v0.0.5/) | [尺寸图 PDF](v0.0.5/dimensions.pdf)、[板框 DXF](v0.0.5/Rider-v005-Board.dxf)、[部件 STEP](v0.0.5/Rider-v005-Parts.step)、[坐标 CSV](v0.0.5/Rider-v005-XY.csv) | [导入说明](v0.0.5/NOTES.txt)。主板、电池和探头分开展示，三组的总包络不能作为壳体尺寸。 |
| [v0.0.3](v0.0.3/) | [打印包 STL](v0.0.3/Rider-v0.0.3-print.zip)、[整机 STEP](v0.0.3/RiderCompact.step)、[分件模型](v0.0.3/Rider-CoreTemp-v0.0.3-3D.zip)、[装配图集](v0.0.3/Rider-CoreTemp-v0.0.3-装配图集.pdf) | 探头铜片朝贴肤侧，开窗尺寸见[装配说明](../README.md#v003-紧凑充电版)。 |
| [v0.0.2](v0.0.2/) | [打印清单](v0.0.2/Rider-JLC3DP-list.csv)、[零件 STEP 和 STL](v0.0.2/print/)、[整机模型](v0.0.2/Rider.step) | 早期大板、独立贴肤圆片和另一种电池方案，勿混用新版零件。 |

[Blender 草模与概念件](concepts/)仅供外观演变参考，实际装配请按上表选文件。

## 试打紧凑版

1. 解压 v0.0.3 打印包，按毫米、100% 比例导入下壳 `Skin-shell`、上盖 `Control-lid`、带夹 `Strap-bridge` 和电池托片 `Battery-tray`，每件一份。
2. 如果使用海梦 345 硅胶按键，以上盖替换件 [STL](v0.0.3/Control-lid-345.stl) 或 [STEP](v0.0.3/Control-lid-345.step) 代替普通上盖。
3. 按[装配图集](v0.0.3/Rider-CoreTemp-v0.0.3-装配图集.pdf)试装，检查探头、USB-C 插拔、键程、线束和电池是否受挤压。装配与佩戴后的射频仍需实测。

## 从参数化源文件生成

以下命令使用 Python 3.11 和 [build123d 依赖](requirements.txt)。在仓库根目录运行，将模型复制到独立目录后再生成，以保留原始交付件。

```sh
work=$(mktemp -d)
cp -R hardware/enclosure/v0.0.2 hardware/enclosure/v0.0.3 "$work/"
python3.11 -m venv "$work/venv"
"$work/venv/bin/python" -m pip install -r hardware/enclosure/requirements.txt
"$work/venv/bin/python" "$work/v0.0.3/RiderCompact.py"
unzip -t "$work/v0.0.3/Rider-v0.0.3-print.zip"
```

[RiderCompact.py](v0.0.3/RiderCompact.py) 引用 [Rider.py](v0.0.2/Rider.py) 的几何函数，两个版本目录需并列。脚本直接执行时生成四件 STL 压缩包。`gen_step()` 返回整机模型。[345 上盖脚本](v0.0.3/Control-lid-345.py) 的 `gen_step()` 使用原分件包中的上盖作为输入。生成文件和通过几何检查都不能代替首件试装。
