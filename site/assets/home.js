// Home page enhancements: the hero stage loop, the screenshot appearance toggle and the platform tabs.
// Exports no globals. Every block is optional; without this script the page shows its final, static state.
// @ts-check

const STEP_MS = 1700;
const LAST_STEP = 4;
const HOLD_TICKS = 2;
const RESUME_MS = 5000;

/** @param {HTMLElement} stage */
function runStage(stage) {
  const chosen = stage.querySelector('[data-stage-chosen]');
  const island = stage.querySelector('[data-stage-island]');
  const reduced = matchMedia('(prefers-reduced-motion: reduce)').matches;
  let tick = 0;
  /** @type {number | undefined} */ let loop;
  /** @type {number | undefined} */ let resume;

  /** @param {number} step @param {string} choice */
  const show = (step, choice) => {
    stage.dataset.step = String(step);
    stage.dataset.answer = choice;
    if (chosen) chosen.textContent = stage.dataset[choice === 'Hold' ? 'hold' : 'ship'] ?? choice;
    if (island instanceof HTMLElement) {
      island.textContent = step >= 3
        ? (island.dataset.done ?? '') + (chosen?.textContent ?? choice)
        : island.dataset.wait ?? '';
    }
  };
  const start = () => {
    window.clearInterval(loop);
    loop = window.setInterval(() => {
      tick = tick >= LAST_STEP + HOLD_TICKS ? 0 : tick + 1;
      show(Math.min(tick, LAST_STEP), 'Ship');
    }, STEP_MS);
  };
  for (const button of stage.querySelectorAll('[data-pick]')) {
    button.addEventListener('click', () => {
      window.clearInterval(loop);
      window.clearTimeout(resume);
      show(LAST_STEP, button instanceof HTMLElement ? button.dataset.pick ?? 'Ship' : 'Ship');
      if (reduced) return;
      resume = window.setTimeout(() => { tick = 0; show(0, 'Ship'); start(); }, RESUME_MS);
    });
  }
  if (reduced) return;
  show(0, 'Ship');
  start();
}

/** Preview the screenshots in the other appearance by switching each picture's dark source on or off.
 * @param {HTMLElement} group */
function runAppearance(group) {
  const buttons = [...group.querySelectorAll('button[data-shots]')];
  const sources = [...document.querySelectorAll('[data-shot-set] source')];
  /** @param {string} mode */
  const apply = mode => {
    for (const source of sources) source.setAttribute('media', mode === 'dark' ? 'all' : 'not all');
    for (const button of buttons) {
      button.setAttribute('aria-pressed', String(button instanceof HTMLElement && button.dataset.shots === mode));
    }
  };
  for (const button of buttons) {
    button.addEventListener('click', () => apply(button instanceof HTMLElement ? button.dataset.shots ?? 'light' : 'light'));
  }
  const system = matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light';
  for (const button of buttons) {
    button.setAttribute('aria-pressed', String(button instanceof HTMLElement && button.dataset.shots === system));
  }
  group.hidden = false;
}

/** @param {HTMLElement} root */
function runTabs(root) {
  const buttons = [...root.querySelectorAll('button[data-tab]')];
  const panels = [...root.querySelectorAll('[data-panel]')];
  /** @param {string} name */
  const select = name => {
    for (const button of buttons) {
      button.setAttribute('aria-pressed', String(button instanceof HTMLElement && button.dataset.tab === name));
    }
    for (const panel of panels) {
      panel.classList.toggle('is-on', panel instanceof HTMLElement && panel.dataset.panel === name);
    }
  };
  for (const button of buttons) {
    button.addEventListener('click', () => select(button instanceof HTMLElement ? button.dataset.tab ?? '' : ''));
  }
  const first = buttons[0];
  if (!(first instanceof HTMLElement) || !first.dataset.tab) return;
  for (const group of root.querySelectorAll('[data-tab-list]')) if (group instanceof HTMLElement) group.hidden = false;
  root.classList.add('tabs-ready');
  select(first.dataset.tab);
}

const stage = document.querySelector('[data-stage]');
if (stage instanceof HTMLElement) runStage(stage);
const appearance = document.querySelector('[data-appearance]');
if (appearance instanceof HTMLElement) runAppearance(appearance);
const tabs = document.querySelector('[data-tabs]');
if (tabs instanceof HTMLElement) runTabs(tabs);
