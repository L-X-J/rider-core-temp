# 仓库协作指引

开始生成或修改代码前先阅读 [AGENT.md](AGENT.md)，遵守其中的项目架构和版本约束。

处理 OpenCoreBodyTemp（Rider CoreTemp）的原理图或 PCB（包括新画、改版、排版、评审、同步）前，必须先读[原理图规范](hardware/SCHEMATIC_RULES.md)、[PCB 工程设计与评审规范](hardware/PCB_RULES.md)和[硬件协作规则](hardware/README.md#eda-协作)。只以 Kay Team 的 Rider CoreTemp 全在线工程为准；目标文档未确认时不要修改，也不要回退到旧本地工程。PCB 必须按 G0–G5 关口推进，先核对实际器件和工艺、完成分区布局和关键电流回路评审，再布线。DRC 通过不等于设计合格。交付时使用 PCB 规范 R01–R12 评审表，记录图板网表/DRC、关键回流、DFM/制造文件以及未验证项；未过放行关口不得称可定版或下单。
