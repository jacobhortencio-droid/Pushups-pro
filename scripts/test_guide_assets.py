"""Validate the packaged incline, wall and knee guides without Blender, Android or network."""
import json
import math
from pathlib import Path
import struct
import unittest

MODELS = Path(__file__).resolve().parents[1] / "assets/models"


class GuideTestBase:
    @classmethod
    def setUpClass(cls):
        raw = (MODELS / cls.asset).read_bytes()
        magic, version, size, ji, chunk = struct.unpack_from("<4sIIII", raw)
        if (magic, version, size, chunk) != (b"glTF", 2, len(raw), 0x4E4F534A):
            raise ValueError("Invalid GLB header")
        cls.size = size
        cls.doc = json.loads(raw[20:20+ji])
        length, binary_chunk = struct.unpack_from("<II", raw, 20+ji)
        if binary_chunk != 0x004E4942 or 28+ji+length != size:
            raise ValueError("Invalid GLB binary block")
        cls.binary = raw[28+ji:]
        cls.nodes = {node["name"]: (i, node)
                     for i, node in enumerate(cls.doc["nodes"])}

    def _samples(self, index, dim):
        accessor = self.doc["accessors"][index]
        self.assertEqual(accessor["componentType"], 5126)
        view = self.doc["bufferViews"][accessor["bufferView"]]
        stride = view.get("byteStride", dim*4)
        base = view.get("byteOffset", 0)+accessor.get("byteOffset", 0)
        return [struct.unpack_from(f"<{dim}f", self.binary, base+i*stride)
                for i in range(accessor["count"])]

    def _channel(self, node, channel_path, dim):
        animation, = self.doc["animations"]
        index, _ = self.nodes[node]
        channels = [c for c in animation["channels"]
                    if c["target"] == {"node": index, "path": channel_path}]
        channel, = channels
        sampler = animation["samplers"][channel["sampler"]]
        self.assertEqual(sampler.get("interpolation", "LINEAR"), "LINEAR")
        return (self._samples(sampler["input"], 1),
                self._samples(sampler["output"], dim))

    def assert_no_external_resources(self):
        for kind in ("buffers", "images"):
            self.assertTrue(all("uri" not in entry
                                for entry in self.doc.get(kind, [])))
        self.assertEqual(self.doc.get("extensionsRequired", []), [])


class InclineGuideTest(GuideTestBase, unittest.TestCase):
    asset = "push_up_incline.glb"

    def test_package_is_small_embedded_and_uses_one_synchronised_clip(self):
        self.assertLess(self.size, 340 * 1024)
        self.assert_no_external_resources()
        clip, = self.doc["animations"]
        self.assertEqual(clip["name"], "InclinePushUp")
        self.assertGreater(len(clip["channels"]), 25)
        targets = {c["target"]["node"] for c in clip["channels"]}
        for nm in ("Palm_L", "Palm_R", "Shoe_L", "Shoe_R",
                   "Stable platform | surface", "Ground"):
            self.assertNotIn(self.nodes[nm][0], targets)
        self.assertEqual(self.doc.get("extensionsRequired", []), [])

    def test_stylised_human_details_reuse_meshes_without_external_textures(self):
        for name in ("Face | head and jaw", "Cropped hair", "Nose",
                     "Short sleeve_L", "Shorts leg_R", "Shoe sole"):
            self.assertIn("mesh", self.nodes[name][1])
        self.assertEqual(self.nodes["Forearm_L"][1]["mesh"],
                         self.nodes["Forearm_R"][1]["mesh"])
        self.assertEqual(self.doc.get("images", []), [])
        self.assertLess(self.size, 280*1024)

    def test_hand_contacts_and_body_motion_after_export(self):
        # Export uses glTF Y-up. With sampled linear translation, equality
        # at every shared key also bounds the in-between wrist centres.
        for side in ("L", "R"):
            ts_f, fore = self._channel(f"Forearm_{side}", "translation", 3)
            ts_e, elbows = self._channel(f"Elbow_{side}", "translation", 3)
            self.assertEqual(ts_f, ts_e)
            self.assertEqual(len(ts_f), 61)
            self.assertAlmostEqual(ts_f[-1][0]-ts_f[0][0], 2.5, places=5)
            palm = self.nodes[f"Palm_{side}"][1]["translation"]
            wrist = [palm[0]-.04, palm[1]+.017, palm[2]]
            for midpoint, elbow in zip(fore, elbows):
                actual = [2*c-e for c, e in zip(midpoint, elbow)]
                self.assertLess(math.dist(wrist, actual), 2e-5)
            self.assertAlmostEqual(palm[1]-.03, .49, places=5)

        _, heads = self._channel("Head", "translation", 3)
        self.assertGreater(heads[0][1]-heads[30][1], .20)
        self.assertLess(math.dist(heads[0], heads[-1]), 2e-5)


class WallGuideTest(GuideTestBase, unittest.TestCase):
    asset = "push_up_wall.glb"

    def test_wall_uses_one_small_self_contained_clip_with_fixed_contacts(self):
        self.assertLess(self.size, 250 * 1024)
        self.assert_no_external_resources()
        clip, = self.doc["animations"]
        self.assertEqual(clip["name"], "WallPushUp")
        targets = {c["target"]["node"] for c in clip["channels"]}
        for name in ("Palm_L", "Palm_R", "Shoe_L", "Shoe_R",
                     "Vertical support", "Ground"):
            self.assertNotIn(self.nodes[name][0], targets)
        for side in ("L", "R"):
            palm = self.nodes[f"Palm_{side}"][1]["translation"]
            self.assertAlmostEqual(palm[0] + .03, 1.14, places=5)
            shoe = self.nodes[f"Shoe_{side}"][1]["translation"]
            self.assertAlmostEqual(shoe[1] - .045, 0, places=5)

    def test_wrist_contacts_and_body_motion_after_export(self):
        for side in ("L", "R"):
            ts_f, fore = self._channel(f"Forearm_{side}", "translation", 3)
            ts_e, elbows = self._channel(f"Elbow_{side}", "translation", 3)
            self.assertEqual(ts_f, ts_e)
            self.assertEqual(len(ts_f), 61)
            self.assertAlmostEqual(ts_f[-1][0] - ts_f[0][0], 2.5, places=5)
            palm = self.nodes[f"Palm_{side}"][1]["translation"]
            wrist = [palm[0] - .04, palm[1] - .02, palm[2]]
            for midpoint, elbow in zip(fore, elbows):
                actual = [2*c-e for c, e in zip(midpoint, elbow)]
                self.assertLess(math.dist(wrist, actual), 2e-5)

        _, heads = self._channel("Head", "translation", 3)
        self.assertGreater(heads[30][0] - heads[0][0], .16)
        # Conservative bound for the stylised head, including face details.
        self.assertLess(max(h[0] for h in heads) + .14, 1.14)
        self.assertLess(math.dist(heads[0], heads[-1]), 2e-5)


class KneeGuideTest(GuideTestBase, unittest.TestCase):
    asset = "push_up_knees.glb"

    def test_local_clip_contacts_and_controlled_motion(self):
        self.assert_no_external_resources()
        self.assertLess(self.size, 230 * 1024)
        clip, = self.doc["animations"]
        self.assertEqual(clip["name"], "KneePushUp")
        self.assertGreater(len(clip["channels"]), 25)
        targets = {c["target"]["node"] for c in clip["channels"]}

        for side in ("L", "R"):
            palm_i, palm = self.nodes[f"Palm_{side}"]
            self.assertNotIn(palm_i, targets)
            self.assertNotIn(self.nodes[f"Shoe_{side}"][0], targets)
            self.assertAlmostEqual(palm["translation"][1] - palm["scale"][1],
                                   0, places=6)
            knee_i, knee = self.nodes[f"Knee_{side}"]
            self.assertAlmostEqual(knee["translation"][1] - knee["scale"][1],
                                   .02, places=6)
            self.assertNotIn(knee_i, targets)
            self.assertNotIn(self.nodes[f"Calf_{side}"][0], targets)

            ts_f, fore = self._channel(f"Forearm_{side}", "translation", 3)
            ts_e, elbows = self._channel(f"Elbow_{side}", "translation", 3)
            self.assertEqual(ts_f, ts_e)
            self.assertEqual(len(ts_f), 61)
            self.assertAlmostEqual(ts_f[-1][0] - ts_f[0][0], 2.5, places=5)
            p = palm["translation"]
            wrist = [p[0] - .04, p[1] + .017, p[2]]
            for midpoint, elbow in zip(fore, elbows):
                actual = [2*c-e for c, e in zip(midpoint, elbow)]
                self.assertLess(math.dist(wrist, actual), 2e-5)

        _, hip = self._channel("Pelvis", "translation", 3)
        _, heads = self._channel("Head", "translation", 3)
        self.assertGreater(hip[0][1] - hip[30][1], .09)
        self.assertGreater(heads[0][1] - heads[30][1], .27)
        self.assertLess(math.dist(heads[0], heads[-1]), 2e-5)


if __name__ == "__main__":
    unittest.main()
