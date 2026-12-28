(() => {
  'use strict';

  const STRINGS = {
    en: {
      'nav.download': 'Download',
      'hero.titleA': 'A quiet place to ',
      'hero.titleB': 'keep what matters.',
      'hero.sub': 'Articles, papers, videos, podcasts, and books.',
      'cta.mac': 'Download for Mac',
      'mac.all': 'All',
      'mac.videos': 'Videos',
      'mac.podcasts': 'Podcasts',
      'mac.articles': 'Articles',
      'mac.books': 'Books',
      'mac.library': 'Library',
      'mac.searchLabel': 'Search library',
      'mac.searchPlaceholder': 'Paste link or search…',
      'mac.highlights': 'Highlights',
      'item.arch.title': 'The Architecture of Quiet Systems',
      'item.film.title': 'Designing for 120Hz Stillness',
      'item.pod.title': 'On Reading Slowly',
      'item.pod.meta': '54:18 · Quiet Hours',
      'item.book.title': 'In Praise of Shadows',
      'item.book.author': 'Jun’ichirō Tanizaki',
      'item.loci.title': 'Memory, Place, and the Method of Loci',
      'video.sub1': 'Stillness is an engineering choice, not an ornament.',
      'video.sub2': '静止是工程取舍，而非装饰。',
      'video.chapter': 'Light & Latency',
      'ep.ch1': 'Morning habits',
      'ep.ch2': 'The pace of attention',
      'ep.ch3': 'Reading with ears',
      'ep.ch4': 'Keeping what lasts',
      'ep.t1': 'Before we get into tools, I’m curious when your own reading habit slowed down.',
      'ep.t2.lead': 'The moment I stopped letting feeds decide my morning. ',
      'ep.t2.mark': 'If an essay couldn’t wait a week, it probably wasn’t worth keeping.',
      'ep.t2sub': '就在我不再让信息流决定早晨的那一刻。一篇等不了一周的文章，大概率也不值得留下。',
      'ep.t3': 'That changes how you listen to podcasts too, doesn’t it? Half the time I forget the line I loved ten minutes later.',
      'book.head': 'In Praise of Shadows',
      'book.p1': 'We find beauty not in the thing itself, but in the patterns of shadows, the light and the darkness, that one thing against another creates.',
      'book.p2': 'A phosphorescent jewel gives off its glow and color in the dark and loses its beauty in the light of day. Were it not for shadows, there would be no beauty.',
      'book.p3': 'Light enters quietly through translucent paper, softened by cedar eaves until the room itself becomes a vessel for stillness.',
      'book.p4': 'A book read in unhurried light settles into memory differently — not as fragments skimmed, but as a place you can return to years later.',
      'act2.titleA': 'Read across',
      'act2.titleB': 'languages.',
      'act2.original': 'Original',
      'act2.dual': 'Dual',
      'act2.translated': 'Translated',
      'act2.readtime': '6 min',
      'spread.p1.pri': 'Good tools disappear at the edge of attention. They wait without calling out, hold their shape across years, and leave room for a thought to finish forming.',
      'spread.p2.mark.pri': 'What you return to matters more than what arrives today.',
      'spread.p2.rest.pri': ' A library should feel like a room with afternoon light — still, ordered, and entirely yours.',
      'spread.p3.pri': 'When prose is set with patience and space around each margin, reading stops feeling like triage and becomes conversation again.',
      'spread.thought': '“Rooms remember for us. Keep less; return often.”',
      'act3.title': 'Listen. Fold the noise.',
      'act3.focus': 'Focus',
      'act3.show': 'Quiet Hours · 54:18',
      'act3.folded1': '1 folded',
      'act3.t1': 'Before we get into tools, I’m curious when your own reading habit slowed down.',
      'act3.t2': 'The moment I stopped letting feeds decide my morning. If an essay couldn’t wait a week, it probably wasn’t worth keeping.',
      'act3.t3': 'That changes how you listen to podcasts too, doesn’t it? Half the time I forget the line I loved ten minutes later.',
      'act3.t4': 'Exactly. Once speech becomes text you can scan, mark, and fold down to three minutes, listening stops slipping through your fingers.',
      'act3.t5': 'And you still keep the whole recording whenever you want to hear the tone again.',
      'act4.title': 'From desk to pocket.',
      'act4.sub': 'End-to-end encrypted. No account.',
      'act4.lan': 'LAN',
      'act4.tunnel': 'Tunnel',
      'act4.relay': 'Relay',
      'act5.title': 'Plain files, yours forever.',
      'folio.transcript': 'The moment I stopped letting feeds decide my morning. If an essay couldn\'t wait a week, it probably wasn\'t worth keeping.',
      'folio.quote': 'What you return to matters more than what arrives today.',
      'folio.thought': 'Rooms remember for us. Keep less; return often.',
      'act6.title': 'No feeds. No badges. No cloud.',
      'footer.ios': 'iPhone & iPad',
      'footer.source': 'Build from source',
      'dialog.title': 'Build & Devices',
      'dialog.runMac': 'Build Mac',
      'dialog.runIos': 'iPhone & iPad',
      'dialog.copy': 'Copy',
      'dialog.copied': 'Copied',
    },
    zh: {
      'nav.download': '下载',
      'hero.titleA': '收好值得',
      'hero.titleB': '细读的一切。',
      'hero.sub': '文章、论文、视频、播客与书，归于一处。',
      'cta.mac': '下载 Mac 版',
      'mac.all': '全部',
      'mac.videos': '视频',
      'mac.podcasts': '播客',
      'mac.articles': '文章',
      'mac.books': '书',
      'mac.library': '资料库',
      'mac.searchLabel': '搜索资料库',
      'mac.searchPlaceholder': '粘贴链接或搜索…',
      'mac.highlights': '划线',
      'item.arch.title': '安静系统的建筑学',
      'item.film.title': '为 120 帧的静止而设计',
      'item.pod.title': '慢读的技艺',
      'item.pod.meta': '54:18 · 静思时间',
      'item.book.title': '阴翳礼赞',
      'item.book.author': '谷崎润一郎',
      'item.loci.title': '记忆、空间与记忆宫殿',
      'video.sub1': '静止是工程取舍，而非装饰。',
      'video.sub2': 'Stillness is an engineering choice, not an ornament.',
      'video.chapter': '光线与延迟',
      'ep.ch1': '早晨的阅读习惯',
      'ep.ch2': '注意力的节拍',
      'ep.ch3': '用耳朵阅读',
      'ep.ch4': '留下长久的东西',
      'ep.t1': '聊工具之前，我很好奇你自己的阅读节奏是从什么时候慢下来的。',
      'ep.t2.lead': '就在我不再让信息流决定早晨的那一刻。',
      'ep.t2.mark': '一篇等不了一周的文章，大概率也不值得留下。',
      'ep.t2sub': 'The moment I stopped letting feeds decide my morning. If an essay couldn’t wait a week, it probably wasn’t worth keeping.',
      'ep.t3': '听播客其实也一样，对吧？很多时候十分钟前打动我的一句话，转眼就忘了。',
      'book.head': '阴翳礼赞',
      'book.p1': '美不存在于物体之中，而存在于物与物之间产生的阴翳的波纹和明暗之中。',
      'book.p2': '夜明珠置于暗处方能放出光彩，若暴露于白昼之下，便失去宝石的魅力。离开了阴翳的作用，也就没有美。',
      'book.p3': '光线穿过和纸与深檐，被温柔地过滤下来，房间本身便成了一只盛放安静的器皿。',
      'book.p4': '在不急不缓的光线里读完一本书，留在记忆里的不再是匆忙扫过的片段，而是一处多年后仍能回去的空间。',
      'act2.titleA': '跨越语言，',
      'act2.titleB': '安安静静地读。',
      'act2.original': '原文',
      'act2.dual': '对照',
      'act2.translated': '译文',
      'act2.readtime': '6 分钟',
      'spread.p1.pri': '好的工具退居注意力的边缘。它们安静等待而不喧哗，历经数年仍保持原貌，为一个念头留出成形的余地。',
      'spread.p2.mark.pri': '你会重读的，远比今天涌来的更重要。',
      'spread.p2.rest.pri': '资料库应当像一间落着午后光线的房间——安静、有序，且完全属于你。',
      'spread.p3.pri': '当文字以耐心排定、四边留有余白，阅读便不再像处理待办，而重新成为一场对话。',
      'spread.thought': '“空间会替人记住。少收一些，常回来读。”',
      'act3.title': '听见重点，折起其余。',
      'act3.focus': '只看重点',
      'act3.show': '静思时间 · 54:18',
      'act3.folded1': '已折起 1 段',
      'act3.t1': '聊工具之前，我很好奇你自己的阅读节奏是从什么时候慢下来的。',
      'act3.t2': '就在我不再让信息流决定早晨的那一刻。一篇等不了一周的文章，大概率也不值得留下。',
      'act3.t3': '听播客其实也一样，对吧？很多时候十分钟前打动我的一句话，转眼就忘了。',
      'act3.t4': '没错。一旦声音变成可以浏览、划线、并折起只剩三分钟重点的文稿，听过的东西就不再从指缝溜走。',
      'act3.t5': '而且想重听语气的时候，整段原声依然留在原地。',
      'act4.title': '从桌面，到掌中。',
      'act4.sub': '端到端加密，无需账号。',
      'act4.lan': '直连',
      'act4.tunnel': '隧道',
      'act4.relay': '中继',
      'act5.title': '可读文件，永远属于你。',
      'folio.transcript': '就在我不再让信息流决定早晨的那一刻。一篇等不了一周的文章，大概率也不值得留下。',
      'folio.quote': '你会重读的，远比今天涌来的更重要。',
      'folio.thought': '空间会替人记住。少收一些，常回来读。',
      'act6.title': '无信息流。无红点。无账号。',
      'footer.ios': 'iPhone 与 iPad',
      'footer.source': '从源码构建',
      'dialog.title': '构建与设备',
      'dialog.runMac': '构建 Mac 版',
      'dialog.runIos': 'iPhone 与 iPad',
      'dialog.copy': '复制',
      'dialog.copied': '已复制',
    },
  };

  const SPREAD_CONTENT = {
    en: {
      title: 'The Architecture of Quiet Systems',
      p1: 'Good tools disappear at the edge of attention. They wait without calling out, hold their shape across years, and leave room for a thought to finish forming.',
      p2Mark: 'What you return to matters more than what arrives today.',
      p2Rest: ' A library should feel like a room with afternoon light — still, ordered, and entirely yours.',
      p3: 'When prose is set with patience and space around each margin, reading stops feeling like triage and becomes conversation again.',
    },
    zh: {
      title: '安静系统的建筑学',
      p1: '好的工具退居注意力的边缘。它们安静等待而不喧哗，历经数年仍保持原貌，为一个念头留出成形的余地。',
      p2Mark: '你会重读的，远比今天涌来的更重要。',
      p2Rest: '资料库应当像一间落着午后光线的房间——安静、有序，且完全属于你。',
      p3: '当文字以耐心排定、四边留有余白，阅读便不再像处理待办，而重新成为一场对话。',
    },
  };

  const state = {
    lang: document.documentElement.dataset.lang === 'zh' ? 'zh' : 'en',
    theme: document.documentElement.dataset.theme === 'light' ? 'light' : 'dark',
    room: 'all',
    bilingualMode: 'dual',
    route: 'lan',
    folio: 0,
    pbPlaying: false,
    pbSeconds: 1104, // 18:24
    pbDuration: 3258, // 54:18
    pbRates: [1.0, 1.25, 1.5],
    pbRateIdx: 0,
    obsPlaying: false,
    obsFocused: false,
    obsPct: 36,
    filamentPaused: false,
    reducedMotion: window.matchMedia('(prefers-reduced-motion: reduce)').matches,
  };

  const $ = (sel, root = document) => root.querySelector(sel);
  const $$ = (sel, root = document) => Array.from(root.querySelectorAll(sel));

  function t(key) {
    return (STRINGS[state.lang] && STRINGS[state.lang][key]) || STRINGS.en[key] || '';
  }

  function formatClock(sec) {
    const s = Math.max(0, Math.floor(sec));
    const m = Math.floor(s / 60);
    const r = s % 60;
    return `${m}:${String(r).padStart(2, '0')}`;
  }

  /* ========================================================================
     1. I18N & THEME ENGINE
     ======================================================================== */

  function updateSpreadText() {
    const mode = state.bilingualMode;
    const sheet = $('#bilingual-sheet');
    if (!sheet) return;
    sheet.dataset.mode = mode;

    // Original = EN, Translated = ZH; Dual puts visitor's interface language on top (true T-S3)
    let priLang = 'en';
    let secLang = 'zh';
    if (mode === 'translated') {
      priLang = 'zh';
      secLang = 'en';
    } else if (mode === 'original') {
      priLang = 'en';
      secLang = 'zh';
    } else {
      priLang = state.lang === 'zh' ? 'zh' : 'en';
      secLang = state.lang === 'zh' ? 'en' : 'zh';
    }

    const pri = SPREAD_CONTENT[priLang];
    const sec = SPREAD_CONTENT[secLang];

    $('#spread-title-pri').textContent = pri.title;
    $('#spread-title-sec').textContent = sec.title;
    $('#spread-p1-pri').textContent = pri.p1;
    $('#spread-p1-sec').textContent = sec.p1;
    $('#spread-p2-mark-pri').textContent = pri.p2Mark;
    $('#spread-p2-rest-pri').textContent = pri.p2Rest;
    $('#spread-p2-mark-sec').textContent = sec.p2Mark;
    $('#spread-p2-rest-sec').textContent = sec.p2Rest;
    $('#spread-p3-pri').textContent = pri.p3;
    $('#spread-p3-sec').textContent = sec.p3;
  }

  function updateRoomTitle() {
    const titleEl = $('#mac-page-title');
    if (!titleEl) return;
    const keyMap = {
      all: 'mac.library',
      videos: 'mac.videos',
      podcasts: 'mac.podcasts',
      articles: 'mac.articles',
      books: 'mac.books',
    };
    titleEl.textContent = t(keyMap[state.room] || 'mac.library');
  }

  function applyLanguage(lang) {
    state.lang = lang === 'zh' ? 'zh' : 'en';
    document.documentElement.lang = state.lang === 'zh' ? 'zh-CN' : 'en';
    document.documentElement.dataset.lang = state.lang;
    try { localStorage.setItem('loci-lang', state.lang === 'zh' ? 'zh-CN' : 'en'); } catch (_) {}

    $$('[data-i18n]').forEach((el) => {
      const key = el.getAttribute('data-i18n');
      if (key) el.textContent = t(key);
    });

    $$('[data-i18n-placeholder]').forEach((el) => {
      const key = el.getAttribute('data-i18n-placeholder');
      if (key) el.setAttribute('placeholder', t(key));
    });

    const langBtn = $('#lang-toggle');
    if (langBtn) {
      langBtn.textContent = state.lang === 'zh' ? 'EN' : '中文';
      langBtn.setAttribute('aria-label', state.lang === 'zh' ? 'Switch to English' : '切换为中文');
    }

    updateRoomTitle();
    updateSpreadText();
    requestAnimationFrame(() => {
      positionSegmented($('#bilingual-seg'));
      positionSegmented($('#route-seg'));
    });
  }

  function applyTheme(theme) {
    state.theme = theme === 'light' ? 'light' : 'dark';
    document.documentElement.dataset.theme = state.theme;
    try { localStorage.setItem('loci-theme', state.theme); } catch (_) {}
  }

  $('#lang-toggle')?.addEventListener('click', () => {
    applyLanguage(state.lang === 'en' ? 'zh' : 'en');
  });

  $('#theme-toggle')?.addEventListener('click', () => {
    applyTheme(state.theme === 'dark' ? 'light' : 'dark');
  });

  /* ========================================================================
     2. TOPBAR SCROLL HAIRLINE
     ======================================================================== */

  const topbar = $('[data-topbar]');
  const obsidianSection = $('.act-obsidian');
  function syncTopbar() {
    if (!topbar) return;
    topbar.dataset.scrolled = window.scrollY > 12 ? 'true' : 'false';
    if (obsidianSection) {
      const rect = obsidianSection.getBoundingClientRect();
      const overObsidian = rect.top <= 48 && rect.bottom >= 28;
      if (overObsidian) topbar.dataset.surface = 'obsidian';
      else delete topbar.dataset.surface;
    }
  }
  window.addEventListener('scroll', syncTopbar, { passive: true });
  syncTopbar();

  /* ========================================================================
     3. ACT I: LIVE LOCI MACOS STUDIO & PLAYBAR
     ======================================================================== */

  const heroWindow = $('#hero-window');
  const macBackBtn = $('#mac-back-btn');
  const macLinkWrap = $('#mac-link-field-wrap');
  const macSearch = $('#mac-search');

  function setRoom(room) {
    state.room = room;
    if (heroWindow) heroWindow.dataset.room = room;

    $$('[data-room-btn]').forEach((btn) => {
      const active = btn.dataset.roomBtn === room;
      btn.classList.toggle('is-active', active);
      if (active) btn.setAttribute('aria-current', 'page');
      else btn.removeAttribute('aria-current');
    });

    $$('[data-room-view]').forEach((view) => {
      const active = view.dataset.roomView === room;
      view.hidden = !active;
      view.classList.toggle('is-active', active);
    });

    if (macBackBtn) macBackBtn.hidden = room === 'all';
    if (macLinkWrap) macLinkWrap.hidden = room !== 'all';
    $$('[data-bar-for]').forEach((grp) => {
      grp.hidden = (grp.dataset.barFor === 'all') !== (room === 'all');
    });
    updateRoomTitle();
  }

  $$('[data-room-btn]').forEach((btn) => {
    btn.addEventListener('click', () => setRoom(btn.dataset.roomBtn));
  });

  $$('[data-open-room]').forEach((el) => {
    el.addEventListener('click', () => setRoom(el.dataset.openRoom));
  });

  macBackBtn?.addEventListener('click', () => setRoom('all'));

  macSearch?.addEventListener('input', () => {
    const q = macSearch.value.trim().toLowerCase();
    $$('#hero-gallery-grid .gallery-card').forEach((card) => {
      const hay = (card.dataset.searchKey || '') + ' ' + card.textContent.toLowerCase();
      card.hidden = q.length > 0 && !hay.includes(q);
    });
  });

  // Hero PlayBar playback simulation
  const pbToggle = $('#pb-toggle');
  const pbElapsed = $('#pb-elapsed');
  const pbRemaining = $('#pb-remaining');
  const pbFill = $('#pb-fill');
  const pbKnob = $('#pb-knob');
  const pbMobileFill = $('#pb-mobile-fill');
  const pbScrubber = $('#pb-scrubber');
  const pbRate = $('#pb-rate');

  function syncPlayBar() {
    const pct = (state.pbSeconds / state.pbDuration) * 100;
    if (pbElapsed) pbElapsed.textContent = formatClock(state.pbSeconds);
    if (pbRemaining) pbRemaining.textContent = `−${formatClock(state.pbDuration - state.pbSeconds)}`;
    if (pbFill) pbFill.style.width = `${pct}%`;
    if (pbKnob) pbKnob.style.left = `${pct}%`;
    if (pbMobileFill) pbMobileFill.style.width = `${pct}%`;
    if (pbScrubber) pbScrubber.setAttribute('aria-valuenow', String(Math.floor(state.pbSeconds)));
  }

  let pbTimer = null;
  function setPlayBarPlaying(playing) {
    state.pbPlaying = playing;
    pbToggle?.classList.toggle('is-playing', playing);
    pbToggle?.setAttribute('aria-label', playing ? 'Pause' : 'Play');
    clearInterval(pbTimer);
    if (playing) {
      pbTimer = setInterval(() => {
        state.pbSeconds = (state.pbSeconds + state.pbRates[state.pbRateIdx]) % state.pbDuration;
        syncPlayBar();
      }, 1000);
    }
  }

  pbToggle?.addEventListener('click', () => setPlayBarPlaying(!state.pbPlaying));
  $('#pb-back')?.addEventListener('click', () => {
    state.pbSeconds = Math.max(0, state.pbSeconds - 15);
    syncPlayBar();
  });
  $('#pb-fwd')?.addEventListener('click', () => {
    state.pbSeconds = Math.min(state.pbDuration - 1, state.pbSeconds + 30);
    syncPlayBar();
  });
  pbRate?.addEventListener('click', () => {
    state.pbRateIdx = (state.pbRateIdx + 1) % state.pbRates.length;
    pbRate.textContent = `${state.pbRates[state.pbRateIdx].toFixed(state.pbRates[state.pbRateIdx] === 1.25 ? 2 : 1)}×`;
    if (state.pbPlaying) setPlayBarPlaying(true);
  });

  function scrubPlayBarFromClientX(clientX) {
    if (!pbScrubber) return;
    const rect = pbScrubber.getBoundingClientRect();
    const ratio = Math.min(1, Math.max(0, (clientX - rect.left) / rect.width));
    state.pbSeconds = Math.round(ratio * state.pbDuration);
    syncPlayBar();
  }

  pbScrubber?.addEventListener('pointerdown', (e) => {
    pbScrubber.setPointerCapture(e.pointerId);
    scrubPlayBarFromClientX(e.clientX);
    const onMove = (ev) => scrubPlayBarFromClientX(ev.clientX);
    const onUp = () => {
      pbScrubber.removeEventListener('pointermove', onMove);
      pbScrubber.removeEventListener('pointerup', onUp);
    };
    pbScrubber.addEventListener('pointermove', onMove);
    pbScrubber.addEventListener('pointerup', onUp);
  });

  /* ========================================================================
     4. GLIDING SEGMENTED CONTROLS & ACT II BILINGUAL SPREAD
     ======================================================================== */

  function positionSegmented(container) {
    if (!container) return;
    const active = $('.seg-btn.is-active', container);
    const thumb = $('.segmented-thumb', container);
    if (!active || !thumb) return;
    const left = active.offsetLeft - 3;
    thumb.style.width = `${active.offsetWidth}px`;
    thumb.style.transform = `translateX(${left}px)`;
  }

  const bilingualSeg = $('#bilingual-seg');
  $$('[data-bilingual-mode]').forEach((btn) => {
    btn.addEventListener('click', () => {
      state.bilingualMode = btn.dataset.bilingualMode;
      $$('[data-bilingual-mode]').forEach((b) => {
        const active = b === btn;
        b.classList.toggle('is-active', active);
        b.setAttribute('aria-selected', String(active));
      });
      positionSegmented(bilingualSeg);
      updateSpreadText();
    });
  });

  const hlTrigger = $('#highlight-trigger');
  const marginThought = $('#margin-thought');
  function toggleMarginThought() {
    if (!marginThought || !hlTrigger) return;
    const next = !marginThought.classList.contains('is-open');
    marginThought.classList.toggle('is-open', next);
    hlTrigger.classList.toggle('is-open', next);
    hlTrigger.setAttribute('aria-expanded', String(next));
  }
  hlTrigger?.addEventListener('click', toggleMarginThought);
  hlTrigger?.addEventListener('keydown', (e) => {
    if (e.key === 'Enter' || e.key === ' ') {
      e.preventDefault();
      toggleMarginThought();
    }
  });

  /* ========================================================================
     5. ACT III: OBSIDIAN LISTENING ROOM, WAVEFORM & FOCUS FOLD
     ======================================================================== */

  const waveformEl = $('#waveform-bars');
  const listeningRoom = $('#listening-room');
  const focusToggle = $('#focus-toggle');
  const obsPlayBtn = $('#obs-play-btn');
  const obsClock = $('#obs-clock');
  const turnSlots = $$('#obs-transcript .turn-slot');

  // Sculpted acoustic envelope (56 bars)
  const WAVE_HEIGHTS = [
    26, 34, 48, 38, 28, 22, 30, 42, 36, 24,
    20, 46, 62, 78, 92, 84, 68, 74, 88, 96,
    82, 70, 60, 72, 64, 44, 30, 26, 38, 52,
    46, 34, 24, 30, 58, 76, 94, 86, 72, 84,
    98, 90, 76, 66, 78, 86, 74, 58, 42, 34,
    28, 38, 44, 32, 24, 20,
  ];

  // Key ranges in bar index (0..55): Key 01 = 11..25 (20%-45%), Key 02 = 34..48 (62%-86%)
  function isKeyBar(i) {
    return (i >= 11 && i <= 25) || (i >= 34 && i <= 48);
  }

  const wfBars = [];
  if (waveformEl) {
    WAVE_HEIGHTS.forEach((h, i) => {
      const bar = document.createElement('span');
      bar.className = 'wf-bar' + (isKeyBar(i) ? ' is-key' : '');
      bar.style.height = `${h}%`;
      waveformEl.appendChild(bar);
      wfBars.push(bar);
    });
  }

  // Excerpt spans 17:52 (1072s) to 19:26 (1166s) = 94s
  const EXCERPT_START = 1072;
  const EXCERPT_LEN = 94;

  function syncListeningUI() {
    const activeBarCount = Math.round((state.obsPct / 100) * wfBars.length);
    wfBars.forEach((bar, i) => {
      bar.classList.toggle('is-played', i < activeBarCount);
    });
    if (waveformEl) waveformEl.setAttribute('aria-valuenow', String(Math.round(state.obsPct)));
    if (obsClock) obsClock.textContent = formatClock(EXCERPT_START + (state.obsPct / 100) * EXCERPT_LEN);

    let activeTurn = 0;
    if (state.obsPct >= 86) activeTurn = 4;
    else if (state.obsPct >= 62) activeTurn = 3;
    else if (state.obsPct >= 46) activeTurn = 2;
    else if (state.obsPct >= 20) activeTurn = 1;

    turnSlots.forEach((slot, idx) => {
      slot.classList.toggle('is-active', idx === activeTurn);
    });
  }

  function scrubWaveFromClientX(clientX) {
    if (!waveformEl) return;
    const rect = waveformEl.getBoundingClientRect();
    state.obsPct = Math.min(100, Math.max(0, ((clientX - rect.left) / rect.width) * 100));
    syncListeningUI();
  }

  waveformEl?.addEventListener('pointerdown', (e) => {
    waveformEl.setPointerCapture(e.pointerId);
    scrubWaveFromClientX(e.clientX);
    const onMove = (ev) => scrubWaveFromClientX(ev.clientX);
    const onUp = () => {
      waveformEl.removeEventListener('pointermove', onMove);
      waveformEl.removeEventListener('pointerup', onUp);
    };
    waveformEl.addEventListener('pointermove', onMove);
    waveformEl.addEventListener('pointerup', onUp);
  });

  waveformEl?.addEventListener('keydown', (e) => {
    if (e.key === 'ArrowRight') {
      state.obsPct = Math.min(100, state.obsPct + 5);
      syncListeningUI();
    } else if (e.key === 'ArrowLeft') {
      state.obsPct = Math.max(0, state.obsPct - 5);
      syncListeningUI();
    }
  });

  focusToggle?.addEventListener('click', () => {
    state.obsFocused = !state.obsFocused;
    listeningRoom.dataset.focused = String(state.obsFocused);
    focusToggle.setAttribute('aria-pressed', String(state.obsFocused));
    if (!state.obsFocused) {
      turnSlots.forEach((s) => s.removeAttribute('data-peek'));
    } else if (state.obsPct < 20 || (state.obsPct > 45 && state.obsPct < 62) || state.obsPct > 86) {
      state.obsPct = 24;
      syncListeningUI();
    }
  });

  $$('[data-jump-turn]').forEach((btn) => {
    btn.addEventListener('click', () => {
      const idx = Number(btn.dataset.jumpTurn);
      const slot = turnSlots[idx];
      if (!slot) return;
      state.obsPct = Number(slot.dataset.pct || 0);
      syncListeningUI();
    });
  });

  $$('[data-unfold-turn]').forEach((btn) => {
    btn.addEventListener('click', () => {
      const idx = Number(btn.dataset.unfoldTurn);
      const slot = turnSlots[idx];
      if (slot) slot.dataset.peek = 'true';
    });
  });

  let obsRaf = null;
  let obsLastTs = 0;
  function tickListening(ts) {
    if (!state.obsPlaying) return;
    if (!obsLastTs) obsLastTs = ts;
    const dt = (ts - obsLastTs) / 1000;
    obsLastTs = ts;
    state.obsPct += dt * 3.4;

    // In Focus mode, skip folded stretches smoothly (authentic K-S6!)
    if (state.obsFocused) {
      if (state.obsPct < 20) state.obsPct = 20;
      else if (state.obsPct > 45 && state.obsPct < 62) state.obsPct = 62;
      else if (state.obsPct > 86) state.obsPct = 20;
    } else if (state.obsPct >= 100) {
      state.obsPct = 0;
    }

    syncListeningUI();
    obsRaf = requestAnimationFrame(tickListening);
  }

  obsPlayBtn?.addEventListener('click', () => {
    state.obsPlaying = !state.obsPlaying;
    obsPlayBtn.classList.toggle('is-playing', state.obsPlaying);
    obsPlayBtn.setAttribute('aria-label', state.obsPlaying ? 'Pause' : 'Play');
    if (state.obsPlaying) {
      obsLastTs = 0;
      obsRaf = requestAnimationFrame(tickListening);
    } else if (obsRaf) {
      cancelAnimationFrame(obsRaf);
    }
  });

  syncListeningUI();

  /* ========================================================================
     6. ACT IV: LIVING GOLDEN AMBER FILAMENT & INTERACTIVE IPHONE
     ======================================================================== */

  const syncStage = $('#sync-stage');
  const routeSeg = $('#route-seg');
  const filPulse = $('#fil-pulse');
  const filHalo = $('#fil-pulse-halo');
  const filNodeL = $('#fil-node-l');
  const filNodeR = $('#fil-node-r');
  const filPulseV = $('#fil-pulse-v');
  const filHaloV = $('#fil-pulse-halo-v');
  const filNodeT = $('#fil-node-t');
  const filNodeB = $('#fil-node-b');
  const filPauseBtn = $('#filament-pause');

  const ROUTE_PATHS = {
    lan: { el: $('#path-lan'), elV: $('#path-lan-v'), period: 950, cy: 60, cxV: 60 },
    tunnel: { el: $('#path-tunnel'), elV: $('#path-tunnel-v'), period: 1450, cy: 60, cxV: 60 },
    relay: { el: $('#path-relay'), elV: $('#path-relay-v'), period: 2400, cy: 72, cxV: 54 },
  };

  function setRoute(route) {
    state.route = route;
    if (syncStage) syncStage.dataset.route = route;
    $$('[data-route-btn]').forEach((btn) => {
      const active = btn.dataset.routeBtn === route;
      btn.classList.toggle('is-active', active);
      btn.setAttribute('aria-selected', String(active));
    });
    const cfg = ROUTE_PATHS[route];
    if (cfg && filNodeL && filNodeR) {
      filNodeL.setAttribute('cy', String(cfg.cy));
      filNodeR.setAttribute('cy', String(cfg.cy));
    }
    if (cfg && filNodeT && filNodeB) {
      filNodeT.setAttribute('cx', String(cfg.cxV));
      filNodeB.setAttribute('cx', String(cfg.cxV));
    }
    positionSegmented(routeSeg);
    renderFilamentAt(0.5);
  }

  $$('[data-route-btn]').forEach((btn) => {
    btn.addEventListener('click', () => setRoute(btn.dataset.routeBtn));
  });

  function renderFilamentAt(progress) {
    const cfg = ROUTE_PATHS[state.route];
    if (!cfg) return;
    if (cfg.el && filPulse && filHalo) {
      const len = cfg.el.getTotalLength();
      const pt = cfg.el.getPointAtLength(len * progress);
      filPulse.setAttribute('cx', pt.x.toFixed(1));
      filPulse.setAttribute('cy', pt.y.toFixed(1));
      filHalo.setAttribute('cx', pt.x.toFixed(1));
      filHalo.setAttribute('cy', pt.y.toFixed(1));
    }
    if (cfg.elV && filPulseV && filHaloV) {
      const lenV = cfg.elV.getTotalLength();
      const ptV = cfg.elV.getPointAtLength(lenV * progress);
      filPulseV.setAttribute('cx', ptV.x.toFixed(1));
      filPulseV.setAttribute('cy', ptV.y.toFixed(1));
      filHaloV.setAttribute('cx', ptV.x.toFixed(1));
      filHaloV.setAttribute('cy', ptV.y.toFixed(1));
    }
  }

  let filInView = false;
  let filRaf = null;
  let filPhase = 0.25;
  let filPrevTs = 0;

  function stepFilament(ts) {
    if (!filInView || state.filamentPaused || state.reducedMotion) {
      filRaf = null;
      return;
    }
    if (!filPrevTs) filPrevTs = ts;
    const dt = ts - filPrevTs;
    filPrevTs = ts;
    const cfg = ROUTE_PATHS[state.route];
    filPhase = (filPhase + dt / cfg.period) % 1;
    // Ease slightly near endpoints for organic light travel
    const eased = filPhase < 0.5
      ? 2 * filPhase * filPhase
      : 1 - Math.pow(-2 * filPhase + 2, 2) / 2;
    renderFilamentAt(eased);
    filRaf = requestAnimationFrame(stepFilament);
  }

  function ensureFilamentLoop() {
    if (filInView && !state.filamentPaused && !state.reducedMotion && !filRaf) {
      filPrevTs = 0;
      filRaf = requestAnimationFrame(stepFilament);
    } else if (state.reducedMotion || state.filamentPaused) {
      renderFilamentAt(0.5);
    }
  }

  if (syncStage && 'IntersectionObserver' in window) {
    const io = new IntersectionObserver((entries) => {
      filInView = entries[0]?.isIntersecting || false;
      ensureFilamentLoop();
    }, { threshold: 0.1 });
    io.observe(syncStage);
  } else {
    renderFilamentAt(0.5);
  }

  filPauseBtn?.addEventListener('click', () => {
    state.filamentPaused = !state.filamentPaused;
    filPauseBtn.dataset.paused = String(state.filamentPaused);
    filPauseBtn.setAttribute('aria-label', state.filamentPaused ? 'Play filament animation' : 'Pause filament animation');
    ensureFilamentLoop();
  });

  // iPhone Borderless Reader Chrome & ListenRing Sheet
  const iphoneFrame = $('#iphone-demo');
  const iphoneTap = $('#iphone-tap-surface');
  const iphoneRingBtn = $('#iphone-ring-btn');
  const iphoneReaderView = $('#iphone-reader-view');
  const iphoneListeningView = $('#iphone-listening-view');
  const iphoneCloseListen = $('#iphone-close-listen');
  const iphonePlayBtn = $('#iphone-play-btn');

  iphoneTap?.addEventListener('click', () => {
    const next = iphoneFrame.dataset.chrome !== 'true';
    iphoneFrame.dataset.chrome = String(next);
  });

  function setIphoneView(view) {
    iphoneFrame.dataset.view = view;
    const isListen = view === 'listening';
    iphoneReaderView.hidden = isListen;
    iphoneListeningView.hidden = !isListen;
    if (isListen) iphoneFrame.dataset.chrome = 'false';
  }

  iphoneRingBtn?.addEventListener('click', () => {
    setIphoneView(iphoneFrame.dataset.view === 'listening' ? 'reader' : 'listening');
  });

  iphoneCloseListen?.addEventListener('click', () => setIphoneView('reader'));

  iphonePlayBtn?.addEventListener('click', () => {
    const playing = !iphonePlayBtn.classList.contains('is-playing');
    iphonePlayBtn.classList.toggle('is-playing', playing);
    iphonePlayBtn.setAttribute('aria-label', playing ? 'Pause' : 'Play');
  });

  /* ========================================================================
     7. ACT V: PHYSICAL FANNED ARCHIVAL FOLIOS
     ======================================================================== */

  const folioSheets = $$('#folio-deck .folio-sheet');
  const folioBtns = $$('[data-folio-btn]');

  function setActiveFolio(index) {
    state.folio = index;
    const total = folioSheets.length;
    folioSheets.forEach((sheet, i) => {
      const rel = (i - index + total) % total;
      // 0 = center front, 1 = right, 2 = centered behind, 3 (-1) = left
      const pos = rel === 3 ? -1 : rel;
      sheet.dataset.pos = String(pos);
      sheet.setAttribute('aria-pressed', String(i === index));
    });

    folioBtns.forEach((btn, i) => {
      const active = i === index;
      btn.classList.toggle('is-active', active);
      btn.setAttribute('aria-selected', String(active));
    });
  }

  folioSheets.forEach((sheet) => {
    const idx = Number(sheet.dataset.folioIndex);
    sheet.addEventListener('click', () => setActiveFolio(idx));
    sheet.addEventListener('keydown', (e) => {
      if (e.key === 'Enter' || e.key === ' ') {
        e.preventDefault();
        setActiveFolio(idx);
      }
    });
  });

  folioBtns.forEach((btn) => {
    btn.addEventListener('click', () => setActiveFolio(Number(btn.dataset.folioBtn)));
  });

  setActiveFolio(0);

  /* ========================================================================
     8. NATIVE <dialog> WITH MODERN-WEB-GUIDANCE FALLBACKS
     ======================================================================== */

  const dialog = $('#source-dialog');
  const dialogClose = $('#dialog-close');

  let supportsDisplayTransition;
  function canTransitionDisplay() {
    if (supportsDisplayTransition !== undefined) return supportsDisplayTransition;
    if (!window.CSS?.supports?.('transition-behavior', 'allow-discrete') || !document.body) {
      return false;
    }
    const probe = document.createElement('div');
    probe.style.cssText = 'transition: display 1s allow-discrete !important; display: block;';
    document.body.appendChild(probe);
    getComputedStyle(probe).display;
    probe.style.display = 'none';
    supportsDisplayTransition = getComputedStyle(probe).display === 'block';
    probe.remove();
    return supportsDisplayTransition;
  }

  function supportsTopLayerExit() {
    return window.CSS?.supports?.('overlay', 'auto') && canTransitionDisplay();
  }

  async function closeDialogSmoothly() {
    if (!dialog || !dialog.open) return;
    if (!supportsTopLayerExit()) {
      dialog.setAttribute('data-closing', '');
      const anims = dialog.getAnimations({ subtree: true });
      if (anims.length > 0) {
        await Promise.race([
          Promise.allSettled(anims.map((a) => a.finished)),
          new Promise((r) => setTimeout(r, 400)),
        ]);
      }
      if (!dialog.hasAttribute('data-closing')) return;
      dialog.removeAttribute('data-closing');
    }
    dialog.close();
  }

  $$('[data-open-dialog]').forEach((btn) => {
    btn.addEventListener('click', () => {
      if (!dialog) return;
      const target = btn.dataset.openDialog;
      $$('[data-dialog-section]', dialog).forEach((row) => {
        row.classList.toggle('is-highlighted', row.dataset.dialogSection === target);
      });
      dialog.removeAttribute('data-closing');
      dialog.showModal();
    });
  });

  dialogClose?.addEventListener('click', closeDialogSmoothly);

  dialog?.addEventListener('cancel', (event) => {
    event.preventDefault();
    closeDialogSmoothly();
  });

  // Fallback for browsers without <dialog closedby="any">
  if (dialog && !('closedBy' in HTMLDialogElement.prototype)) {
    const isOutside = (e) => {
      const r = dialog.getBoundingClientRect();
      return e.clientX < r.left || e.clientX > r.right || e.clientY < r.top || e.clientY > r.bottom;
    };
    let pressedOutside = false;
    dialog.addEventListener('pointerdown', (e) => {
      pressedOutside = isOutside(e);
    });
    dialog.addEventListener('pointerup', (e) => {
      if (pressedOutside && isOutside(e)) closeDialogSmoothly();
    });
  }

  // Copy buttons inside dialog
  $$('.cmd-copy').forEach((btn) => {
    btn.addEventListener('click', async () => {
      const text = btn.dataset.copy || '';
      try {
        await navigator.clipboard.writeText(text);
        btn.textContent = t('dialog.copied');
        setTimeout(() => { btn.textContent = t('dialog.copy'); }, 1600);
      } catch (_) {}
    });
  });

  /* ========================================================================
     9. INITIALIZATION & RESIZE SYNC
     ======================================================================== */

  applyTheme(state.theme);
  applyLanguage(state.lang);
  setRoom('all');
  setRoute('lan');
  syncPlayBar();

  window.addEventListener('resize', () => {
    positionSegmented(bilingualSeg);
    positionSegmented(routeSeg);
  }, { passive: true });
})();
