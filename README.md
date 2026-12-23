# ListViewKit IM & Sticky Section Demo

基于 [Lakr233/ListViewKit](https://github.com/Lakr233/ListViewKit)（纯 `UIScrollView` + Fenwick Tree 树状数组虚拟化列表）构建的 iOS Demo。

## 包含 3 个演示页面

### 1. IM 分页聊天 (`IMChatViewController`)
- **20,000 条模拟消息库**：支持初始加载 500 条，右上角菜单可一键压测 5,000 / 10,000 条秒开。
- **双模式下拉加载历史（零闪跳）**：
  - 原生 `UIRefreshControl` 手动下拉 + 滑近顶部自动静默分页加载；
  - 开启 `listView.maintainsVisibleContentPosition = true` + 多宽度精确高度缓存 `(id, width, revision)`，头部 `prepend` 历史消息后当前阅读位置纹丝不动。
- **AI 流式输出模拟**：点击底部 ✨ 按钮每 33ms 动态追加长文本并局部刷新高度，支持吸底跟随与翻看历史时锁锚点互不干扰。
- **实时 HUD**：顶部实时显示已加载条数、可见行范围与实际挂载的 `ListRowView` 数量（验证复用池生效）。

### 2. 分区 Header 悬停 & Pin (`StickySectionViewController`)
- **5,200+ 条联系人 × 26 字母分区 + 置顶区**。
- **通讯录级 Sticky Header 悬停**：通过 `layoutContent()` + `rectForRow(at:)` + 3 行 `clamp` 夹紧公式实现吸顶与被下一个分区头顺滑“顶走”效果。
- **顶部全局 Pin 固定栏 + 动态置顶**：点击任意行右侧图钉按钮可实时 Pin / 取消 Pin，带列表 Diff 动画；顶部 Pin 条支持点击快速定位。
- **右侧 A~Z 字母快速索引条**：支持拖动直达任意分区。

### 3. AutoLayout 自适配撑大 (`AutoLayoutFeedViewController`)
- **零手动算高（纯 Auto Layout Self-Sizing）**：注册 `ListRow` 时不传 `.height { ... }`，完全由 `ListViewKit` 内置隐藏原型视图 + `systemLayoutSizeFitting` 自动撑大。
- **2,000 条动态复杂卡片**：包含 `UIStackView` 标签行、可点击「展开全文/收起」的多行文本（配合 `invalidateLayout(forRowsWith:animated: true)` 动画重排）、以及无图 / 110pt / 164pt 动态约束媒资块。
- **最佳实践演示**：利用 `context.purpose == .measurement` 跳过测量期副作用，并在顶部 HUD 实时统计 `AL 测高次数`，直观验证回滚命中缓存零重复测算。

## 运行方式
双击 `ListViewKitIMDemo.xcodeproj`，选择 iOS Simulator 运行即可。
