# Exercise the static build's public file set, navigation and local resource references.
# Uses only unittest, a temporary output directory and the repository's actual build command.
import hashlib
import json
import re
from html.parser import HTMLParser
from pathlib import Path
import subprocess
import tempfile
import unittest
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parent
NAVIGATION = (
    ('index.html', '/zh/', 'zh-Hans', None),
    ('404.html', '/zh/', 'zh-Hans', None),
    ('download/index.html', '/zh/download/', 'zh-Hans', '/download/'),
    ('changelog/index.html', '/zh/', 'zh-Hans', '/changelog/'),
    ('privacy/index.html', '/zh/', 'zh-Hans', '/privacy/'),
    ('support/index.html', '/zh/', 'zh-Hans', '/support/'),
    ('docs/self-host/index.html', '/zh/docs/self-host/', 'zh-Hans', '/docs/self-host/'),
    ('docs/agents/index.html', '/zh/', 'zh-Hans', '/docs/agents/'),
    ('zh/index.html', '/', 'en', None),
    ('zh/download/index.html', '/download/', 'en', '/zh/download/'),
    ('zh/docs/self-host/index.html', '/docs/self-host/', 'en', '/zh/docs/self-host/'),
    ('guides/index.html', '/zh/guides/', 'zh-Hans', '/guides/'),
    ('guides/claude-code-notifications/index.html', '/zh/guides/claude-code-notifications/', 'zh-Hans', None),
    ('guides/claude-code-from-phone/index.html', '/zh/guides/claude-code-from-phone/', 'zh-Hans', None),
    ('guides/codex-from-phone/index.html', '/zh/guides/codex-from-phone/', 'zh-Hans', None),
    ('guides/apple-watch/index.html', '/zh/guides/apple-watch/', 'zh-Hans', None),
    ('zh/guides/index.html', '/guides/', 'en', '/zh/guides/'),
    ('zh/guides/claude-code-notifications/index.html', '/guides/claude-code-notifications/', 'en', None),
    ('zh/guides/claude-code-from-phone/index.html', '/guides/claude-code-from-phone/', 'en', None),
    ('zh/guides/codex-from-phone/index.html', '/guides/codex-from-phone/', 'en', None),
    ('zh/guides/apple-watch/index.html', '/guides/apple-watch/', 'en', None),
    ('docs/index.html', '/zh/', 'zh-Hans', None),
    ('docs/cli/index.html', '/zh/', 'zh-Hans', None),
    ('docs/panels/index.html', '/zh/', 'zh-Hans', None),
    ('docs/security/index.html', '/zh/', 'zh-Hans', None),
    ('docs/webhooks/index.html', '/zh/', 'zh-Hans', None),
    ('mac/index.html', '/zh/mac/', 'zh-Hans', None),
    ('zh/mac/index.html', '/mac/', 'en', None),
    ('guides/codex-hooks/index.html', '/zh/guides/codex-hooks/', 'zh-Hans', None),
    ('zh/guides/codex-hooks/index.html', '/guides/codex-hooks/', 'en', None),
    ('guides/multiple-agents/index.html', '/zh/guides/multiple-agents/', 'zh-Hans', None),
    ('zh/guides/multiple-agents/index.html', '/guides/multiple-agents/', 'en', None),
    ('guides/claude-code-headless/index.html', '/zh/guides/claude-code-headless/', 'zh-Hans', None),
    ('zh/guides/claude-code-headless/index.html', '/guides/claude-code-headless/', 'en', None),
)
INDEXNOW_FILES = [path.name for path in ROOT.glob('*.txt') if re.fullmatch(r'[0-9a-f]{32}', path.stem)]
PAGES = [page for page, _, _, _ in NAVIGATION]


class References(HTMLParser):
    def __init__(self) -> None:
        super().__init__()
        self.links: list[dict[str, str | None]] = []

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        self.links.append(dict(attrs))


class SiteBuildTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.temporary = tempfile.TemporaryDirectory(prefix='hiboss-site-test-')
        cls.output = Path(cls.temporary.name) / 'public'
        subprocess.run(['bash', str(ROOT / 'build.sh'), str(cls.output)], check=True, capture_output=True)

    @classmethod
    def tearDownClass(cls) -> None:
        cls.temporary.cleanup()

    def test_build_contains_exactly_the_public_pages_and_assets(self) -> None:
        assets = {'install.sh', 'robots.txt', 'sitemap.xml', 'llms.txt', *INDEXNOW_FILES, 'updates/macos/appcast.xml',
                  'assets/site.css', 'assets/island-demo.css', 'assets/island-demo.js',
                  'assets/home.css', 'assets/home.js', 'assets/fonts/schibsted-grotesk.woff2',
                  'assets/fonts/OFL.txt',
                  'assets/promo-video.js', 'assets/promo-en.mp4', 'assets/promo-en.jpg',
                  'assets/promo-zh.mp4', 'assets/promo-zh.jpg',
                  'assets/icon.png', 'assets/apple-touch-icon.png', 'assets/og.jpg', 'assets/badge-osa.svg'}
        assets.update(f'assets/shots/{name}.jpg' for name in ['watch-detail', 'watch-options', 'watch-confirm', 'watch-detail-zh', 'watch-options-zh', 'watch-confirm-zh'])
        assets.update(f'assets/shots/{screen}-{theme}.jpg'
                      for screen in ['home', 'decision', 'session', 'sessions', 'box', 'allclear', 'panels', 'progress',
                                     'mac-island', 'mac-window', 'home-zh', 'decision-zh', 'session-zh', 'sessions-zh',
                                     'box-zh', 'progress-zh', 'allclear-zh', 'mac-window-zh']
                      for theme in ['light', 'dark'])
        actual = {str(path.relative_to(self.output)) for path in self.output.rglob('*') if path.is_file()}
        self.assertEqual(actual, set(PAGES) | assets)

    def test_public_installer_matches_the_cli_installer(self) -> None:
        self.assertEqual((self.output / 'install.sh').read_bytes(),
                         (ROOT.parent / 'scripts' / 'install.sh').read_bytes())

    def test_navigation_preserves_current_pages_and_language_counterparts(self) -> None:
        for page, target, language, current in NAVIGATION:
            with self.subTest(page=page):
                parser = References()
                text = (self.output / page).read_text(encoding='utf-8')
                parser.feed(text)
                self.assertNotIn('<!-- include ', text)
                self.assertNotIn('{{language}}', text)
                switch = [link for link in parser.links if link.get('class') == 'lang']
                self.assertEqual([(a.get('href'), a.get('hreflang'), a.get('lang')) for a in switch],
                                 [(target, language, language)])
                active = [link.get('href') for link in parser.links if link.get('aria-current') == 'page']
                self.assertEqual(active, [] if current is None else [current])

    def test_all_local_links_and_images_exist_in_the_output(self) -> None:
        for page in PAGES:
            parser = References()
            parser.feed((self.output / page).read_text(encoding='utf-8'))
            for attrs in parser.links:
                for name in ['href', 'src', 'srcset', 'poster']:
                    reference = attrs.get(name) or ''
                    if reference.startswith('/') and not reference.startswith('//'):
                        path = urlsplit(reference).path.lstrip('/')
                        target = self.output / (
                            path + 'index.html' if path.endswith('/') or not path else path)
                        self.assertTrue(target.is_file(), f'{page}: missing {reference}')

    def test_public_pages_use_product_identity(self) -> None:
        for page in PAGES:
            with self.subTest(page=page):
                text = (self.output / page).read_text(encoding='utf-8')
                self.assertIn('© 2026 HiBoss', text)
        privacy = (self.output / 'privacy/index.html').read_text(encoding='utf-8')
        self.assertNotIn('Published by', privacy)

    def test_search_metadata_is_complete_and_structured_data_parses(self) -> None:
        indexed = [page for page in PAGES if page != '404.html']
        for page in indexed:
            with self.subTest(page=page):
                head = (self.output / page).read_text(encoding='utf-8').split('</head>')[0]
                for needle in ['rel="canonical"', 'og:locale', 'og:image:width', 'twitter:card']:
                    self.assertIn(needle, head)
                self.assertEqual('hreflang="zh-Hans"' in head, 'hreflang="x-default"' in head)
                description = re.search(r'<meta name="description" content="([^"]*)">', head)
                self.assertIsNotNone(description)
                self.assertLessEqual(len(description.group(1)), 160)
        for page, url in [('index.html', 'https://hiboss.org/'), ('zh/index.html', 'https://hiboss.org/zh/')]:
            text = (self.output / page).read_text(encoding='utf-8')
            blocks = re.findall(r'<script type="application/ld\+json">(.*?)</script>', text, re.S)
            self.assertEqual(len(blocks), 1)
            graph = {node['@type']: node for node in json.loads(blocks[0])['@graph']}
            self.assertEqual(graph['SoftwareApplication']['url'], url)
            self.assertEqual(graph['WebSite']['url'], 'https://hiboss.org/')
        sitemap = (self.output / 'sitemap.xml').read_text(encoding='utf-8')
        self.assertEqual(len(re.findall(r'<url>', sitemap)), len(re.findall(r'<lastmod>\d{4}-\d{2}-\d{2}</lastmod>', sitemap)))
        self.assertEqual(len(INDEXNOW_FILES), 1)
        verification = self.output / INDEXNOW_FILES[0]
        self.assertEqual(verification.read_text(encoding='utf-8'), verification.stem)
        llms = (self.output / 'llms.txt').read_text(encoding='utf-8')
        for page in indexed:
            location = 'https://hiboss.org/' + page.removesuffix('index.html')
            self.assertIn(f'<loc>{location}</loc>', sitemap)
            self.assertIn(f'({location})', llms)

    def test_home_pages_show_mac_decisions_in_both_appearances(self) -> None:
        for page, window_screen in [('index.html', 'mac-window'), ('zh/index.html', 'mac-window-zh')]:
            with self.subTest(page=page):
                parser = References()
                parser.feed((self.output / page).read_text(encoding='utf-8'))
                images = [attrs for attrs in parser.links if attrs.get('class') == 'island-shot']
                self.assertEqual(len(images), 1)
                self.assertEqual(images[0].get('src'), '/assets/shots/mac-island-light.jpg')
                self.assertTrue(images[0].get('alt'))
                self.assertTrue(any(attrs.get('srcset') == '/assets/shots/mac-island-dark.jpg'
                                    for attrs in parser.links))
                window_images = [attrs for attrs in parser.links if attrs.get('class') == 'mac-window-shot']
                self.assertEqual(len(window_images), 1)
                self.assertEqual(window_images[0].get('src'), f'/assets/shots/{window_screen}-light.jpg')
                self.assertTrue(window_images[0].get('alt'))
                self.assertTrue(any(attrs.get('srcset') == f'/assets/shots/{window_screen}-dark.jpg'
                                    for attrs in parser.links))

    def test_home_pages_include_local_interactive_demo_with_screenshot_fallback(self) -> None:
        for page in ['index.html', 'zh/index.html']:
            with self.subTest(page=page):
                parser = References()
                parser.feed((self.output / page).read_text(encoding='utf-8'))
                scripts = [a for a in parser.links
                           if urlsplit(a.get('src') or '').path == '/assets/island-demo.js']
                self.assertEqual(len(scripts), 1)
                self.assertEqual(scripts[0].get('type'), 'module')
                for name in ['island-demo.js', 'island-demo.css', 'home.js', 'home.css']:
                    digest = hashlib.sha256((self.output / 'assets' / name).read_bytes()).hexdigest()[:12]
                    text = (self.output / page).read_text(encoding='utf-8')
                    self.assertIn(f'/assets/{name}?v={digest}', text)
                choices = [a for a in parser.links if 'data-choice' in a]
                self.assertEqual(len(choices), 2)
                self.assertEqual(sum('data-default' in a for a in choices), 1)
                self.assertTrue(any(a.get('role') == 'status' for a in parser.links))
                self.assertTrue(any(a.get('class') == 'island-fallback' for a in parser.links))

    def test_home_pages_embed_their_own_language_promo_video(self) -> None:
        for page, language in [('index.html', 'en'), ('zh/index.html', 'zh')]:
            with self.subTest(page=page):
                parser = References()
                parser.feed((self.output / page).read_text(encoding='utf-8'))
                videos = [a for a in parser.links if 'data-promo-video' in a]
                self.assertEqual(len(videos), 1)
                video = videos[0]
                for flag in ['controls', 'muted', 'playsinline']:
                    self.assertIn(flag, video)
                self.assertNotIn('autoplay', video)
                self.assertEqual((video.get('width'), video.get('height'), video.get('preload')),
                                 ('1920', '1080', 'none'))
                self.assertTrue(video.get('aria-label'))
                expected = {}
                for name in [f'promo-{language}.jpg', f'promo-{language}.mp4', 'promo-video.js']:
                    data = (self.output / 'assets' / name).read_bytes()
                    expected[name] = f'/assets/{name}?v={hashlib.sha256(data).hexdigest()[:12]}'
                self.assertEqual(video.get('poster'), expected[f'promo-{language}.jpg'])
                sources = [a.get('src') for a in parser.links if a.get('type') == 'video/mp4']
                self.assertEqual(sources, [expected[f'promo-{language}.mp4']])
                self.assertIn(expected['promo-video.js'], [a.get('src') for a in parser.links])

    def test_promo_media_stays_within_the_size_budget(self) -> None:
        for language in ['en', 'zh']:
            with self.subTest(language=language):
                self.assertLess((self.output / f'assets/promo-{language}.mp4').stat().st_size, 4_000_000)
                self.assertLess((self.output / f'assets/promo-{language}.jpg').stat().st_size, 400_000)

    def test_build_rejects_missing_relative_and_existing_outputs(self) -> None:
        before = sorted(path.relative_to(self.output) for path in self.output.rglob('*'))
        for args in [[], ['relative-output'], [str(self.output)]]:
            with self.subTest(args=args):
                result = subprocess.run(['bash', str(ROOT / 'build.sh'), *args], capture_output=True)
                self.assertEqual(result.returncode, 2)
                self.assertIn(b'usage:', result.stderr)
        self.assertEqual(sorted(path.relative_to(self.output) for path in self.output.rglob('*')), before)


if __name__ == '__main__':
    unittest.main()
