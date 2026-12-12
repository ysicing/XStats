#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Run the installer in a temporary filesystem with isolated macOS services."""

import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
WIDGET_ID = "work.12306.xstats.app.widget"
SUFFIX = "/Contents/PlugIns/XStatsWidget.appex"
FINDER_ID = "work.12306.xstats.app.finder"
FINDER_SUFFIX = "/Contents/PlugIns/XStatsFinderExtension.appex"
SHARE_ID = "work.12306.xstats.app.share"
SHARE_SUFFIX = "/Contents/PlugIns/XStatsShareExtension.appex"
EXTENSIONS = [(WIDGET_ID, SUFFIX), (FINDER_ID, FINDER_SUFFIX), (SHARE_ID, SHARE_SUFFIX)]

SERVICE = r'''#!/usr/bin/env python3
import json, os, pathlib, re, sys
name = pathlib.Path(sys.argv[0]).name
args = sys.argv[1:]
root = pathlib.Path(os.environ["INSTALL_TEST_ROOT"])
with (root / "calls.jsonl").open("a") as f:
    f.write(json.dumps([name, *args]) + "\n")
state_file = root / "registry.json"
state = json.loads(state_file.read_text())
launched = root / "app-launched"
finder_refreshed = root / "finder-refreshed"
suffixes = {
    "work.12306.xstats.app.widget": "/Contents/PlugIns/XStatsWidget.appex",
    "work.12306.xstats.app.finder": "/Contents/PlugIns/XStatsFinderExtension.appex",
    "work.12306.xstats.app.share": "/Contents/PlugIns/XStatsShareExtension.appex",
}
if name == "pluginkit":
    if "-m" in args:
        if os.environ.get("INSTALL_TEST_QUERY_FAIL"):
            print("match: Connection invalid", file=sys.stderr)
            sys.exit(1)
        if os.environ.get("INSTALL_TEST_MALFORMED"):
            print("unexpected registry reply")
            sys.exit(0)
        if os.environ.get("INSTALL_TEST_REPLY"):
            print(os.environ["INSTALL_TEST_REPLY"])
            sys.exit(0)
        identifier = args[args.index("-i") + 1]
        suffix = suffixes[identifier]
        entries = [entry for entry in state if entry["path"].endswith(suffix)]
        replies = json.loads(os.environ.get("INSTALL_TEST_POST_REPLIES", "{}")).get(identifier)
        if replies and launched.exists():
            queries_file = root / "post-queries.json"
            queries = json.loads(queries_file.read_text()) if queries_file.exists() else {}
            index = queries.get(identifier, 0)
            queries[identifier] = index + 1
            queries_file.write_text(json.dumps(queries))
            reply = replies[min(index, len(replies) - 1)]
            if reply == "query-failure":
                print("match: Connection invalid", file=sys.stderr)
                sys.exit(1)
            if reply == "query-stderr":
                print("match: Connection invalid", file=sys.stderr)
            if reply == "malformed":
                print("(no matches)\nunexpected registry reply")
                sys.exit(0)
            if reply == "zero-count-garbage":
                print("(0 plug-ins)\nunexpected registry reply")
                sys.exit(0)
            if reply == "empty":
                entries = []
            elif reply == "wrong-parent":
                entries = [{"path": entries[0]["path"], "parent": str(root / "Wrong.app")}]
            elif reply in ["other-parent", "multiple"]:
                other = str(root / "other workspace/Old.app")
                extra = {"path": other + suffix, "parent": other}
                entries = [extra] if reply == "other-parent" else entries + [extra]
        for entry in entries:
            print("     " + identifier + "(1.4.10)")
            print("            Path = " + entry["path"])
            print("            Parent Bundle = " + entry["parent"])
        print(" (%d plug-ins)" % len(entries) if entries else "  (no matches)")
    elif args[0] == "-r":
        if os.environ.get("INSTALL_TEST_REMOVE_FAIL"):
            sys.exit(2)
        if not any(entry["path"] == args[1] for entry in state):
            print("remove: no plugin at " + args[1], file=sys.stderr)
            sys.exit(1)
        state = [x for x in state if x["path"] != args[1]]
        if launched.exists() and args[1].endswith(suffixes["work.12306.xstats.app.finder"]):
            finder_refreshed.touch()
    elif args[0] == "-a":
        path = args[1]
        _, suffix = next(pair for pair in suffixes.items() if path.endswith(pair[1]))
        if not launched.exists() or os.environ.get("INSTALL_TEST_ADD_FAIL"):
            sys.exit(2)
        state = [entry for entry in state if entry["path"] != path]
        state.append({"path": path, "parent": path.removesuffix(suffix)})
    state_file.write_text(json.dumps(state))
elif name == "open":
    if len(args) != 2 or args[0] != "-a" or os.environ.get("INSTALL_TEST_OPEN_FAIL"):
        sys.exit(2)
    launched.touch()
    parent = args[1]
    for identifier, suffix in suffixes.items():
        path = parent + suffix
        if identifier != os.environ.get("INSTALL_TEST_AUTO_MISSING") and pathlib.Path(path).is_dir():
            state = [entry for entry in state if entry["path"] != path]
            state.append({"path": path, "parent": parent})
        if os.environ.get("INSTALL_TEST_REDISCOVER"):
            other = str(root / "other workspace/Old.app")
            state.append({"path": other + suffix, "parent": other})
    state_file.write_text(json.dumps(state))
elif name == "lsregister":
    if args[0] != "-u":
        sys.exit("the app should be discovered on launch")
    if args[0] == "-u":
        state = [entry for entry in state if entry["parent"] != args[1]]
        state_file.write_text(json.dumps(state))
elif name == "mdfind":
    print(root / "other workspace/Old.app")
elif name in ["pgrep", "pkill"]:
    if name == "pgrep" and args[:2] == ["-x", "-u"] and args[-1] == "Finder":
        if os.environ.get("INSTALL_TEST_FINDER_HOST"):
            print("900001")
            sys.exit(0)
        sys.exit(1)
    processes_file = root / "processes.json"
    processes = json.loads(processes_file.read_text())
    if args[0] != "-f":
        sys.exit("process match must use an executable path")
    pattern = args[1].replace("[[:space:]]", r"\s")
    matches = [p for p in processes if re.search(pattern, p)]
    if name == "pkill":
        processes_file.write_text(json.dumps([p for p in processes if p not in matches]))
    elif matches:
        print("\n".join(str(100 + i) for i in range(len(matches))))
    sys.exit(0 if matches else 1)
elif name == "ps":
    if args == ["-p", "900001", "-o", "comm="]:
        print("/System/Library/CoreServices/Finder.app/Contents/MacOS/Finder")
    else:
        sys.exit(1)
elif name == "launchctl":
    if args != ["print", "pid/900001"]:
        sys.exit(2)
    if finder_refreshed.exists() and os.environ.get("INSTALL_TEST_FINDER_HOST") == "query-failure":
        sys.exit(1)
    finder = "work.12306.xstats.app.finder"
    print("services = {")
    if not finder_refreshed.exists() or os.environ.get("INSTALL_TEST_FINDER_HOST") == "stuck":
        print(f"  900002  -  {finder}.147BD52C-0AE2-42A9-8719-68CF2E4619B2")
        print(f"  900003  -  {finder}.C4681B8C-5B37-44FE-A3BC-AB49B70C8759")
    elif any(entry["path"].endswith(suffixes[finder]) for entry in state):
        print(f"  900004  -  {finder}.67BED27F-D609-4FB5-BE1D-B8B400D85076")
    print("}")
    # A lookalike outside the service section must not count as an instance.
    print(f"  900005  -  {finder}.D456051E-8EF3-4104-9B22-3FD8EC732818")
elif name == "codesign":
    if os.environ.get("INSTALL_TEST_BAD_SIGNATURE"):
        sys.exit(1)
elif name == "defaults":
    print("1.4.10" if args[-1] == "CFBundleShortVersionString" else "159")
'''


class InstallLocalTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="xstats-install-test-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name).resolve()
        self.repo = self.root / "repo with spaces"
        (self.repo / "scripts").mkdir(parents=True)
        self.bin = self.root / "bin"
        self.bin.mkdir()
        self.target = self.root / "Applications/XStats.app"
        self.source = self.repo / "build/DerivedData-arm64/Build/Products/Release/XStats.app"
        self.other = self.root / "other workspace/Old.app"
        self.stale = self.repo / "build/DerivedData-arm64/Build/Products/Debug/XStats.app"
        self.missing = self.root / "deleted preview/FoldPreview.app"
        for app in [self.source, self.target, self.other, self.stale]:
            self.make_app(app)
        # A parent with a different identifier must still be found by its Widget.
        self.make_app(self.other, "work.12306.xstats.foldpreview")
        self.settings = self.root / "Library/widget-layout.plist"
        self.settings.parent.mkdir()
        self.settings.write_bytes(b"existing-five-widgets-and-layout")
        self.registry = [
            {"path": str(app) + SUFFIX, "parent": str(app)}
            for app in [self.target, self.source, self.other, self.missing]
        ]
        (self.root / "registry.json").write_text(json.dumps(self.registry))
        (self.root / "processes.json").write_text("[]")
        for name in ["pluginkit", "lsregister", "mdfind", "pgrep", "pkill", "ps",
                     "launchctl", "codesign", "open", "defaults", "sleep"]:
            path = self.bin / name
            path.write_text(SERVICE)
            path.chmod(0o755)
        # Redirect fixed system paths in the copied script, never in production.
        script = (ROOT / "scripts/install_local.sh").read_text()
        script = script.replace("/Applications/", str(self.root / "Applications") + "/")
        script = script.replace(
            "/System/Library/Frameworks/CoreServices.framework/Frameworks/"
            "LaunchServices.framework/Support/lsregister", str(self.bin / "lsregister"))
        self.script = self.repo / "scripts/install_local.sh"
        self.script.write_text(script)
        self.env = dict(os.environ, PATH=f"{self.bin}:{os.environ['PATH']}", HOME=str(self.root),
                        INSTALL_TEST_ROOT=str(self.root), TMPDIR=str(self.root))

    def make_app(self, path, bundle_id="work.12306.xstats.app"):
        for bundle, identifier in [(path, bundle_id), (Path(str(path) + SUFFIX), WIDGET_ID),
                                   (Path(str(path) + FINDER_SUFFIX), FINDER_ID),
                                   (Path(str(path) + SHARE_SUFFIX), SHARE_ID)]:
            (bundle / "Contents").mkdir(parents=True, exist_ok=True)
            info = {"CFBundleIdentifier": identifier,
                    "CFBundleShortVersionString": "1.4.10", "CFBundleVersion": "159"}
            if identifier == WIDGET_ID:
                info["NSExtension"] = {
                    "NSExtensionPointIdentifier": "com.apple.widgetkit-extension"}
            if identifier == FINDER_ID:
                info["NSExtension"] = {"NSExtensionPointIdentifier": "com.apple.FinderSync"}
            if identifier == SHARE_ID:
                info["NSExtension"] = {"NSExtensionPointIdentifier": "com.apple.share-services"}
            (bundle / "Contents/Info.plist").write_bytes(plistlib.dumps(info))
        (path / "marker").write_text(str(path))

    def run_install(self, source=None, *arguments, **flags):
        (self.root / "calls.jsonl").write_text("")
        (self.root / "app-launched").unlink(missing_ok=True)
        (self.root / "finder-refreshed").unlink(missing_ok=True)
        (self.root / "post-queries.json").write_text("{}")
        return subprocess.run(["bash", str(self.script), str(source or self.source), *arguments],
                              env=dict(self.env, **flags), capture_output=True,
                              text=True, timeout=20)

    def calls(self):
        path = self.root / "calls.jsonl"
        return [json.loads(line) for line in path.read_text().splitlines()] if path.exists() else []

    def test_repairs_deleted_and_renamed_preview_registrations_preserving_files(self):
        result = self.run_install()
        self.assertEqual(result.returncode, 0, result.stderr)
        calls = self.calls()
        for app in [self.other, self.missing]:
            self.assertIn(["pluginkit", "-r", str(app) + SUFFIX], calls)
            self.assertIn(["lsregister", "-u", str(app)], calls)
        self.assertFalse(any(call[:2] == ["pluginkit", "-a"] for call in calls))
        # LaunchServices may fail with -10814 when a bundle is unregistered twice.
        self.assertEqual(calls.count(["lsregister", "-u", str(self.target)]), 1)
        self.assertEqual(json.loads((self.root / "registry.json").read_text()), [
            {"path": str(self.target) + SUFFIX, "parent": str(self.target)},
            {"path": str(self.target) + FINDER_SUFFIX, "parent": str(self.target)},
            {"path": str(self.target) + SHARE_SUFFIX, "parent": str(self.target)}])
        for app in [self.other, self.stale]:
            self.assertEqual((app / "marker").read_text(), str(app))
        self.assertEqual(self.settings.read_bytes(), b"existing-five-widgets-and-layout")
        self.assertEqual((self.target / "marker").read_text(), str(self.source))
        self.assertIn(["open", "-a", str(self.target)], calls)
        self.assertFalse(any("NotificationCenter" in arg for call in calls for arg in call))

    def test_replaces_share_registration_without_unregistering_parent_twice(self):
        self.registry.extend([
            {"path": str(app) + SHARE_SUFFIX, "parent": str(app)}
            for app in [self.target, self.source, self.other]
        ])
        (self.root / "registry.json").write_text(json.dumps(self.registry))
        result = self.run_install()
        self.assertEqual(result.returncode, 0, result.stderr)
        calls = self.calls()
        for app in [self.target, self.source, self.other]:
            self.assertIn(["pluginkit", "-r", str(app) + SHARE_SUFFIX], calls)
            self.assertEqual(calls.count(["lsregister", "-u", str(app)]), 1)
        self.assertIn(["pluginkit", "-m", "-A", "-D", "-vvv", "-i", SHARE_ID], calls)

    def test_rollback_can_install_a_signed_build_without_a_share_extension(self):
        shutil.rmtree(str(self.source) + SHARE_SUFFIX)
        self.registry.append({"path": str(self.target) + SHARE_SUFFIX, "parent": str(self.target)})
        (self.root / "registry.json").write_text(json.dumps(self.registry))

        result = self.run_install()
        self.assertNotEqual(result.returncode, 0)
        self.assertTrue(self.source.exists())
        result = self.run_install(self.source, "--rollback")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(["pluginkit", "-r", str(self.target) + SHARE_SUFFIX], self.calls())
        self.assertNotIn(["pluginkit", "-a", str(self.target) + SHARE_SUFFIX], self.calls())
        self.assertIn(["open", "-a", str(self.target)], self.calls())

    def test_registry_failure_stops_before_replacing_installed_app(self):
        for flag in ["INSTALL_TEST_QUERY_FAIL", "INSTALL_TEST_MALFORMED",
                     "INSTALL_TEST_REMOVE_FAIL"]:
            with self.subTest(flag=flag):
                result = self.run_install(**{flag: "1"})
                self.assertNotEqual(result.returncode, 0, result.stdout)
                self.assertEqual((self.target / "marker").read_text(), str(self.target))
                self.assertTrue(self.source.exists())
                self.assertNotIn(["open", "-a", str(self.target)], self.calls())

    def test_finder_registration_does_not_unregister_parent_twice(self):
        self.registry.extend([
            {"path": str(app) + FINDER_SUFFIX, "parent": str(app)}
            for app in [self.target, self.source, self.other]
        ])
        (self.root / "registry.json").write_text(json.dumps(self.registry))
        result = self.run_install()
        self.assertEqual(result.returncode, 0, result.stderr)
        for app in [self.target, self.source, self.other]:
            self.assertIn(["pluginkit", "-r", str(app) + FINDER_SUFFIX,], self.calls())
            self.assertEqual(self.calls().count(["lsregister", "-u", str(app)]), 1)
            self.assertLess(
                self.calls().index(["pluginkit", "-r", str(app) + FINDER_SUFFIX]),
                self.calls().index(["lsregister", "-u", str(app)]))
        self.assertNotIn(["pluginkit", "-a", str(self.target) + FINDER_SUFFIX], self.calls())
        self.assertFalse(any(call[:3] == ["pluginkit", "-e", "use"] for call in self.calls()))

    def test_finder_version_mismatch_stops_before_mutating(self):
        path = Path(str(self.source) + FINDER_SUFFIX) / "Contents/Info.plist"
        info = plistlib.loads(path.read_bytes())
        info["CFBundleVersion"] = "1"
        path.write_bytes(plistlib.dumps(info))
        result = self.run_install()
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(any(call[0] in ["pkill", "pluginkit", "lsregister", "open"]
                             for call in self.calls()))

    def test_missing_share_extension_stops_before_replacing_installed_app(self):
        share = Path(str(self.source) + SHARE_SUFFIX)
        share.rename(share.with_suffix(".disabled"))

        result = self.run_install()

        self.assertNotEqual(result.returncode, 0)
        self.assertIn("XStatsShareExtension.appex", result.stderr)
        self.assertEqual((self.target / "marker").read_text(), str(self.target))
        self.assertTrue(self.source.exists())
        self.assertFalse(any(call[0] in ["pkill", "pluginkit", "lsregister", "open"]
                             for call in self.calls()))

    def test_registered_legacy_app_is_only_unregistered_once(self):
        legacy = self.root / "Applications/OpenStats.app"
        self.make_app(legacy)
        self.registry.append({"path": str(legacy) + SUFFIX, "parent": str(legacy)})
        (self.root / "registry.json").write_text(json.dumps(self.registry))
        result = self.run_install()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.calls().count(["lsregister", "-u", str(legacy)]), 1)
        self.assertFalse(legacy.exists())
        self.assertIn(["open", "-a", str(self.target)], self.calls())

    def test_invalid_parent_in_registry_is_not_unregistered(self):
        records = [{"path": str(self.other) + SUFFIX, "parent": str(self.root / "Unrelated.app")}]
        (self.root / "registry.json").write_text(json.dumps(records))
        result = self.run_install()
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertFalse(any(call[:2] == ["lsregister", "-u"] for call in self.calls()))
        self.assertTrue(self.source.exists())

    def test_only_stops_processes_in_source_and_installed_app(self):
        unrelated = [str(self.other) + "/Contents/MacOS/XStats",
                     str(self.other) + SUFFIX + "/Contents/MacOS/XStatsWidget"]
        owned = [str(self.target) + "/Contents/MacOS/XStats",
                 str(self.source) + "/Contents/MacOS/XStats",
                 str(self.source) + SUFFIX + "/Contents/MacOS/XStatsWidget -LaunchArguments data"]
        (self.root / "processes.json").write_text(json.dumps(unrelated + owned))
        result = self.run_install()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads((self.root / "processes.json").read_text()), unrelated)

    def test_empty_registry_can_be_installed(self):
        (self.root / "registry.json").write_text("[]")
        result = self.run_install()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(["open", "-a", str(self.target)], self.calls())

    def test_successful_registration_waits_for_all_extensions_to_become_visible(self):
        replies = {identifier: ["empty", "empty", "normal"]
                   for identifier, _ in EXTENSIONS}
        result = self.run_install(INSTALL_TEST_POST_REPLIES=json.dumps(replies))
        self.assertEqual(result.returncode, 0, result.stderr)
        calls = self.calls()
        launch = calls.index(["open", "-a", str(self.target)])
        self.assertFalse(any(call[:2] == ["pluginkit", "-a"] for call in calls))
        for identifier, _ in EXTENSIONS:
            query = ["pluginkit", "-m", "-A", "-D", "-vvv", "-i", identifier]
            self.assertEqual(calls[:launch].count(query), 1)
            self.assertEqual(calls[launch:].count(query), 3)
        waits = [float(call[1]) for call in calls if call[0] == "sleep"]
        self.assertEqual(len(waits), 6)
        self.assertLessEqual(sum(waits), 3)
        self.assertIn(["open", "-a", str(self.target)], calls)
        self.assertIn("✅", result.stdout)
        self.assertEqual(self.settings.read_bytes(), b"existing-five-widgets-and-layout")

    def test_only_the_missing_extension_is_added_once_after_discovery(self):
        result = self.run_install(INSTALL_TEST_AUTO_MISSING=FINDER_ID)
        self.assertEqual(result.returncode, 0, result.stderr)
        calls = self.calls()
        launch = calls.index(["open", "-a", str(self.target)])
        add = ["pluginkit", "-a", str(self.target) + FINDER_SUFFIX]
        query = ["pluginkit", "-m", "-A", "-D", "-vvv", "-i", FINDER_ID]
        self.assertEqual([call for call in calls if call[:2] == ["pluginkit", "-a"]], [add])
        self.assertEqual(calls[launch:calls.index(add)].count(query), 3)
        self.assertIn(query, calls[calls.index(add) + 1:])

    def test_duplicate_finder_instances_are_refreshed_after_launch(self):
        result = self.run_install(INSTALL_TEST_FINDER_HOST="duplicate")
        self.assertEqual(result.returncode, 0, result.stderr)
        calls = self.calls()
        remove = ["pluginkit", "-r", str(self.target) + FINDER_SUFFIX]
        add = ["pluginkit", "-a", str(self.target) + FINDER_SUFFIX]
        self.assertLess(calls.index(["open", "-a", str(self.target)]), calls.index(remove))
        self.assertLess(calls.index(remove), calls.index(add))
        self.assertEqual([call for call in calls if call[:2] == ["pluginkit", "-a"]], [add])
        self.assertIn("✅", result.stdout)

    def test_finder_refresh_restores_registration_even_if_exit_cannot_be_confirmed(self):
        for failure, diagnostic in [
            ("stuck", "Finder 扩展未退出"),
            ("query-failure", "无法确认 Finder 扩展实例"),
        ]:
            with self.subTest(failure=failure):
                source = self.repo / failure / "XStats.app"
                self.make_app(source)
                result = self.run_install(source, INSTALL_TEST_FINDER_HOST=failure)
                self.assertNotEqual(result.returncode, 0, result.stdout)
                self.assertIn(diagnostic, result.stderr)
                self.assertNotIn("✅", result.stdout)
                adds = [call for call in self.calls() if call[:2] == ["pluginkit", "-a"]]
                self.assertEqual(adds, [["pluginkit", "-a", str(self.target) + FINDER_SUFFIX]])
                self.assertIn(
                    {"path": str(self.target) + FINDER_SUFFIX, "parent": str(self.target)},
                    json.loads((self.root / "registry.json").read_text()),
                )

    def test_zero_count_with_unknown_text_is_not_a_valid_empty_snapshot(self):
        replies = {WIDGET_ID: ["zero-count-garbage", "normal"]}
        result = self.run_install(INSTALL_TEST_POST_REPLIES=json.dumps(replies))
        self.assertNotEqual(result.returncode, 0, result.stdout)
        calls = self.calls()
        self.assertNotIn(["pluginkit", "-a", str(self.target) + SUFFIX], calls)
        self.assertFalse(any(call[0] == "sleep" for call in calls))
        self.assertNotIn("✅", result.stdout)

    def test_permanently_missing_registration_fails_after_bounded_attempts(self):
        for identifier, suffix in EXTENSIONS:
            with self.subTest(identifier=identifier):
                (self.root / "registry.json").write_text(json.dumps(self.registry))
                source = self.repo / identifier / "XStats.app"
                self.make_app(source)
                result = self.run_install(
                    source, INSTALL_TEST_POST_REPLIES=json.dumps({identifier: ["empty"]}))
                self.assertNotEqual(result.returncode, 0, result.stdout)
                calls = self.calls()
                self.assertEqual(calls.count(["pluginkit", "-a", str(self.target) + suffix]), 1)
                self.assertEqual(sum(call[:2] == ["pluginkit", "-m"] and call[-1] == identifier
                                     for call in calls), 6)
                self.assertEqual(len([call for call in calls if call[0] == "sleep"]), 4)
                self.assertNotIn("✅", result.stdout)
                self.assertEqual(self.settings.read_bytes(), b"existing-five-widgets-and-layout")

    def test_invalid_postcheck_after_empty_snapshot_is_not_retried(self):
        for identifier, suffix in EXTENSIONS:
            for reply in ["query-failure", "query-stderr", "malformed", "wrong-parent",
                          "other-parent", "multiple"]:
                with self.subTest(identifier=identifier, reply=reply):
                    (self.root / "registry.json").write_text(json.dumps(self.registry))
                    source = self.repo / identifier / reply / "XStats.app"
                    self.make_app(source)
                    replies = {identifier: ["empty", reply, "normal"]}
                    result = self.run_install(
                        source, INSTALL_TEST_POST_REPLIES=json.dumps(replies))
                    self.assertNotEqual(result.returncode, 0, result.stdout)
                    calls = self.calls()
                    self.assertNotIn(["pluginkit", "-a", str(self.target) + suffix], calls)
                    self.assertEqual(sum(call[:2] == ["pluginkit", "-m"]
                                         and call[-1] == identifier for call in calls), 3)
                    self.assertEqual(len([call for call in calls if call[0] == "sleep"]), 1)
                    self.assertNotIn("✅", result.stdout)

    def test_failed_reregistration_is_not_retried(self):
        for identifier, suffix in EXTENSIONS:
            with self.subTest(identifier=identifier):
                (self.root / "registry.json").write_text(json.dumps(self.registry))
                source = self.repo / identifier / "XStats.app"
                self.make_app(source)
                result = self.run_install(source, INSTALL_TEST_AUTO_MISSING=identifier,
                                          INSTALL_TEST_ADD_FAIL="1")
                self.assertNotEqual(result.returncode, 0, result.stdout)
                calls = self.calls()
                self.assertEqual(calls.count(["pluginkit", "-a", str(self.target) + suffix]), 1)
                self.assertEqual(sum(call[:2] == ["pluginkit", "-m"] and call[-1] == identifier
                                     for call in calls), 4)
                self.assertEqual(len([call for call in calls if call[0] == "sleep"]), 2)
                self.assertNotIn("✅", result.stdout)

    def test_partial_or_inconsistent_registry_stops_before_unregistering(self):
        for reply in [
            "  (no matches)\nunexpected registry reply",
            f" {WIDGET_ID}(1.4.10)\n Path = {self.other}{SUFFIX}\n (1 plug-in)",
            f" {WIDGET_ID}(1.4.10)\n Path = {self.other}{SUFFIX}\n"
            f" Parent Bundle = {self.other}\n (2 plug-ins)",
        ]:
            with self.subTest(reply=reply):
                result = self.run_install(INSTALL_TEST_REPLY=reply)
                self.assertNotEqual(result.returncode, 0, result.stdout)
                self.assertFalse(any(call[0] == "lsregister" or call[:2] == ["pluginkit", "-r"]
                                     for call in self.calls()))
                self.assertTrue(self.source.exists())

    def test_launch_failure_or_rediscovered_copy_never_reports_success(self):
        for flag in ["INSTALL_TEST_OPEN_FAIL", "INSTALL_TEST_REDISCOVER"]:
            with self.subTest(flag=flag):
                # Each attempt starts with a separate source; failed postchecks keep the target.
                (self.root / "registry.json").write_text(json.dumps(self.registry))
                source = self.repo / f"{flag}/XStats.app"
                self.make_app(source)
                result = self.run_install(source, **{flag: "1"})
                self.assertNotEqual(result.returncode, 0, result.stdout)
                self.assertIn(["open", "-a", str(self.target)], self.calls())
                self.assertTrue(self.target.exists())
                self.assertFalse(any(call[:2] == ["pluginkit", "-a"] for call in self.calls()))
                self.assertNotIn("✅", result.stdout)
                self.assertFalse(any(call[0] == "sleep" for call in self.calls()))

    def test_rejects_installed_target_as_source_before_mutating(self):
        result = self.run_install(self.target)
        self.assertNotEqual(result.returncode, 0)
        self.assertTrue((self.target / "marker").exists())
        self.assertEqual((self.target / "marker").read_text(), str(self.target))
        self.assertFalse(any(call[0] in ["pkill", "pluginkit", "lsregister", "open"]
                             for call in self.calls()))

    def test_rejects_wrong_identity_or_invalid_signature_before_mutating(self):
        self.make_app(self.source, "work.12306.xstats.other")
        result = self.run_install()
        self.assertNotEqual(result.returncode, 0)
        self.assertTrue(self.source.exists())
        self.make_app(self.source)
        result = self.run_install(INSTALL_TEST_BAD_SIGNATURE="1")
        self.assertNotEqual(result.returncode, 0)
        self.assertTrue(self.source.exists())
        self.assertFalse(any(call[0] in ["pkill", "pluginkit", "lsregister", "open"]
                             for call in self.calls()))


if __name__ == "__main__":
    unittest.main()
