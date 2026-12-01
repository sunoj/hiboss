// Fill the promo composition with one language's copy and lay out the typed terminal lines.
// The copy repeats sentences that are already on the home pages; ?lang=zh selects Chinese.
const COPY = {
  en: {
    needsYou: 'Needs you', termComment: '# An agent asks, and waits for your answer',
    termLine1: 'hiboss ask --option "Ship" --option "Wait" --default "Wait" \\',
    termLine2: '    "Deploy v2.4 to production?"',
    heroAsk: 'Your agents ask.', heroDecide: 'You decide.',
    heroSub: 'You answer from your iPhone, your Mac or a chat app.',
    defaultTitle: 'Silence is never approval',
    defaultSub: 'A deadline can pick a default so work moves on. It is recorded as a default, never as your decision.',
    macTitle: 'Decide from the top of your Mac', islandDefault: 'Chooses Sidebar by default',
    islandQuestion: 'Which navigation should we ship?', choiceA: 'Sidebar', defaultBadge: 'Default',
    choiceADesc: 'Keep projects and sessions within easy reach.', choiceB: 'Tabs',
    choiceBDesc: 'Give the active workspace more room.', replyPlaceholder: 'Reply with your own instruction…',
    noPush: 'No notification', quietTitle: 'Quiet until it needs you',
    quietSub: 'Live panels and progress posts send no notification. You look when you choose.',
    ownTitle: 'Your server, your data',
    ownSub: 'Open source under the MIT License. No HiBoss cloud in the middle.',
    flowAgents: 'Your agents', flowAgentsSub: 'Claude Code, Codex and others call the hiboss CLI.',
    flowServer: 'Your server', flowServerSub: 'A Cloudflare Worker in your own account.',
    flowApps: 'Your apps', flowAppsSub: 'iPhone, Mac and the web console.',
    allClear: 'Nothing needs you', endTitle: 'Let agents work. Stay the one who decides.',
  },
  zh: {
    needsYou: '需要你', termComment: '# 智能体提问，并等待你的答复',
    termLine1: 'hiboss ask --option "上线" --option "等等" --default "等等" \\',
    termLine2: '    "现在把 v2.4 发布到生产环境吗？"',
    heroAsk: '智能体来问，', heroDecide: '你来拍板。',
    heroSub: '在 iPhone、Mac 或聊天应用里回复就行。',
    defaultTitle: '不回复，绝不算批准',
    defaultSub: '到点可以自动选默认项，让工作继续。它被记为默认项，绝不算你的决定。',
    macTitle: '在 Mac 屏幕顶部，直接拍板', islandDefault: '默认选择侧栏',
    islandQuestion: '我们应该采用哪种导航？', choiceA: '侧栏', defaultBadge: '默认',
    choiceADesc: '随时访问项目和会话。', choiceB: '标签页',
    choiceBDesc: '给当前工作区留出更多空间。', replyPlaceholder: '用自己的话回复…',
    noPush: '不推送通知', quietTitle: '不需要你时保持安静',
    quietSub: '实时面板和进展帖子都不推送通知，你想看时再看。',
    ownTitle: '你的服务器，你的数据',
    ownSub: '以 MIT 许可开源。中间没有 HiBoss 云。',
    flowAgents: '你的智能体', flowAgentsSub: 'Claude Code、Codex 等通过 hiboss 命令行接入。',
    flowServer: '你的服务器', flowServerSub: '运行在你自己账号里的 Cloudflare Worker。',
    flowApps: '你的应用', flowAppsSub: 'iPhone、Mac 和网页控制台。',
    allClear: '没有需要你处理的事', endTitle: '放手让智能体干活，拍板的始终是你。',
  },
};
const STEP_MS = 24;

const params = new URLSearchParams(location.search);
const chinese = params.get('lang') === 'zh';
const copy = chinese ? COPY.zh : COPY.en;
document.documentElement.lang = chinese ? 'zh-Hans' : 'en';

for (const node of document.querySelectorAll('[data-t]')) node.textContent = copy[node.dataset.t];
for (const image of document.querySelectorAll('[data-shot]')) {
  image.src = `../assets/shots/${image.dataset.shot}${chinese ? '-zh' : ''}-light.jpg`;
}

// One span per character, each appearing one step after the previous one. A line that names
// another with data-after starts when that line has finished.
const finished = {};
for (const line of document.querySelectorAll('.type')) {
  const start = line.dataset.after
    ? finished[line.dataset.after]
    : parseFloat(getComputedStyle(line).getPropertyValue('--t0')) * 1000;
  const characters = [...line.textContent];
  line.textContent = '';
  characters.forEach((character, index) => {
    const span = document.createElement('span');
    span.textContent = character;
    span.style.setProperty('--at', `${start + index * STEP_MS}ms`);
    span.style.setProperty('--step', `${STEP_MS}ms`);
    if (index === characters.length - 1) span.className = 'last';
    line.append(span);
  });
  finished[line.dataset.t] = start + characters.length * STEP_MS;
}
for (const name of Object.keys(finished)) {
  const follower = document.querySelector(`.type[data-after="${name}"]`);
  if (follower) document.querySelector(`.type[data-t="${name}"] .last`).classList.add('handoff');
}

// Outside the renderer, scale the stage to the window for previewing.
if (!params.has('render')) {
  const fit = () => {
    const scale = Math.min(innerWidth / 1920, innerHeight / 1080);
    document.querySelector('.stage').style.transform = `scale(${scale})`;
  };
  addEventListener('resize', fit);
  fit();
}
