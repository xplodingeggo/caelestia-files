import os, subprocess, sys, tempfile, unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import fsinfo
import thumb


class ClipboardTest(unittest.TestCase):
    def test_uri_list(self):
        data = "# comment\r\nfile:///tmp/a%20b\r\nhttps://x.org/c\r\n"
        self.assertEqual(fsinfo.parse_clipboard("text/uri-list", data, ""), (["/tmp/a b"], False))

    def test_kde_cut_flag(self):
        self.assertEqual(fsinfo.parse_clipboard("text/uri-list", "file:///a\n", "1"), (["/a"], True))

    def test_gnome_cut(self):
        data = "cut\nfile:///a\nfile:///b"
        self.assertEqual(fsinfo.parse_clipboard("x-special/gnome-copied-files", data, ""), (["/a", "/b"], True))


class ThumbTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        os.environ["XDG_CACHE_HOME"] = os.path.join(self.tmp.name, "cache")
        self.video = os.path.join(self.tmp.name, "v.mp4")

    def tearDown(self):
        self.tmp.cleanup()

    def test_short_video_gets_thumbnail(self):
        subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i", "testsrc=duration=1:size=640x360",
                        self.video], check=True)
        result = thumb.thumbnail(self.video)
        self.assertTrue(result and os.path.getsize(result) > 0)
        self.assertEqual(thumb.thumbnail(self.video), result)

    def test_broken_video_gives_nothing(self):
        with open(self.video, "w") as f:
            f.write("not a video")
        self.assertEqual(thumb.thumbnail(self.video), "")
        self.assertEqual(thumb.thumbnail(self.video), "")


if __name__ == "__main__":
    unittest.main()
