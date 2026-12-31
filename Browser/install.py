#!/usr/bin/python3
"""Compatibility entry point for older source-install instructions."""
from pathlib import Path
import subprocess

root = Path(__file__).resolve().parents[1]
subprocess.run(["bash", "Browser/build.sh"], cwd=root, check=True)
archive = root / "build/Agent-Orbit-Gemini-macOS-arm64.zip"
subprocess.run(["/usr/bin/open", "-R", str(archive)], check=True)
print("解压 ZIP 并打开 Agent Orbit Gemini.app，选择「安装或更新」。")
