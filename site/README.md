# HiBoss public site

This static site serves `hiboss.org`: the home page, download page, self-host and agent guides, changelog,
privacy policy and support page, and the articles under `/guides/`, with Chinese versions of home, download,
the self-host guide and the guides under `/zh/`.
It uses plain HTML, local stylesheets, one local display font and small local scripts, with no cookies or external
resources. It is separate from the authenticated admin console in `web/`.

## Editing

- Pages include the shared header and footer in `partials/`, with separate English and Chinese
  fragments. `render.py` sets each page's current navigation link and language counterpart at build time.
- The App Store link is a single marked line in `download/index.html` and `zh/download/index.html` (`APP STORE SWITCH`).
- iPhone screenshots in `assets/shots/` come from the iOS app's demo mode, at 600 px wide,
  in light and dark variants; `*-zh-*` are the same screens launched in Simplified Chinese.
  Decision captures enable `HIBOSS_DEMO_OPTION_MEDIA=1` so image previews, option descriptions and
  the default choice are visible together. `panels-*` is an earlier capture of a screen that launch flags
  alone do not reach.
- `assets/island-day.svg` and `island-night.svg` are sources for the promo composition only; they are not
  part of the public output.
- `mac-island-*.jpg` captures the native Mac Island using
  `IslandAppearanceSnapshotTests/testReferenceDecisionInBothAppearances` with
  `HIBOSS_V4_SNAPSHOTS` set to the capture directory. The Island stays dark in both appearances.
  Keep every image under 400 KB.
- The home pages progressively enhance the native Island screenshot with a local interactive demo
  docked to the viewport top.
  `island-demo.js` reveals it on scroll and handles choices, typed replies, closing and replay.
  Replies stay in page memory; the selected result is shown for one second before the card hides.
  A new preview cancels the old dismissal timer. No reply reaches an agent.
  `island-demo.css` pins the card to the browser content edge and respects reduced-motion preferences.
- The renderer fingerprints demo asset URLs from their file bytes so updated motion and behavior
  reach browsers that cached an earlier version.
- The home pages show a silent 25-second promo video, `assets/promo-en.mp4` and `promo-zh.mp4`, with a
  poster each. `promo-video.js` plays it while it is on screen and leaves it paused for visitors who
  prefer reduced motion. The source is `promo/composition.html`: every motion is a CSS animation, and
  `promo/render.cjs` seeks the page frame by frame in headless Chrome and pipes the frames to `ffmpeg`.
  It uses the screenshots in `assets/shots/` and sentences from the home pages. After a change, render
  both languages with `NODE_PATH=<dir with playwright-core>/node_modules node site/promo/render.cjs en`
  (then `zh`); `--frames-at 2,8,15 --out-dir <dir>` writes review stills instead. Keep each video under
  4 MB. `promo/` is not part of the public output.
- The home pages have their own stylesheet and script, `assets/home.css` and `assets/home.js`, loaded after
  `site.css`. `home.js` advances the hero stage through its five steps, lets the stage buttons pick an answer,
  switches the feature screenshots between light and dark, and turns the three platform panels into tabs.
  Without it the stage shows its final step, the screenshots follow the system appearance and the panels stack.
  The stage is illustrative: the lines after the command are not real CLI output.
- Headings on the home pages use Schibsted Grotesk from `assets/fonts/`, a Latin subset under the SIL Open
  Font License (`assets/fonts/OFL.txt`). Chinese headings fall back to the system font.
- The Mac section places the shared Island partial inside a drawn screen. The native screenshot stays visible
  there while the interactive card docks to the browser top.
- A new file must also be added to the list in `build.sh`. A new public page also needs a line in `sitemap.xml`
  and in `llms.txt`, the plain-text site summary for AI assistants; the build test checks both.
- `sitemap.xml` carries a `lastmod` date for every page; change it when the page content changes.
- The 32-character `.txt` file at the root is the public IndexNow key that lets search engines verify update notices.
- `404.html` at the root is what Cloudflare Pages serves, with status 404, for an unknown path.
- `updates/macos/appcast.xml` is the Mac app's Sparkle feed; `macos/scripts/release.sh` rewrites it for each release (`macos/RELEASE.md`).

## Preview

Build into a new directory, serve that output, and open `http://localhost:8080/`:

```sh
site/build.sh /absolute/new/preview-directory
python3 -m http.server 8080 --directory /absolute/new/preview-directory
```

## Build

Run `site/build.sh /absolute/new/output-directory` from the repository root. The script renders the listed HTML pages and copies an explicit list of public assets into a new directory.
Building requires Bash and Python 3.10 or later; the output has no runtime dependencies. Templates and build scripts
are excluded from the public output.

## Verification

Run `python3 -B site/test_build.py -v` from the repository root. The tests build into an isolated
output directory and check the public file set, navigation, resource links and output-directory guard.

## Hosting

Deploy that output directory to Cloudflare Pages with `hiboss.org` as the custom domain.

For a Direct Upload project, deploy the output directory with Wrangler:

```sh
npx wrangler pages deploy /absolute/output-directory --project-name YOUR_PAGES_PROJECT --branch main
```

Provide Cloudflare credentials through the deploy environment. Keep them outside the output directory and repository.
