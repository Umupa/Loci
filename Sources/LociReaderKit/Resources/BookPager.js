window.loci = (() => {
  const post = (message) => window.webkit.messageHandlers.book.postMessage(message);
  for (const image of document.images) image.loading = 'eager';
  const style = document.createElement('style');
  (document.head || document.documentElement).appendChild(style);
  const range = document.createRange();
  let width = innerWidth;
  let margin = 0;
  let shift = 0;
  let scrolling = false;
  let unjustified = false;
  let cachedTexts = null;

  function layout(css, edge, language, scroll) {
    if (language && !document.documentElement.getAttribute('lang') && !document.documentElement.getAttribute('xml:lang')) {
      document.documentElement.setAttribute('lang', language);
    }
    style.textContent = css;
    width = innerWidth;
    margin = edge;
    scrolling = scroll;
    shift = 0;
    document.body.style.transform = '';
    if (!unjustified && !/^(zh|ja)/i.test(document.documentElement.lang || document.documentElement.getAttribute('xml:lang') || '')) {
      unjustified = true;
      const justified = [];
      for (const block of document.querySelectorAll('p, div, li')) {
        if (getComputedStyle(block).textAlign === 'justify') justified.push(block);
      }
      for (const block of justified) {
        block.style.setProperty('text-align', 'start', 'important');
      }
    }
  }

  function room() {
    return Math.max(0, document.body.scrollHeight - document.body.clientHeight);
  }

  function line() {
    return parseFloat(getComputedStyle(document.body).lineHeight) || 32;
  }

  function pages() {
    if (scrolling) {
      const left = room();
      return left > 1 ? Math.ceil(left / Math.max(120, document.body.clientHeight - 2 * line())) + 1 : 1;
    }
    const moved = document.body.style.transform;
    document.body.style.transform = '';
    const total = (document.scrollingElement || document.documentElement).scrollWidth;
    document.body.style.transform = moved;
    return Math.max(1, Math.ceil((total - 2) / width));
  }

  function go(page) {
    if (scrolling) {
      const count = pages();
      document.body.scrollTop = count > 1 ? (room() * page) / (count - 1) : 0;
      return page;
    }
    shift = page * width;
    document.body.style.transform = `translateX(${-shift}px)`;
    return page;
  }

  function at() {
    if (!scrolling) return Math.round(shift / width);
    const left = room();
    return left > 1 ? Math.round((document.body.scrollTop / left) * (pages() - 1)) : 0;
  }

  function glide(direction) {
    const body = document.body;
    if (direction > 0 ? body.scrollTop >= room() - 1 : body.scrollTop <= 0) return false;
    body.scrollBy({ top: direction * Math.max(120, body.clientHeight - 2 * line()), behavior: 'smooth' });
    return true;
  }

  function pathOf(node) {
    const path = [];
    while (node && node !== document.body) {
      path.unshift(Array.prototype.indexOf.call(node.parentNode.childNodes, node));
      node = node.parentNode;
    }
    return path;
  }

  function nodeAt(path) {
    let node = document.body;
    for (const index of path) node = node && node.childNodes[index];
    return node || null;
  }

  function texts() {
    if (cachedTexts) return cachedTexts;
    const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, {
      acceptNode: (node) => (node.data.trim() ? NodeFilter.FILTER_ACCEPT : NodeFilter.FILTER_SKIP),
    });
    const all = [];
    let node;
    while ((node = walker.nextNode())) all.push(node);
    cachedTexts = all;
    return all;
  }

  function past(rect) {
    return scrolling ? rect.bottom > document.body.getBoundingClientRect().top + 1 : rect.right > 1;
  }

  function lastPast(node) {
    range.selectNodeContents(node);
    const rects = range.getClientRects();
    return rects.length > 0 && past(rects[rects.length - 1]);
  }

  function characterPast(node, index) {
    range.setStart(node, index);
    range.setEnd(node, index + 1);
    const rect = range.getClientRects()[0];
    return rect ? past(rect) : false;
  }

  function spot() {
    const all = texts();
    let low = 0;
    let high = all.length;
    while (low < high) {
      const middle = (low + high) >> 1;
      if (lastPast(all[middle])) high = middle;
      else low = middle + 1;
    }
    if (low >= all.length) return null;
    const node = all[low];
    let first = 0;
    let last = node.data.length - 1;
    while (first < last) {
      const middle = (first + last) >> 1;
      if (characterPast(node, middle)) last = middle;
      else first = middle + 1;
    }
    return { node: pathOf(node), character: first };
  }

  function rectAt(path, character) {
    const node = nodeAt(path);
    if (!node) return null;
    if (node.nodeType !== Node.TEXT_NODE) return node.getBoundingClientRect();
    const at = Math.min(character, Math.max(0, node.length - 1));
    range.setStart(node, at);
    range.setEnd(node, Math.min(at + 1, node.length));
    return range.getClientRects()[0] || null;
  }

  function place(rect) {
    if (!rect) return null;
    if (!scrolling) return go(Math.max(0, Math.floor((rect.left + shift + 1) / width)));
    document.body.scrollTop += rect.top - document.body.getBoundingClientRect().top;
    return at();
  }

  function reveal(path, character) {
    return place(rectAt(path, character));
  }

  function revealAnchor(id) {
    const element = document.getElementById(id);
    return element ? place(element.getClientRects()[0] || element.getBoundingClientRect()) : null;
  }

  function shows(path, character) {
    const rect = rectAt(path, character);
    if (!rect) return false;
    if (!scrolling) return rect.left >= -1 && rect.right <= innerWidth + 1;
    const frame = document.body.getBoundingClientRect();
    return rect.top >= frame.top - 1 && rect.bottom <= frame.bottom + 1;
  }

  async function ready() {
    const pictures = [...document.images].map((image) =>
      image.complete ? 0 : new Promise((done) => { image.onload = image.onerror = done; }));
    await Promise.race([Promise.all(pictures), new Promise((done) => setTimeout(done, 3000))]);
    await document.fonts.ready;
    return pages();
  }

  function broken() {
    return document.getElementsByTagName('parsererror').length > 0;
  }

  addEventListener('keydown', (event) => {
    if (event.metaKey || event.ctrlKey || event.altKey) return;
    const forward = event.key === 'ArrowRight' || event.key === 'PageDown' || (event.key === ' ' && !event.shiftKey);
    const backward = event.key === 'ArrowLeft' || event.key === 'PageUp' || (event.key === ' ' && event.shiftKey);
    if (scrolling && (event.key === 'ArrowDown' || event.key === 'ArrowUp')) {
      event.preventDefault();
      document.body.scrollBy({ top: (event.key === 'ArrowDown' ? 3 : -3) * line(), behavior: 'smooth' });
      return;
    }
    if (!forward && !backward) return;
    event.preventDefault();
    post({ turn: forward ? 1 : -1 });
  });

  let swept = 0;
  let held = false;
  let quiet = null;
  let edges = null;
  addEventListener('wheel', (event) => {
    if (scrolling) {
      pushPastEdge(event);
      return;
    }
    event.preventDefault();
    clearTimeout(quiet);
    quiet = setTimeout(() => { held = false; swept = 0; }, 180);
    if (held) return;
    swept += Math.abs(event.deltaX) >= Math.abs(event.deltaY) ? event.deltaX : event.deltaY;
    if (Math.abs(swept) < 40) return;
    post({ turn: swept > 0 ? 1 : -1 });
    held = true;
    swept = 0;
  }, { passive: false });

  function pushPastEdge(event) {
    clearTimeout(quiet);
    quiet = setTimeout(() => { edges = null; swept = 0; }, 250);
    const body = document.body;
    if (!edges) edges = { top: body.scrollTop <= 0, bottom: body.scrollTop >= room() - 1 };
    const direction = Math.sign(event.deltaY);
    if (!(direction > 0 ? edges.bottom : direction < 0 && edges.top)) return;
    swept += event.deltaY;
    if (Math.abs(swept) < 160) return;
    edges = { top: false, bottom: false };
    swept = 0;
    post({ turn: direction });
  }

  let settling = null;
  document.addEventListener('scroll', () => {
    if (!scrolling) return;
    clearTimeout(settling);
    settling = setTimeout(() => post({ scrolled: 1 }), 160);
  }, true);

  addEventListener('click', (event) => {
    const link = event.target.closest && event.target.closest('a[href]');
    if (link) {
      event.preventDefault();
      post({ link: link.href });
      return;
    }
    if (scrolling || !getSelection().isCollapsed) return;
    if (event.clientX < margin) post({ turn: -1 });
    else if (event.clientX > innerWidth - margin) post({ turn: 1 });
  });

  return { layout, pages, go, at, glide, spot, reveal, revealAnchor, shows, ready, broken };
})();
