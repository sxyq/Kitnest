#!/usr/bin/env python3
"""生成/刷新「函数清单」CSV（v210 重写）。

为什么重写
----------
旧表两个硬伤（2026-11-04 逐条核对，6940 行）：
  1) owner 列 739 条（26.2%）归属错误——生成器用扁平正则扫类型声明、不跟花括号深度，
     一个文件里出现嵌套 struct 之后，后面所有类级函数都被挂到那个内层 struct 上
     （例：MonitorSampler.start 记成 Buffers.start；AppBootstrap 的热键函数记成
     DefaultHotkeyEntry.*）。
  2) 行号不跟源码走：改过代码不重跑，就有 133 条对不上（集中在最近改过的 6 个文件）。

本脚本的做法
------------
* 逐行扫描，维护「花括号深度 + 类型栈」——类型的归属 = 当前仍处在其作用域内的最内层类型；
* 函数/初始化器按签名定位起点，再扫到配对右括号算行数与复杂度；
* 属性（let/var）同样记 owner，但 `kind` 区分开，便于只看函数时过滤。

列的语义
--------
module      Features/<X> → X；Core/App/Storage/Models/... 按目录名
file        相对 apps/FrsetNext/Sources
owner       真实所属类型（顶层声明为 "-"）
kind        func / init / deinit / var / let / class / struct / enum / protocol / extension
name        声明名
line        声明起始行（1-based）
lines       函数体行数（含签名与结尾大括号；属性为 0）
complexity  1 + if/guard/for/while/repeat/case/catch/&&/||/? 的粗计（同旧表口径的近似值）
feature_id  功能归属 ID（2026-11-23 增）——按 docs/00-总览/源码与文档映射.csv 自动填入，
            匹配优先级 override_symbol > override_file > 最长 source_prefix；未命中填「未映射」
doc_path    该归属的主要实现文档（2026-11-23 增，仓库相对路径）；未命中填「未映射」，不生成假链接

用法
----
    python3 tools/func_table.py            # 写回默认 CSV
    python3 tools/func_table.py --check    # 只统计，不写文件（CI/提交前自检）
"""
from __future__ import annotations

import argparse
import csv
import io
import os
import re
import sys
import time
from collections import Counter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "apps", "FrsetNext", "Sources")
OUT = os.path.join(ROOT, "docs", "00-总览", "数据表", "FrsetNext-函数清单.csv")

# 性能热点标注（2026-11-24 v292 全链路实测）——写入 CSV 的 perf_priority 列。
# 分级：P0=实测证实为关键路径大头；P1=有实测证据的次热点/待优化；P2=已加计时或已修待复测。
# key = (file, owner, name)。CSV 只有 file#owner#name 粒度，重载共用同一标注。
# 数据出处：2026-11-24 授权实测（岛 163ms 定位 / 截图 92-257ms / 归档 0.16s 引擎 /
# 主面板 77ms / 内存 81-151MB），详见 docs/40-修改记录 对模块记录与当轮实测报告。
PERF_HOTSPOTS = {
    # ---- P0：实测证实的关键路径大头 ----
    ("Features/Toolbox/Search/FileNameIndex.swift", "FileNameIndex", "search"):
        "P0 全盘文件名检索（已优化待续）：144.7 万条 / 177MB 池。原实现每个命中都建 path 串+URL"
        "+lastPathComponent，短词 deck（47 万命中）实测 19.0s；改为惰性构造+ASCII 字节快路径后"
        "683ms，多词 319-404ms，命中集不变（22 万例对拍 0 不一致）；内存仍只 +5MB（mmap）",
    ("Features/Capture/Screenshot/ScreenSnapshot.swift", "ScreenSnapshot", "captureScreenForScreenshot"):
        "P0 截图抓帧：子任务 141-214ms，决定首块覆盖层 119-164ms（通道选择+probe+画面对照）",
    ("Features/Capture/Screenshot/NativeRegionCapture.swift", "NativeRegionCapture", "run"):
        "P0 screencapture 子进程：空闲 71-149ms / 8 核满载 92-257ms（14.1MB BMP，读取 ~1ms、解码 0.1ms）",
    ("Features/Archive/UI/ArchiveBrowserWindow.swift", "ArchiveBrowserModel", "visibleEntries"):
        "P0 每次 body 求值入口：v292 已消除空搜索白算 O(N)（1万 7.7ms→<0.001ms，10万 77ms→<0.001ms），保持",
    # ---- P1：有实测证据的次热点/待优化 ----
    ("Features/Monitor/Storage/DiskIndex.swift", "DiskIndexStore", "reloadFromCache"):
        "P1 存储窗打开只读缓存：磁盘索引 JSON/plist 解码，实测 1.4s 内 footprint +121~170MB，"
        "落定 229MB；**关窗后仍常驻约 120MB**（单例快照）。释放方案实测受阻：关窗本身会把"
        "主线程卡在 Path.contains（见 StorageTreemap.contentShape/onContinuousHover），待专项",
    ("Features/Island/IslandController.swift", "IslandController", "position"):
        "P2 岛展开定位（实测降级）：冷 36-45ms / 热 15-20ms；setFrame display on/off 实测差 <8ms，"
        "首帧 didUpdate 双峰 30-50/140-170ms 与模式无关；历史 163ms 为部署后首次冷进程一次性值",
    ("Features/Panel/Presentation/PanelController.swift", "PanelController", "show"):
        "P1 主面板开：主线程 77ms 首开/42ms 复开（快照 29+落位 19+帧构建 15+上屏 14）",
    ("Core/Motion/GenieWarp.swift", "GenieWarp", "play"):
        "P1 神灯播放：384ms/23-24 帧 60fps 零缺失；帧构建 15-47ms 是主线程最大单项",
    ("Features/Archive/UI/ArchiveBrowserWindow.swift", "ArchiveBrowserModel", "reload"):
        "P1 归档索引 UI 侧：v292 已加首批/发布次数/rebuild 计时；100k 实测首批 56 条@46ms、"
        "完整@1338ms、UI 完成 1381ms（发布 9 次、rebuild 0ms）",
    ("Features/Archive/Core/ArchiveCore.swift", "ArchiveCore", "listStreaming"):
        "P1 渐进索引引擎：10k 完整@165ms / 100k 完整@1338ms（发布 9 次）；峰值 footprint "
        "100k 90→293MB、落定 190MB；条目数组本身仅 227B/条（100k=21.6MB），驻留 method/modified 只省 4.3MB",
    ("Features/Clipboard/Store/ClipboardFileStorages.swift", "ClipboardImageStorage", "store"):
        "P1 图片入库重编码：42.1MB TIFF→HEIC 0.90 0.3MB/219ms（持久化串行队列，不阻塞主线程）；历史 TIFF 不回溯",
    ("Features/Clipboard/Store/ClipboardManager.swift", "ClipboardManager", "writeToDatabase"):
        "P1 入库落盘主路径（persist 串行队列）：图片编码/富文本写盘/去重判定；大图单次 219ms 级别",
    ("Features/Clipboard/Store/ClipboardManager.swift", "ClipboardManager", "reload"):
        "P1 三栏工作台列表刷新（fetch+截断 800 条）：滚动/搜索场景待实测",
    ("Features/FloatingBall/DesktopPetView.swift", "DesktopPetView", "petContent"):
        "P2 桌面精灵 3.3fps（0.3s）动画时钟：静态实测 0.3% CPU / 93MB（与空闲基线同）；"
        "轻动/自定义 PNG 需人手交互，待实测",
    ("Features/Capture/Screenshot/ScreenshotManager.swift", "ScreenshotManager", "beginCapture"):
        "P1 截图编排：首块覆盖层 119-164ms（双屏第二块 +66-70ms），v292 已加全链分段计时",
    ("Features/Archive/Table/ArchiveEntryTable.swift", "ArchiveEntryTableRepresentable", "updateNSView"):
        "P1 归档表格行更新：万条滚动/选中刷新路径，待实测",
    ("Features/Island/IslandSurface.swift", "IslandMaterialHost", "updateNSView"):
        "P1 岛材质宿主逐帧回调：surfaceDidChange→updatePointer；layout p95 0.048ms 已低，观察每帧指针判定",
    # ---- P2：已加计时/已修的观察项 ----
    ("Features/Capture/Screenshot/ScreenshotManager.swift", "ScreenshotManager", "streamScreenSnapshots"):
        "P2 v292 已加子任务/主线程回调/流开始三段计时 + 取消传播修复；待满载复测",
    ("Features/Capture/Screenshot/ScreenshotManager.swift", "ScreenshotManager", "presentOverlay"):
        "P2 四段计时：建窗 2-13ms/状态 0/激活 0-1ms/orderFront 0-1ms（上屏非瓶颈）",
    ("Features/Island/IslandController.swift", "IslandController", "beginSelectionRefresh"):
        "P2 v292 选区异步：0-9ms 后台完成，不再阻塞开窗",
    ("Features/Island/IslandController.swift", "IslandController", "refreshClipboard"):
        "P2 v292 复用 ClipboardManager.items 内存快照（默认过滤态），消除展开时 SQLite 查询",
    ("Features/Island/IslandController.swift", "IslandController", "refreshEntries"):
        "P2 v292 入口窗状态去重（EntryWindowState），消除重复 setFrame/order 往返",
    ("Features/Island/IslandSurface.swift", "IslandMaterialView", "applyGeometry"):
        "P2 取样面更新计数（非对象重建）；layout p50 0.008ms/p95 0.053ms 已低，probe.islandMaterial 开关控制",
}
MAP_CSV = os.path.join(ROOT, "docs", "00-总览", "源码与文档映射.csv")

MODULE_DIRS = {
    "Core": "Core", "App": "App", "Storage": "Storage", "Models": "Models",
    "MemoryHelper": "MemoryHelper", "OCRHelper": "OCRHelper",
}

# 声明前缀修饰符（三个正则共用）。
#
# v261：漏一个修饰符就会**整类声明静默漏记**，且不报错、只能靠台账对账发现。
# 实测：`nonisolated private static func` 里的 nonisolated 不在旧白名单，
# ProcessFreezer.visibleWindowPIDs / collectCandidates / isProtected 三个函数
# 从 v260 起一直不在表里，台账重建时才暴露（表现为「源码已无此函数」的误判）。
# 所以这里抽成共享常量：新修饰符只改一处，三个正则同时生效。
_DECL_MODIFIER = (
    r"(?:public|private|internal|fileprivate|open|package|final|indirect|static|"
    r"dynamic|distributed|optional|mutating|nonmutating|override|required|"
    r"convenience|lazy|weak|unowned|readonly|nonisolated(?:\([^)]*\))?)"
)
_MODS = rf"(?:(?:@\w+(?:\([^)]*\))?|{_DECL_MODIFIER})\s+)*"
# `class func` 的 class 是修饰符，但它在 TYPE_RE 里是关键字——只能给 FUNC_RE 单独补。
_MODS_FUNC = rf"(?:(?:@\w+(?:\([^)]*\))?|{_DECL_MODIFIER}|class)\s+)*"

TYPE_RE = re.compile(
    rf"^\s*{_MODS}"
    r"(class|struct|enum|extension|protocol|actor)\s+([A-Za-z_][A-Za-z0-9_]*)"
)
FUNC_RE = re.compile(
    rf"^\s*{_MODS_FUNC}"
    # v241：`\b` 必须加——否则 "function" 会被 `func` 命中、把 "tion" 当成函数名
    #（CodeTheme.swift 的 "function" 键曾凭空生成 14 条假函数行）
    r"(func|init|deinit|subscript)\b\s*!?\s*([A-Za-z_][A-Za-z0-9_]*)?"
)
PROP_RE = re.compile(
    rf"^\s*(?:(?:@\w+(?:\([^)]*\))?|{_DECL_MODIFIER}(?:\(set\))?|class)\s+)*"
    r"(let|var)\s+([A-Za-z_][A-Za-z0-9_]*)"
)

BRANCH_WORDS = ("if ", "guard ", "for ", "while ", "repeat ", "case ", "catch ", "&&", "||", " ? ")


def read_text(path, *, encoding="utf-8", errors="strict"):
    """索引批处理串行读取；256 KiB/块、16 MiB/s，无盘内协调文件。"""
    chunks = []
    start, size = time.monotonic(), 0
    with open(path, "rb") as fh:
        while chunk := fh.read(262144):
            chunks.append(chunk)
            size += len(chunk)
            time.sleep(max(0, size / (16 * 1024 * 1024) - (time.monotonic() - start)))
    return b"".join(chunks).decode(encoding, errors=errors)


def write_text(path, text, *, encoding="utf-8"):
    """索引批处理串行写入；256 KiB/块、8 MiB/s，写错直接上抛。"""
    data = text.encode(encoding)
    start = time.monotonic()
    with open(path, "wb") as fh:
        for offset in range(0, len(data), 262144):
            chunk = data[offset:offset + 262144]
            fh.write(chunk)
            time.sleep(max(0, (offset + len(chunk)) / (8 * 1024 * 1024)
                           - (time.monotonic() - start)))


def read_csv(path):
    return list(csv.DictReader(io.StringIO(read_text(path, encoding="utf-8-sig"), newline="")))


def write_csv(path, rows, fieldnames):
    """未变记录保留原始字节表示；改变的记录仅由 CSV writer 输出。"""
    unchanged = {}
    header = None
    if os.path.exists(path):
        lines = io.StringIO(read_text(path, encoding="utf-8-sig"), newline="").readlines()
        reader = csv.reader(lines)
        old_fields = next(reader)
        end = reader.line_num
        if old_fields == fieldnames:
            header = "".join(lines[:end])
            for values in reader:
                raw = "".join(lines[end:reader.line_num])
                unchanged.setdefault(tuple(values), []).append(raw)
                end = reader.line_num
    text = io.StringIO(newline="")
    writer = csv.DictWriter(text, fieldnames=fieldnames)
    if header is None:
        writer.writeheader()
    else:
        text.write(header)
    for row in rows:
        values = tuple("" if row.get(field) is None else str(row[field]) for field in fieldnames)
        raw = unchanged.get(values)
        if raw:
            text.write(raw.pop(0))
        else:
            writer.writerow(row)
    write_text(path, text.getvalue(), encoding="utf-8-sig")


def strip_line(line: str, state: dict) -> tuple[str, dict]:
    """去掉注释与字符串字面量，返回 (可计大括号的代码, 跨行状态)。

    v259（2026-11-07）：旧版是**逐行无状态**正则，两个硬伤都出在这里——
      1) 三引号多行字符串不识别，里面的内容被当代码计括号。实测
         `ClipboardRepository.columns` 的 SQL 里有一行 `OR content LIKE '%{%'`，
         那个 `{` 让 `appendClauses` 的括号深度永久 +1，体扫描一路吞到文件尾
         （记成 319 行，实际 59 行），把后面 fetch/count/insert/delete 等
         16 条声明整体漏掉。
      2) 块注释 `/* … */` 不识别，注释里的括号同样污染深度。
    现在按字符扫描并携带状态：块注释、多行字符串跨行续用，单行字符串整体折叠。
    """
    out = []
    i, n = 0, len(line)
    while i < n:
        if state["block"]:
            j = line.find("*/", i)
            if j < 0:
                return "".join(out), state
            state["block"] = False
            i = j + 2
            continue
        if state["str3"]:
            j = line.find('"""', i)
            if j < 0:
                return "".join(out), state
            state["str3"] = False
            i = j + 3
            continue
        ch = line[i]
        if ch == "/" and line.startswith("//", i):
            break
        if ch == "/" and line.startswith("/*", i):
            state["block"] = True
            i += 2
            continue
        if line.startswith('"""', i):
            state["str3"] = True
            i += 3
            continue
        if ch == '"':
            # 单行字符串（含 #"…"# 原始串）：整体折叠，内部括号不计
            i += 1
            while i < n:
                if line[i] == "\\":
                    i += 2
                    continue
                if line[i] == '"':
                    i += 1
                    break
                i += 1
            out.append('""')
            continue
        out.append(ch)
        i += 1
    return "".join(out), state


def strip_codes(lines: list[str]) -> list[str]:
    """把整份文件按 strip_line 预处理成「可计括号」的代码行。"""
    state = {"block": False, "str3": False}
    codes = []
    for raw in lines:
        code, state = strip_line(raw, state)
        codes.append(code)
    return codes


def module_of(rel: str) -> str:
    parts = rel.split(os.sep)
    if len(parts) >= 2 and parts[0] == "Features":
        return parts[1]
    return MODULE_DIRS.get(parts[0], parts[0])


def load_mapping(path: str = MAP_CSV):
    """读「源码与文档映射.csv」→ (符号覆盖, 文件覆盖, 前缀规则)。

    2026-11-23：函数 CSV 增 feature_id/doc_path 两列，归属由本映射唯一决定。
    匹配优先级：override_symbol（file#owner#name 三元组，覆盖同名重载整族）
    > override_file（整文件）> 最长 source_prefix（目录前缀）。
    声明的 owner/name 参与三元组，避免单纯按函数名建不可靠对应。
    """
    sym_rules: dict[str, tuple[str, str]] = {}
    file_rules: dict[str, tuple[str, str]] = {}
    prefix_rules: list[tuple[str, str, str]] = []
    if not os.path.exists(path):
        print("警告：缺映射表", os.path.relpath(path, ROOT), "——feature_id/doc_path 全部记未映射")
        return sym_rules, file_rules, prefix_rules
    for r in read_csv(path):
        fid = (r.get("feature_id") or "").strip()
        doc = (r.get("doc_path") or "").strip()
        if not fid or not doc:
            continue
        sym = (r.get("override_symbol") or "").strip()
        fl = (r.get("override_file") or "").strip()
        pre = (r.get("source_prefix") or "").strip()
        if sym:
            sym_rules[sym] = (fid, doc)
        if fl:
            file_rules[fl] = (fid, doc)
        if pre:
            prefix_rules.append((pre, fid, doc))
    # 这三个共享数据文件的逐文件记录归入 App 启动与数据链说明。
    for rel, fid in (("Models/Models.swift", "MODELS"),
                     ("Models/SearchEngine.swift", "MODELS"),
                     ("Storage/Database.swift", "DATABASE")):
        file_rules["apps/FrsetNext/Sources/" + rel] = (
            fid, "docs/20-源码实现/App/模块说明.md")
    prefix_rules.sort(key=lambda x: -len(x[0]))  # 最长前缀优先
    return sym_rules, file_rules, prefix_rules


def map_decl(rel_file: str, owner: str, name: str, rules, *, repo_relative=False) -> tuple[str, str]:
    """给一条声明填 (feature_id, doc_path)。未命中显式返回「未映射」。"""
    sym_rules, file_rules, prefix_rules = rules
    full = rel_file.replace(os.sep, "/")
    if not repo_relative:
        full = "apps/FrsetNext/Sources/" + full
    key = f"{full}#{owner}#{name}"
    if key in sym_rules:
        return sym_rules[key]
    if full in file_rules:
        return file_rules[full]
    for pre, fid, doc in prefix_rules:
        if full.startswith(pre):
            return (fid, doc)
    return ("未映射", "未映射")


def function_details(codes: list[str], start: int):
    """参数内默认闭包属于签名；无函数体的协议要求在本声明结束。"""
    parens = brackets = depth = 0
    opening = None
    end = start
    while end < len(codes):
        code = codes[end]
        for column, char in enumerate(code):
            if opening is not None:
                depth += (char == "{") - (char == "}")
                if depth == 0:
                    header = codes[start:opening[0]] + [codes[opening[0]][:opening[1]]]
                    return end, re.sub(r"\s+", " ", " ".join(header)).strip(), True
            elif char == "{" and parens == 0 and brackets == 0:
                opening, depth = (end, column), 1
            else:
                parens += (char == "(") - (char == ")")
                brackets += (char == "[") - (char == "]")
        if opening is None and parens == 0 and brackets == 0:
            following = end + 1
            while following < len(codes) and not codes[following].strip():
                following += 1
            continuation = following < len(codes) and re.match(
                r"\s*(?:\{|->|where\b|async\b|throws\b|rethrows\b)", codes[following])
            if not continuation and not code.rstrip().endswith((",", "->")):
                return end, re.sub(r"\s+", " ", " ".join(codes[start:end + 1])).strip(), False
        end += 1
    return len(codes) - 1, re.sub(r"\s+", " ", " ".join(codes[start:])).strip(), False


def property_details(codes: list[str], start: int):
    """同一属性行保留完整访问器范围，不把体内声明当成员。"""
    condition_start = start
    while condition_start > 0 and codes[condition_start - 1].rstrip().endswith(","):
        condition_start -= 1
    conditional = re.match(r"\s*(?:if|guard|while)\b", codes[condition_start])
    end = start
    braces = parens = brackets = 0
    while end < len(codes):
        code = codes[end]
        if conditional and "{" in code:
            prefix = code[:code.index("{")]
            if parens + prefix.count("(") - prefix.count(")") == 0 and brackets + prefix.count("[") - prefix.count("]") == 0:
                header = "\n".join(codes[start:end] + [prefix])
                return end, "stored", re.sub(r"\s+", " ", header.split("=", 1)[0]).strip(), ""
        braces += code.count("{") - code.count("}")
        parens += code.count("(") - code.count(")")
        brackets += code.count("[") - code.count("]")
        if braces <= 0 and parens <= 0 and brackets <= 0:
            following = end + 1
            while following < len(codes) and not codes[following].strip():
                following += 1
            if not code.rstrip().endswith(("=", ":", ",")) and not (
                    following < len(codes) and codes[following].lstrip().startswith("{")):
                break
        end += 1
    end = min(end, len(codes) - 1)
    declaration = "\n".join(codes[start:end + 1])
    opening = declaration.find("{")
    header = declaration[:opening] if opening >= 0 else declaration
    signature = re.sub(r"\s+", " ", header.split("=", 1)[0]).strip()
    if opening < 0:
        return end, "stored", signature, ""
    body = declaration[opening + 1:declaration.rfind("}")]
    accessors = []
    for match in re.finditer(r"\b(get|set|willSet|didSet|_read|_modify)\b"
                             r"(?:\s*\([^)]*\))?(?:\s+(?:async|throws))*\s*\{", body):
        prefix = body[:match.start()]
        if prefix.count("{") == prefix.count("}"):
            accessors.append(re.sub(r"\s+", " ", match.group(0)[:-1]).strip())
    if any(a.startswith(("willSet", "didSet")) for a in accessors):
        category = "observed"
    elif "=" in header:
        category, accessors = "stored_closure", ["init"]
        initializer = declaration.split("=", 1)[1].lstrip()
        if initializer.startswith("[") and not re.search(r"[{}]", re.sub(r"\{\s*\}", "", initializer)):
            category, accessors = "stored", []
    elif re.fullmatch(r"\s*get(?:\s+(?:async|throws))*(?:\s+set)?\s*", body):
        category, accessors = "requirement", []
    else:
        category = "computed"
        accessors = accessors or ["get"]
    return end, category, signature, "|".join(accessors)


def scan_file(path: str, rel: str):
    lines = read_text(path, errors="replace").splitlines()

    codes, source_lines = [], []
    for line, code in enumerate(strip_codes(lines), 1):
        parts = [code]
        if TYPE_RE.match(code) and "{" in code and code.count("{") == code.count("}"):
            opening, closing = code.index("{"), code.rfind("}")
            # 同行类型成员仍走下面同一扫描逻辑，保留真实物理行号。
            parts = [code[:opening + 1]]
            start = opening + 1
            braces = parens = brackets = 0
            for column in range(start, closing):
                char = code[column]
                braces += (char == "{") - (char == "}")
                parens += (char == "(") - (char == ")")
                brackets += (char == "[") - (char == "]")
                if char == ";" and braces == parens == brackets == 0:
                    parts.append(code[start:column])
                    start = column + 1
            parts.extend((code[start:closing], code[closing:]))
        for part in parts:
            declaration = PROP_RE.match(part)
            start = braces = parens = brackets = 0
            prefix = part[:declaration.start(2)] if declaration else ""
            for column, char in enumerate(part) if declaration else ():
                braces += (char == "{") - (char == "}")
                parens += (char == "(") - (char == ")")
                brackets += (char == "[") - (char == "]")
                if char == "," and braces == parens == brackets == 0 and re.match(
                        r"\s*[A-Za-z_]\w*\s*(?:=|:)", part[column + 1:]):
                    codes.append(prefix + part[start:column].lstrip() if start else part[:column])
                    source_lines.append(line)
                    start = column + 1
            codes.append(prefix + part[start:].lstrip() if start else part)
            source_lines.append(line)
    rows = []
    # 栈元素：(类型名, 进入时的深度)
    stack: list[tuple[str, int]] = []
    executable_scopes = []
    depth = 0
    i = 0
    n = len(codes)

    while i < n:
        code = codes[i]
        while executable_scopes and i > executable_scopes[-1][0]:
            executable_scopes.pop()
        owner = stack[-1][0] if stack else "-"
        if executable_scopes:
            _, owner, type_depth = executable_scopes[-1]
            if len(stack) > type_depth:
                owner += "." + ".".join(name for name, _ in stack[type_depth:])

        mtype = TYPE_RE.match(code)
        if mtype:
            name = mtype.group(2)
            # 类型声明只用于「归属栈」，不进表（表口径 = 函数 + 属性，与旧表一致）
            stack.append((name, depth))
            depth += code.count("{") - code.count("}")
            while stack and depth <= stack[-1][1]:
                stack.pop()
            i += 1
            continue

        mfun = FUNC_RE.match(code)
        if mfun:
            kind = mfun.group(1)
            name = mfun.group(2) or ("init" if kind == "init" else kind)
            start = i
            j, signature, has_body = function_details(codes, start)
            body_lines = codes[start:j + 1]
            complexity = 1
            for bc in body_lines:
                complexity += sum(bc.count(w) for w in BRANCH_WORDS)
            rows.append({
                "module": module_of(rel), "file": rel, "owner": owner,
                "kind": "func" if kind == "func" else kind,
                "name": name, "line": source_lines[start],
                "lines": source_lines[j] - source_lines[start] + 1,
                "complexity": complexity, "signature": signature, "has_body": int(has_body),
            })
            # 局部函数保留父声明完整签名；函数内变量不作为类型属性。
            if has_body:
                scope = signature if owner == "-" else owner + "::" + signature
                executable_scopes.append((j, scope, len(stack)))
            depth += code.count("{") - code.count("}")
            i += 1
            continue

        mprop = PROP_RE.match(code)
        if mprop and executable_scopes and len(stack) == executable_scopes[-1][2]:
            depth += code.count("{") - code.count("}")
            while stack and depth <= stack[-1][1]:
                stack.pop()
            i += 1
            continue
        if mprop:
            start = i
            end, category, signature, accessors = property_details(codes, start)
            executable = category in ("computed", "observed", "stored_closure")
            body_lines = codes[start:end + 1]
            rows.append({
                "module": module_of(rel), "file": rel, "owner": owner,
                "kind": mprop.group(1), "name": mprop.group(2),
                "line": source_lines[start],
                "lines": source_lines[end] - source_lines[start] + 1 if executable else 0,
                "complexity": 1 + sum(bc.count(w) for bc in body_lines for w in BRANCH_WORDS)
                if executable else 1,
                "signature": signature, "has_body": int(executable),
                "property_kind": category, "accessors": accessors,
            })
            # 执行属性建立作用域，只保留其中真正声明的局部函数。
            if executable:
                scope = signature if owner == "-" else owner + "::" + signature
                executable_scopes.append((end, scope, len(stack)))
            depth += code.count("{") - code.count("}") if executable else sum(
                bc.count("{") - bc.count("}") for bc in body_lines)
            while stack and depth <= stack[-1][1]:
                stack.pop()
            i = i + 1 if executable else end + 1
            continue

        depth += code.count("{") - code.count("}")
        while stack and depth <= stack[-1][1]:
            stack.pop()
        i += 1

    return rows


# ── 逐函数审查记录（2026-11-24 新增）────────────────────────────────────
#
# 为什么单独一份文件：`函数清单.csv` 是**生成物**（行号随每次改码漂移），
# 手工审查结论写进去会被下一次 `func_table.py` 覆盖。审查记录是人工维护的
# **来源**，生成时按 (file, owner, name, signature) 合并进 CSV：
#   · 签名命中 → 精确匹配（同名重载不会互相串结论）；
#   · 旧空签名记录原样保留，不自动向新签名转移结论；
#   · 没有记录 → NOT_REVIEWED（绝不默认 REVIEWED_OK）。
REVIEW = os.path.join(ROOT, "docs", "00-总览", "数据表", "函数审查记录.csv")
REVIEW_FIELDS = ["review_status", "reviewed_revision", "review_note",
                 "action", "measurement", "perf_issue", "review2", "review3"]
REVIEW_STATUSES = ("NOT_REVIEWED", "REVIEWED_OK", "NEEDS_MEASUREMENT",
                   "NEEDS_FIX", "FIXED", "VERIFIED", "DEAD_CANDIDATE")


def load_reviews() -> dict:
    if not os.path.exists(REVIEW):
        return {}
    out = {}
    for row in read_csv(REVIEW):
        key = (row.get("file", ""), row.get("owner", ""),
               row.get("name", ""), row.get("signature", ""))
        out[key] = row
    return out


def apply_reviews(rows: list) -> Counter:
    """把审查记录合并进清单行；返回各状态计数（全部来自真实记录）。"""
    reviews = load_reviews()
    stats = Counter()
    for r in rows:
        rec = reviews.get((r["file"], r["owner"], r["name"], r["signature"])) if r.get("signature") else None
        if rec and rec.get("review3") == "scope=executable_property" and r.get("property_kind") == "requirement":
            rec = {**rec, "review_status": "NOT_REVIEWED", "action": "DECLARATION",
                   "review_note": "协议要求，无执行体；同签名默认实现另计。" + rec.get("review_note", "")}
        if rec is None:
            for f in REVIEW_FIELDS:
                r[f] = r.get(f, "") or ("NOT_REVIEWED" if f == "review_status" else "")
            stats[r["review_status"]] += 1
            continue
        for f in REVIEW_FIELDS:
            r[f] = rec.get(f, "")
        status = r["review_status"] or "NOT_REVIEWED"
        if status not in REVIEW_STATUSES:
            print(f"?? 未知审查状态 {status!r}：{r['file']}#{r['owner']}#{r['name']}")
            status = "NOT_REVIEWED"
        r["review_status"] = status
        stats[status] += 1
    return stats


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--check", action="store_true", help="只统计不写文件")
    ap.add_argument("--out", default=OUT)
    ap.add_argument("--files", nargs="+", help="仅重解析指定Sources相对路径，其余原行保留")
    args = ap.parse_args()

    previous_rows = read_csv(args.out) if os.path.exists(args.out) else []
    previous = {(r["file"], r["owner"], r["name"], r["signature"]): r for r in previous_rows}

    all_rows = []
    files = 0
    sources = [(SRC, [], args.files)] if args.files else os.walk(SRC)
    for base, _dirs, names in sources:
        for name in sorted(names):
            if name.startswith("._") or not name.endswith(".swift"):
                continue
            path = os.path.join(base, name)
            rel = os.path.relpath(path, SRC)
            files += 1
            all_rows.extend(scan_file(path, rel))

    all_rows.sort(key=lambda r: (r["file"], r["line"]))
    # 2026-11-23：feature_id/doc_path 由映射表自动填入（不手工逐函数填）。
    rules = load_mapping()
    unmapped = Counter()
    for r in all_rows:
        fid, doc = map_decl(r["file"], r["owner"], r["name"], rules)
        r["feature_id"], r["doc_path"] = fid, doc
        old = previous.get((r["file"], r["owner"], r["name"], r["signature"]), {})
        for field in REVIEW_FIELDS:
            if old.get(field):
                r[field] = old[field]
        if fid == "未映射":
            unmapped[r["file"]] += 1
    review_stats = apply_reviews(all_rows)
    if args.files:
        all_rows.extend(r for r in previous_rows if r["file"] not in args.files)
        all_rows.sort(key=lambda r: (r["file"], int(r["line"])))
    funcs = [r for r in all_rows if r["kind"] in ("func", "init", "deinit", "subscript")]
    kinds = Counter(r["kind"] for r in all_rows)
    modules = Counter(r["module"] for r in all_rows if r["kind"] != "var" and r["kind"] != "let")

    print(f"文件 {files}；声明 {len(all_rows)}；方法类声明 {len(funcs)}")
    function_bodies = Counter(str(r["has_body"]) for r in funcs)
    property_kinds = Counter(r["property_kind"] for r in all_rows if "property_kind" in r)
    print(f"实现函数 {function_bodies['1']}；无体方法声明 {function_bodies['0']}；"
          f"可执行属性 {property_kinds['computed'] + property_kinds['observed'] + property_kinds['stored_closure']}；"
          f"存储属性 {property_kinds['stored']}；"
          f"无体属性声明 {property_kinds['requirement']}")
    func_review = Counter()
    for r in funcs:
        func_review[r.get("review_status", "NOT_REVIEWED")] += 1
    total_reviewed = sum(v for k, v in func_review.items() if k != "NOT_REVIEWED")
    print("旧记录状态（仅函数类声明）：" + " · ".join(f"{k} {func_review.get(k, 0)}"
                                    for k in REVIEW_STATUSES)
          + f"（有状态记录 {total_reviewed}/{len(funcs)}；源码适用性另核）")
    print("属性分类:", dict(property_kinds))
    print("kind:", dict(kinds))
    print("模块:", modules.most_common())
    if unmapped:
        print(f"未映射 {sum(unmapped.values())} 条声明，分布在 {len(unmapped)} 个文件：",
              ", ".join(sorted(unmapped)[:12]), "…" if len(unmapped) > 12 else "")

    if args.check:
        return 0

    os.makedirs(os.path.dirname(args.out), exist_ok=True)
    for r in all_rows:
        old = previous.get((r["file"], r["owner"], r["name"], r["signature"]), {})
        r["perf_priority"] = old.get("perf_priority") or PERF_HOTSPOTS.get((r["file"], r["owner"], r["name"]), "")
    write_csv(args.out, all_rows, ["module", "file", "owner", "kind",
                                                "name", "signature", "has_body", "property_kind", "accessors", "line", "lines",
                                                "complexity", "feature_id", "doc_path",
                                                "perf_priority"] + REVIEW_FIELDS)
    print("已写入", os.path.relpath(args.out, ROOT))
    return 0


if __name__ == "__main__":
    sys.exit(main())
