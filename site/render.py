# Expand shared bilingual navigation in the explicitly listed static HTML pages.
# Exports render_page; depends only on Python's standard library and local HTML fragments.
import hashlib
from pathlib import Path, PurePosixPath
import sys

SOURCE = Path(__file__).resolve().parent
GUIDES = ('/guides/', '/guides/claude-code-notifications/', '/guides/claude-code-from-phone/',
          '/guides/codex-from-phone/', '/guides/apple-watch/', '/guides/codex-hooks/',
          '/guides/multiple-agents/', '/guides/claude-code-headless/')
PAIRED = {'/': '/zh/', '/download/': '/zh/download/', '/docs/self-host/': '/zh/docs/self-host/', '/mac/': '/zh/mac/',
          **{url: '/zh' + url for url in GUIDES}}
HEADER_ACTIVE = {'/download/', '/docs/self-host/', '/docs/agents/', '/changelog/',
                 '/zh/download/', '/zh/docs/self-host/'}


def fragment(kind: str, url: str) -> str:
    chinese = url.startswith('/zh/')
    language = 'zh' if chinese else 'en'
    name = f'{kind}-{language}' if kind in ('header', 'footer', 'island') else kind
    source = (SOURCE / 'partials' / f'{name}.html').read_text(encoding='utf-8')
    source = source.split('-->\n', 1)[1].removesuffix('\n')
    if kind == 'header':
        counterpart = url.removeprefix('/zh') if chinese else PAIRED.get(url, '/zh/')
        source = source.replace('{{language}}', counterpart)
    if ((kind == 'header' and url in HEADER_ACTIVE)
            or (kind == 'footer' and url in {'/privacy/', '/support/', '/guides/', '/zh/guides/'})):
        source = source.replace(f'href="{url}"', f'href="{url}" aria-current="page"')
    return source


def render_page(relative: str) -> str:
    path = PurePosixPath(relative)
    if path.is_absolute() or '..' in path.parts or path.suffix != '.html':
        raise ValueError('expected a relative HTML page path')
    source = (SOURCE / path).read_text(encoding='utf-8')
    url = '/' + str(path).removesuffix('index.html')
    kinds = ['document-meta', 'site-assets', 'header', 'footer']
    if url != '/404.html':
        kinds.append('social-card')
    if url in ('/', '/zh/'):
        kinds.append('island')
    for kind in kinds:
        marker = f'  <!-- include {kind} -->'
        if source.count(marker) != 1:
            raise ValueError(f'expected one {kind} include in {relative}')
        source = source.replace(marker, fragment(kind, url))
    if url in ('/', '/zh/'):
        language = 'zh' if url == '/zh/' else 'en'
        for name in ('island-demo.css', 'island-demo.js', 'promo-video.js', 'home.css', 'home.js',
                     f'promo-{language}.mp4', f'promo-{language}.jpg'):
            digest = hashlib.sha256((SOURCE / 'assets' / name).read_bytes()).hexdigest()[:12]
            if f'/assets/{name}"' not in source:
                raise ValueError(f'expected {name} in {relative}')
            source = source.replace(f'/assets/{name}"', f'/assets/{name}?v={digest}"')
    if '<!-- include ' in source or '{{language}}' in source:
        raise ValueError(f'unresolved template marker in {relative}')
    return source


if __name__ == '__main__':
    if len(sys.argv) != 2:
        raise SystemExit('usage: render.py relative/page.html')
    sys.stdout.write(render_page(sys.argv[1]))
