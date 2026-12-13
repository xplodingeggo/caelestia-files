import json, os, shutil, subprocess, sys, tarfile, tempfile, unittest, zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
SCRIPT = os.path.join(HERE, "fileop.py")


def run(*args):
    return subprocess.run([sys.executable, SCRIPT, *args], capture_output=True, text=True)


def purge_trash(prefix):
    """Drop only the trash items that came from under prefix."""
    out = subprocess.run(["gio", "trash", "--list"], capture_output=True, text=True).stdout
    for line in out.splitlines():
        uri, _, orig = line.partition("\t")
        if orig.startswith(prefix):
            subprocess.run(["gio", "remove", "-f", uri], check=True)


def journal(result):
    return json.loads(result.stdout.strip().splitlines()[-1])["undo"]


class FileOpTest(unittest.TestCase):
    def setUp(self):
        # Under $HOME so that gio trash works.
        base = os.path.expanduser("~/.cache")
        self.tmp = tempfile.TemporaryDirectory(prefix="fileop-test-", dir=base)
        os.chdir(self.tmp.name)
        os.makedirs("src/dir")
        os.mkdir("dst")
        self.write("src/a.txt", "new")
        self.write("src/dir/inner", "x")

    def tearDown(self):
        purge_trash(self.tmp.name + "/")
        os.chdir("/")
        self.tmp.cleanup()

    def write(self, path, text):
        with open(path, "w") as f:
            f.write(text)

    def read(self, path):
        with open(path) as f:
            return f.read()

    def undo(self, result):
        r = run("undo", json.dumps(journal(result)))
        self.assertEqual(r.returncode, 0, r.stderr)

    def test_copy_never_overwrites(self):
        self.write("dst/a.txt", "old")
        self.assertEqual(run("copy", "dst", "src/a.txt").returncode, 0)
        self.assertEqual(run("copy", "dst", "src/a.txt").returncode, 0)
        self.assertEqual(self.read("dst/a.txt"), "old")
        self.assertEqual(self.read("dst/a (copy).txt"), "new")
        self.assertEqual(self.read("dst/a (copy 2).txt"), "new")

    def test_copy_dir_keeps_symlinks(self):
        os.symlink("inner", "src/dir/link")
        self.assertEqual(run("copy", "dst", "src/dir").returncode, 0)
        self.assertEqual(self.read("dst/dir/inner"), "x")
        self.assertEqual(os.readlink("dst/dir/link"), "inner")

    def test_copy_dir_into_itself_refused(self):
        self.assertEqual(run("copy", "src/dir", "src").returncode, 1)
        self.assertEqual(os.listdir("src/dir"), ["inner"])

    def test_move_never_overwrites(self):
        self.write("dst/a.txt", "old")
        self.assertEqual(run("move", "dst", "src/a.txt").returncode, 0)
        self.assertFalse(os.path.exists("src/a.txt"))
        self.assertEqual(self.read("dst/a.txt"), "old")
        self.assertEqual(self.read("dst/a (copy).txt"), "new")

    def test_move_to_same_dir_is_noop(self):
        r = run("move", "src", "src/a.txt")
        self.assertEqual(r.returncode, 0)
        self.assertEqual(journal(r), [])
        self.assertEqual(sorted(os.listdir("src")), ["a.txt", "dir"])

    def test_rename_refuses_existing_and_bad_names(self):
        for name in ("dir", "", "..", "x/y"):
            self.assertEqual(run("rename", "src/a.txt", name).returncode, 1, name)
        self.assertEqual(self.read("src/a.txt"), "new")

    def test_undo_copy_move_rename_mkdir(self):
        self.undo(run("copy", "dst", "src/a.txt"))
        self.assertEqual(os.listdir("dst"), [])
        self.undo(run("move", "dst", "src/a.txt"))
        self.assertEqual(self.read("src/a.txt"), "new")
        self.undo(run("rename", "src/a.txt", "b.txt"))
        self.assertEqual(self.read("src/a.txt"), "new")
        self.undo(run("mkdir", "dst", "n"))
        self.assertEqual(os.listdir("dst"), [])

    def test_undo_move_refuses_to_overwrite(self):
        r = run("move", "dst", "src/a.txt")
        self.write("src/a.txt", "newer")
        self.assertEqual(run("undo", json.dumps(journal(r))).returncode, 1)
        self.assertEqual(self.read("src/a.txt"), "newer")
        self.assertEqual(self.read("dst/a.txt"), "new")

    def test_trash_and_undo(self):
        r = run("trash", "src/a.txt")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertFalse(os.path.exists("src/a.txt"))
        self.undo(r)
        self.assertEqual(self.read("src/a.txt"), "new")

    def test_delete(self):
        self.assertEqual(run("delete", "src/dir", "src/a.txt").returncode, 0)
        self.assertEqual(os.listdir("src"), [])

    def test_extract_into_new_folder(self):
        subprocess.run(["bsdtar", "-czf", "pack.tar.gz", "-C", "src", "a.txt"], check=True)
        os.mkdir("pack")
        r = run("extract", "pack.tar.gz")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.read("pack (copy)/a.txt"), "new")
        self.assertEqual(os.listdir("pack"), [])

    def test_failed_extract_leaves_nothing(self):
        self.write("bad.zip", "not a zip")
        self.assertEqual(run("extract", "bad.zip").returncode, 1)
        self.assertNotIn("bad", os.listdir("."))

    def test_compress_tar_gz_and_undo(self):
        r = run("compress", "tar.gz", "6", "src", "src/a.txt", "src/dir")
        self.assertEqual(r.returncode, 0, r.stderr)
        with tarfile.open("src/Archive.tar.gz") as tar:
            self.assertEqual(sorted(tar.getnames()), ["a.txt", "dir", "dir/inner"])
        self.undo(r)
        self.assertFalse(os.path.exists("src/Archive.tar.gz"))

    def test_compress_zip_uses_source_name(self):
        r = run("compress", "zip", "1", "src", "src/dir")
        self.assertEqual(r.returncode, 0, r.stderr)
        with zipfile.ZipFile("src/dir.zip") as zf:
            self.assertEqual(sorted(zf.namelist()), ["dir/", "dir/inner"])

    def test_compress_never_overwrites(self):
        self.write("src/a.tar.gz", "old")
        r = run("compress", "tar.gz", "9", "src", "src/a.txt")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.read("src/a.tar.gz"), "old")
        with tarfile.open("src/a (copy).tar.gz") as tar:
            self.assertEqual(tar.getnames(), ["a.txt"])

    def test_compress_bad_level(self):
        self.assertEqual(run("compress", "zip", "12", "src", "src/a.txt").returncode, 1)
        self.assertFalse(os.path.exists("src/a.zip"))

    def test_one_failure_does_not_stop_others(self):
        r = run("copy", "dst", "src/missing", "src/a.txt")
        self.assertEqual(r.returncode, 1)
        self.assertIn("missing", r.stderr)
        self.assertTrue(os.path.exists("dst/a.txt"))

    def test_cancel_removes_partial_copy(self):
        sys.path.insert(0, HERE)
        import fileop

        def tick(_):
            raise fileop.Cancelled

        with self.assertRaises(fileop.Cancelled):
            fileop.copy_guarded("src/dir", "dst/dir", tick)
        self.assertEqual(os.listdir("dst"), [])
        self.assertEqual(self.read("src/dir/inner"), "x")


if __name__ == "__main__":
    unittest.main()
