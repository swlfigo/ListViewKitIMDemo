# ListViewKit IM & Sticky Section Demo

基于 [Lakr233/ListViewKit](https://github.com/Lakr233/ListViewKit)（纯 `UIScrollView` + Fenwick Tree 树状数组虚拟化列表）构建的 iOS Demo。

## 包含 3 个演示页面

### 1. IM 分页聊天 (`IMChatViewController`) — 下拉大批量头插历史 & 保持原位
- **20,000 条模拟消息库**：默认加载最新 80 条（方便一滑就到顶测试下拉），右上角菜单可切换每次下拉插入 **300 / 1,000 条**，或一键灌入 **5,000 / 10,000 条** 压测。
- **下拉大批量头插零闪跳（`PullToLoadHistoryControl`）**：
  - 滑到最顶部继续下拉 → 圆形进度环展开 + 触觉反馈 → 松手顶部悬停 loading → 数据到达后同一帧无动画复位 inset 并一次性将 **300 / 1,000 条**历史数据插入数组头部；
  - 借助 `listView.maintainsVisibleContentPosition = true` + 多宽度精确高度缓存，原顶部消息（如 `#19921`）原地锁死、零回顶、零闪跳，新插入的历史消息全部排在其上方。
- **悬浮日期胶囊 & AI 流式输出**：滚动时自动显示日期胶囊并在停止 1.2s 后淡出；底部 ✨ 按钮支持 33ms 流式吐字测试。

### 2. 分区 Header 悬停 & Pin (`StickySectionViewController`)
- **5,200+ 条联系人 × 26 字母分区 + 置顶区**。
- **通讯录级 Sticky Header 悬停**：通过 `layoutContent()` + `rectForRow(at:)` + 3 行 `clamp` 夹紧公式实现吸顶与被下一个分区头顺滑“顶走”效果。
- **顶部全局 Pin 固定栏 + 动态置顶**：点击任意行右侧图钉按钮可实时 Pin / 取消 Pin，带列表 Diff 动画；顶部 Pin 条支持点击快速定位。
- **右侧 A~Z 字母快速索引条**：支持拖动直达任意分区。

### 3. AutoLayout 自适配撑大 (`AutoLayoutFeedViewController`) — 同款下拉大批量头插
- **零手动算高（纯 Auto Layout Self-Sizing）**：注册 `ListRow` 时不传 `.height { ... }`，完全由 `ListViewKit` 内置隐藏原型视图 + `systemLayoutSizeFitting` 自动撑大。
- **同款下拉大批量加载历史**：同样接入 `PullToLoadHistoryControl` + `maintainsVisibleContentPosition = true`，下拉松手一次将 **300 / 1,000 条** 纯 Auto Layout 卡片插入头部，验证不手算高度时依然稳锁原位不闪跳。
- **展开动画与缓存观测**：支持点击「展开全文/收起」动画重排，顶部 HUD 实时展示 `AL 测高次数`，直观验证回滚命中缓存零重复解约束。

## 运行方式
双击 `ListViewKitIMDemo.xcodeproj`，选择 iOS Simulator 运行即可。
