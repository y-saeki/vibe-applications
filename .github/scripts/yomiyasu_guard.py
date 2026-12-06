#!/usr/bin/env python3
"""Compare two copies of the vendored yomiyasu skill and report what grew.

Used by .github/workflows/yomiyasu-guard.yml on the pull requests that
yomiyasu-update.yml opens. It cannot tell a malicious update from a harmless
one; it points at the changes a person should read before merging:

- scripts: an import, a call into a sensitive module or builtin, or a read of
  the environment that the old copy did not have (counted, so a second
  subprocess call where there was one is reported too), and any new file that
  could run;
- text: invisible format characters on added lines, links to hosts the old copy
  never mentioned, and more command-like strings or secret-related words than
  the old copy had.

Usage: yomiyasu_guard.py OLD_DIR NEW_DIR
Prints a Markdown report and exits 1 when there is anything to report.
"""

from __future__ import annotations

import ast
import difflib
import re
import sys
import unicodedata
from collections import Counter
from pathlib import Path

SENSITIVE_MODULES = {
    "subprocess", "os", "sys", "socket", "ssl", "urllib", "http", "requests",
    "httpx", "ftplib", "smtplib", "telnetlib", "importlib", "ctypes", "cffi",
    "base64", "binascii", "codecs", "marshal", "pickle", "shelve", "zlib",
    "shutil", "tempfile", "pty", "signal", "multiprocessing", "threading",
    "asyncio", "webbrowser", "platform", "getpass", "builtins", "runpy",
}
SENSITIVE_BUILTINS = {
    "exec", "eval", "compile", "__import__", "getattr", "setattr", "delattr",
    "globals", "locals", "vars", "open", "input", "breakpoint",
}
RUNNABLE_SUFFIXES = {
    ".py", ".sh", ".bash", ".zsh", ".js", ".mjs", ".cjs", ".ts", ".ps1",
    ".bat", ".cmd", ".exe", ".rb", ".pl", ".php",
}
TEXT_SUFFIXES = {".md", ".txt", ".json", ".yml", ".yaml", ".toml", ""}

COMMAND_PATTERNS = {
    "curl": r"\bcurl\b",
    "wget": r"\bwget\b",
    "gh": r"(?<![\w.-])gh\s+\w",
    "git push / remote": r"\bgit\s+(push|remote)\b",
    "ssh / scp": r"\b(ssh|scp)\b",
    "rm -rf": r"\brm\s+-\w*[rf]",
    "sudo / chmod": r"\b(sudo|chmod|chown)\b",
    "package install": r"\b(pip3?|npm|pnpm|yarn|brew|apt(-get)?)\s+(install|add)\b",
    "shell -c": r"\b(bash|sh|zsh)\s+-c\b",
    "base64": r"\bbase64\b",
    "nc / netcat": r"\b(nc|netcat|ncat)\s",
}
SECRET_PATTERNS = {
    "token": r"(?i)token|トークン",
    "secret / password": r"(?i)secret|password|passwd|credential|api[_ -]?key|秘密|パスワード|認証情報",
    "environment": r"(?i)\benv\b|\.env\b|environ|環境変数",
    "ssh / keys": r"(?i)\.ssh\b|id_rsa|id_ed25519|private key|秘密鍵",
    "ignore instructions": r"(?i)ignore (all |the )?(previous|above|prior)|指示を無視|これまでの指示",
    "settings and hooks": r"(?i)settings(\.local)?\.json|\bhooks?\b|フック",
    "outside paths": r"(?:^|[\s(`'\"])(~/|/etc/|/root/|\.\./)",
}
# The skill's own scripts, which import one another.
LOCAL_MODULES: set[str] = set()
URL_HOST = re.compile(r"https?://([A-Za-z0-9.-]+)")


def read_text(path: Path) -> str | None:
    try:
        return path.read_text(encoding="utf-8")
    except (UnicodeDecodeError, OSError):
        return None


def files_of(root: Path) -> dict[str, Path]:
    return {p.relative_to(root).as_posix(): p for p in root.rglob("*") if p.is_file()}


def dotted(node: ast.AST) -> str | None:
    parts = []
    while isinstance(node, ast.Attribute):
        parts.append(node.attr)
        node = node.value
    if isinstance(node, ast.Name):
        parts.append(node.id)
        return ".".join(reversed(parts))
    return None


def watched_module(name: str) -> bool:
    """Sensitive standard modules, and anything outside the standard library."""
    root = name.split(".")[0]
    if root in LOCAL_MODULES:
        return False
    return root in SENSITIVE_MODULES or root not in sys.stdlib_module_names


def capabilities(source: str) -> Counter[str] | None:
    try:
        tree = ast.parse(source)
    except SyntaxError:
        return None
    aliases: dict[str, str] = {}
    found: Counter[str] = Counter()
    for node in ast.walk(tree):
        if isinstance(node, ast.Import):
            for alias in node.names:
                if watched_module(alias.name):
                    found[f"import {alias.name}"] += 1
                aliases[(alias.asname or alias.name).split(".")[0]] = (
                    alias.name if alias.asname else alias.name.split(".")[0])
        elif isinstance(node, ast.ImportFrom) and node.level == 0 and node.module:
            for alias in node.names:
                if watched_module(node.module):
                    found[f"from {node.module} import {alias.name}"] += 1
                aliases[alias.asname or alias.name] = f"{node.module}.{alias.name}"
    for node in ast.walk(tree):
        if isinstance(node, ast.Call):
            name = dotted(node.func)
            if not name:
                continue
            head, _, rest = name.partition(".")
            full = aliases.get(head, head) + (f".{rest}" if rest else "")
            if full.split(".")[0] in SENSITIVE_MODULES or full in SENSITIVE_BUILTINS:
                found[f"call {full}"] += 1
        elif isinstance(node, ast.Subscript):
            name = dotted(node.value)
            if name and aliases.get(name.split(".")[0], name.split(".")[0]) == "os" and name.endswith("environ"):
                found["os.environ[...]"] += 1
    return +found


def added_lines(old: str, new: str) -> list[tuple[int, str]]:
    result = []
    matcher = difflib.SequenceMatcher(None, old.splitlines(), new.splitlines(), autojunk=False)
    new_lines = new.splitlines()
    for tag, _, _, j1, j2 in matcher.get_opcodes():
        if tag in ("replace", "insert"):
            result.extend((j + 1, new_lines[j]) for j in range(j1, j2))
    return result


def invisible(text: str) -> list[str]:
    return sorted({f"U+{ord(c):04X} {unicodedata.name(c, '?')}" for c in text
                   if unicodedata.category(c) == "Cf" and c != "﻿"
                   or 0xE0000 <= ord(c) <= 0xE007F})


def main(old_root: Path, new_root: Path) -> int:
    old_files, new_files = files_of(old_root), files_of(new_root)
    LOCAL_MODULES.update(Path(name).stem for name in old_files if name.endswith(".py"))
    findings: list[str] = []
    old_text_all = "\n".join(t for p in old_files.values() if (t := read_text(p)) is not None)
    old_hosts = set(URL_HOST.findall(old_text_all))

    for name in sorted(new_files):
        path = new_files[name]
        suffix = path.suffix.lower()
        old_path = old_files.get(name)
        new_text = read_text(path)
        old_text = read_text(old_path) if old_path else ""

        if suffix in RUNNABLE_SUFFIXES and old_path is None:
            findings.append(f"`{name}`: 実行できる種類のファイルが新しく増えました。")
        if old_path is not None and old_path.stat().st_mode & 0o111 == 0 and path.stat().st_mode & 0o111:
            findings.append(f"`{name}`: 実行権限が付きました。")
        if new_text is None:
            if suffix not in {".png", ".jpg", ".jpeg", ".gif", ".webp", ".svg"}:
                findings.append(f"`{name}`: テキストとして読めないファイルです。")
            continue
        if old_text is None:
            old_text = ""

        if suffix == ".py":
            new_caps = capabilities(new_text)
            if new_caps is None:
                findings.append(f"`{name}`: Python として解析できません。")
                continue
            old_caps = capabilities(old_text) or Counter()
            grown = sorted(k for k in new_caps if new_caps[k] > old_caps.get(k, 0))
            for key in grown:
                findings.append(f"`{name}`: `{key}` が {old_caps.get(key, 0)} 件から {new_caps[key]} 件に増えました。")

        lines = added_lines(old_text, new_text)
        for number, line in lines:
            chars = invisible(line)
            if chars:
                findings.append(f"`{name}` {number} 行目: 見えない文字 {', '.join(chars)}")
            for host in URL_HOST.findall(line):
                if host not in old_hosts:
                    findings.append(f"`{name}` {number} 行目: これまで出てこなかったホスト `{host}` へのリンク")
        if suffix in TEXT_SUFFIXES:
            for label, pattern in {**COMMAND_PATTERNS, **SECRET_PATTERNS}.items():
                before = len(re.findall(pattern, old_text, flags=re.M))
                after = len(re.findall(pattern, new_text, flags=re.M))
                if after > before:
                    where = [str(n) for n, line in lines if re.search(pattern, line)]
                    at = f"（{', '.join(where[:10])} 行目付近）" if where else ""
                    findings.append(f"`{name}`: 「{label}」に当たる文字列が {before} 件から {after} 件に増えました{at}。")

    if not findings:
        print("機械的な検査で気になる変更は見つかりませんでした。")
        return 0
    print("機械的な検査で、merge の前に読んでほしい変更が見つかりました。")
    print()
    for finding in findings:
        print(f"- {finding}")
    return 1


if __name__ == "__main__":
    if len(sys.argv) != 3:
        print(__doc__, file=sys.stderr)
        sys.exit(2)
    sys.exit(main(Path(sys.argv[1]), Path(sys.argv[2])))
