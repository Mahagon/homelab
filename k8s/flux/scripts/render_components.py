#!/usr/bin/env python3
"""Render the Flux controller manifests with every image pinned by digest.

Needs the `flux` CLI. After changing FLUX_VERSION, run this script and commit
the result; a unit test fails while the two disagree.
"""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import urllib.request
from collections.abc import Callable
from pathlib import Path

# renovate: datasource=github-releases depName=fluxcd/flux2
FLUX_VERSION = "v2.10.2"
COMPONENTS = ("source-controller", "kustomize-controller", "helm-controller")
OUTPUT = Path(__file__).resolve().parents[1] / "flux-system" / "components.yaml"

IMAGE = re.compile(r"(?m)^(\s*(?:- )?image: )(ghcr\.io/(fluxcd/[a-z-]+):(v[0-9.]+))$")
DIGEST = re.compile(r"sha256:[0-9a-f]{64}")
INDEX_TYPES = (
    "application/vnd.oci.image.index.v1+json,"
    "application/vnd.docker.distribution.manifest.list.v2+json"
)
TIMEOUT_SECONDS = 30


def resolve_digest(repository: str, tag: str) -> str:
    """Return the multi-arch index digest of a public ghcr.io image."""
    token_url = f"https://ghcr.io/token?scope=repository:{repository}:pull"
    with urllib.request.urlopen(token_url, timeout=TIMEOUT_SECONDS) as response:
        token = json.load(response)["token"]
    request = urllib.request.Request(
        f"https://ghcr.io/v2/{repository}/manifests/{tag}",
        method="HEAD",
        headers={"Authorization": f"Bearer {token}", "Accept": INDEX_TYPES},
    )
    with urllib.request.urlopen(request, timeout=TIMEOUT_SECONDS) as response:
        return response.headers.get("Docker-Content-Digest", "")


def pin_images(manifest: str, resolver: Callable[[str, str], str]) -> str:
    """Append the digest to each controller image, requiring one per component."""
    pinned: list[str] = []

    def pin(match: re.Match[str]) -> str:
        prefix, image, repository, tag = match.groups()
        digest = resolver(repository, tag)
        if not DIGEST.fullmatch(digest):
            raise ValueError(f"No valid digest for {image}: {digest!r}")
        pinned.append(repository.removeprefix("fluxcd/"))
        return f"{prefix}{image}@{digest}"

    result = IMAGE.sub(pin, manifest)
    if sorted(pinned) != sorted(COMPONENTS):
        raise ValueError(f"Expected images for {COMPONENTS}, pinned {pinned}")
    return result


def main() -> int:
    """Write the pinned manifests next to the sync configuration."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--flux", default="flux", help="path to the flux CLI")
    args = parser.parse_args()
    manifest = subprocess.run(
        [
            args.flux,
            "install",
            "--export",
            f"--version={FLUX_VERSION}",
            f"--components={','.join(COMPONENTS)}",
        ],
        check=True,
        stdout=subprocess.PIPE,
        text=True,
    ).stdout
    OUTPUT.write_text(pin_images(manifest, resolve_digest), encoding="utf-8")
    print(f"Wrote {OUTPUT}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
