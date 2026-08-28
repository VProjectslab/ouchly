#!/usr/bin/env python3
"""Checks Swift sources for the traps this project already fell into.

A full build only works on a Mac (SwiftUI and AppKit do not exist on Linux),
so this catches what can be caught by reading the text. Every rule was added
AFTER something actually broke, never "just in case".

Run:   python3 tools/check.py
Exit:  0 — clean, 1 — findings.
"""
import os
import re
import sys

SRC = os.path.join(os.path.dirname(__file__), "..", "Sources")
DEPLOY_TARGET = 13          # .macOS(.v13) in Package.swift

problems = []


def swift_files():
    for root, _, files in os.walk(SRC):
        for f in files:
            if f.endswith(".swift"):
                yield os.path.join(root, f)


def check_onchange(path, text):
    """The parameterless onChange arrived in macOS 14 — on 13 the build fails."""
    for i, line in enumerate(text.splitlines(), 1):
        if ".onChange(of:" in line and DEPLOY_TARGET < 14:
            # old form: { _ in ... } or { value in ... }
            if not re.search(r"\{\s*\w+\s+in", line):
                problems.append(
                    f"{path}:{i}: parameterless onChange needs macOS 14, "
                    f"but the deployment target is {DEPLOY_TARGET}. Use: {{ _ in ... }}")


def check_exhaustive_switch(path, text):
    """A switch over our own enums must cover every case or carry a default."""
    enums = {}
    for m in re.finditer(r"enum\s+(\w+)[^{]*\{(.*?)\n\}", text, re.S):
        name, body = m.group(1), m.group(2)
        cases = re.findall(r"case\s+(\w+)", body)
        # plain enums only, no associated values
        if cases and "(" not in body.split("case")[1][:40]:
            enums[name] = set(cases)

    for m in re.finditer(r"switch\s+self\s*\{(.*?)\n(\s*)\}", text, re.S):
        block = m.group(1)
        if "default:" in block:
            continue
        # One branch may list several cases — "case .sitting, .sittingTail:" —
        # so collect them all, not just the first.
        used = set()
        for branch in re.findall(r"case\s+([^:]+):", block):
            used.update(re.findall(r"\.(\w+)", branch))
        for name, all_cases in enums.items():
            if used and used.issubset(all_cases):
                missing = all_cases - used
                if missing:
                    line = text[:m.start()].count("\n") + 1
                    problems.append(
                        f"{path}:{line}: switch over {name} does not cover "
                        f"{sorted(missing)} and has no default")
                break


def check_timers(path, text):
    """Timer.scheduledTimer stalls while a menu is open — it needs .common."""
    for i, line in enumerate(text.splitlines(), 1):
        if "Timer.scheduledTimer" in line:
            problems.append(
                f"{path}:{i}: Timer.scheduledTimer freezes while a menu is open "
                f"or a slider is dragged. Use: Timer(...) + RunLoop.main.add(t, forMode: .common)")


def check_readability_eof(path, text):
    """A readabilityHandler not cleared on EOF spins the process at 100% CPU."""
    if "readabilityHandler = {" not in text:
        return
    # the handler must clear itself when the read returns nothing
    if "readabilityHandler = nil" not in text:
        line = text[:text.index("readabilityHandler = {")].count("\n") + 1
        problems.append(
            f"{path}:{line}: readabilityHandler is never cleared on EOF. "
            f"Once the process on the other end dies, the handler is called "
            f"forever — 100% CPU on a dead pipe.")


def check_hardware_restore(path, text):
    """House rule: if you change a hardware setting, put it back.

    Three checks, each standing on a real breakage:
    1) restoration exists at all;
    2) factory values come from a snapshot FILE, not from the current registry
       state — otherwise a run following a crash reads OUR value and records
       it as the factory one;
    3) no guessing of the form "if it holds our number, the original was 0" —
       zero in ReportInterval means "this sensor reports nothing, ever".
    """
    if "IORegistryEntrySetCFProperty" not in text:
        return
    if "restore" not in text.lower():
        problems.append(
            f"{path}: writes to the IORegistry with no visible restoration. "
            f"Hardware settings must be handed back on exit.")
    if "baselineFile" not in text:
        problems.append(
            f"{path}: factory sensor values must be read from the snapshot file "
            f"(baselineFile), or after a crash our own value gets taken for "
            f"the original.")
    if re.search(r"==\s*reportIntervalMicros\s*\)\s*\?", text):
        problems.append(
            f"{path}: the factory value is being guessed from the current registry "
            f"state. That is how the ambient-light setting was lost once — snapshot only.")


def main():
    for path in swift_files():
        text = open(path, encoding="utf-8").read()
        short = os.path.relpath(path, os.path.join(SRC, ".."))
        check_onchange(short, text)
        check_exhaustive_switch(short, text)
        check_timers(short, text)
        check_readability_eof(short, text)
        check_hardware_restore(short, text)

    if problems:
        print(f"Problems found: {len(problems)}\n")
        for p in problems:
            print(" ", p)
        return 1
    print("Clean: onChange ✓  switch ✓  timers ✓  pipe EOF ✓  hardware restore ✓")
    return 0


if __name__ == "__main__":
    sys.exit(main())
