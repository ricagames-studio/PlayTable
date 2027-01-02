import re
import unittest
from pathlib import Path


FASTLANE = Path(__file__).resolve().parents[2] / "fastlane"
METADATA = FASTLANE / "metadata"
ANDROID = METADATA / "android"
APPLE_LOCALES = ("es-ES", "es-MX", "pt-BR", "pt-PT", "en-US", "en-GB", "en-CA", "en-AU")


class StoreMetadataTests(unittest.TestCase):
    def field(self, directory, name, limit=None):
        path = directory / f"{name}.txt"
        value = path.read_text(encoding="utf-8").strip()
        self.assertTrue(value, path)
        if limit:
            self.assertLessEqual(len(value), limit, path)
        return value

    def test_play_store_titles_and_descriptions(self):
        locales = [p for p in ANDROID.iterdir() if p.is_dir() and not p.name.startswith(".")]
        self.assertGreaterEqual(len(locales), 27)
        for directory in locales:
            with self.subTest(locale=directory.name):
                title = self.field(directory, "title", 30)
                self.assertRegex(title, r"^PlayTable\s*:\s+\S[^\n]*$")
                self.field(directory, "short_description", 80)
                self.field(directory, "full_description", 4000)

    def test_every_play_locale_has_notes_for_the_current_build(self):
        preset = (FASTLANE.parent / "export_presets.cfg").read_text(encoding="utf-8")
        codes = re.findall(r"^version/code=(\d+)$", preset, re.MULTILINE)
        self.assertEqual(len(codes), 1)
        for directory in sorted(ANDROID.iterdir()):
            if directory.is_dir() and not directory.name.startswith("."):
                with self.subTest(locale=directory.name):
                    self.field(directory / "changelogs", codes[0], 500)

    def test_testflight_has_instructions_in_each_supported_language(self):
        for locale in ("pt-BR", "en-US", "es-ES"):
            with self.subTest(locale=locale):
                self.field(FASTLANE / "testflight" / locale, "what_to_test", 4000)

    def test_apple_privacy_links_point_to_the_localized_playtable_policy(self):
        base = "https://games.ricasolucoes.com.br/games/playtable/privacy/"
        for locale in APPLE_LOCALES:
            with self.subTest(locale=locale):
                suffix = {"pt": "", "es": "es/", "en": "en/"}[locale.split("-")[0]]
                self.assertEqual(self.field(METADATA / locale, "privacy_url"), base + suffix)

    def test_regional_apple_listings_match_play_and_include_screenshots(self):
        for locale in APPLE_LOCALES:
            with self.subTest(locale=locale):
                directory = METADATA / locale
                name = self.field(directory, "name", 30)
                play_locales = ("es-419", "es-US") if locale == "es-MX" else (locale,)
                for play_locale in play_locales:
                    self.assertEqual(name, self.field(ANDROID / play_locale, "title"))
                self.field(directory, "description", 4000)
                self.field(directory, "promotional_text", 170)
                self.field(directory, "release_notes", 4000)
                for key in ("privacy_url", "support_url", "marketing_url"):
                    self.assertTrue(self.field(directory, key).startswith("https://"))
                for device in ("iPhone 6.5", "iPad Pro (12.9-inch) (3rd generation)"):
                    shots = FASTLANE / "screenshots" / locale
                    for index in range(1, 4):
                        path = shots / f"{device}-{index}.png"
                        self.assertTrue(path.is_file(), path)

    def test_apple_keywords_complement_the_name_and_subtitle(self):
        for locale in APPLE_LOCALES:
            with self.subTest(locale=locale):
                directory = METADATA / locale
                name = self.field(directory, "name")
                subtitle = self.field(directory, "subtitle", 30)
                keywords = self.field(directory, "keywords")
                self.assertLessEqual(len(keywords.encode("utf-8")), 100)
                used = set(re.findall(r"\w+", f"{name} {subtitle}".casefold()))
                for keyword in keywords.casefold().split(","):
                    self.assertGreater(len(keyword), 2)
                    self.assertEqual(keyword, keyword.strip())
                    words = set(keyword.split())
                    self.assertFalse(used & words, keyword)
                    used.update(words)
