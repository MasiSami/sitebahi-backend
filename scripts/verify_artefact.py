"""Verify a built artefact by its contents, never by its size.

Why this exists: an APK, an AAB and an Inno Setup installer are all
compressed containers, so a plain grep over the file finds nothing and a
size that looks right proves nothing. Every build so far has been checked
by hand; this does it the same way every time.

What it checks, per artefact, is that the compiled Dart snapshot contains
the strings the app cannot work without, and does NOT contain the ones
that would mean the wrong edition shipped:

  * the events endpoint, so the app can reach the backend at all;
  * samimasi5088@okaxis and "Saami Masi" -- where the money goes and the
    only name a payer may ever see;
  * payready / resetmail / not-authorized / throttled / "given up on" /
    "Could not finish signing in" -- the code paths added for the reset
    mail, the gateway handshake and the sign-in that used to spin;
  * no QrImage / qr_flutter / "Scan QR" anywhere, because a QR would show
    the account holder's real name;
  * "Everything is included" only in a store build -- a direct-distribution
    build has a paid tier, a store one does not.

Usage:
    python scripts/verify_artefact.py build/android/SITEBAHI-1.0.0-arm64.apk
    python scripts/verify_artefact.py build/windows/x64/runner/Release/data/app.so
    python scripts/verify_artefact.py --all

Exit code is 0 only when every artefact passes.
"""

from __future__ import annotations

import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

# (needle, must_be_present)
REQUIRED = [
    b"AKfycbxPxMGR0hYp",
    b"samimasi5088@okaxis",
    b"Saami Masi",
    b"payready",
    b"resetmail",
    b"not-authorized",
    b"Could not finish signing in",
    b"throttled",
    b"given up on",
]

FORBIDDEN = [
    b"QrImage",
    b"qr_flutter",
    b"Scan QR",
]

# Present in a store edition only: the store builds have no paid tier, so the
# plans screen says everything is included instead of selling anything.
STORE_ONLY = b"Everything is included"


def snapshot_bytes(path: Path) -> tuple[bytes, str]:
    """The compiled Dart blob out of whatever container this is."""
    if path.suffix in (".apk", ".aab"):
        with zipfile.ZipFile(path) as z:
            names = [n for n in z.namelist() if n.endswith("libapp.so")]
            if not names:
                raise SystemExit(f"{path.name}: no libapp.so inside -- not a Flutter build?")
            blob = b"".join(z.read(n) for n in names)
            return blob, f"{len(names)} libapp.so"
    # app.so from a Windows release build, or any raw snapshot.
    return path.read_bytes(), "raw"


def is_store(path: Path) -> bool:
    return "play" in path.name or "appstore" in path.name


def check(path: Path) -> bool:
    if not path.exists():
        print(f"  MISSING  {path}")
        return False
    blob, how = snapshot_bytes(path)
    mb = path.stat().st_size / (1024 * 1024)
    print(f"\n{path.name}  ({mb:.1f} MB, {how}, snapshot {len(blob) / (1024 * 1024):.1f} MB)")

    ok = True
    for needle in REQUIRED:
        if needle in blob:
            print(f"  ok       {needle.decode()}")
        else:
            print(f"  MISSING  {needle.decode()}")
            ok = False
    for needle in FORBIDDEN:
        if needle in blob:
            print(f"  PRESENT  {needle.decode()}  <- must not be here")
            ok = False
        else:
            print(f"  ok       no {needle.decode()}")

    store = is_store(path)
    has = STORE_ONLY in blob
    if store and not has:
        print(f"  MISSING  {STORE_ONLY.decode()}  <- store build has no paid tier")
        ok = False
    elif not store and has:
        print(f"  PRESENT  {STORE_ONLY.decode()}  <- this is not a store build")
        ok = False
    else:
        print(f"  ok       {'store' if store else 'direct'} edition tier copy")

    return ok


def default_targets() -> list[Path]:
    out = sorted((ROOT / "build" / "android").glob("SITEBAHI-*.a*"))
    win = ROOT / "build" / "windows" / "x64" / "runner" / "Release" / "data" / "app.so"
    if win.exists():
        out.append(win)
    return out


def main(argv: list[str]) -> int:
    args = [a for a in argv if a != "--all"]
    targets = [Path(a) if Path(a).is_absolute() else ROOT / a for a in args] or default_targets()
    if not targets:
        print("Nothing to check -- no artefacts found under build/.")
        return 1
    results = [check(p) for p in targets]
    print(f"\n{sum(results)}/{len(results)} artefacts verified.")
    return 0 if all(results) else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
