// Three things move on this page, and all three are the app in miniature:
// the terminal in the page's own edge (it follows the app's rule: rest the
// pointer against the edge and it comes out where the pointer is; move away
// and it goes back), the small desktop at the top that shows the gesture by
// itself, and the desktop widget with its idle rain.
(() => {
  const $ = (selector, root = document) => root.querySelector(selector);
  const $$ = (selector, root = document) => [...root.querySelectorAll(selector)];
  const still = matchMedia('(prefers-reduced-motion: reduce)');
  const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
  const clamp = (value, low, high) => (high < low ? (low + high) / 2 : Math.min(Math.max(value, low), high));
  const escape = text => text.replace(/[&<>]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;' }[c]));
  const EDGES = ['left', 'right', 'top', 'bottom'];
  const isSide = edge => edge === 'left' || edge === 'right';

  // Runs `play` while `element` is on screen and the tab is in front, and
  // tells it to stop (alive() turns false) when it is not.
  function whileVisible(element, play) {
    let run = 0, seen = false;
    const alive = token => () => token === run && seen && !document.hidden;
    const update = () => {
      run += 1;
      if (seen && !document.hidden) play(alive(run));
    };
    new IntersectionObserver(entries => {
      seen = entries[entries.length - 1].isIntersecting;
      update();
    }, { threshold: 0.25 }).observe(element);
    document.addEventListener('visibilitychange', update);
    return update;
  }

  // A pretend terminal screen inside `root`: lines printed above a prompt.
  function screenOf(root, keep = 40) {
    const term = $('.term', root), out = $('.out', root), ps1 = $('.ps1', root), typed = $('.typed', root);
    const screen = {
      prompt: '',
      setPrompt(html) { screen.prompt = html; ps1.innerHTML = html; },
      print(html = '') {
        const row = document.createElement('div');
        row.innerHTML = html || ' ';
        out.append(row);
        while (out.childElementCount > keep) out.firstElementChild.remove();
        term.scrollTop = term.scrollHeight;
      },
      async type(text, alive, pace = 55) {
        for (const letter of text) {
          if (!alive()) return;
          typed.textContent += letter;
          await sleep(pace + Math.random() * 40);
        }
      },
      enter() {
        screen.print(screen.prompt + escape(typed.textContent));
        typed.textContent = '';
      },
      clear() { out.replaceChildren(); typed.textContent = ''; }
    };
    return screen;
  }

  // ---- The terminal in this page's edge --------------------------------

  const drawer = $('#drawer');
  const tab = new EdgeTab($('#edge-host'), drawer);
  const term = $('.term', drawer);
  const out = $('.out', drawer);
  const ps1 = $('.ps1', drawer);
  const typed = $('.typed', drawer);
  const input = $('.keys-in', drawer);
  const cwdLabel = $('.cwd', drawer);
  const badge = $('.badge', drawer);
  const pinButton = $('[data-pin]', drawer);
  const seam = $('.seam');

  // The app's numbers.
  const MARGIN = 16, CORNER = 72, DEPTH = 3, KEEP = 14, DWELL = 160, LINGER = 70;

  let edge = 'right';
  let isOut = false, pinned = false, held = false, byTouch = false;
  let armTimer = 0, leaveTimer = 0;
  let keep = null;
  let pointer = { x: -1, y: -1, buttons: 0 };

  // The width and height of the page as laid out, without the scrollbar.
  const vw = () => document.documentElement.clientWidth;
  const vh = () => document.documentElement.clientHeight;

  function pressing({ x, y }) {
    const w = vw(), h = vh();
    switch (edge) {
      case 'right': return x >= w - DEPTH && y > CORNER && y < h - CORNER;
      case 'left': return x <= DEPTH - 1 && y > CORNER && y < h - CORNER;
      case 'top': return y <= DEPTH - 1 && x > CORNER && x < w - CORNER;
      default: return y >= h - DEPTH && x > CORNER && x < w - CORNER;
    }
  }

  /// Where the terminal rests for a pointer at `at`: flush against its edge.
  function place(at) {
    const side = isSide(edge);
    const w = Math.min(side ? 500 : 700, vw() - (side ? 24 : 2 * MARGIN));
    const h = Math.min(side ? 440 : 280, vh() - (side ? 2 * MARGIN : 24));
    const shown = side
      ? { x: edge === 'right' ? vw() - w : 0, y: clamp(at.y - h / 2, MARGIN, vh() - MARGIN - h), w, h }
      : { x: clamp(at.x - w / 2, MARGIN, vw() - MARGIN - w), y: edge === 'bottom' ? vh() - h : 0, w, h };
    tab.place(shown, edge, side ? at.y : at.x);

    // The terminal itself, with some slack: the pointer can roam here.
    keep = { left: shown.x - KEEP, top: shown.y - KEEP, right: shown.x + w + KEEP, bottom: shown.y + h + KEEP };
    if (edge === 'right') keep.right = Infinity;
    if (edge === 'left') keep.left = -Infinity;
    if (edge === 'top') keep.top = -Infinity;
    if (edge === 'bottom') keep.bottom = Infinity;
  }

  const inside = ({ x, y }) => keep && x >= keep.left && x <= keep.right && y >= keep.top && y <= keep.bottom;

  function show(at, options = {}) {
    if (isOut) return;
    // Growing out of a seam that is already lit, it stays where the seam is.
    if (!options.fromSeam) place(at);
    isOut = true;
    held = !!options.hold;
    byTouch = !!options.touch;
    drawer.inert = false;
    tab.open();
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
    tab.close();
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
          place(pointer);
          tab.hint();
          armTimer = setTimeout(() => {
            armTimer = 0;
            if (pressing(pointer) && !pointer.buttons) show(pointer, { fromSeam: true });
            else tab.unhint();
          }, DWELL);
        } else {
          tab.anchor = isSide(edge) ? pointer.y : pointer.x;
        }
      } else if (armTimer) {
        clearTimeout(armTimer);
        armTimer = 0;
        tab.unhint();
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

  /// The live edge gets brighter as the pointer gets closer to it.
  function glow() {
    if (pointer.x < 0) return;
    const distance = {
      right: vw() - pointer.x, left: pointer.x, top: pointer.y, bottom: vh() - pointer.y
    }[edge];
    seam.style.setProperty('--near', clamp(1 - distance / 260, 0.25, 1).toFixed(2));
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
    const at = isSide(edge)
      ? { x: edge === 'right' ? vw() : 0, y: vh() / 2 }
      : { x: vw() / 2, y: edge === 'bottom' ? vh() : 0 };
    show(at, { hold: true, touch });
  }

  for (const button of $$('[data-open]')) {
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
  $('[data-back]', drawer).addEventListener('click', () => {
    setPinned(false);
    hide();
  });

  // ---- The edge it lives on, here and on the small desktop -------------

  const chips = $$('.edges button');
  const edgeName = $('[data-edge-name]');
  let stage = null;

  function setEdge(side) {
    if (!EDGES.includes(side) || side === edge) return;
    hide();
    clearTimeout(armTimer);
    armTimer = 0;
    tab.set(0);
    tab.seam = 0;
    tab.render();
    edge = side;
    document.body.dataset.edge = side;
    for (const chip of chips) chip.setAttribute('aria-pressed', String(chip.dataset.edge === side));
    if (edgeName) edgeName.textContent = side;
    if (stage) stage.setEdge(side);
  }
  for (const chip of chips) chip.addEventListener('click', () => setEdge(chip.dataset.edge));

  // ---- The shell (a small pretend one) ---------------------------------

  const HOME = ['Applications', 'Desktop', 'edge-terminal', 'widget'];
  const FILES = ['install.sh', 'README.md'];
  const PROGRAMS = ['vim', 'nvim', 'htop', 'top', 'ssh', 'npm', 'node', 'git', 'python3', 'swift', 'make', 'brew'];
  let cwd = '~';
  let history = [], cursor = 0;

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
    const slash = cwd.lastIndexOf('/');
    cwdLabel.innerHTML = slash < 0 ? cwd : `<em>${cwd.slice(0, slash + 1)}</em>${cwd.slice(slash + 1)}`;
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
      print(`<span class="ok">Done.</span> Now rest the pointer against the ${side} edge.`);
      // Let the line be read before the terminal leaves for its new edge.
      setTimeout(() => setEdge(side), 900);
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

  // ---- The small desktop: the gesture, shown by itself -----------------

  const SCRIPTS = [
    { type: 'git status -sb', lines: ['<span class="dim">## main...origin/main</span>', ' <span class="hi">M</span> index.html', ' <span class="hi">M</span> style.css'] },
    { type: 'npm test', program: 'npm', lines: ['<span class="ok">✓</span> 52 tests passed <span class="dim">(1.1 s)</span>'] },
    { type: 'ls', lines: ['<span class="dir">assets</span>  <span class="dir">fonts</span>  index.html  style.css'] },
    { type: 'git push', program: 'git', lines: ['<span class="dim">To github.com:you/site.git</span>', '   3f2a91c..a41c9e2  main -> main'] }
  ];
  const PROMPT = '<span class="dir">site</span> <span class="dim">❯</span> ';

  function makeStage(root) {
    // The desktop is drawn at this size and scaled to the room it has.
    const W = 920, H = 575, BAR = 24, DOCK = 66;
    const frame = $('.screen', root), body = $('.stage-term', root), cursorEl = $('.cursor', root);
    const badgeEl = $('.badge', body);
    const small = new EdgeTab($('.stage-host', root), body);
    const screen = screenOf(body, 9);
    screen.setPrompt(PROMPT);
    let side = 'right', turn = 0;

    const fit = () => frame.style.setProperty('--k', (root.clientWidth / W).toFixed(4));
    new ResizeObserver(fit).observe(root);
    fit();

    // Where the pointer waits, where it presses, and where the terminal rests.
    const waiting = () => ({ left: [560, 330], right: [330, 330], top: [420, 400], bottom: [440, 200] }[side]);
    const press = () => ({ left: [0, 300], right: [W - 1, 300], top: [560, 0], bottom: [560, H - 1] }[side]);
    function rest() {
      const at = press();
      if (isSide(side)) {
        const w = 400, h = 304;
        return { x: side === 'right' ? W - w : 0, y: clamp(at[1] - h / 2, BAR + 12, H - 12 - h), w, h };
      }
      const w = 540, h = 214;
      return { x: clamp(at[0] - w / 2, 12, W - 12 - w), y: side === 'top' ? BAR : H - DOCK - h, w, h };
    }

    async function move(to, ms) {
      cursorEl.style.transitionDuration = `${ms}ms`;
      cursorEl.style.transform = `translate(${to[0]}px,${to[1]}px)`;
      await sleep(ms);
    }

    async function play(alive) {
      small.set(0);
      small.seam = 0;
      small.render();
      if (still.matches) {
        // No motion wanted: the terminal at rest, with something in it.
        const shown = rest();
        small.place(shown, side, isSide(side) ? press()[1] : press()[0]);
        small.set(1);
        screen.clear();
        screen.print(PROMPT + 'git status -sb');
        for (const line of SCRIPTS[0].lines) screen.print(line);
        root.classList.add('is-typing');
        return;
      }
      await move(waiting(), 0);
      await sleep(600);
      while (alive()) {
        const script = SCRIPTS[turn++ % SCRIPTS.length];
        const shown = rest(), at = press();
        await move(at, 780);
        if (!alive()) return;
        small.place(shown, side, isSide(side) ? at[1] : at[0]);
        small.hint();
        await sleep(230);
        if (!alive()) return;
        small.open();
        root.classList.add('is-typing');
        await sleep(520);
        await move([shown.x + shown.w * 0.5, shown.y + shown.h * 0.62], 420);
        await screen.type(script.type, alive);
        if (!alive()) return;
        await sleep(240);
        screen.enter();
        if (script.program) {
          badgeEl.textContent = script.program;
          badgeEl.classList.add('busy');
          await sleep(520);
        }
        for (const line of script.lines) {
          if (!alive()) return;
          screen.print(line);
          await sleep(90);
        }
        badgeEl.textContent = 'zsh';
        badgeEl.classList.remove('busy');
        await sleep(1500);
        if (!alive()) return;
        // The pointer leaves; the terminal is gone before it has arrived.
        const leaving = move(waiting(), 640);
        await sleep(210);
        root.classList.remove('is-typing');
        small.close();
        await leaving;
        await sleep(1000);
      }
    }

    const restart = whileVisible(root, play);
    return {
      setEdge(next) {
        side = next;
        small.host.dataset.edge = next;
        root.classList.remove('is-typing');
        restart();
      }
    };
  }

  const stageRoot = $('.stage');
  if (stageRoot) stage = makeStage(stageRoot);

  // ---- The desktop widget and its idle rain ----------------------------

  function makeWidget(root) {
    const screen = screenOf(root, 12);
    const canvas = $('canvas', root), context = canvas.getContext('2d');
    const state = $('[data-widget-state]'), skip = $('[data-widget-skip]');
    const GLYPHS = '0123456789{}[]()<>|/;:=+-*&%$#@!?~_abcdfghkrsz';
    const COLUMN = 24, ROW = 24;
    let drops = [], raining = false, timer = 0, wake = null, turn = 0;
    screen.setPrompt(PROMPT);

    function size() {
      const scale = devicePixelRatio || 1;
      canvas.width = root.clientWidth * scale;
      canvas.height = root.clientHeight * scale;
      context.setTransform(scale, 0, 0, scale, 0, 0);
      const columns = Math.floor((root.clientWidth - 20) / COLUMN);
      drops = Array.from({ length: columns }, (_, index) => newDrop(index, true));
    }

    function newDrop(index, anywhere) {
      const rows = Math.ceil(root.clientHeight / ROW);
      const length = 3 + Math.floor(Math.random() * 7);
      return {
        index, length,
        head: anywhere ? Math.floor(Math.random() * (rows + length)) - length : -Math.floor(Math.random() * 6),
        every: 1 + Math.floor(Math.random() * 3), tick: 0,
        glyphs: Array.from({ length: rows + length + 2 }, () => GLYPHS[Math.floor(Math.random() * GLYPHS.length)]),
        // Not every column rains at once.
        on: Math.random() < 0.72
      };
    }

    function draw() {
      const rows = Math.ceil(root.clientHeight / ROW);
      context.clearRect(0, 0, root.clientWidth, root.clientHeight);
      context.font = '13px "SF Mono", ui-monospace, Menlo, monospace';
      context.textBaseline = 'top';
      for (const drop of drops) {
        if (!drop.on) continue;
        for (let step = 0; step < drop.length; step += 1) {
          const row = drop.head - step;
          if (row < 0 || row >= rows) continue;
          // The head is the brightest; the trail fades upwards.
          context.fillStyle = step === 0 ? '#F4F0FC' : `rgba(167,139,250,${(0.9 * (1 - step / drop.length)).toFixed(2)})`;
          context.fillText(drop.glyphs[row % drop.glyphs.length], 14 + drop.index * COLUMN, 8 + row * ROW);
        }
      }
    }

    function fall() {
      const rows = Math.ceil(root.clientHeight / ROW);
      drops = drops.map(drop => {
        drop.tick += 1;
        if (drop.tick % drop.every) return drop;
        drop.head += 1;
        return drop.head - drop.length > rows ? newDrop(drop.index, false) : drop;
      });
      draw();
    }

    function rain(on) {
      raining = on;
      root.classList.toggle('is-raining', on);
      clearInterval(timer);
      if (on) {
        draw();
        if (!still.matches) timer = setInterval(fall, 95);
      }
      state.textContent = on ? 'Two minutes later.' : 'In use.';
      skip.textContent = on ? 'Press a key' : 'Skip two minutes';
    }

    async function play(alive) {
      rain(false);
      if (still.matches) {
        screen.clear();
        screen.print(PROMPT + 'git status -sb');
        for (const line of SCRIPTS[0].lines) screen.print(line);
        return;
      }
      // A wait that the button can cut short.
      const pause = ms => new Promise(resolve => {
        const id = setTimeout(resolve, ms);
        wake = () => { clearTimeout(id); resolve(); };
      });
      while (alive()) {
        const script = SCRIPTS[turn++ % SCRIPTS.length];
        await sleep(700);
        await screen.type(script.type, alive);
        if (!alive()) return;
        await sleep(220);
        screen.enter();
        for (const line of script.lines) screen.print(line);
        await pause(3200);
        if (!alive()) return;
        rain(true);
        await pause(6500);
        if (!alive()) return rain(false);
        rain(false);
      }
    }

    skip.addEventListener('click', () => {
      if (still.matches) return rain(!raining);
      if (wake) wake();
    });
    new ResizeObserver(size).observe(root);
    size();
    whileVisible(root, play);
  }

  const widgetRoot = $('.desk-widget');
  if (widgetRoot) makeWidget(widgetRoot);

  // ---- Copy buttons ----------------------------------------------------

  for (const button of $$('.cmd .copy')) {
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
