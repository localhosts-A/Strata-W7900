#!/usr/bin/env python3
"""Compatibility entry point for notebooks using the root tools directory."""

from pathlib import Path
from runpy import run_path

if __name__ == "__main__":
    run_path(str(Path(__file__).resolve().parents[1] / "terminal" / "tools" / "mtp_qwen4_rt.py"), run_name="__main__")
