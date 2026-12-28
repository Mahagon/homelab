from __future__ import annotations

import importlib.util
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path


MODULE_PATH = Path(__file__).parents[1] / "renovate_compatibility.py"
SPEC = importlib.util.spec_from_file_location("renovate_compatibility", MODULE_PATH)
assert SPEC and SPEC.loader
compatibility = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = compatibility
SPEC.loader.exec_module(compatibility)


HELM_RELEASE = """
apiVersion: source.toolkit.fluxcd.io/v1
kind: HelmRepository
metadata:
  namespace: apps
  name: charts
spec:
  url: https://example.invalid/charts
---
apiVersion: helm.toolkit.fluxcd.io/v2
kind: HelmRelease
metadata:
  name: example
  namespace: apps
spec:
  chart:
    spec:
      chart: example-chart
      version: 1.2.3
      sourceRef:
        kind: HelmRepository
        name: charts
  values:
    domain: ${DOMAIN}
"""


class CompatibilityTest(unittest.TestCase):
    def test_parses_single_and_multi_source_applications(self) -> None:
        """Parse Helm sources from single- and multi-source Applications."""
        single = {
            "kind": "Application",
            "metadata": {"name": "replicator"},
            "spec": {
                "source": {
                    "repoURL": "https://example.invalid/charts",
                    "chart": "replicator",
                    "targetRevision": "1.2.3",
                },
                "destination": {"namespace": "kube-system"},
            },
        }
        multi = {
            "kind": "Application",
            "metadata": {"name": "argocd"},
            "spec": {
                "sources": [
                    {
                        "repoURL": "https://example.invalid/charts",
                        "chart": "argocd",
                        "targetRevision": "4.5.6",
                        "helm": {"values": "domain: ${DOMAIN}"},
                    },
                    {"repoURL": "git@example.invalid:repo.git", "path": "manifests"},
                ],
                "destination": {"namespace": "argocd"},
            },
        }

        single_sources = compatibility.helm_sources(single)
        multi_sources = compatibility.helm_sources(multi)

        self.assertEqual(single_sources[0].chart, "replicator")
        self.assertEqual(single_sources[0].namespace, "kube-system")
        self.assertEqual(len(multi_sources), 1)
        self.assertEqual(multi_sources[0].values, "domain: ${DOMAIN}")

    def test_parses_flux_helm_release(self) -> None:
        """Resolve a HelmRelease through the HelmRepository in the same file."""
        sources = compatibility.helm_sources_from_text(HELM_RELEASE)
        self.assertEqual(len(sources), 1)
        self.assertEqual(sources[0].application, "example")
        self.assertEqual(sources[0].namespace, "apps")
        self.assertEqual(sources[0].repository, "https://example.invalid/charts")
        self.assertEqual(sources[0].chart, "example-chart")
        self.assertEqual(sources[0].version, "1.2.3")
        self.assertEqual(sources[0].values, "domain: ${DOMAIN}\n")

    def test_rejects_helm_release_it_cannot_render(self) -> None:
        """Fail loudly instead of skipping a chart that cannot be rendered."""
        cases = {
            "not in the same file": ("  name: charts\nspec", "  name: other\nspec"),
            "missing: version": ("      version: 1.2.3\n", ""),
            "valuesFrom": ("  values:\n", "  valuesFrom: [{kind: Secret}]\n  values:\n"),
        }
        for message, (old, new) in cases.items():
            with self.subTest(message), self.assertRaisesRegex(ValueError, message):
                changed = HELM_RELEASE.replace(old, new)
                self.assertNotEqual(changed, HELM_RELEASE)
                compatibility.helm_sources_from_text(changed)

    def test_recognizes_helm_source_paths(self) -> None:
        """Accept both declaration files below k8s/apps and nothing else."""
        accepted = ("k8s/apps/a/application.yaml", "k8s/apps/a/manifests/helmrelease.yaml")
        rejected = ("k8s/apps/a/manifests/vpa.yaml", "k8s/flux/helmrelease.yaml")
        for path in accepted:
            self.assertTrue(compatibility.is_helm_source_path(Path(path)), path)
        for path in rejected:
            self.assertFalse(compatibility.is_helm_source_path(Path(path)), path)

    def test_substitutes_known_placeholders_and_preserves_runtime_variables(self) -> None:
        """Replace known placeholders while preserving runtime variables."""
        value = compatibility.substitute_placeholders("${DOMAIN} ${EMAIL} ${HACS_VERSION}")
        self.assertEqual(
            value,
            "example.invalid security@example.com ${HACS_VERSION}",
        )

    def test_extracts_unique_added_image_references(self) -> None:
        """Extract unique image references only from added diff lines."""
        diff = """--- a/pod.yaml
+++ b/pod.yaml
- image: old/image:1
+          image: ghcr.io/example/app:2@sha256:abc
+          image: ghcr.io/example/app:2@sha256:abc # duplicate
 context: image: ignored/example:1
"""
        self.assertEqual(
            compatibility.added_image_references(diff),
            ["ghcr.io/example/app:2@sha256:abc"],
        )

    def test_platform_detection_ignores_attestations(self) -> None:
        """Find supported platforms while ignoring attestation descriptors."""
        descriptor = {
            "manifests": [
                {"platform": {"os": "unknown", "architecture": "unknown"}},
                {"platform": {"os": "linux", "architecture": "amd64"}},
            ]
        }
        self.assertTrue(compatibility.supports_platform(descriptor, "linux", "amd64"))
        self.assertFalse(compatibility.supports_platform(descriptor, "linux", "arm64"))

    def test_single_manifest_uses_image_config_for_platform(self) -> None:
        """Use image configuration metadata for single-platform manifests."""
        def runner(command: list[str]) -> str:
            """Return fixture metadata for an image inspection command."""
            if command[-1] == "{{json .Manifest}}":
                return json.dumps({"digest": "sha256:good"})
            return json.dumps({"os": "linux", "architecture": "amd64"})

        compatibility.validate_image("example/app@sha256:good", runner)

    def test_pinned_tag_must_match_digest_and_platform(self) -> None:
        """Require pinned tags to match their digest and target platform."""
        descriptors = {
            "example/app:2@sha256:good": {
                "digest": "sha256:good",
                "manifests": [{"platform": {"os": "linux", "architecture": "amd64"}}],
            },
            "example/app:2": {
                "digest": "sha256:good",
                "manifests": [{"platform": {"os": "linux", "architecture": "amd64"}}],
            },
        }

        def runner(command: list[str]) -> str:
            """Return the descriptor fixture selected by image reference."""
            return json.dumps(descriptors[command[4]])

        compatibility.validate_image("example/app:2@sha256:good", runner)
        descriptors["example/app:2"]["digest"] = "sha256:moved"
        with self.assertRaisesRegex(ValueError, "not the pinned digest"):
            compatibility.validate_image("example/app:2@sha256:good", runner)
        compatibility.validate_image(
            "example/app:2@sha256:good", runner, require_tag_match=False
        )

    def test_helm_render_failure_propagates(self) -> None:
        """Propagate Helm rendering failures to the compatibility check."""
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            application = root / "k8s/apps/example/application.yaml"
            application.parent.mkdir(parents=True)
            application.write_text(
                """kind: Application
metadata:
  name: example
spec:
  source:
    repoURL: https://example.invalid/charts
    chart: example
    targetRevision: 1.2.3
  destination:
    namespace: example
""",
                encoding="utf-8",
            )

            def failing_runner(command: list[str]) -> str:
                """Raise a representative Helm rendering failure."""
                raise RuntimeError("helm failed")

            old_cwd = Path.cwd()
            try:
                os.chdir(root)
                with self.assertRaisesRegex(RuntimeError, "helm failed"):
                    compatibility.render_helm_sources(
                        [Path("k8s/apps/example/application.yaml")],
                        root / "output",
                        "1.36.3",
                        failing_runner,
                    )
            finally:
                os.chdir(old_cwd)
