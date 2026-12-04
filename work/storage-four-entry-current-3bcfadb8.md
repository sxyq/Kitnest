# 存储四入口当前源码与消费者补证

日期：2026-12-04（Asia/Taipei）。工作树：`/Volumes/Lexar/Project/kitnest-performance`，main。

原包：`work/storage-window-lifecycle-8daf1e6f.md`。原阅读树`8daf1e6f6c12d09926a8b63b7bd3dae73f1e22d7`保留。本轮实际初读树`3bcfadb875ef7a3dc287b93840db8701fcf667b9`，逐个文件相对原包实际文件版diff均为空，当前Storage工作区diff也为空。没有新源码缺陷需要修改，本轮不新标FIXED。连续曲面、液态挤压/回弹、触控板行为沿现有实现。

本包补足原表精确键、四项消费者及后台生命周期含义；原包原段不改，共享CSV/模块文档/Git由27整合。本轮新增源码差异：+0/-0。

## 实际文件阅读版

所有源码相对`apps/FrsetNext/Sources/Features/Monitor/Storage/`。

| 文件 | 本轮核得实际文件提交 | 与原包关系 |
| --- | --- | --- |
| DiskIndex.swift | c41755c3fbe6678f7e617f0b247e62073e6d98df | 文件内容未变 |
| StorageManagerWindow.swift | e10eb4eec0d7a62d476c69c81fd4ea0a3064bc56 | 文件内容未变 |
| StorageTreemap.swift | e10eb4eec0d7a62d476c69c81fd4ea0a3064bc56 | 文件内容未变 |
| StorageVoronoi.swift | e10eb4eec0d7a62d476c69c81fd4ea0a3064bc56 | 原算法完整证据复用，本轮不再读算法实现 |

已沿原规则/技能执行；Storage下未发现额外AGENTS。使用已有CodeGraph query定位DiskLayoutStore/navigationReference，原文件与实际调用为依据，不重建索引。

## 一、关窗与后台收尾

完整入口：`StorageManagerWindowController.windowWillClose(_ notification: Notification)` 54–58，先post.storageWindowWillClose，后suspend/unload。对应重开`show(autoScan:drill:openAgent:)` 60–90先resume，73发布DidShow；普通打开通过root的onAppear/DidShow调用loadIfNeeded，不自动扫描。

`StorageManagerRootView.body`完整508–611：555–559的WillClose消费者把isWindowVisible置false、directoryHistory/detailNode换为navigationReference。可见性分支移除GeometryReader/地图内容；574–575收到indexRevision后调用的handleIndexRevisionChange在455–456先判断可见性。549–553重开后才恢复索引/导航。

必须替换原说明中“unload沿扫描取消退场”的含义：**关窗不调用cancelScan**。这是现有注释744前所说明的“先让已接受的扫描/删除收尾”规则，本轮保持。实际函数为：

```swift
    func unload() {
        loaded = false
        queue.async { [weak self] in
            DispatchQueue.main.async {
                guard let self, !self.loaded else { return }
                let retired = self.currentState()
                // 沿用 setter 同步释放镜像、候选和目录摘要，并使旧加载结果过期。
                self.snapshot = nil
                self.queue.async { withExtendedLifetime(retired) {} }
            }
        }
    }
```

完整读到：DiskIndexScanner.scan 441–481把walk与completion放在同一个传入串行queue；DiskIndexStore.rescan 832–864在该队列处理扫描/缓存写入后投递主线程完成。unload先排到既有diskindex队列后，再发主线程清快照；已开始工作可先完成，它不是立即取消/立即降驻留的实现。快速重开loaded已恢复true时748跳过清空，保留原复用行为。

显式取消出口仍为`DiskIndexStore.cancelScan()` 866–872：推进scanToken，scanner.cancel并清scanner/isScanning/progressText。`DiskIndexScanner.cancel()` 438经431–436的原锁保护标志停止walk。调用者是scope.didSet 682–690以及root的Esc 589–590、原取消按钮1332；本轮不将关窗变成显式取消。

缓存装载完整`reloadFromCache(autoScanIfMissing:)` 757–779：按scope/revision复用同一次cacheLoad；主线程773–774核对scope、indexRevision和isScanning，再发布snapshot。这里没有loaded判断，不能描述为“隐藏时绝不发布”；同串行队列中的unload安排后续清理。已经解码的snap沿769的defer交回队列结束持有。保留本来的快速关开复用与已接受工作收尾。

## 二、GeometryReader布局反馈

完整根body 508–611的GeometryReader只在isWindowVisible内；HeaderHeightMeter.body 318–322输出实际header高度，HeaderHeightKey.reduce 312–314取max。

完整header 615–681按文字、授权提示和工具栏内在高度布局；522–524使用fixedSize(vertical:true)再挂测量背景，header自身不读取headerHeight去设高。反馈写回点529–532要求isWindowVisible、measured>1、与当前高度差>0.5，关窗0高度与小数抖动不进入同一写回。

headerHeight在StorageBodyLayout中只参与主体/曲面几何；bodyColumns 490–506用它设清单与地图列可用高度并向下留出顶带。rightPane完整944–1098把同一layout.geometry交StorageTreemap、StorageSwipeRegion及最终clipShape。源实现没有本轮需要改写的高度回写；实际授权提示增减/连续缩放是否稳定仍待实机。

## 三、命中计算与原交互

`StorageSwipeRegion.updateNSView(_:context:)` 161–167更新原SwipeView，不重建。hitTop/geometry各自didSet 179–184只在值变化时令hitBounds失效。

完整`SwipeView.refreshHitPathIfNeeded()` 220–230仅在正尺寸且bounds或geometry改变时构造命中路径：StorageMapShape的共享轮廓与排除顶部芯片行的canvas求交。完整installSwipeMonitor 238–298在每次scrollWheel先复用/必要时刷新路径，250把窗口坐标convert到本视图；仅手势开始阶段251判断是否在命中区。窗口可见性、event.window、momentumPhase、轴判定及一次手势一层的原条件不动；viewDidMoveToWindow 208–215移除旧monitor再按窗口安装，deinit 300–302移除monitor。

完整StorageTreemap.body 611–717把真实鼠标位置量化到0.5pt；同点且活跃680直接返回，681–685通过共享StorageMapShape路径与tile.frame/hitPath定位；687–688只在point/id/active变化时写状态。原tileView的命中入口719–744使用localHitPath；绘制压力场和按钮命中职责分开，未改挤压/回弹。

路径缓存完整StorageShapeCache.path两个重载512–526及cached 528–546，以canvas/surfaceTop/crestLeft/sweepEnd/tile/rect/top为键，容量24；锁外build，回锁后二次读取复用并发已生成结果。StorageMapShape.path/rawPath 470–490复用同一曲面和坐标映射。缓存存Path/几何，不存DiskNode或索引快照。布局及路径实际CPU成本/Path.contains堆栈是否仍在原现场复现，保持待量测。

同时补准旧“延迟工作项”表述：当前真实鼠标hover为同步状态更新，未使用DispatchWorkItem。`startScriptedHoverIfNeeded(tiles:)` 597–609仅原probe启用时把tiles捕获到演示onUpdate；StorageHoverScript.start 833–857创建main run loop Timer。其stop 859–862 invalidate并nil Timer；DiskLayoutStore.suspend 200与treemap.onDisappear 702都会stop。不要把演示Timer与真实鼠标路径混为同一任务。

## 四、快照、导航及布局结果释放

### 导航持有

root原@Stored directoryHistory（334）、detailNode（342）随单例窗口存活，所以关窗需裁剪它们。完整navigationReference 1142–1147给真实目录清children，聚合目录递归保留成员身份，并对每个引用清foldedCategorySummary：

```swift
    private func navigationReference(_ node: DiskNode) -> DiskNode {
        var reference = node
        reference.children = node.isAggregate ? node.children.map(navigationReference) : []
        reference.foldedCategorySummary = nil
        return reference
    }
```

DiskNode 26–70为值结构，children是数组，foldedCategorySummary是[DiskDataCategory]?；DiskDataCategory 204–207中的pathBytes为[DiskDataPath]?。清children与foldedCategorySummary同时处理目录子树与逐路径分类数据，不仅裁剪一层children。多个值/数组引用不按个数当成独立整树副本。

重开完整handleIndexRevisionChange 455–474按当前snapshot刷新导航和detail；refreshedNavigationNode完整1150–1169对真实目录按path取当前树，对disk-files与展示聚合沿原成员更新。不为了减持图块删除返回/前进历史或改变聚合语义。

### 索引快照与派生缓存

完整snapshot.didSet 664–674调用invalidateCandidates，清largestDirectoryCache，推进indexRevision，并在stateLock内同步mirroredSnapshot/mirroredRevision。currentState 707–711成对加锁取镜像。unload最终snapshot=nil时走同一出口；candidateCache/目录摘要与镜像不会绕过此setter留下本方快照引用。invalidateCandidates完整924–927，candidates完整930–961及largestDirectories完整964–979都已读取。

retired持有旧snapshot/revision，最终交回diskindex队列结束其持有；扫描/删除/解码闭包仍可在它们完成前保留所需值。代码出口与实际内存回落时间分开记录；本包不将快照多个字段引用计为多个分配副本，也不从累计磁盘写入或源码推算约2GB事件原因。

### 后台布局

DiskLayoutStore为@MainActor，resume完整195，suspend完整198–209：isActive=false、stop演示、取出cache/lastByNode/pending作为retired，清当前缓存/顺序/待算请求并推进generation，retired交回原布局队列。active不立即置nil、不增建队列，等原在算任务完成。

完整layout 211–245只在活动且尺寸有效时请求；连续变化沿active+单pending合并。完整startLayout 247–273在原串行队列生成made，再主线程核对/处理pending；无后继请求时必须isActive且generation==requestGeneration才storeLayout。旧made通过260的defer再交回原队列结束持有。新窗口已resume且产生pending时按新请求启动，旧made不进入新布局。完整storeLayout 275–288沿原容量6/lastByNode容量24管理缓存。没有新增取消机制或另一路调度。

## 原表精确键与状态

共39个已有执行体/访问器消费者键及6个状态/持有键。共同字段：module=Monitor，feature_id=STORAGE，doc_path=docs/20-源码实现/Features/Monitor/Storage/模块说明.md。file列前缀均为Features/Monitor/Storage/；由此与各行owner/kind/name/signature组成原完整键。has/property/accessors及声明行+原lines照原CSV保留，原reviewed_revision含历史非提交标记时也不替换为当前HEAD。

| file | owner | kind | name | signature | has_body/property_kind/accessors | line+lines | 原review_status | 原reviewed_revision |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| DiskIndex.swift | DiskIndexScanner | func | cancel | `func cancel()` | 1/—/— | 438+1 | REVIEWED_OK | `70030300` |
| DiskIndex.swift | DiskIndexScanner | func | scan | `func scan(scope: DiskScanScope, queue: DispatchQueue, progress: @escaping (Int, String) -> Void, completion: @escaping (DiskIndexSnapshot?) -> Void)` | 1/—/— | 441+41 | REVIEWED_OK | `70030300` |
| DiskIndex.swift | DiskIndexStore | func | currentState | `private func currentState() -> (snapshot: DiskIndexSnapshot?, revision: Int)` | 1/—/— | 707+5 | REVIEWED_OK | `c7e2f9e0+wt` |
| DiskIndex.swift | DiskIndexStore | func | loadIfNeeded | `func loadIfNeeded()` | 1/—/— | 725+17 | REVIEWED_OK | `70030300` |
| DiskIndex.swift | DiskIndexStore | func | unload | `func unload()` | 1/—/— | 744+12 | REVIEWED_OK | `4f503349` |
| DiskIndex.swift | DiskIndexStore | func | reloadFromCache | `func reloadFromCache(autoScanIfMissing: Bool = false)` | 1/—/— | 757+23 | REVIEWED_OK | `70030300` |
| DiskIndex.swift | DiskIndexStore | func | rescan | `func rescan()` | 1/—/— | 832+33 | FIXED | `20261125` |
| DiskIndex.swift | DiskIndexStore | func | cancelScan | `func cancelScan()` | 1/—/— | 866+7 | REVIEWED_OK | `70030300` |
| DiskIndex.swift | DiskIndexStore | func | invalidateCandidates | `private func invalidateCandidates()` | 1/—/— | 924+4 | REVIEWED_OK | `70030300` |
| DiskIndex.swift | DiskIndexStore | func | candidates | `func candidates() -> [CleanupCandidate]` | 1/—/— | 930+32 | REVIEWED_OK | `70030300` |
| DiskIndex.swift | DiskIndexStore | func | largestDirectories | `func largestDirectories() -> [DiskNode]` | 1/—/— | 964+16 | REVIEWED_OK | `70030300` |
| StorageManagerWindow.swift | StorageManagerWindowController | func | windowWillClose | `public func windowWillClose(_ notification: Notification)` | 1/—/— | 54+5 | REVIEWED_OK | `4f503349` |
| StorageManagerWindow.swift | StorageManagerWindowController | func | show | `public func show(autoScan: Bool = false, drill: String? = nil, openAgent: Bool = false)` | 1/—/— | 60+31 | REVIEWED_OK | `70030300` |
| StorageManagerWindow.swift | StorageSwipeRegion | func | makeNSView | `func makeNSView(context: Context) -> SwipeView` | 1/—/— | 157+3 | REVIEWED_OK | `49cd59ed` |
| StorageManagerWindow.swift | StorageSwipeRegion | func | updateNSView | `func updateNSView(_ nsView: SwipeView, context: Context)` | 1/—/— | 161+7 | FIXED | `修正：几何失效` |
| StorageManagerWindow.swift | SwipeView | func | viewDidMoveToWindow | `override func viewDidMoveToWindow()` | 1/—/— | 208+8 | REVIEWED_OK | `49cd59ed` |
| StorageManagerWindow.swift | SwipeView | func | refreshHitPathIfNeeded | `func refreshHitPathIfNeeded()` | 1/—/— | 220+11 | FIXED | `优化：命中缓存` |
| StorageManagerWindow.swift | SwipeView | func | installSwipeMonitor | `private func installSwipeMonitor()` | 1/—/— | 238+61 | REVIEWED_OK | `49cd59ed` |
| StorageManagerWindow.swift | HeaderHeightKey | func | reduce | `static func reduce(value: inout CGFloat, nextValue: () -> CGFloat)` | 1/—/— | 312+3 | REVIEWED_OK | `49cd59ed` |
| StorageManagerWindow.swift | HeaderHeightMeter | var | body | `var body: some View` | 1/computed/get | 318+5 | REVIEWED_OK | `e10eb4eec0d7a62d476c69c81fd4ea0a3064bc56` |
| StorageManagerWindow.swift | StorageManagerRootView | func | handleIndexRevisionChange | `private func handleIndexRevisionChange()` | 1/—/— | 455+20 | REVIEWED_OK | `70030300` |
| StorageManagerWindow.swift | StorageManagerRootView | var | body | `var body: some View` | 1/computed/get | 508+104 | REVIEWED_OK | `e10eb4eec0d7a62d476c69c81fd4ea0a3064bc56` |
| StorageManagerWindow.swift | StorageManagerRootView | var | header | `private var header: some View` | 1/computed/get | 615+67 | NEEDS_MEASUREMENT | `e10eb4eec0d7a62d476c69c81fd4ea0a3064bc56` |
| StorageManagerWindow.swift | StorageManagerRootView | func | navigationReference | `private func navigationReference(_ node: DiskNode) -> DiskNode` | 1/—/— | 1142+6 | REVIEWED_OK | `4f503349` |
| StorageManagerWindow.swift | StorageManagerRootView | func | refreshedNavigationNode | `private func refreshedNavigationNode(_ node: DiskNode) -> DiskNode?` | 1/—/— | 1150+20 | REVIEWED_OK | `70030300` |
| StorageTreemap.swift | DiskLayoutStore | func | resume | `func resume()` | 1/—/— | 195+1 | REVIEWED_OK | `4f503349` |
| StorageTreemap.swift | DiskLayoutStore | func | suspend | `func suspend()` | 1/—/— | 198+12 | REVIEWED_OK | `4f503349` |
| StorageTreemap.swift | DiskLayoutStore | func | layout | `func layout(for node: DiskNode, size: CGSize, freeSpace: Int64?, indexRevision: Int, contentTopRatio: CGFloat, geometry: StorageSurfaceGeometry) -> [DiskTile]` | 1/—/— | 211+35 | REVIEWED_OK | `c7e2f9e0+wt` |
| StorageTreemap.swift | DiskLayoutStore | func | startLayout | `private func startLayout(_ request: Request)` | 1/—/— | 247+27 | REVIEWED_OK | `c7e2f9e0+wt` |
| StorageTreemap.swift | DiskLayoutStore | func | storeLayout | `private func storeLayout(key: Key, nodeID: String, value: [DiskTile])` | 1/—/— | 275+14 | REVIEWED_OK | `c7e2f9e0+wt` |
| StorageTreemap.swift | StorageMapShape | func | path | `func path(in rect: CGRect) -> Path` | 1/—/— | 470+5 | FIXED | `7a4a57a7+wt` |
| StorageTreemap.swift | StorageMapShape | func | rawPath | `private static func rawPath(in geometry: StorageSurfaceGeometry, rect: CGRect) -> Path` | 1/—/— | 476+15 | FIXED | `新增：路径构造` |
| StorageTreemap.swift | StorageShapeCache | func | path | `func path(for geometry: StorageSurfaceGeometry, in rect: CGRect, build: (StorageSurfaceGeometry, CGRect) -> Path) -> Path` | 1/—/— | 512+7 | REVIEWED_OK | `7a4a57a7+wt` |
| StorageTreemap.swift | StorageShapeCache | func | path | `func path(for geometry: StorageSurfaceGeometry, in rect: CGRect, top: CGFloat, build: (StorageSurfaceGeometry, CGRect) -> Path) -> Path` | 1/—/— | 520+7 | REVIEWED_OK | `c7e2f9e0+wt` |
| StorageTreemap.swift | StorageShapeCache | func | cached | `private func cached(_ key: Key, build: () -> Path) -> Path` | 1/—/— | 528+19 | REVIEWED_OK | `c7e2f9e0+wt` |
| StorageTreemap.swift | StorageTreemap | func | startScriptedHoverIfNeeded | `private func startScriptedHoverIfNeeded(tiles: [DiskTile])` | 1/—/— | 597+13 | REVIEWED_OK | `49cd59ed+wt` |
| StorageTreemap.swift | StorageTreemap | var | body | `var body: some View` | 1/computed/get | 611+107 | NEEDS_MEASUREMENT | `e10eb4eec0d7a62d476c69c81fd4ea0a3064bc56` |
| StorageTreemap.swift | StorageHoverScript | func | start | `func start(route: [CGPoint], duration: TimeInterval = 6, onUpdate: @escaping (CGPoint) -> Void)` | 1/—/— | 833+25 | REVIEWED_OK | `70030300` |
| StorageTreemap.swift | StorageHoverScript | func | stop | `func stop()` | 1/—/— | 859+4 | REVIEWED_OK | `70030300` |
| DiskIndex.swift | DiskIndexStore | var | snapshot | `@Published private(set) var snapshot: DiskIndexSnapshot?` | 1/observed/didSet | 664+11 | REVIEWED_OK | `4f503349` |
| DiskIndex.swift | DiskIndexStore | var | scope | `@Published var scope: DiskScanScope` | 1/observed/didSet | 682+9 | REVIEWED_OK | `c41755c3fbe6678f7e617f0b247e62073e6d98df` |
| StorageManagerWindow.swift | StorageManagerRootView | var | isWindowVisible | `@Stored private var isWindowVisible` | 0/stored/— | 329+0 | NOT_REVIEWED | `(空)` |
| StorageManagerWindow.swift | StorageManagerRootView | var | headerHeight | `@Stored private var headerHeight: CGFloat` | 0/stored/— | 332+0 | NOT_REVIEWED | `(空)` |
| StorageManagerWindow.swift | StorageManagerRootView | var | directoryHistory | `@Stored private var directoryHistory: [[DiskNode]]` | 0/stored/— | 334+0 | NOT_REVIEWED | `(空)` |
| StorageManagerWindow.swift | StorageManagerRootView | var | detailNode | `@Stored private var detailNode: DiskNode?` | 0/stored/— | 342+0 | NOT_REVIEWED | `(空)` |

本次四个原NOT_REVIEWED新补存储声明是`StorageManagerRootView.isWindowVisible@329`、`StorageManagerRootView.headerHeight@332`、`StorageManagerRootView.directoryHistory@334`、`StorageManagerRootView.detailNode@342`；建议REVIEWED_OK/KEEP，不计为函数执行体。isWindowVisible控制正文/通知消费，headerHeight只存标量，directoryHistory与detailNode按上述关窗裁剪、重开解析链保留；初始化表达式也已按329–342实际源码读取。

已有FIXED键保持其历史修复状态，不据本次零差异重复计数。尤其StorageManagerRootView.header、StorageTreemap.body原NEEDS_MEASUREMENT保留，绝不转为VERIFIED。snapshot/scope为带didSet的observed属性，有完整执行体，与四个stored声明分开记录。

## 实机待确认字段

- 关窗：当前扫描/删除/解码/布局是否在途、各工作实际结束时间、窗口关闭耗时、结束后snapshot/图块的实际存活及驻留变化；快速关开导航恢复与单次解码复用。
- 布局：窗口尺寸、授权提示显示状态、header实测高度与写回序列、是否出现反复布局；保持原header NEEDS_MEASUREMENT。
- 命中/交互：共享曲面边界与鼠标/触控板命中一致性，横纵轴、自然滚动与phase行为，连续缩放/挤压/回弹的实际帧耗时及原Path.contains现场关联；保持原treemap NEEDS_MEASUREMENT。
- 快照：同PID/同时间窗口的持有者/分配对象、队列工作完成与驻留变化关联；本轮无新现场数据，不新增约2GB归因。

本轮仅小型定向串行读取，原CSV逐行限速至16MiB/s；无重任务、构建、测试、UI、运行App操作或性能量测。源码停写，稳定包交主线程转27；原27应用路由此前返回archived，不重复失败路由。原共享资料与Git仅27写。

