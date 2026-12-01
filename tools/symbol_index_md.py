#!/usr/bin/env python3
"""把符号扫描结果渲染成 Markdown 索引（按目录/文件分组）。"""
import csv
import os
import sys
from collections import defaultdict, OrderedDict
from func_table import read_csv, read_text, write_text

MODULE_NAMES = {
    'App': '应用装配', 'Core': '基础设施', 'Models': '数据模型', 'Storage': '存储层',
    'FrsetStatsBar': 'STATS 菜单栏引擎（C/ObjC）', 'MemoryHelper': '内存探针子进程',
    'OCRHelper': 'OCR 子进程',
}


def module_of(rel):
    parts = rel.split(os.sep)
    if len(parts) == 1:
        return '（根）'
    if parts[0] == 'Features' and len(parts) > 1:
        return 'Features/' + parts[1]
    return parts[0]


def main():
    src, csv_path, out = sys.argv[1], sys.argv[2], sys.argv[3]
    rows = read_csv(csv_path)
    files = OrderedDict()
    for dirpath, _, names in os.walk(src):
        for n in sorted(names):
            if not n.startswith('._') and n.endswith('.swift'):
                rel = os.path.relpath(os.path.join(dirpath, n), src)
                files[rel] = len(read_text(os.path.join(dirpath, n), errors='replace').splitlines())

    by_file = defaultdict(list)
    for r in rows:
        by_file[r.get('path') or r.get('file')].append(r)

    by_module = defaultdict(list)
    for rel in sorted(files):
        by_module[module_of(rel)].append(rel)

    total_files = len(files)
    total_lines = sum(files.values())
    total_decls = len(rows)
    FUNC_KINDS = ('func', 'init', 'deinit', 'subscript')
    total_funcs = sum(1 for r in rows if r['kind'] in FUNC_KINDS)
    total_types = sum(1 for r in rows if r['kind'] not in FUNC_KINDS + ('let', 'var'))

    lines = []
    lines.append('# FrsetNext 符号索引（自动生成，逐声明）')
    lines.append('')
    lines.append('> 由 `tools/func_table.py` 产出 CSV 后交本脚本渲染，**不手工编辑**。')
    lines.append(f'> 覆盖 {total_files} 个 Swift 文件、{total_lines} 行、{total_decls} 个声明'
                 f'（函数 {total_funcs} 个，含 init/deinit/subscript；属性 '
                 f'{total_decls - total_funcs - total_types} 个）。')
    lines.append('> 「体行数」= 声明占用行数（含签名行与右花括号），用于判断复杂度，不是 LOC 统计。')
    lines.append('>')
    lines.append('> **口径**：① 只扫 `.swift`，`FrsetStatsBar/` 的 1 万行 C/ObjC 不在其中（见 A2-statsbar.md）；')
    lines.append('> ② 属性执行体按 computed/observed/stored_closure 单列；体内局部变量不记成类型成员，'
                 '局部函数以父声明完整签名保留实际作用域；')
    lines.append('> ③ 多行字符串与块注释按跨行状态剥离，SQL 里的 `{` 不再污染括号深度'
                 '（v259 修，旧表漏了 ClipboardRepository 16 条）。')
    property_kinds = defaultdict(int)
    for r in rows:
        if r.get('property_kind'):
            property_kinds[r['property_kind']] += 1
    lines.append('> 属性单列：' + '，'.join(f'{k} {v}' for k, v in sorted(property_kinds.items()))
                 + '；property_kind/accessors/signature 保留在原CSV，存储字段不计函数。')
    lines.append('> 逐行级细节以 `docs/20-源码实现/` 的模块说明（2026-11-23 起；历史测绘快照见 `docs/90-历史归档/深度阅读/`）为准。')
    lines.append('')
    lines.append('## 总量分布')
    lines.append('')
    lines.append('| 模块 | 文件 | 行数 | 声明 | 函数 |')
    lines.append('|---|---|---|---|---|')
    for mod in sorted(by_module, key=lambda m: -sum(files[f] for f in by_module[m])):
        fs = by_module[mod]
        decls = sum(len(by_file[f]) for f in fs)
        funcs = sum(1 for f in fs for r in by_file[f] if r['kind'] in FUNC_KINDS)
        lines.append(f'| {mod} | {len(fs)} | {sum(files[f] for f in fs)} | {decls} | {funcs} |')
    lines.append('')

    for mod in sorted(by_module, key=lambda m: -sum(files[f] for f in by_module[m])):
        lines.append(f'## {mod}')
        lines.append('')
        for rel in by_module[mod]:
            decls = by_file.get(rel, [])
            lines.append(f'### `{rel}` · {files[rel]} 行 · {len(decls)} 声明')
            lines.append('')
            if not decls:
                lines.append('（无类型/函数声明，纯扩展或常量）')
                lines.append('')
                continue
            lines.append('| 行 | 类型 | 名称 | 所属 | 体行数 |')
            lines.append('|---|---|---|---|---|')
            kind_cn = {'func': '函数', 'init': '初始化', 'subscript': '下标',
                       'let': '属性', 'var': '属性',
                       'struct': '结构体', 'class': '类',
                       'enum': '枚举', 'protocol': '协议', 'extension': '扩展', 'actor': 'actor'}
            for r in decls:
                start = r.get('start') or r.get('line')
                container = r.get('container') or r.get('owner')
                name = r['name'] if r['kind'] in ('func', 'init', 'subscript') else f"**{r['name']}**"
                lines.append(f"| {start} | {kind_cn.get(r['kind'], r['kind'])} | {name} | {container or '—'} | {r['lines'] or '—'} |")
            lines.append('')

    write_text(out, '\n'.join(lines))
    print(f'wrote {out}: {len(lines)} lines, {total_decls} decls, {total_files} files')


if __name__ == '__main__':
    main()
