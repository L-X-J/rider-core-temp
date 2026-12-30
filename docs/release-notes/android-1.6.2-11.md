OCBT 现在只扫描蓝牙广播名以 `OCBT-` 开头的设备，包括 `OCBT-T1`。若胸带仍广播 `ICXL-RTemp`，请先用旧版 App 导出记录并按[迁移说明](https://github.com/L-X-J/OpenCoreBodyTemp/tree/master/mobile#旧设备迁移)更新胸带固件，再安装本版。Android 1.6.0 用户需从新仓库手动下载安装一次。

App 更名为 OCBT，图标采用轮胎刻度和温度计。固件升级支持 OCBT-T1 和历史版本的文件名，仍会核对板型、分区与版本。

设备日志导出支持新旧记录和混合快照。CSV 增加原始温度、驱动和佩戴状态、预热进度、心率参与和区间错误。旧记录缺失的诊断列留空。
