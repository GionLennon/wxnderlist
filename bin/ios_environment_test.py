#!/usr/bin/env python3
"""No view in the iPhone app reads an object from the environment in the way that crashes without one.

`@Environment(Session.self) var session` stops the app when SwiftUI updates a view before passing the environment
on, which it does when a sheet opens on a Mac and when an iPhone Duo folds. Views use `@CurrentSession`."""
import pathlib, re, unittest

APP = pathlib.Path(__file__).resolve().parent.parent / "ios"
PARTS = ["Wxnderlist", "Widget", "ShareExtension"]
OBJECT = re.compile(r"@Environment\(\w+\.self\)[^\n:]*(:\s*\w+)?(?P<optional>\?)?|@EnvironmentObject\b")


def crashes(line):
    code = line.split("//")[0]
    m = OBJECT.search(code)
    return bool(m) and not m["optional"]


class Environment(unittest.TestCase):
    def test_it_knows_which_ones_crash(self):
        self.assertTrue(crashes("    @Environment(Session.self) var session"))
        self.assertTrue(crashes("    @EnvironmentObject var session: Session"))
        self.assertFalse(crashes("    @Environment(Session.self) private var given: Session?"))
        self.assertFalse(crashes("    @Environment(\\.dismiss) var dismiss"))
        self.assertFalse(crashes("/// `@Environment(Session.self)` stops the app"))

    def test_no_view_crashes_without_one(self):
        found = [f"{p.name}:{n}" for part in PARTS for p in sorted((APP / part).rglob("*.swift")) for n, line in enumerate(p.read_text().split("\n"), 1) if crashes(line)]
        self.assertEqual(found, [], "use @CurrentSession (ios/Wxnderlist/CurrentSession.swift)")


if __name__ == "__main__":
    unittest.main()
