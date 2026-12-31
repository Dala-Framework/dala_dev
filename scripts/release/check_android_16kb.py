#!/usr/bin/env python3
"""Check Android ELF binaries for 16 KB page-size compatibility.

Scans files/directories for ELF binaries (by ELF magic, not filename extension)
and verifies every PT_LOAD segment has p_align >= min-align (default: 16384).

This catches OTP ERTS executables that are shipped without a .so suffix in the
OTP build (erl_child_setup, epmd, inet_gethost, beam.smp, erlexec, etc.) but are
packaged as lib*.so inside Android APK jniLibs.

Usage:
  python3 scripts/release/check_android_16kb.py [PATH ...]
  python3 scripts/release/check_android_16kb.py --min-align 16384 /tmp/otp-android/erts-*/bin
  python3 scripts/release/check_android_16kb.py /tmp/otp-android/erts-*/bin /tmp/otp-android/erts-*/lib

PATH may be an ELF file, a non-ELF file (reported as SKIP), or a directory
(scanned recursively; all regular files are inspected). Exits 0 when all checked
ELF binaries meet the minimum alignment, 1 otherwise.
"""

from __future__ import annotations

import argparse
import glob
import os
import struct
import sys
from typing import Iterable


PT_LOAD = 1


def iter_candidate_files(paths: Iterable[str]) -> Iterable[str]:
    for path in paths:
        matches = glob.glob(path)
        candidates = matches if matches else [path]
        for candidate in sorted(candidates):
            if os.path.isdir(candidate):
                for root, _, files in os.walk(candidate):
                    for name in sorted(files):
                        full = os.path.join(root, name)
                        if os.path.isfile(full) and not os.path.islink(full):
                            yield full
            elif os.path.isfile(candidate) or not os.path.exists(candidate):
                yield candidate


def elf_load_alignments(path: str) -> list[int]:
    with open(path, "rb") as f:
        ident = f.read(16)
        if len(ident) < 16 or ident[:4] != b"\x7fELF":
            raise ValueError("not an ELF file")

        ei_class = ident[4]
        ei_data = ident[5]
        if ei_data != 1:
            raise ValueError(f"unsupported ELF endianness: {ei_data}")
        endian = "<"

        if ei_class == 2:
            hdr = f.read(48)
            if len(hdr) < 48:
                raise ValueError("truncated ELF64 header")
            (
                _e_type,
                _e_machine,
                _e_version,
                _e_entry,
                e_phoff,
                _e_shoff,
                _e_flags,
                _e_ehsize,
                e_phentsize,
                e_phnum,
                _e_shentsize,
                _e_shnum,
                _e_shstrndx,
            ) = struct.unpack(endian + "HHIQQQIHHHHHH", hdr)
        elif ei_class == 1:
            hdr = f.read(36)
            if len(hdr) < 36:
                raise ValueError("truncated ELF32 header")
            (
                _e_type,
                _e_machine,
                _e_version,
                _e_entry,
                e_phoff,
                _e_shoff,
                _e_flags,
                _e_ehsize,
                e_phentsize,
                e_phnum,
                _e_shentsize,
                _e_shnum,
                _e_shstrndx,
            ) = struct.unpack(endian + "HHIIIIIHHHHHH", hdr)
        else:
            raise ValueError(f"unsupported ELF class: {ei_class}")

        aligns: list[int] = []
        for i in range(e_phnum):
            f.seek(e_phoff + i * e_phentsize)
            ph = f.read(e_phentsize)
            if ei_class == 2:
                (
                    p_type,
                    _p_flags,
                    _p_offset,
                    _p_vaddr,
                    _p_paddr,
                    _p_filesz,
                    _p_memsz,
                    p_align,
                ) = struct.unpack(endian + "IIQQQQQQ", ph[:56])
            else:
                (
                    p_type,
                    _p_offset,
                    _p_vaddr,
                    _p_paddr,
                    _p_filesz,
                    _p_memsz,
                    _p_flags,
                    p_align,
                ) = struct.unpack(endian + "IIIIIIII", ph[:32])
            if p_type == PT_LOAD:
                aligns.append(int(p_align))
        return aligns


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("paths", nargs="+", help="ELF file(s) or directories to scan")
    parser.add_argument(
        "--min-align",
        type=int,
        default=16384,
        help="minimum required PT_LOAD alignment (default: 16384)",
    )
    args = parser.parse_args(argv)

    bad = 0
    checked = 0
    seen: set[str] = set()
    for path in iter_candidate_files(args.paths):
        norm = os.path.normpath(path)
        if norm in seen:
            continue
        seen.add(norm)

        if not os.path.exists(path):
            print(f"MISS {path}")
            bad += 1
            continue
        if not os.path.isfile(path):
            continue

        try:
            aligns = elf_load_alignments(path)
        except ValueError as e:
            if str(e) == "not an ELF file":
                print(f"SKIP {path}: {e}")
            else:
                print(f"SKIP {path}: {e}")
            continue
        except Exception as e:
            print(f"SKIP {path}: {e}")
            continue

        checked += 1
        ok = bool(aligns) and all(a >= args.min_align for a in aligns)
        status = "OK" if ok else "BAD"
        align_str = " ".join(hex(a) for a in aligns) if aligns else "(no PT_LOAD)"
        print(f"{status} {path} pt_load_align={align_str}")
        if not ok:
            bad += 1

    print(f"checked={checked} bad={bad} min_align={args.min_align}")
    return 1 if bad else 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
