"""Rebuild the native interface inputs from a trusted companion checkout.

Run npm ci in the website checkout first. This script needs Node, Dart, and
fonttools[woff]. The default command compares files without touching the app.
Use --write to refresh the generated files, then inspect the diff and tests.
"""

import argparse
import filecmp
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory


APP = Path(__file__).resolve().parents[2]
STEPS = (
    "ui/sync_edition_data.mjs",
    "ui/sync_shrine.mjs",
    "ui/sync_site_icons.mjs",
    "ui/sync_site_routes.mjs",
    "sync_site_archive.mjs",
    "sync_site_guide.mjs",
    "sync_room_reference.mjs",
    "sync_live2d_semantics.mjs",
    "sync_privacy_policy.mjs",
    "sync_site_i18n.mjs",
)


def generate(website, staging):
    """Snapshot inputs out of tree, so a failed import can't leave a half-update."""
    for folder in (
        "assets/images",
        "assets/site",
        "lib/core",
        "lib/live2d",
        "lib/features/site",
        "lib/features/game",
        "lib/features/pixel",
        "test/fixtures",
        "tool/ui",
    ):
        (staging / folder).mkdir(parents=True, exist_ok=True)
    for source in (
        "tool/ui/shrine_surface.js",
        "tool/ui/room_status.json",
        "tool/native_ui_copy.json",
        # Preserve native form labels while refreshing web instructions.
        "assets/site/play-testing.json",
    ):
        shutil.copyfile(APP / source, staging / source)

    def run(program, *args):
        subprocess.run([program, *args], cwd=staging, check=True)

    run(sys.executable, APP / "tool/ui/sync_edition.py", website)
    for script in STEPS:
        run("node", APP / "tool" / script, website)
    run("dart", "format", "--language-version=3.13", "lib")
    return sorted(
        path.relative_to(staging)
        for folder in ("assets", "lib", "test")
        for path in (staging / folder).rglob("*")
        if path.is_file()
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("website", type=Path, help="trusted tsukuyomi-space checkout")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--check", action="store_true", help="compare only (default)")
    mode.add_argument("--write", action="store_true", help="refresh generated files")
    args = parser.parse_args()
    website = args.website.resolve(strict=True)
    if not (website / "src/frontend/router/index.js").is_file():
        parser.error("Expected the website checkout with src/frontend/router/index.js")
    if not (website / "node_modules").is_dir():
        parser.error("Run npm ci in the website checkout first")
    with TemporaryDirectory(prefix="tsukuyomi-frontend-") as temp:
        staging = Path(temp)
        files = generate(website, staging)
        changed = [
            path
            for path in files
            if not (APP / path).is_file()
            or not filecmp.cmp(staging / path, APP / path, shallow=False)
        ]
        # The dedicated artwork tree has no manually authored files. Report
        # obsolete entries for review. Never delete files from a working tree.
        obsolete = sorted(
            path.relative_to(APP)
            for path in (APP / "assets/edition").rglob("*")
            if path.is_file()
            and not path.name.startswith(".")
            and path.relative_to(APP) not in files
        )
        print(f"{len(files)} outputs, {len(changed)} changed, {len(obsolete)} obsolete")
        for path in changed:
            print(f"  {'refresh' if args.write else 'diff'}  {path}")
            if args.write:
                (APP / path).parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(staging / path, APP / path)
        for path in obsolete:
            print(f"  review  {path}")
        return int(bool(obsolete or (changed and not args.write)))


if __name__ == "__main__":
    sys.exit(main())
