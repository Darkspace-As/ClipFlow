# 下一次接手入口 · 2026-12-25

在正式仓库 Darkspace-As/ClipFlow 的 `refactor/clipflow-liquid-glass` 继续。起点是 `origin/codex/clipflow-ios-foundation` 的 `953d224d5ca02f08e979c3f89e0a5d6bf57882f3`，工作区与唯一 worktree 原本干净，未发现 AGENTS.md。main 当时仅有 README。没有从 main 另起项目，没有重置分支或改动工作流。起点的旧候选 IPA 不包含新界面。

## 已有实现与替换

|提交|变更与复用|
|---|---|
|0777673|保存本次消息中的 F01–F18 和关键行为编号。尚无完整交接文件和原图。|
|3c5f6b5|保留快照、可编辑侧文件和收件箱。加入旧数据兼容、去重、阅读、可恢复规则及备份核心。|
|0b9fc78|并行变更冲突、情景优先级、文件副本、组件投影。|
|2f62bf6|移除原 SectionName 四页切换、旧单列表 Shelf 和旧设置实现。统一导航和详情状态，替换阅读器，保留 Preview、平台补采、评论、115 队列和系统分享逻辑。增加 WidgetKit 目标和本地 IPA 校验要求。|
|faa2009|归档 v2、v1 兼容、手动重新解析、同图候选、URL 与系统控制入口。|
|979d44b|笔记发送预览和回执，工程结构检查。|

没有引入新第三方依赖。主界面从 App/Navigation.swift 开始，Store 在 App/ClipFlowApp.swift。收录到 Library.prepare，确认后调用 Store.savePreview，再在 Library.save 内按收件时的策略生成或复用快照。Catalog 控制列表、索引和可共享范围。个人修改由 Library.updatePersonal 在 actor 内读取最新值再写回。规则和整库恢复分别保留恢复点，规则不在重新采集旧条目时自动重套。

## 数据保护

- 保持原 Bundle ID、App Group、沙盒位置和签名关系。升级前先制作可独立读取的旧库副本，并使用独立资料区试恢复。更换标识会切换资料区，不能据此判定原资料丢失。
- 不做批量改库。缺少的新字段按可选值读，旧快照的首次与最近时间只在内存推导。首次有意修改写 Personal。已编辑正文指向旧快照；重新采集保留个人资料。同一 ID 的不同内容拒绝恢复覆盖。回收站确认永久删除只影响本机。
- v1 仍能恢复。v2 新增 personal.md，旧二进制不能读取 v2 单条归档。回退代码请在另一工作目录使用基线和升级前的库，保留新库及整库备份，不要用旧程序原地覆盖新资料。备份边界见[格式](../ARCHIVE_FORMAT.md)。

## 接手顺序

1. 先检查本分支、远端和其他工作区。两份工作流目前只匹配原开发分支的 push 和手工触发，本轮不允许触发远端 CI。继续改动前重新核对。禁止向旧分支代推或自动开 PR。
2. 按[验证步骤](VALIDATION.md)在 Mac 做真实 Apple 类型检查、构建及模拟器 UI 测试，优先处理 SwiftUI、双目标 OpenIntent、Widget 及第三份签名。随后在两种设备跑离线恢复和分享权限矩阵，保存实际截图。当前没有新版二进制或实机证据。
3. 收到独立执行文件、224 条完整编号规格、原始 CSV 和 75 张参考图后，在 [PRODUCT_SPEC](PRODUCT_SPEC.md) 和 [SCREEN_TRACEABILITY](SCREEN_TRACEABILITY.csv) 保留原编号与原标注。按[状态表](STATUS.md)逐项补证，不从域编号推断图号。
4. 继续补相册真实样本、真实评论分页、分屏与手势冲突、独立播放器与规则扩展、Focus、标签实体、布局记忆和 iCloud 分层同步。115 按[接入说明](../STORAGE_115.md)验证，Notion、flomo、飞书和微信读书分别核对账号、权限及 API 可用性。
