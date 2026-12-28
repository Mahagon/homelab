from __future__ import annotations

import importlib.util
import sys
import unittest
from pathlib import Path


SCRIPTS = Path(__file__).parents[1]
sys.path.insert(0, str(SCRIPTS))
MODULE_PATH = SCRIPTS / "kubernetes_inventory.py"
SPEC = importlib.util.spec_from_file_location("kubernetes_inventory", MODULE_PATH)
assert SPEC and SPEC.loader
inventory = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = inventory
SPEC.loader.exec_module(inventory)


class KubernetesInventoryTest(unittest.TestCase):
    def test_extracts_images_from_containers_and_embedded_yaml(self) -> None:
        """Extract explicit images from ordinary and embedded YAML."""
        manifest = """
containers:
  - name: app
    image: ghcr.io/example/app:2@sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
helperPod.yaml: |
  containers:
    - image: busybox:1.38@sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
ignored: image: context-only
"""
        self.assertEqual(
            inventory.image_references(manifest),
            {
                "ghcr.io/example/app:2@sha256:" + "a" * 64,
                "busybox:1.38@sha256:" + "b" * 64,
            },
        )

    def test_ignores_helm_style_image_maps(self) -> None:
        """Skip Helm values that split an image into repository and tag keys."""
        values = """
admissionController:
  image:
    repository: registry.example/app
    tag: 1.0.0@sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc
  certGen:
    image:
      repository: registry.example/certgen
containers:
  - image: busybox:1.38@sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
"""
        self.assertEqual(
            inventory.image_references(values),
            {"busybox:1.38@sha256:" + "b" * 64},
        )

    def test_rendered_inventory_ignores_helm_test_hooks(self) -> None:
        """Exclude Helm test-hook images from the deployed inventory."""
        rendered = """
apiVersion: apps/v1
kind: Deployment
metadata:
  name: app
spec:
  template:
    spec:
      initContainers:
        - name: init
          image: example/init:1
      containers:
        - name: app
          image: example/app:1
---
apiVersion: v1
kind: Pod
metadata:
  name: test
  annotations:
    helm.sh/hook: test
spec:
  containers:
    - name: test
      image: example/test:1
"""
        self.assertEqual(
            inventory.workload_image_references(rendered),
            {"example/app:1", "example/init:1"},
        )

    def test_explicit_images_require_tag_and_digest(self) -> None:
        """Require explicit images to carry readable tags and digests."""
        inventory.validate_explicit_pin("example/app:1@sha256:" + "a" * 64)
        with self.assertRaisesRegex(ValueError, "sha256"):
            inventory.validate_explicit_pin("example/app:1")
        with self.assertRaisesRegex(ValueError, "human-readable tag"):
            inventory.validate_explicit_pin("example/app@sha256:" + "a" * 64)

    def test_matrix_deduplicates_and_scopes_image_allowlists(self) -> None:
        """Deduplicate targets and select repository-specific allowlists."""
        cloudflared = "cloudflare/cloudflared:1@sha256:" + "a" * 64
        app = "ghcr.io/example/app:2@sha256:" + "b" * 64
        external_dns = "registry.k8s.io/external-dns/external-dns:v0.22.0@sha256:" + "c" * 64
        entries = inventory.matrix_entries({cloudflared, app, external_dns}, {app})

        self.assertEqual(
            [entry["image"] for entry in entries], [cloudflared, app, external_dns]
        )
        self.assertEqual(entries[0]["source"], "raw")
        self.assertEqual(
            entries[0]["ignorefile"],
            inventory.IMAGE_IGNORE_FILES["cloudflare/cloudflared"],
        )
        self.assertEqual(entries[1]["source"], "raw+helm")
        self.assertEqual(entries[1]["ignorefile"], inventory.DEFAULT_IGNORE)
        self.assertEqual(
            entries[2]["ignorefile"],
            inventory.IMAGE_IGNORE_FILES["registry.k8s.io/external-dns/external-dns"],
        )

    def test_renovate_uses_its_image_specific_allowlist(self) -> None:
        """Select the Renovate allowlist if that tooling image is inventoried."""
        renovate = "ghcr.io/renovatebot/renovate:44.79.6@sha256:" + "d" * 64
        self.assertEqual(
            inventory.ignore_file(renovate),
            inventory.IMAGE_IGNORE_FILES["ghcr.io/renovatebot/renovate"],
        )

    def test_home_assistant_uses_its_image_specific_allowlist(self) -> None:
        """Select the Home Assistant allowlist for its explicit image."""
        home_assistant = (
            "ghcr.io/home-assistant/home-assistant:2026.9.2@sha256:" + "e" * 64
        )
        self.assertEqual(
            inventory.ignore_file(home_assistant),
            inventory.IMAGE_IGNORE_FILES["ghcr.io/home-assistant/home-assistant"],
        )

    def test_external_dns_uses_its_image_specific_allowlist(self) -> None:
        """Select the external-dns allowlist for its rendered Helm image."""
        external_dns = "registry.k8s.io/external-dns/external-dns:v0.22.0"
        self.assertEqual(
            inventory.ignore_file(external_dns),
            inventory.IMAGE_IGNORE_FILES[
                "registry.k8s.io/external-dns/external-dns"
            ],
        )

    def test_matrix_prefers_a_pinned_copy_of_the_same_tag(self) -> None:
        """Prefer an immutable reference when raw and Helm tags overlap."""
        pinned = "quay.io/example/app:v1@sha256:" + "a" * 64
        entries = inventory.matrix_entries({pinned}, {"quay.io/example/app:v1"})
        self.assertEqual(len(entries), 1)
        self.assertEqual(entries[0]["image"], pinned)
        self.assertEqual(entries[0]["source"], "raw+helm")

    def test_category_is_stable_across_tag_and_digest_updates(self) -> None:
        """Keep Code Scanning categories stable across image updates."""
        old = "ghcr.io/example/app:1@sha256:" + "a" * 64
        new = "ghcr.io/example/app:2@sha256:" + "b" * 64
        self.assertEqual(inventory.scan_category(old), inventory.scan_category(new))

    def test_helm_sources_can_be_loaded_from_historical_text(self) -> None:
        """Load Helm source metadata from historical HelmRelease YAML."""
        text = """
apiVersion: source.toolkit.fluxcd.io/v1
kind: HelmRepository
metadata:
  name: example
spec:
  url: https://example.invalid/charts
---
apiVersion: helm.toolkit.fluxcd.io/v2
kind: HelmRelease
metadata:
  name: example
  namespace: example
spec:
  chart:
    spec:
      chart: example
      version: 1.2.3
      sourceRef:
        kind: HelmRepository
        name: example
"""
        sources = inventory.helm_sources_from_text(text)
        self.assertEqual(len(sources), 1)
        self.assertEqual(sources[0].chart, "example")


if __name__ == "__main__":
    unittest.main()
