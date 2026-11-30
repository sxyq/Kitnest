# 刘海工作区竞品结构化对比

> 访问日期：2026-11-29（Asia/Taipei）。本页只记录公开资料；未获得安装版独占操作时段，因此不把网页宣传当成本地体验。

## 1. 来源与版本

| 项目 | 官方入口 | 公开版本/日期 | 访问日期 | 证据类型 |
|---|---|---|---|---|
| NotchNook Classic | [官网](https://lo.cafe/notchnook/) · [官方更新记录](https://getnotchnook.com/whats-new) | 1.6.21（build 91），2026-11-27；macOS 14.6+，Apple silicon 与 Intel | 2026-11-29 | 官方产品页、官方更新记录 |
| NotchNook Pro | [官网](https://lo.cafe/notchnook/) · [Pro 更新记录](https://lo.cafe/changelog/) | 2.0.12（build 2081），2026-11-25；macOS 14.6+，Apple silicon | 2026-11-29 | 官方产品页、官方更新记录 |
| DynamicLake | [官网](https://www.dynamiclake.com/) · [官方更新记录](https://www.dynamiclake.com/changelog) | 2.2.2，2026-11（未列具体日）；官网首页列 macOS 14+、Apple silicon 与 Intel；2.0 公告日期为 2026-10-23，兼容字段为 macOS 14.1+ | 2026-11-29 | 官方产品页、官方更新记录、官方公告 |
| TopNotch | [官网](https://topnotch.app/) · [官方更新记录](https://topnotch.app/changes) · [官方更新订阅](https://updates.topnotch.app/appcast.xml) | 更新订阅最高版本为 1.3.2，发布时间为 2023-06-25 19:21:40 +0200；`sparkle:version` 与 `shortVersionString` 均为 1.3.2；macOS 11.0+ | 2026-11-29 | 官方产品页、官方更新记录、Sparkle 更新订阅 |

## 2. 能力与形态

| 维度 | NotchNook | DynamicLake | TopNotch | Kitnest 对照 |
|---|---|---|---|---|
| 核心定位 | 将刘海区域扩展为可交互工作区 | Dynamic Island 风格通知与实时活动 | 用黑色区域隐藏刘海，并提供圆角/壁纸装饰 | Kitnest 的 Island 是真实悬浮窗口与菜单栏工具，不是刘海遮罩 |
| 媒体 | Classic 有媒体控制；Pro 另列同步歌词 | 媒体、音乐队列与实时活动 | 非核心能力 | `NowPlayingController` 读取系统 MediaRemote；封面分流见 §4 |
| 通知/实时状态 | Pro 列出 Live Activities | 官方列出通知、实时活动及富媒体通知 | 非主功能 | Kitnest Island 承载媒体、监测与工具入口 |
| 文件/拖放 | Tray、剪贴板历史、AirDrop、文件转换 | DynaClip 文件托盘；Pro 插件可扩展 | 非主功能 | Kitnest TransferDock 提供 AirDrop、通用互传与投屏 |
| 日历/工具 | 日历会议入口、笔记、待办、计时器、AI agents | 插件、剪贴板、计时器、天气等 | 非主功能 | Kitnest 有 Calendar、AI、Toolbox 等独立模块 |
| 多屏/兼容性 | macOS 14.6+；Pro 为 Apple silicon，Classic 支持 Intel；官网称有/无刘海及外接屏可用 | 官网首页列 macOS 14+、Intel 与 Apple silicon；2.0 公告列 macOS 14.1+、多显示器 | macOS 11+；官网称支持多显示器与 Spaces | Kitnest 保留多屏定位与无刘海适配；安装版观察待授权 |
| 交互与动画 | 官方 Pro 演示可见媒体/歌词、文本面板、底部工具条及收回窄条 | 官方嵌入片段可见音乐卡片的进度和材质变化；2.0 公告另列 Full Lake、Glance、Live Activity、Sneak Peek | 官网图示遮罩、圆角和动态壁纸 | Kitnest 的弹簧曲线、延迟收起、切页和拖动可由源码核对 |

Kitnest 对照列描述完整版 main/性能分支；Lite 保留其已移除中转与投屏的功能边界。

## 3. 证据边界

### 已由公开资料支持

- NotchNook：官网区分 Pro/Classic；Classic 最新记录为 1.6.21 build 91（2026-11-27），缩小安装包并加入 Pro 交互演示；Pro 最新记录为 2.0.12 build 2081（2026-11-25）。Pro 2.0.10 记载双显示器选择可能引发高 CPU 与内存增长，2.0.7 记载修复显示器热插拔后残留刘海副本及降低 Pulse 部件的 CPU/内存，2.0.12 记载代理运行时额外 CPU 已降低。均为厂商发布说明，未给量化幅度或独立复测。
- DynamicLake：官网更新记录最新为 2.2.2（2026-11）；2.0 公告列多屏、插件、富媒体通知及四种内容呈现形式。2026-10-08 官方更新说明记载降低实时天气动画 CPU 使用量，未公布幅度或测量条件。
- TopNotch：遮挡刘海、圆角、动态壁纸、多显示器/Spaces 适配方向；官方更新订阅最高版本为 1.3.2，发布日期为 2023-06-25，最低 macOS 为 11.0。官方 1.3.2 记录修复 macOS 14 壁纸支持。

### 演示资料

- 2026-11-29 从两款产品官网 HTML 定位内嵌 MP4，各均匀抽取 9 帧并阅读。片段未标注 App 版本，证据类型记录为「官方演示抽帧」。

| 产品 / 官方媒体来源 | 文件时长 / 分辨率 | 抽帧可见内容 |
|---|---|---|
| NotchNook Pro：[官网嵌入片段](https://lo.cafe/assets/products/notchnook-pro-20261104-sm.mp4) | 27.467s / 960×432 | 黑色面板贴屏幕顶边居中；媒体页左侧为封面和控制，右侧显示歌词；下方有图标工具条，随后出现文本面板并收回窄条 |
| DynamicLake：[官网嵌入片段](https://framerusercontent.com/assets/9G61mR6YT5UrfWKAPeqtjuJ4X9w.mp4) | 3.000s / 1040×672 | 同一音乐卡片内有封面、曲名、进度、上一首/播放暂停/下一首及设备入口；片段展示进度位置及背景透明度变化 |

- NotchNook 第三方候选：[The Verge 介绍](https://www.youtube.com/watch?v=PNvOX3yPOMI)、[早期演示](https://www.youtube.com/watch?v=Uk_v4EYwt6w)；仅有页面元数据记录。
- DynamicLake：[官方 2.0 公告](https://www.dynamiclake.com/blog/dynamiclake-2.0---dynamic-island-for-mac)记录功能；[第三方视频候选](https://www.youtube.com/watch?v=S_18DQFhoME)的频道归属及内容仍待阅读。
- TopNotch 官方页提供产品图与能力说明，未发现官方演示视频；[第三方合集](https://www.youtube.com/watch?v=Wdl3UmSWZWs)提及 TopNotch，本轮未逐帧观看。

### 尚未取得

- DynamicLake 2.2.2 的具体发布日期，以及三款产品安装版构建信息与本地运行结果。
- 三款产品的逐步操作、动画时长、帧率、内存曲线、CPU 曲线及资源释放行为。

## 4. 两类性能关注点的归属

公开资料能支持以下具体记录，不能据此推断当前运行版本存在同类问题：

- **NotchNook**：官方 1.6.16（2026-10-31）更新说明称修复动态视频播放器在打开/关闭壁纸或更新记录页时的内存泄漏；这是已发布的历史修复说明，未给内存曲线或 1.6.21 复测结果。未发现专辑封面重复解码次数的官方记录。
- **DynamicLake**：官方 2026-10-08 更新说明称降低实时天气动画 CPU 使用量，未公布幅度或测量条件；官方 1.5.5.2（2025-04-06）更新说明曾修复 Apple Music 专辑封面无法载入，未提及重复处理。
- **TopNotch**：官网描述动态桌布、多显示器/Spaces 和后台桌布变化监测，未公开动画资源释放或封面处理细节。

上述条目均为厂商更新说明，非独立复测。当前没有三款产品的源码、持续运行内存数据或封面解码计数可作横向比较。

Kitnest 的本地源码证据如下：

| 关注点 | 当前证据 | 结论 |
|---|---|---|
| 持续动画资源读取 | `Features/FloatingBall/DesktopPetView.swift`：旧路径每 0.3 秒以 `NSImage(contentsOfFile:)` 读取自定义 PNG；当前已改为 path+mtime 缓存，动画仍由 `TimelineView` 约 3 fps 驱动 | Kitnest 自有已修复项，不是竞品问题证据 |
| 专辑封面重复处理 | `Features/Audio/NowPlayingController.swift`：封面已加载或 URL 任务在途时 `refresh()` 只取元数据；`send(_:)` 的上一首 5 / 下一首 4 带图，播放/暂停及 `seek(to:)` 不主动带图；每次响应识别曲目和地址变化，缺图时重读 | 同曲且同地址才沿用旧 data；换曲与地址变化补读新封面 |
| 封面 URL 生命周期 | `loadArtwork(_:)` 取消旧任务，按代际清理句柄，支持文件 URL/网络 URL，失败后允许同曲目再次尝试 | 源码证据已具备；真实播放器切换仍需独占交互时段 |

## 5. 对 Kitnest 的可执行结论

1. **形态层**：NotchNook 与 DynamicLake 可作为刘海动态工作区参考；TopNotch 只适合作为刘海遮罩与多屏兼容参考。
2. **功能层**：NotchNook 的 Tray/歌词/提词器、DynamicLake 的实时活动/通知组织方式值得记录；不据此新增 Kitnest 功能。
3. **性能层**：竞品公开资料不足以支持资源释放或封面处理的横向结论；Kitnest 只沿本地源码和既有同版本测量继续优化。
4. **实机层**：待获得独占交互时段后，按同一台 Mac、同一显示器配置、同一媒体和同一操作序列记录版本、布局、动画、CPU、内存与封面请求次数。

## 6. 来源清单

- NotchNook 官方产品页：<https://lo.cafe/notchnook/>（访问日期：2026-11-29）
- NotchNook 官方更新记录：<https://getnotchnook.com/whats-new>（访问日期：2026-11-29）
- NotchNook Pro 官方更新记录：<https://lo.cafe/changelog/>（访问日期：2026-11-29）
- DynamicLake 官方产品页：<https://www.dynamiclake.com/>（访问日期：2026-11-29）
- DynamicLake 官方更新记录：<https://www.dynamiclake.com/changelog>（访问日期：2026-11-29）
- DynamicLake 2.0 官方公告：<https://www.dynamiclake.com/blog/dynamiclake-2.0---dynamic-island-for-mac>（访问日期：2026-11-29）
- DynamicLake 2026-10 更新说明：<https://www.dynamiclake.com/blog/a-fresh-look-at-dynamiclake-new-dynaglance-dynaclip-and-more>（访问日期：2026-11-29）
- TopNotch 官方产品页：<https://topnotch.app/>（访问日期：2026-11-29）
- TopNotch 官方更新记录：<https://topnotch.app/changes>（访问日期：2026-11-29）
- TopNotch 官方 Sparkle 更新订阅：<https://updates.topnotch.app/appcast.xml>（访问日期：2026-11-29；版本与发布日期读取 XML 字段）
- 两段官网内嵌视频及第三方候选见 §3，分别标注抽帧观察和页面元数据
- Kitnest 本地源码：`apps/FrsetNext/Sources/Features/Audio/NowPlayingController.swift`、`apps/FrsetNext/Sources/Features/FloatingBall/DesktopPetView.swift`

## 7. Boring Notch、NotchDrop 与 Alcove 补充

访问日期：2026-11-29。Boring Notch 与 NotchDrop 使用维护者仓库的 README；版本日期另取 GitHub 发布元数据，Alcove 使用官网功能页。

| 产品 / 明确来源 | 公开功能与交互 | 版本或资料日期 | Kitnest 后续对照点 |
|---|---|---|---|
| Boring Notch：[TheBoredTeam/boring.notch](https://github.com/TheBoredTeam/boring.notch) · [发布列表](https://github.com/TheBoredTeam/boring.notch/releases) | 悬停展开；媒体、日历、提醒事项、带 AirDrop 的 Shelf，以及音量/亮度/键盘背光 HUD；README 将自定义布局、锁屏组件、扩展系统列为规划项 | 正式版 v2.7.3，2025-11-24 08:07:43 UTC；预览版 v2.8-rc.2，2026-10-10 02:37:35 UTC；另有 nightly。README 的运行要求为 macOS 14+，构建要求另列 macOS 15.6+ / Xcode 26+ | 悬停进入与退出、文件拖放结束后的保留方式、HUD 与常驻工作区的切换 |
| NotchDrop（Lakr233）：[维护者仓库](https://github.com/Lakr233/NotchDrop) | 将文件拖入刘海；直接打开 AirDrop；文件默认保存一天且可配置；点击打开，按住 Option 点击删除 | main README，访问日期 2026-11-29；本行以仓库作者限定研究对象 | 文件拖入、拖出、打开和删除的完整路径，以及与菜单栏管理工具并用时的入口 |
| Alcove：[官方产品页](https://tryalcove.com/) | 官网列出通知、Live Activities、滑动手势、可定制 HUD、锁屏组件与过渡动画 | 官网功能页未标示版本号 | 临时通知和 HUD 的进入/退出、手势切换，以及恢复工作区内容的位置 |

Boring Notch 仓库标示 GPL-3.0，NotchDrop 仓库标示 MIT。上述功能来自官方描述；后续同机观察记录触发方式、内容时序、拖放结束、全屏和显示器切换，具体动画与资源数据留待独占交互时段。

补充来源：

- Boring Notch README：<https://github.com/TheBoredTeam/boring.notch#readme>
- Boring Notch 发布元数据：<https://api.github.com/repos/TheBoredTeam/boring.notch/releases?per_page=5>（分别读取 `prerelease`、`tag_name` 与 `published_at`，访问日期：2026-11-29）
- NotchDrop README：<https://github.com/Lakr233/NotchDrop#readme>
- Alcove 官方产品页：<https://tryalcove.com/>

### 7.1 NotchDrop 源码中的交互时序

2026-11-29 读取维护者仓库 `main` 分支的官方源码归档，获取方式为 GitHub archive。以下记录源码声明与调用顺序；安装版的动画观感、交互耗时及资源数据仍待独占时段观察。

| 对照点 | NotchDrop 当前源码 | Kitnest 性能工作区当前源码 |
|---|---|---|
| 指针悬停与焦点 | `NotchViewModel+Events.setupCancellables` 在指针进入硬件刘海热区时，将 closed 切为 popping，离开恢复 closed；`NotchView.notchSize` 的 popping 高度为硬件刘海高度加4pt。点击及拖入调用 `notchOpen`，其中统一执行 `NSApp.activate` | `IslandController.updatePointer` 按 `hoverEnabled`、`hoverDelay` 排可取消的展开任务；普通悬停调用 `expand(takeFocus:false)`，只抬窗，明确点击等入口才请求键盘焦点 |
| 拖入唤起 | `NotchView.dragDetector` 的范围在主体宽、高上各增加32pt；`.onDrop(.data)` 的目标状态变为 true 且当前 closed 时，直接 `notchOpen(.drag)` 并发出触感。文件实际由 `TrayView` 的落点转交后台 `TrayDrop.load` | 岛通过 `.leftMouseDragged → updatePointer` 进入现有悬停链；展开后中转工具页的 `.onDrop(.fileURL)` 走 `TransferDockContent.urls → handleLocalDrop → local.add`。外部拖动与普通指针共用当前悬停偏好和延时 |
| 离开与收起 | 普通悬停只改变 closed/popping；opened 态由点外或再次点击硬件刘海收起。拖放目标离开时，另读实际指针，只有落在展开矩形外才收起；closed 状态稳定0.5秒后降低外壳可见度 | `updatePointer` 在指针离开后按 `collapseDelay` 排收起任务；明确打开、鼠标按下保护、编辑、菜单和预览区域参与判定，`endInteraction` 释放普通点击保护后重新判定 |
| 常规动效声明 | `vm.animation` 共用 `interactiveSpring(duration:0.5, extraBounce:0.25, blendDuration:0.125)`；外壳状态与正文过渡都引用该值 | 外壳展开为 `spring(response:0.42, dampingFraction:0.80)`，收起为 `smooth(duration:0.30)`；正文延后80ms再淡入220ms，收起淡出120ms。上述字段分别保留 duration 与 response 各自的含义 |
| 文件拖出 | `DropItemView.draggable(item)` 使用 `DropItem.transferRepresentation`，导出时把暂存文件再复制到本次临时目录，然后返回 `SentTransferredFile` | `IslandFileDragView.mouseDragged` 以现有 URL 建立 `NSDraggingItem`；结束回调解除交互保护，并区分取消与结束反馈。该拖出方法内没有再次复制文件 |
| 外部操作交接 | 文件点击先 `notchClose`，固定0.5秒后交给 `NSWorkspace.open`；分享落点在0.25秒后发起收起，文件准备完成后再延后0.5秒开始分享 | `performOutside` 将操作存入 `afterCollapse`；`surfaceDidChange` 收到目标收起尺寸后，再交接给外部操作，关联当前外壳几何完成状态 |

本轮保留 Kitnest 的悬停焦点策略、按外壳回收完成交接及现有 URL 拖出路径。拖动相关的源码改动位于悬浮精灵：`FloatingBallController.dragOffset` 改用 `@Published`，将开始与结束拖动及时传给静态单帧/动画时钟分支；定向类型编译已通过，实际视觉结果待实测。

源码来源：

- [NotchDrop 状态与动画参数](https://github.com/Lakr233/NotchDrop/blob/main/NotchDrop/NotchViewModel.swift)、[指针与点击事件](https://github.com/Lakr233/NotchDrop/blob/main/NotchDrop/NotchViewModel%2BEvents.swift)、[外壳与拖入探测](https://github.com/Lakr233/NotchDrop/blob/main/NotchDrop/NotchView.swift)
- [文件落点](https://github.com/Lakr233/NotchDrop/blob/main/NotchDrop/TrayDrop%2BView.swift)、[后台入库](https://github.com/Lakr233/NotchDrop/blob/main/NotchDrop/TrayDrop.swift)、[提供方文件读取](https://github.com/Lakr233/NotchDrop/blob/main/NotchDrop/Ext%2BFileProvider.swift)
- [文件导出](https://github.com/Lakr233/NotchDrop/blob/main/NotchDrop/TrayDrop%2BDropItem.swift)、[点击与拖出入口](https://github.com/Lakr233/NotchDrop/blob/main/NotchDrop/TrayDrop%2BDropItemView.swift)、[分享交接](https://github.com/Lakr233/NotchDrop/blob/main/NotchDrop/Share%2BView.swift)
- Kitnest：`Features/Island/IslandController.swift`、`IslandFileDrag.swift`、`Features/TransferDock/UI/TransferDockView.swift`、`Features/FloatingBall/FloatingBallController.swift` 与 `DesktopPetView.swift`。

## 8. 压缩工具材料定位

现有材料为[ArcZip 1.2.5 UI逆向与增量对齐报告](../ArcZip/ArcZip-1.2.5-UI逆向与增量对齐报告.md)，日期2026-11-22；样本`ArcZip-1.2.5-384.dmg`，包标识`com.maczhang.ArcZip`，版本1.2.5（384）。「AIC ZIP」对应的文件名、样本名或包标识仍缺。
