#!/usr/bin/env python3
"""主应用 Swift 表以外的源码索引，沿用原 CSV 与函数审查记录。

递归覆盖 C/ObjC、Python、Shell、JS、Java 及独立 Swift 工具。
source_scope 区分实际运行、构建、工具、历史工具、第三方、现有测试；
script 行是顶层入口，不计入函数数。生成网页/字节码不重复计数。
签名未精确命中函数审查记录.csv 时保持 NOT_REVIEWED。
默认写回原非Swift表；--check 只输出统计；--files 只更新指定文件。
"""
from __future__ import annotations

import argparse
import ast
import os
import re
import sys
from collections import Counter

from func_table import (REVIEW_FIELDS, ROOT, SRC, apply_reviews, load_mapping,
                        map_decl, read_csv, read_text, scan_file, write_csv)

OUT = os.path.join(ROOT, "docs", "00-总览", "数据表", "FrsetNext-函数清单-非Swift.csv")
LANGUAGES = {".m": "objc", ".mm": "objc", ".c": "c", ".h": "c",
             ".py": "python", ".sh": "shell", ".js": "javascript",
             ".mjs": "javascript", ".java": "java", ".swift": "swift"}
FIELDS = ["language", "file", "owner", "kind", "name", "signature", "has_body", "property_kind", "accessors", "line", "lines",
          "module", "source_scope", "feature_id", "doc_path", "perf_priority"] + REVIEW_FIELDS
LITERALS = re.compile(r'/\*[\s\S]*?\*/|//[^\n]*|@?"(?:\\.|[^"\\])*"|'
                      r"'(?:\\.|[^'\\])*'|" + chr(96) + r"(?:\\.|[^" + chr(96) + r"\\])*" + chr(96))
OBJC_TYPE = re.compile(r"^[ \t]*@(implementation|interface|protocol|end)\b[ \t]*([A-Za-z_]\w*)?", re.M)
OBJC_METHOD = re.compile(r"^[ \t]*[-+]\s*\([^)]*\)\s*[A-Za-z_]\w*", re.M)
C_FUNC = re.compile(r"^[ \t]*(?:[A-Za-z_]\w*(?:<[^;{}()\n]+>)?[\s*]+)+([A-Za-z_]\w*)[ \t]*\(", re.M)


def blank(match):
    return re.sub(r"[^\n]", " ", match.group(0))


def masked(text, language):
    """保留偏移；字符串、注释与 Shell 内嵌脚本不参与括号计数。"""
    if language == "shell":
        text = re.sub(r"<<-?\s*['\"]?(\w+)['\"]?[^\n]*\n[\s\S]*?^\1[ \t]*$",
                      blank, text, flags=re.M)
        return re.sub(r"'[^']*'|\"(?:\\.|[^\"\\])*\"|#[^\n]*", blank, text)
    if language == "javascript":
        regex = r"(?:(?<=[(=,:!&|?;])|(?<=return))\s*/(?:\\.|\[(?:\\.|[^\]\\\n])*\]|[^/\n\\\[])+/[a-z]*"
        return re.sub(regex + "|" + LITERALS.pattern, blank, text)
    return LITERALS.sub(blank, text)


def pairs(code):
    stack, out = [], {}
    for offset, char in enumerate(code):
        if char in "({[":
            stack.append((char, offset))
        elif char in ")}]" and stack and stack[-1][0] == {")": "(", "}": "{", "]": "["}[char]:
            _, start = stack.pop()
            out[start] = offset
    return out


def entry(text, start, end, name, signature, owner="-", kind="func"):
    signature = re.sub(r'"(?:\\.|[^"\\])*"|\'(?:(?:\\.)|[^\'\\])*\'|\s+',
                       lambda m: " " if m.group(0).isspace() else m.group(0), signature).strip()
    return {"owner": owner, "kind": kind, "name": name,
            "signature": signature, "has_body": 1,
            "line": text.count("\n", 0, start) + 1,
            "lines": text.count("\n", start, end) + 1}


def scan_py(lines):
    tree = ast.parse("\n".join(lines))
    rows = []

    def visit(node, owner="-"):
        for child in ast.iter_child_nodes(node):
            if isinstance(child, (ast.FunctionDef, ast.AsyncFunctionDef)):
                signature = ("async " if isinstance(child, ast.AsyncFunctionDef) else "")
                signature += f"def {child.name}({ast.unparse(child.args)})"
                if child.returns:
                    signature += " -> " + ast.unparse(child.returns)
                rows.append({"owner": owner, "kind": "func", "name": child.name,
                             "signature": signature, "has_body": 1, "line": child.lineno,
                             "lines": child.end_lineno - child.lineno + 1})
                visit(child, child.name if owner == "-" else owner + "." + child.name)
            elif isinstance(child, ast.ClassDef):
                visit(child, child.name if owner == "-" else owner + "." + child.name)
            else:
                visit(child, owner)

    visit(tree)
    return rows


def scan_braced(text, language):
    code = masked(text, language)
    ends = pairs(code)
    rows = []
    pattern = {"objc": OBJC_METHOD, "c": C_FUNC,
               "shell": re.compile(r"^[ \t]*(?:function\s+)?([\w.-]+)\s*\(\s*\)\s*\{|"
                                   r"^[ \t]*function\s+([\w.-]+)\s*\{", re.M),
               "java": re.compile(r"^[ \t]*(?:(?:public|private|protected|static|final|synchronized)\s+)*"
                                  r"[\w<>\[\].]+\s+(\w+)\s*\(", re.M),
               "javascript": re.compile(r"\b(?:async\s+)?function\s*\*?\s*([\w$]*)\s*\(")}[language]
    spans = [(m.end() - 1, ends[m.end() - 1], m.group(1))
             for m in re.finditer(r"\b(?:const|let|var)\s+([\w$]+)\s*=\s*\{", code)
             if m.end() - 1 in ends] if language == "javascript" else []
    candidates = [(m.start(), m, None) for m in pattern.finditer(code)]
    if language == "javascript":
        starts = {end: start for start, end in ends.items()}
        for arrow in re.finditer(r"=>", code):
            pos = arrow.start() - 1
            while code[pos].isspace():
                pos -= 1
            if code[pos] == ")":
                start = starts[pos]
            else:
                start = pos
                while start > 0 and re.match(r"[\w$]", code[start - 1]):
                    start -= 1
            async_prefix = re.search(r"\basync\s+$", code[:start])
            if async_prefix:
                start = async_prefix.start()
            candidates.append((start, None, arrow.end()))
    for start, match, arrow_end in sorted(candidates, key=lambda item: item[0]):
        while code[start].isspace():
            start += 1
        if language == "c" and re.match(r"(?:return|else)\b", code[start:]):
            continue
        if language == "shell":
            opening = code.find("{", start, match.end())
            name = match.group(1) or match.group(2)
        elif arrow_end is not None:
            opening = arrow_end
            name = ""
        else:
            paren = code.find("(", start, match.end())
            closing = ends.get(paren)
            if closing is None:
                continue
            opening = closing + 1
            name = match.group(1) if language != "objc" else ""
        while opening < len(code) and code[opening].isspace():
            opening += 1
        if language == "objc":
            delimiter = re.search(r"[;{]", code[opening:])
            if not delimiter:
                continue
            opening += delimiter.start()
            labels = re.findall(r"\b(\w+)\s*:", code[start:opening])
            name = "".join(label + ":" for label in labels) if labels else re.search(
                r"\)\s*(\w+)", code[start:opening]).group(1)
        if arrow_end is not None and code[opening:opening + 1] != "{":
            end = opening
            while end < len(code) and code[end] not in ",;\n)}]":
                end = ends[end] + 1 if end in ends else end + 1
        elif code[opening:opening + 1] == "{" and opening in ends:
            end = ends[opening]
        elif language in ("objc", "java") and code[opening:opening + 1] == ";":
            end = opening
        else:
            continue
        owner = "-"
        if language == "objc":
            types = list(OBJC_TYPE.finditer(code, 0, start))
            if types and types[-1].group(1) != "end":
                owner = types[-1].group(2)
        elif language == "java":
            types = list(re.finditer(r"\bclass\s+(\w+)", code[:start]))
            owner = types[-1].group(1) if types else "-"
        elif language == "javascript":
            enclosing = [s for s in spans if s[0] < start < s[1]]
            owner = max(enclosing, key=lambda item: item[0])[2] if enclosing else "-"
            if not name:
                assigned = re.search(r"([\w$]+)\s*[:=]\s*$", code[max(0, start - 120):start])
                line = text.count("\n", 0, start) + 1
                column = start - text.rfind("\n", 0, start)
                name = assigned.group(1) if assigned else f"<callback@{line}:{column}>"
        if name in ("if", "for", "while", "switch", "return", "sizeof", "NS_ENUM", "NS_OPTIONS"):
            continue
        row = entry(text, start, end, name, text[start:opening], owner,
                    "method" if language == "objc" else "func")
        row["has_body"] = int(code[opening:opening + 1] != ";")
        rows.append(row)
        spans.append((opening, end, name if owner == "-" else owner + "." + name))
    return rows


def scan_objc(lines):
    return scan_braced("\n".join(lines), "objc")


def scan_c(lines):
    return scan_braced("\n".join(lines), "c")


def scope_of(rel):
    if rel.startswith("tools/mtapy/"):
        return "third_party"
    if rel.startswith(("docs/30-", "FRONT/tools/verify_",
                       "apps/FrsetNext/tools/amd_inject_smoke/",
                       "apps/FrsetNext/tools/amd_mcpui_probe/",
                       "apps/FrsetNext/tools/amd_mirror_smoke/")):
        return "existing_test"
    if rel.startswith(("tools/perf_audit/", "tools/perfaudit/")) or rel.endswith("swift_fieldmd.py"):
        return "historical_tool"
    if rel.startswith(("apps/FrsetNext/Sources/", "tools/icondump/", "FRONT/assets/")):
        return "runtime"
    if os.path.basename(rel) in {"build.sh", "package_dmg.sh", "bundle_scrcpy.sh", "publish_update.sh", "sync_variant.sh"}:
        return "build"
    return "tool"


def scan(path, rel, language):
    text = read_text(path)
    lines = text.splitlines()
    if language == "python":
        rows = scan_py(lines)
    elif language == "swift":
        rows = [r for r in scan_file(path, rel) if r["kind"] in ("func", "init", "deinit", "subscript")
                or r.get("property_kind") in ("computed", "observed", "stored_closure", "stored", "requirement")]
    else:
        rows = scan_braced(text, language)
        if language == "objc":
            rows += scan_c(lines)
    if language not in ("c", "objc"):
        rows.append(entry(text, 0, len(text.rstrip("\n")), "<top-level>", "<top-level>", kind="script"))
    unique = {}
    for row in rows:
        key = (row["owner"], row["kind"], row["name"], row["signature"])
        if key not in unique or int(row["has_body"]) > int(unique[key]["has_body"]):
            unique[key] = row
    rows = list(unique.values())
    for row in rows:
        row.update(language=language, file=rel, module=rel.split("/")[0], source_scope=scope_of(rel))
        row.pop("complexity", None)
    return rows


def collect():
    rows, files = [], 0
    app = os.path.join(ROOT, "apps", "FrsetNext")
    roots = [SRC, os.path.join(ROOT, "tools"), os.path.join(ROOT, "FRONT"),
             os.path.join(ROOT, "deploy"), os.path.join(ROOT, "docs", "30-测试"),
             os.path.join(app, "tools")]
    for root in roots:
        for base, dirs, names in os.walk(root):
            dirs[:] = sorted(d for d in dirs if not d.startswith(".") and d not in ("node_modules", "__pycache__"))
            for name in sorted(names):
                language = LANGUAGES.get(os.path.splitext(name)[1])
                if name.startswith("._") or not language or (language == "swift" and root == SRC):
                    continue
                path = os.path.join(base, name)
                files += 1
                rows.extend(scan(path, os.path.relpath(path, ROOT), language))
    for name in sorted(os.listdir(app)):
        language = LANGUAGES.get(os.path.splitext(name)[1])
        if name.startswith("._") or not language:
            continue
        path = os.path.join(app, name)
        if os.path.isfile(path):
            files += 1
            rows.extend(scan(path, os.path.relpath(path, ROOT), language))
    rows.sort(key=lambda r: (r["language"], r["file"], r["line"], r["name"]))
    return rows, files


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--files", nargs="+", help="定向更新原表中的仓库相对文件路径")
    args = parser.parse_args()
    previous = {(r["file"], r["owner"], r["name"], r["signature"]): r
                for r in read_csv(OUT)} if os.path.exists(OUT) else {}
    if args.files:
        targets = set(args.files)
        rows = [r for r in read_csv(OUT) if r["file"] not in targets]
        for rel in sorted(targets):
            language = LANGUAGES[os.path.splitext(rel)[1]]
            rows.extend(sorted(scan(os.path.join(ROOT, rel), rel, language),
                               key=lambda r: (int(r["line"]), r["name"])))
        files = len(targets)
    else:
        rows, files = collect()
    rules = load_mapping()
    for row in rows:
        if args.files and row["file"] not in targets:
            continue
        row["source_scope"] = scope_of(row["file"])
        old = previous.get((row["file"], row["owner"], row["name"], row["signature"]), {})
        feature_id, doc_path = map_decl(
            row["file"], row["owner"], row["name"], rules, repo_relative=True)
        row["feature_id"] = feature_id if feature_id != "未映射" else old.get("feature_id", feature_id)
        row["doc_path"] = doc_path if doc_path != "未映射" else old.get("doc_path", doc_path)
        row["perf_priority"] = old.get("perf_priority", "")
        for field in REVIEW_FIELDS:
            if field != "review_status" and old.get(field):
                row[field] = old[field]
    apply_reviews([r for r in rows if not args.files or r["file"] in targets])
    states = Counter(r["review_status"] for r in rows)
    function_rows = [r for r in rows if r["kind"] in ("func", "method", "init", "deinit", "subscript")]
    functions = Counter(r["language"] for r in function_rows)
    bodies = Counter(str(r.get("has_body", "")) for r in function_rows)
    print(f"文件 {files}；索引条目 {len(rows)}；函数类条目 {sum(functions.values())}；"
          f"脚本顶层 {sum(r['kind'] == 'script' for r in rows)}；语言 {dict(functions)}；状态 {dict(states)}")
    print(f"函数体标记 {bodies['1']}；无体声明 {bodies['0']}；"
          f"旧行待分类 {sum(v for k, v in bodies.items() if k not in ('0', '1'))}")
    if not args.check:
        write_csv(OUT, rows, FIELDS)
        print("已写入", os.path.relpath(OUT, ROOT))
    return 0


if __name__ == "__main__":
    sys.exit(main())
