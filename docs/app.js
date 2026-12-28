// The terminal on this page follows the same rule as the app: rest the
// pointer against the live edge and it comes out where the pointer is; move
// away and it goes back. The numbers are the app's own.
(() => {
  const $ = (selector, root = document) => root.querySelector(selector);
  const drawer = $('#drawer');
  const term = $('.term', drawer);
  const out = $('.out', drawer);
  const ps1 = $('.ps1', drawer);
  const typed = $('.typed', drawer);
  const input = $('.keys-in', drawer);
  const cwdLabel = $('.cwd', drawer);
  const badge = $('.badge', drawer);
  const pinButton = $('.pin', drawer);
  const seam = $('.seam');

  const GAP = 10, MARGIN = 16, CORNER = 72, DEPTH = 3, KEEP = 14, DWELL = 160, LINGER = 70;
  const EDGES = ['left', 'right', 'top', 'bottom'];

  let edge = 'right';
  let isOut = false, pinned = false, held = false, byTouch = false;
  let armTimer = 0, leaveTimer = 0;
  let keep = null;
  let pointer = { x: -1, y: -1, buttons: 0 };

  // ---- Where it goes -------------------------------------------------

  // The width and height of the page as laid out, without the scrollbar.
  const vw = () => document.documentElement.clientWidth;
  const vh = () => document.documentElement.clientHeight;
  const isSide = () => edge === 'left' || edge === 'right';
  const clamp = (value, low, high) => (high < low ? (low + high) / 2 : Math.min(Math.max(value, low), high));

  function pressing({ x, y }) {
    const w = vw(), h = vh();
    switch (edge) {
      case 'right': return x >= w - DEPTH && y > CORNER && y < h - CORNER;
      case 'left': return x <= DEPTH - 1 && y > CORNER && y < h - CORNER;
      case 'top': return y <= DEPTH - 1 && x > CORNER && x < w - CORNER;
      default: return y >= h - DEPTH && x > CORNER && x < w - CORNER;
    }
  }

  function place({ x, y }) {
    const w = Math.min(isSide() ? 500 : 700, vw() - 2 * MARGIN);
    const h = Math.min(isSide() ? 440 : 280, vh() - 2 * MARGIN);
    let left, top;
    if (isSide()) {
      top = clamp(y - h / 2, MARGIN, vh() - MARGIN - h);
      left = edge === 'right' ? vw() - GAP - w : GAP;
    } else {
      left = clamp(x - w / 2, MARGIN, vw() - MARGIN - w);
      top = edge === 'bottom' ? vh() - GAP - h : GAP;
    }
    left = Math.max(left, Math.min(GAP, (vw() - w) / 2));
    Object.assign(drawer.style, { left: `${left}px`, top: `${top}px`, width: `${w}px`, height: `${h}px` });
    drawer.dataset.edge = edge;

    // The drawer plus the strip between it and its edge, with some slack.
    keep = { left: left - KEEP, top: top - KEEP, right: left + w + KEEP, bottom: top + h + KEEP };
    if (edge === 'right') keep.right = Infinity;
    if (edge === 'left') keep.left = -Infinity;
    if (edge === 'top') keep.top = -Infinity;
    if (edge === 'bottom') keep.bottom = Infinity;
  }

  const inside = ({ x, y }) => keep && x >= keep.left && x <= keep.right && y >= keep.top && y <= keep.bottom;

  // ---- Out and back --------------------------------------------------

  function show(at, options = {}) {
    if (isOut) return;
    place(at);
    void drawer.offsetWidth; // start the slide from the hidden position on this edge
    isOut = true;
    held = !!options.hold;
    byTouch = !!options.touch;
    drawer.inert = false;
    drawer.classList.add('is-out');
    document.body.classList.add('has-opened');
    input.focus({ preventScroll: true });
    if (!out.childElementCount) greet();
    scrollToEnd();
  }

  function hide() {
    if (!isOut) return;
    isOut = false;
    held = false;
    clearTimeout(leaveTimer);
    leaveTimer = 0;
    drawer.classList.remove('is-out');
    drawer.inert = true;
    input.blur();
  }

  function setPinned(value) {
    pinned = value;
    pinButton.setAttribute('aria-pressed', String(value));
    pinButton.setAttribute('aria-label', value ? 'Let the terminal go when the pointer leaves' : 'Keep the terminal open');
    track();
  }

  /// Looks at the pointer and decides, the way the app does 30 times a second.
  function track() {
    glow();
    if (!isOut) {
      if (pressing(pointer) && !pointer.buttons) {
        if (!armTimer) {
          armTimer = setTimeout(() => {
            armTimer = 0;
            if (pressing(pointer) && !pointer.buttons) show(pointer);
          }, DWELL);
        }
      } else {
        clearTimeout(armTimer);
        armTimer = 0;
      }
      return;
    }
    if (byTouch) return;
    if (held) {
      // Opened from the keyboard or a button: wait for the pointer to come in
      // before "moved away" can mean anything.
      if (inside(pointer)) held = false;
      return;
    }
    if (inside(pointer) || pinned || pointer.buttons) {
      clearTimeout(leaveTimer);
      leaveTimer = 0;
    } else if (!leaveTimer) {
      leaveTimer = setTimeout(() => {
        leaveTimer = 0;
        if (!inside(pointer) && !pinned) hide();
      }, LINGER);
    }
  }

  /// The seam gets brighter as the pointer gets closer to the live edge.
  function glow() {
    if (pointer.x < 0) return;
    const distance = {
      right: vw() - pointer.x, left: pointer.x, top: pointer.y, bottom: vh() - pointer.y
    }[edge];
    seam.style.setProperty('--near', clamp(1 - distance / 260, 0.3, 1).toFixed(2));
  }

  addEventListener('pointermove', event => {
    if (event.pointerType === 'touch') return;
    pointer = { x: event.clientX, y: event.clientY, buttons: event.buttons };
    track();
  }, { passive: true });

  addEventListener('pointerup', event => {
    if (event.pointerType === 'touch') return;
    pointer.buttons = event.buttons;
    track();
  });

  // The pointer went past the edge of the browser window: that is as far
  // against the edge as it can be.
  document.documentElement.addEventListener('mouseleave', event => {
    pointer = {
      x: clamp(event.clientX, 0, vw()), y: clamp(event.clientY, 0, vh()), buttons: event.buttons
    };
    track();
  });

  addEventListener('resize', () => { if (isOut) hide(); });

  // A tap outside sends back a terminal that was opened with a tap.
  addEventListener('pointerdown', event => {
    if (isOut && byTouch && !pinned && !drawer.contains(event.target) && !event.target.closest('[data-open]')) hide();
  });

  function toggle(touch) {
    if (isOut) return hide();
    const at = isSide()
      ? { x: edge === 'right' ? vw() : 0, y: vh() / 2 }
      : { x: vw() / 2, y: edge === 'bottom' ? vh() : 0 };
    show(at, { hold: true, touch });
  }

  for (const button of document.querySelectorAll('[data-open]')) {
    button.addEventListener('click', event => toggle(event.pointerType === 'touch' || event.pointerType === 'pen'));
  }

  addEventListener('keydown', event => {
    if (event.ctrlKey && event.altKey && event.code === 'KeyT') {
      event.preventDefault();
      toggle(false);
    } else if (event.key === 'Escape' && isOut) {
      hide();
    }
  });

  pinButton.addEventListener('click', () => {
    setPinned(!pinned);
    input.focus({ preventScroll: true });
  });

  // ---- The shell (a small pretend one) -------------------------------

  const HOME = ['Applications', 'Desktop', 'edge-terminal', 'widget'];
  const FILES = ['install.sh', 'README.md'];
  const PROGRAMS = ['vim', 'nvim', 'htop', 'top', 'ssh', 'npm', 'node', 'git', 'python3', 'swift', 'make', 'brew'];
  let cwd = '~';
  let history = [], cursor = 0;

  const escape = text => text.replace(/[&<>]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;' }[c]));
  const prompt = () => `<span class="dir">${cwd === '~' ? '~' : cwd.split('/').pop()}</span> <span class="dim">❯</span> `;
  const scrollToEnd = () => { term.scrollTop = term.scrollHeight; };

  function print(html = '') {
    const row = document.createElement('div');
    row.innerHTML = html || ' ';
    out.append(row);
    scrollToEnd();
  }

  function refresh() {
    ps1.innerHTML = prompt();
    typed.textContent = input.value;
    cwdLabel.textContent = cwd;
    scrollToEnd();
  }

  function greet() {
    print('<span class="dim">This shell is a small demo. The one you install is your own.</span>');
    print('Try <span class="hi">help</span>, or move the pointer away and watch it go.');
    print();
  }

  const commands = {
    help() {
      print('<span class="hi">ls</span>, <span class="hi">cd</span> <span class="dim">folder</span>   look around; the header follows you');
      print('<span class="hi">edge</span> <span class="dim">left|right|top|bottom</span>   move this terminal to another edge');
      print('<span class="hi">pin</span>   keep it open when the pointer leaves');
      print('<span class="hi">install</span>   how to get the real one');
      print('<span class="hi">clear</span>, <span class="hi">exit</span>   what you would expect');
    },
    ls() {
      if (cwd !== '~') return print('<span class="dim">(empty)</span>');
      print(HOME.map(name => `<span class="dir">${name}</span>`).join('  ') + '  ' + FILES.join('  '));
    },
    cd(target = '~') {
      const name = target.replace(/\/$/, '');
      if (name === '~' || name === '..' || name === '') cwd = '~';
      else if (cwd === '~' && HOME.includes(name)) cwd = `~/${name}`;
      else print(`cd: no such file or directory: ${escape(target)}`);
    },
    pwd() { print(cwd.replace('~', '/Users/you')); },
    whoami() { print('you'); },
    date() { print(escape(new Date().toString())); },
    echo(...words) { print(escape(words.join(' '))); },
    cat(file) {
      if (file === 'README.md') print('Deskterm: a terminal at the edge of your screen, and one on your desktop.');
      else if (file === 'install.sh') commands.install();
      else print(`cat: ${escape(file || '')}: No such file or directory`);
    },
    edge(side) {
      if (!EDGES.includes(side)) return print('usage: edge left|right|top|bottom');
      edge = side;
      document.body.dataset.edge = side;
      print(`<span class="ok">Done.</span> Move away, then push the pointer against the ${side} edge.`);
    },
    pin() {
      setPinned(!pinned);
      print(pinned ? 'Pinned. It stays until you unpin it.' : 'Unpinned. Move away and it goes.');
    },
    install() {
      print('<span class="dim"># one line</span>');
      print('curl -fsSL https://deskterm.vercel.app/install.sh | bash');
      print('<span class="dim"># or Homebrew</span>');
      print('brew install --cask aalemoro/tap/deskterm');
    },
    clear() { out.replaceChildren(); },
    exit() {
      print('<span class="dim">[the shell exited: a fresh one starts by itself]</span>');
      cwd = '~';
    }
  };

  function run(line) {
    print(prompt() + escape(line));
    const [name, ...args] = line.trim().split(/\s+/);
    if (!name) return;
    if (commands[name]) return commands[name](...args);
    if (PROGRAMS.includes(name)) {
      // What the header does in the app while a program has the terminal.
      badge.textContent = name;
      badge.classList.add('busy');
      setTimeout(() => {
        badge.textContent = 'zsh';
        badge.classList.remove('busy');
      }, 1600);
      return print(`<span class="dim">No ${name} in this demo. The real one runs yours, and the header shows it, like now.</span>`);
    }
    print(`zsh: command not found: ${escape(name)}`);
  }

  input.addEventListener('input', refresh);
  input.addEventListener('keydown', event => {
    const clear = (event.metaKey && event.key === 'k') || (event.ctrlKey && event.key === 'l');
    if (event.key === 'Enter') {
      const line = input.value;
      input.value = '';
      if (line.trim()) history.push(line);
      cursor = history.length;
      run(line);
    } else if (clear) {
      event.preventDefault();
      commands.clear();
    } else if (event.key === 'ArrowUp' || event.key === 'ArrowDown') {
      event.preventDefault();
      cursor = clamp(cursor + (event.key === 'ArrowUp' ? -1 : 1), 0, history.length);
      input.value = history[cursor] || '';
    } else {
      return;
    }
    refresh();
  });
  term.addEventListener('click', () => {
    if (!String(getSelection())) input.focus({ preventScroll: true });
  });
  refresh();

  // ---- Copy buttons --------------------------------------------------

  for (const button of document.querySelectorAll('.cmd .copy')) {
    button.addEventListener('click', async () => {
      try {
        await navigator.clipboard.writeText(button.previousElementSibling.textContent);
        button.textContent = 'Copied';
      } catch {
        button.textContent = 'Select and copy';
      }
      setTimeout(() => { button.textContent = 'Copy'; }, 1600);
    });
  }
})();
