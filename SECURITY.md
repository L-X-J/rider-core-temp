# 安全与隐私

发现可能导致未授权操作、数据泄露、异常充电或无法恢复的固件问题时，请勿在公开 Issue 或 PR 中附上敏感细节。先在仓库的 [Security](https://github.com/L-X-J/OpenCoreBodyTemp/security) 页面查找 **Report a vulnerability**。若入口不可用，请通过维护者已公开的联系方式请求私密沟通渠道。

请在私密报告中写明影响的 PCB 版本、固件版本、App 版本、触发条件和可观察的影响。请移除密钥、签名材料、蓝牙地址、设备标识、骑行轨迹和个人生理记录。复现问题优先使用模拟帧和合成 CSV。

## 使用边界

- 实时 BLE 数据和设备历史可能包含温度与心率。导出前检查接收方。设备日志导出需要短按按键确认，操作流程见 [App 文档](mobile/README.md#设备日志导出)。
- 在线更新只访问公开的 GitHub Releases API 和受限的 HTTPS 附件地址。GitHub 可接收 IP、请求时间、文件名等网络元数据。检查更新不上传蓝牙地址、板型登记内容、骑行记录或 CSV，App 不存储 GitHub 令牌。
- APK 需要项目签名并由系统确认。固件清单尚无独立发布者签名，发布人员应保护仓库与标签写权限。板型登记依赖实物验收，不能抵御伪造设备。详见[信任边界](docs/releases.md#客户端选版和信任边界)。
- OTA 文件扩展名、大小、文件尾和 SHA-256 只能辅助识别误选或损坏。请从可信提交获取对应板型的包，并预先准备有线恢复方式。[分区与升级说明](docs/build.md#flash-分区)
- 涉及供电或充电异常时，停止佩戴和充电，按[首件验收要求](hardware/pcb/v0.0.6/README.md#定版前验收)进行台架复核。
- 日常 Android CI 使用调试签名，GitHub 中手动构建的 iOS 检查包不签名。[iOS 内测](docs/releases.md#ios-testflight)由 Xcode Cloud 管理签名和上传。维护者应保护 `master` 和 `ios-testflight-*` 标签的写权限，审查云端构建脚本。[Android 正式签名](docs/android-signing.md)只在 `master` 自动或手动打包成功后的签名作业中读取 `android-release` 环境的 Secrets。请勿将密钥、密码或 Base64 内容写入仓库、普通变量、日志或构建产物。
