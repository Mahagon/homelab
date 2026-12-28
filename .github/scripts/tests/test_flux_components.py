import pathlib
import re
import sys
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "k8s/flux/scripts"))

from render_components import (
    COMPONENTS,
    FLUX_VERSION,
    OUTPUT,
    pin_images,
)

DIGEST = "sha256:" + "a" * 64
MANIFEST = "".join(
    f"        image: ghcr.io/fluxcd/{name}:v1.2.3\n" for name in COMPONENTS
)


class PinImagesTests(unittest.TestCase):
    def test_appends_digest_and_keeps_tag(self) -> None:
        result = pin_images(MANIFEST, lambda _repository, _tag: DIGEST)
        for name in COMPONENTS:
            self.assertIn(f"image: ghcr.io/fluxcd/{name}:v1.2.3@{DIGEST}\n", result)

    def test_rejects_missing_component(self) -> None:
        with self.assertRaisesRegex(ValueError, "Expected images"):
            pin_images(MANIFEST.split("\n", 1)[1], lambda _repository, _tag: DIGEST)

    def test_rejects_invalid_digest(self) -> None:
        with self.assertRaisesRegex(ValueError, "No valid digest"):
            pin_images(MANIFEST, lambda _repository, _tag: "")


class CommittedManifestTests(unittest.TestCase):
    def test_matches_pinned_flux_version(self) -> None:
        text = OUTPUT.read_text(encoding="utf-8")
        self.assertIn(
            f"# Flux Version: {FLUX_VERSION}\n",
            text,
            "run k8s/flux/scripts/render_components.py after changing FLUX_VERSION",
        )

    def test_every_controller_image_has_a_digest(self) -> None:
        text = OUTPUT.read_text(encoding="utf-8")
        images = re.findall(r"(?m)^\s*(?:- )?image: (\S+)$", text)
        self.assertEqual(len(images), len(COMPONENTS))
        for image in images:
            self.assertRegex(
                image, r"^ghcr\.io/fluxcd/[a-z-]+:v[0-9.]+@sha256:[0-9a-f]{64}$"
            )


if __name__ == "__main__":
    unittest.main()
