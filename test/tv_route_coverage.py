"""Run with Python 3 from any directory. No Flutter SDK or account is needed."""

import re
import sys
import unittest
from collections import Counter, defaultdict
from pathlib import Path


TEST = Path(__file__).resolve().parent
LIB = TEST.parent / "lib"
AUDIT = (TEST / "tv_route_audit.md").read_text(encoding="utf-8")
GET_PAGE = re.compile(r"\bGetPage\s*(?:<[^>]*>)?\s*\(")
NAMED = re.compile(
    r"(?:\.\s*(?:toNamed|offNamed|offOrToNamed|offAllNamed|offNamedUntil|"
    r"pushNamed|pushReplacementNamed|pushNamedAndRemoveUntil)|\btoDupNamed)"
    r"\s*(?:<[^()]*?>)?\s*\("
)
PAGE_CLASS = re.compile(
    r"^\s*(?:(?:base|final|sealed)\s+)?class\s+([A-Z]\w*)"
    r"(?:<[^>{}]+>)?\s+extends\s+(\w+)", re.M
)
SITES = re.compile(
    r"\b(?:(?P<input>TextField|TextFormField|RichTextField|CupertinoTextField|EditableText|SearchBar)"
    r"|(?P<sheet>showModalBottomSheet|showCupertinoModalPopup|showVideoBottomSheet|showBottomSheet_?)"
    r"|(?P<dialog>showDialog|showGeneralDialog|showCupertinoDialog|Get\.dialog|SmartDialog\.show)"
    r"|(?P<menu>PopupMenuButton|PlayerPopupMenuButton|showMenu|MenuAnchor)"
    r"|(?P<picker>showDatePicker|showTimePicker)"
    r"|(?P<scroll>ListView|GridView|CustomScrollView|SingleChildScrollView|NestedScrollView|"
    r"ReorderableListView|DraggableScrollableSheet|PageView|TabBarView)(?:\.\w+)?)"
    r"\s*(?:<[^()]*?>)?\s*\("
)
DECLARATION = re.compile(r"(?:\bvoid|\bFuture<[^>]*>\??|\bPersistentBottomSheetController)\s+$")
NO_FOCUS = re.compile(r"\brequestFocus\s*:\s*false\b")
DIRECT = re.compile(
    r"\b(?:Get\s*\.\s*(?:to|off|offAll|offUntil)"
    r"|(?:Get\s*\.\s*key\s*\.\s*currentState[!?]?"
    r"|Navigator(?:\s*\.\s*of\s*\([^()]*\))?)"
    r"\s*\.\s*(?:push|pushReplacement|pushAndRemoveUntil))"
    r"\s*(?:<[^()]*?>)?\s*\("
)
TRIVIA = re.compile(
    r"""//[^\n]*|/\*.*?\*/|'''.*?'''|\"\"\".*?\"\"\"|'(?:\\.|[^'\\])*'|"(?:\\.|[^"\\])*" """.strip(),
    re.DOTALL,
)


def blocks(kind):
    for block in re.findall(r"^```" + kind + r"\n(.*?)^```", AUDIT, re.M | re.S):
        yield from block.strip().splitlines()


def mask(source, comments_only=False):
    # Preserve offsets for reading literal names and reporting source lines.
    def replace(match):
        if comments_only and not match[0].startswith("/"):
            return match[0]
        return re.sub(r"[^\n]", " ", match[0])

    return TRIVIA.sub(replace, source)


def calls(code, pattern):
    for entry in pattern.finditer(code):
        depth = 1
        for paren in re.compile(r"[()]").finditer(code, entry.end()):
            depth += 1 if paren[0] == "(" else -1
            if depth == 0:
                end = paren.start()
                yield entry.end(), end, code[entry.end():end]
                break
        else:
            raise AssertionError(f"Unbalanced call at offset {entry.start()}")


class RouteCoverage(unittest.TestCase):
    maxDiff = None

    @classmethod
    def setUpClass(cls):
        cls.sources = {}
        cls.code = {}
        for path in sorted(LIB.rglob("*.dart")):
            file = path.relative_to(LIB).as_posix()
            source = path.read_text(encoding="utf-8")
            if not (
                file.startswith(("pages/", "models/common/", "router/"))
                or file in ("main.dart", "common/widgets/flutter/list_tile.dart")
                or DIRECT.search(source)
                or NAMED.search(source)
                or SITES.search(source)
                or NO_FOCUS.search(source)
            ):
                continue
            cls.sources[file] = mask(source, comments_only=True)
            cls.code[file] = mask(source)

    def test_named_routes(self):
        expected = list(blocks("routes"))
        self.assertTrue(expected)
        names = [row.split()[0] for row in expected]
        self.assertEqual(len(names), len(set(names)), "Repeated audit case")
        registered = []
        router = self.sources["router/app_pages.dart"]
        for start, end, body in calls(self.code["router/app_pages.dart"], GET_PAGE):
            name_field = re.search(r"\bname\s*:", body)
            self.assertIsNotNone(name_field, f"Review route declaration: {body}")
            literal = router[start + name_field.end():end]
            name = re.match(r"""\s*(['"])(/[\w/-]*)\1\s*[,)]""", literal)
            self.assertIsNotNone(name, f"Review route declaration: {router[start:end]}")
            factory = re.search(r"\bpage\s*:\s*\(\s*\)\s*=>\s*(?:const\s+)?(\w+)\s*\(", body)
            self.assertIsNotNone(factory, f"Review page factory for {name[2]}")
            registered.append(f"{name[2]} {factory[1]}")
        self.assertCountEqual(expected, registered)

    def test_named_entries(self):
        routes = dict(row.split() for row in blocks("routes"))
        entries = defaultdict(list)
        for file, code in self.code.items():
            for start, end, body in calls(code, NAMED):
                source = self.sources[file]
                argument = source[start:end].split(",", 1)[0].strip()
                location = f"{file}:{source.count(chr(10), 0, start) + 1}"
                literal = re.match(r"""(['"])(/[\w/-]*)(?:\?|\1$)""", argument)
                if literal:
                    targets = [literal[2]]
                elif file == "pages/mine/controller.dart" and argument == "'/$name?mid=$mid'":
                    targets = [
                        "/" + name for name in re.findall(
                            r"""controller\.push\(['"](\w+)['"]\)""", self.sources["pages/mine/view.dart"]
                        )
                    ]
                elif file == "pages/whisper/view.dart" and argument == "item.route":
                    targets = re.findall(
                        r"""\broute:\s*['"](/[\w/-]+)['"]""", self.sources["pages/whisper/controller.dart"]
                    )
                elif file == "utils/page_utils.dart" and argument in ("String page", "page"):
                    continue
                else:
                    self.fail(f"{location} review named target {argument!r}")
                self.assertTrue(targets, location)
                for target in targets:
                    self.assertIn(target, routes, location)
                    entries[target].append((file, body))
                    if SHOW_SITES:
                        print(f"{location} named {target}")

        self.assertRegex(self.code["main.dart"], r"\bgetPages:\s*Routes\.getPages")
        self.assertRegex(self.sources["main.dart"], r"""initialRoute:\s*['"]/['"]""")
        alternate = dict(row.split() for row in blocks("alternate"))
        self.assertSetEqual(set(routes) - entries.keys(), {"/", *alternate})
        for route, file in alternate.items():
            self.assertRegex(self.code[file], rf"\b{routes[route]}\s*\(")
        required = list(blocks("entries"))
        self.assertTrue(required)
        for row in required:
            route, file, *markers = row.split()
            self.assertTrue(
                any(
                    caller == file and set(markers) <= set(re.findall(r"\w+", body))
                    for caller, body in entries[route]
                ),
                f"Missing entry: {row}",
            )

    def test_direct_navigation(self):
        expected = defaultdict(list)
        for row in blocks("direct"):
            file, *identifiers = row.split()
            self.assertTrue(identifiers, row)
            expected[file].append(tuple(identifiers))
        self.assertTrue(expected)
        issues = []
        for file, code in self.code.items():
            remaining = Counter(expected.pop(file, []))
            if not remaining and not DIRECT.search(code):
                continue
            for start, _, body in calls(code, DIRECT):
                tokens = set(re.findall(r"\b\w+\b", body))
                matches = [key for key in remaining if tokens.issuperset(key)]
                if matches:
                    key = max(matches, key=len)
                    if SHOW_SITES:
                        line = code.count("\n", 0, start) + 1
                        print(f"{file}:{line} direct {' '.join(key)}")
                    remaining[key] -= 1
                    if not remaining[key]:
                        del remaining[key]
                else:
                    line = self.sources[file].count("\n", 0, start) + 1
                    issues.append(f"{file}:{line} needs a direct route case")
            if remaining:
                issues.append(f"{file} missing navigation calls: {dict(remaining)}")
        issues.extend(f"Missing source: {file}" for file in expected)
        self.assertEqual([], issues)

    def test_embedded_pages(self):
        routed = {row.split()[1] for row in blocks("routes")}
        for row in blocks("direct"):
            routed.update(row.split()[1:])
        extra = []
        for file, code in self.code.items():
            if not file.startswith("pages/"):
                continue
            for name, base in PAGE_CLASS.findall(code):
                if base == "State" or name in routed:
                    continue
                if file.endswith(("/view.dart", "/child_view.dart")) or name.endswith(
                    ("Page", "Panel", "Screen", "Dialog", "Sheet", "Drawer", "Overlay")
                ):
                    extra.append(f"{file} {name}")
        self.assertCountEqual(blocks("embedded"), extra)

    def test_panel_entries(self):
        required = list(blocks("panels"))
        self.assertTrue(required)
        for row in required:
            file, *targets = row.split()
            constructors = re.findall(r"\b(\w+)\s*(?:<[^()]*?>)?\s*\(", self.code[file])
            missing = Counter(targets) - Counter(constructors)
            self.assertFalse(missing, f"{file} missing calls: {missing}")

    def test_setting_sections(self):
        types = self.code["models/common/setting_type.dart"]
        page = self.code["pages/setting/view.dart"]
        search = self.code["pages/settings_search/view.dart"]
        rows = list(blocks("sections"))
        sections = dict(row.split() for row in rows)
        self.assertEqual(len(rows), len(sections))
        enum = types.split("enum SettingType")[1].split(";")[0]
        self.assertCountEqual(re.findall(r"\b(\w+)\s*\(", enum), sections.keys())
        items = re.findall(r"_SettingsModel\s*\(\s*type:\s*\.(\w+)", page)
        self.assertCountEqual(items, sections.keys())
        self.assertEqual(items[-1], "about")
        self.assertRegex(page, r"onTap:\s*\(\)\s*=>\s*_toPage\(item\.type\)")
        self.assertRegex(page, r"onTap:\s*\(\)\s*=>\s*_toPage\(_items\.last\.type\)")
        self.assertRegex(page, r"_type\s*=\s*type\s*;\s*setState\(")
        models = {key: value for key, value in sections.items() if value.endswith("Settings")}
        self.assertCountEqual(re.findall(r"\.(\w+)\s*=>\s*(\w+Settings)\b", types), models.items())
        self.assertCountEqual(re.findall(r"\.\.\.(\w+Settings)\b", search),
                              [model for key, model in models.items() if key != "updateSetting"])
        self.assertIn("tvSearchSettings", search)
        self.assertIn("SettingType.updateSetting", page)
        for variable in ("_type", "type"):
            branch = re.search(rf"switch\s*\({variable}\)\s*{{([^}}]+)}}", page)
            self.assertIsNotNone(branch, f"Missing setting switch for {variable}")
            for key, value in sections.items():
                if key not in models:
                    self.assertRegex(branch[1], rf"\.{key}\s*=>\s*(?:const\s+)?{value}\s*\(")
            fallback = r"final\s+type" if variable == "_type" else "_"
            self.assertRegex(branch[1], rf"{fallback}\s*=>\s*CommonSetting\s*\(\s*settingType:\s*type\b")
        # Both the TV category rail and the mobile list keep the device override.
        override = r"if\s*\(Platform\.isAndroid\s*&&\s*!isSystemTelevision\)\s*_televisionOverrideTile\(\)"
        self.assertEqual(len(re.findall(override, page)), 2)
        self.assertRegex(page, r"_televisionOverrideTile\(\)\s*=>\s*SwitchListTile\([^;]*setTelevisionOverride\(")
        rail = page.split("Widget _buildTvRail()")[1].split("Widget _televisionOverrideTile()")[0]
        self.assertRegex(rail, r"TvRailColumn\(\s*tabs:\s*true")
        self.assertRegex(rail, r"category\(null,\s*const Icon\(Icons.monitor_heart_outlined\)")
        self.assertRegex(page, r"null\s*=>\s*const TvDiagnostics\(\)")
        self.assertNotIn("enableTvPointer", page)
        self.assertNotIn("_showMobileFeatures", page)
        self.assertNotIn("SettingBoxKey.showMobileFeatures", page)
        for action in ("switchAccountDialog", "_logoutDialog"):
            self.assertRegex(page, rf"\bonTap:[^;]*\b{action}\b")
        self.assertRegex(search, r"\b_list\[index\]\.widget\b")
        self.assertRegex(self.code["pages/setting/common_setting.dart"], r"widget\.settingType\.settings")

    def test_setting_activation(self):
        for file, action, route in (
            ("pages/main/view.dart", "onPressed", "/setting"),
            ("pages/mine/view.dart", "onPressed", "/setting"),
        ):
            callback = rf"\b{action}:\s*\(\)\s*=>\s*Get\.toNamed\(\s*['\"]{route}['\"]"
            self.assertRegex(self.sources[file], callback, f"{file} missing {action} for {route}")
        settings = self.sources["pages/setting/view.dart"]
        self.assertEqual(len(re.findall(r"onTap:\s*_openSearch\b", settings)), 2)
        self.assertRegex(settings, r"_openSearch\(\)\s*async\s*\{\s*final destination = await Get.toNamed\('/settingsSearch'\)")
        self.assertRegex(self.code["pages/setting/view.dart"], r"children:\s*\[\s*_buildSearchItem\(theme\)")
        popup = self.code["pages/setting/widgets/popup_item.dart"]
        self.assertRegex(popup, r"onTapUp:\s*\(details\)\s*=>\s*_showButtonMenu\(")
        self.assertRegex(popup, r"requestFocus:\s*isTelevision")
        tile = self.code["common/widgets/flutter/list_tile.dart"]
        self.assertRegex(tile, r"activateTapUp\s*=\s*isTelevision\s*&&\s*onTap == null\s*&&\s*onTapUp != null")
        self.assertRegex(tile, r"onTap:\s*enabled\s*\?\s*activate\s*:\s*null")
        self.assertRegex(tile, r"onTapUp:\s*enabled\s*&&\s*!activateTapUp\s*\?\s*onTapUp\s*:\s*null")

    def test_interaction_sites(self):
        expected = {}
        for row in blocks("sites"):
            file, *kinds = row.split()
            self.assertNotIn(file, expected)
            expected[file] = Counter(kinds)
        for file, code in self.code.items():
            if file.startswith(("grpc/", "common/widgets/flutter/text_field/")):
                continue
            actual = Counter()
            for match in SITES.finditer(code):
                if DECLARATION.search(code, max(0, match.start() - 80), match.start()):
                    continue
                kind = match.lastgroup
                actual[kind] += 1
                if SHOW_SITES:
                    line = self.sources[file].count("\n", 0, match.start()) + 1
                    print(f"{file}:{line} {kind} {match[kind]}")
            required = expected.pop(file, Counter())
            with self.subTest(file=file):
                opt_outs = [code.count("\n", 0, match.start()) + 1 for match in NO_FOCUS.finditer(code)]
                if SHOW_SITES:
                    for line in opt_outs:
                        print(f"{file}:{line} requestFocus false")
                self.assertLessEqual(
                    len(opt_outs), required.pop("noFocus", 0),
                    f"Review requestFocus: false in {file} at {opt_outs}",
                )
                self.assertEqual(required["input"], actual["input"], "Review input sites")
                self.assertFalse(required - actual, f"Missing sites: {required - actual}")
        self.assertFalse(expected, f"Missing sources: {list(expected)}")


SHOW_SITES = "--sites" in sys.argv
if __name__ == "__main__":
    if SHOW_SITES:
        sys.argv.remove("--sites")
    unittest.main(verbosity=2)
