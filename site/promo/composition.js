// Fill the promo composition with one language's copy and lay out the typed terminal lines.
// The copy repeats sentences that are already on the home pages; ?lang=zh selects Chinese.
const COPY = {
  en: {
    needsYou: 'Needs you', termComment: '# An agent asks, and waits for your answer',
    termLine1: 'hiboss ask "Which release banner grid should ship?" \\',
    termLine2: '    --option "Coarse grid" --option-image "Coarse grid=coarse.png" \\',
    termLine3: '    --option "Fine grid" --option-image "Fine grid=fine.png" \\',
    termLine4: '    --default "Coarse grid"',
    heroAsk: 'Your agents ask.', heroDecide: 'You decide.',
    heroSub: 'Options come with images, descriptions, a default and an optional deadline.',
    macTitle: 'Decide from the top of your Mac', islandDefault: 'Chooses Sidebar by default',
    islandQuestion: 'Which navigation should we ship?', choiceA: 'Sidebar', defaultBadge: 'Default',
    choiceADesc: 'Keep projects and sessions within easy reach.', choiceB: 'Tabs',
    choiceBDesc: 'Give the active workspace more room.', replyPlaceholder: 'Reply with your own instruction…',
    liveChip: 'Live panels · No notification', liveTitle: 'Watch the work without being interrupted',
    liveSub: 'An agent publishes a live panel: a transfer, a test run, a benchmark sweep or a service monitor.',
    signTitle: 'Signed messages, verifiable origin',
    signSub: 'A signature proves who wrote a message and that it was not altered.',
    signAgent: 'Agent messages', signAgentSub: 'Signed with a key that never leaves the agent’s machine.',
    signSeal: 'ES256 signature', signSealSub: 'Verified before the message is shown or acted on.',
    signBoss: 'Your replies', signBossSub: 'Signed with a key held inside your iPhone.',
    ownTitle: 'Your server, your data',
    ownSub: 'Open source under the MIT License. No HiBoss cloud in the middle.',
    flowAgents: 'Your agents', flowAgentsSub: 'Claude Code, Codex and others call the hiboss CLI.',
    flowServer: 'Your server', flowServerSub: 'A Cloudflare Worker in your own account.',
    flowApps: 'Your apps', flowAppsSub: 'iPhone, Mac and the web console.',
    allClear: 'Nothing needs you', endTitle: 'Let agents work. Stay the one who decides.',
  },
  zh: {
    needsYou: '需要你', termComment: '# 智能体提问，并等待你的答复',
    termLine1: 'hiboss ask "发布横幅该用哪种网格？" \\',
    termLine2: '    --option "粗网格" --option-image "粗网格=coarse.png" \\',
    termLine3: '    --option "细网格" --option-image "细网格=fine.png" \\',
    termLine4: '    --default "粗网格"',
    heroAsk: '智能体来问，', heroDecide: '你来拍板。',
    heroSub: '选项可以附上图片和描述，还能指定默认项与截止时间。',
    macTitle: '在 Mac 屏幕顶部，直接拍板', islandDefault: '默认选择侧栏',
    islandQuestion: '我们应该采用哪种导航？', choiceA: '侧栏', defaultBadge: '默认',
    choiceADesc: '随时访问项目和会话。', choiceB: '标签页',
    choiceBDesc: '给当前工作区留出更多空间。', replyPlaceholder: '用自己的话回复…',
    liveChip: '实时面板 · 不推送通知', liveTitle: '不被打扰，也能看着进度',
    liveSub: '智能体可以发布实时面板：下载、测试、基准扫描或服务监控。',
    signTitle: '消息带签名，来源可验证',
    signSub: '签名证明消息是谁写的，而且没有被改动。',
    signAgent: '智能体的消息', signAgentSub: '用不离开本机的密钥签名。',
    signSeal: 'ES256 签名', signSealSub: '验证通过后才展示或采用。',
    signBoss: '你的回复', signBossSub: '用保存在 iPhone 内的密钥签名。',
    ownTitle: '你的服务器，你的数据',
    ownSub: '以 MIT 许可开源。中间没有 HiBoss 云。',
    flowAgents: '你的智能体', flowAgentsSub: 'Claude Code、Codex 等通过 hiboss 命令行接入。',
    flowServer: '你的服务器', flowServerSub: '运行在你自己账号里的 Cloudflare Worker。',
    flowApps: '你的应用', flowAppsSub: 'iPhone、Mac 和网页控制台。',
    allClear: '没有需要你处理的事', endTitle: '放手让智能体干活，拍板的始终是你。',
  },
};
const STEP_MS = 10;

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
