#!/usr/bin/env python3
"""Compare AdKit adapter versions against Podfile.lock, pub.dev, and CocoaPods Trunk.

Standard library only (Python 3.9+). Run from the adkit repository root.
"""
from __future__ import annotations

import json
import re
import sys
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[4]
PODFILE_LOCK = ROOT / "example" / "ios" / "Podfile.lock"

ADAPTERS = [
    ("adkit_csj", "Ads-CN", r"Ads-CN/BUAdSDK"),
    ("adkit_gdt", "GDTMobSDK", r"GDTMobSDK"),
    ("adkit_ks", "KSAdSDK", r"KSAdSDK"),
]

STABLE_VER_RE = re.compile(r"^\d+(?:\.\d+)*$")


def ver_tuple(v: str) -> tuple[int, ...]:
    return tuple(int(part) for part in v.split("."))


def fetch_json(url: str) -> dict:
    req = urllib.request.Request(url, headers={"User-Agent": "adkit-sdk-check/1.0"})
    with urllib.request.urlopen(req, timeout=20) as resp:
        return json.loads(resp.read().decode("utf-8"))


def latest_cocoapods_stable(pod_name: str) -> tuple[str, str]:
    data = fetch_json(f"https://trunk.cocoapods.org/api/v1/pods/{pod_name}")
    stable = [
        v for v in data.get("versions", []) if STABLE_VER_RE.fullmatch(v.get("name", ""))
    ]
    if not stable:
        return ("unknown", "")
    latest = max(stable, key=lambda v: ver_tuple(v["name"]))
    created = (latest.get("created_at") or "")[:10]
    return (latest["name"], created)


def latest_pub_version(pkg_name: str) -> str:
    try:
        data = fetch_json(f"https://pub.dev/api/packages/{pkg_name}")
        return data.get("latest", {}).get("version", "unknown")
    except urllib.error.HTTPError as exc:
        if exc.code == 404:
            return "unpublished"
        raise


def read_repo_versions(pkg_name: str, dep_pattern: str) -> tuple[str, str, str]:
    pkg_dir = ROOT / "packages" / pkg_name
    pubspec = (pkg_dir / "pubspec.yaml").read_text(encoding="utf-8")
    podspec = (pkg_dir / "ios" / f"{pkg_name}.podspec").read_text(encoding="utf-8")

    m_pub = re.search(r"^version:\s*([^\s]+)", pubspec, re.M)
    m_pod = re.search(r"s\.version\s*=\s*['\"]([^'\"]+)['\"]", podspec)
    m_dep = re.search(
        rf"s\.dependency\s+['\"]{dep_pattern}['\"],\s*['\"]([^'\"]+)['\"]", podspec
    )
    pub_ver = m_pub.group(1) if m_pub else "unknown"
    pod_ver = m_pod.group(1) if m_pod else "unknown"
    sdk_constraint = m_dep.group(1) if m_dep else "unknown"
    return (pub_ver, pod_ver, sdk_constraint)


def read_lock_version(dep_pattern: str) -> str:
    if not PODFILE_LOCK.is_file():
        return "missing"
    text = PODFILE_LOCK.read_text(encoding="utf-8")
    m = re.search(rf"^  - {dep_pattern} \((\d+(?:\.\d+)*)\)", text, re.M)
    return m.group(1) if m else "not-found"


def main() -> int:
    print(
        "| Package | Repo / Podspec / pub.dev | Podspec SDK | Podfile.lock | CocoaPods Latest | Status |"
    )
    print("| --- | --- | --- | --- | --- | --- |")

    upgrades: list[str] = []
    warnings: list[str] = []

    for pkg_name, pod_name, dep_pattern in ADAPTERS:
        pub_ver, pod_ver, sdk_constraint = read_repo_versions(pkg_name, dep_pattern)
        lock_ver = read_lock_version(dep_pattern)
        pub_dev_ver = latest_pub_version(pkg_name)
        trunk_ver, trunk_date = latest_cocoapods_stable(pod_name)

        if pub_ver != pod_ver:
            warnings.append(
                f"{pkg_name}: pubspec ({pub_ver}) != podspec ({pod_ver})"
            )

        status = "up-to-date"
        if (
            STABLE_VER_RE.fullmatch(lock_ver)
            and STABLE_VER_RE.fullmatch(trunk_ver)
            and ver_tuple(trunk_ver) > ver_tuple(lock_ver)
        ):
            status = f"UPGRADE ({lock_ver} -> {trunk_ver})"
            upgrades.append(f"{pkg_name}: {pod_name} {lock_ver} -> {trunk_ver}")
        elif not STABLE_VER_RE.fullmatch(lock_ver) or not STABLE_VER_RE.fullmatch(
            trunk_ver
        ):
            status = "check manually"

        trunk_cell = f"{trunk_ver} ({trunk_date})" if trunk_date else trunk_ver
        print(
            f"| `{pkg_name}` | `{pub_ver}` / `{pod_ver}` / `{pub_dev_ver}` "
            f"| `{sdk_constraint}` | `{lock_ver}` | `{trunk_cell}` | {status} |"
        )

    print()
    if warnings:
        for w in warnings:
            print(f"WARNING: {w}", file=sys.stderr)
    if upgrades:
        print("Upgrades available:")
        for u in upgrades:
            print(f"  - {u}")
    else:
        print("All native iOS SDKs are at their latest CocoaPods Trunk stable versions.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
