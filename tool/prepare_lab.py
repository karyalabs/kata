"""Create an isolated native runner for the Flutter lab and print its path."""

import argparse
import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path


def prepare(platform: str) -> Path:
    root = Path(__file__).resolve().parents[1]
    example = root / "example"
    runner = Path(tempfile.mkdtemp(prefix="kata-lab-"))

    subprocess.run(
        [
            "flutter",
            "create",
            "--empty",
            "--no-pub",
            "--project-name=kata_lab",
            f"--platforms={platform}",
            str(runner),
        ],
        stdout=sys.stderr,
        check=True,
    )
    for directory in ("lib", "assets"):
        shutil.copytree(example / directory, runner / directory, dirs_exist_ok=True)

    # Keep the lab's dependencies and assets. The temporary project lives
    # outside the workspace and resolves both unpublished packages locally.
    manifest = (example / "pubspec.yaml").read_text()
    standalone = manifest.replace("resolution: workspace\n", "")
    (runner / "pubspec.yaml").write_text(standalone)
    overrides = {
        name: {"path": str(root / "packages" / name)}
        for name in ("kata", "kata_flutter")
    }
    (runner / "pubspec_overrides.yaml").write_text(
        json.dumps({"dependency_overrides": overrides}, indent=2) + "\n"
    )
    return runner


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "platform", choices=["android", "ios", "linux", "macos", "windows"]
    )
    print(prepare(parser.parse_args().platform))
