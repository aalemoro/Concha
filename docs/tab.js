// The edge terminal's shape and motion, with the app's own numbers
// (Sources/DesktermKit/EdgeDrawer.swift): a lit seam on the edge swells into
// a tab, and the tab sinks back into the seam. Nothing slides.
//
// new EdgeTab(host, body): `host` is the positioned box that stands for the
// screen, `body` the element with the terminal in it.
(() => {
  const SEAM = 64, CORNER = 20, FLARE = 12, OPEN = 0.46, CLOSE = 0.17;
  const still = matchMedia('(prefers-reduced-motion: reduce)');
  const vertical = edge => edge === 'left' || edge === 'right';
  const now = () => performance.now() / 1000;

  // The outline at `openness`: 0 is the bare seam, 1 the tab at rest in `shown`.
  function shape(shown, edge, anchor, openness) {
    const low = vertical(edge) ? shown.y : shown.x;
    const high = low + (vertical(edge) ? shown.h : shown.w);
    const full = vertical(edge) ? shown.w : shown.h;
    const line = { left: shown.x, right: shown.x + shown.w, top: shown.y, bottom: shown.y + shown.h }[edge];
    const half = Math.min(SEAM, high - low) / 2;
    const centre = Math.min(Math.max(anchor, low + half), high - half);
    // It spreads along the edge ahead of pushing away from it.
    const spread = Math.pow(Math.min(1, Math.max(0, openness)), 0.62);
    const lower = centre - half + (low - (centre - half)) * spread;
    const upper = centre + half + (high - (centre + half)) * spread;
    const depth = Math.max(0, full * openness);
    return {
      edge, line, lower, upper, depth, full,
      corner: Math.min(CORNER, depth, (upper - lower) / 2),
      flare: Math.min(FLARE, depth / 2)
    };
  }

  function point(s, along, away) {
    switch (s.edge) {
      case 'left': return [s.line + away, along];
      case 'right': return [s.line - away, along];
      case 'top': return [along, s.line + away];
      default: return [along, s.line - away];
    }
  }

  // Out from the edge in a curve, round the two free corners, back in a curve.
  function outline(s) {
    if (s.depth <= 0.5 || s.upper - s.lower <= 1) return '';
    const f = Math.min(s.flare, s.depth / 2);
    const r = Math.max(0, Math.min(s.corner, s.depth - f, (s.upper - s.lower) / 2));
    const at = (along, away) => point(s, along, away);
    const n = value => Math.round(value * 100) / 100;
    let from = at(s.lower - f, 0);
    let d = `M${n(from[0])} ${n(from[1])}`;
    const line = to => { d += `L${n(to[0])} ${n(to[1])}`; from = to; };
    const turn = (corner, to, radius) => {
      const cross = (corner[0] - from[0]) * (to[1] - corner[1]) - (corner[1] - from[1]) * (to[0] - corner[0]);
      d += `A${n(radius)} ${n(radius)} 0 0 ${cross > 0 ? 1 : 0} ${n(to[0])} ${n(to[1])}`;
      from = to;
    };
    turn(at(s.lower, 0), at(s.lower, f), f);
    line(at(s.lower, s.depth - r));
    turn(at(s.lower, s.depth), at(s.lower + r, s.depth), r);
    line(at(s.upper - r, s.depth));
    turn(at(s.upper, s.depth), at(s.upper, s.depth - r), r);
    line(at(s.upper, f));
    turn(at(s.upper, 0), at(s.upper + f, 0), f);
    return d + 'Z';
  }

  // The way out: a spring that arrives fast, lands a hair long and settles.
  function opening(elapsed) {
    if (elapsed >= OPEN) return 1;
    const t = Math.max(0, elapsed), damping = 0.76, omega = 2 * Math.PI / 0.30;
    const damped = omega * Math.sqrt(1 - damping * damping);
    return 1 - Math.exp(-damping * omega * t) * (Math.cos(damped * t) + (damping * omega / damped) * Math.sin(damped * t));
  }

  // The way back: it leaves at once and keeps gathering speed.
  function closing(elapsed, from) {
    const t = Math.min(1, Math.max(0, elapsed / CLOSE));
    return from * (1 - (0.40 * t + 0.60 * t * t));
  }

  function contentOpacity(openness, leaving) {
    const [from, span] = leaving ? [0.55, 0.40] : [0.30, 0.50];
    const t = Math.min(1, Math.max(0, (openness - from) / span));
    return t * t * (3 - 2 * t);
  }

  const SVG = 'http://www.w3.org/2000/svg';

  class EdgeTab {
    constructor(host, body) {
      this.host = host;
      this.body = body;
      this.openness = 0;
      this.seam = 0;
      this.motion = null;
      this.shown = { x: 0, y: 0, w: 0, h: 0 };
      this.edge = 'right';
      this.anchor = 0;
      this.dwell = 0.16;
      this.onclosed = null;

      host.classList.add('tab-host');
      this.art = document.createElementNS(SVG, 'svg');
      this.art.setAttribute('class', 'tab-art');
      this.art.setAttribute('aria-hidden', 'true');
      this.shade = document.createElementNS(SVG, 'path');
      this.shade.setAttribute('class', 'tab-shade');
      this.art.append(this.shade);
      this.clip = document.createElement('div');
      this.clip.className = 'tab-clip';
      this.clip.append(body);
      body.classList.add('tab-body');
      this.over = document.createElementNS(SVG, 'svg');
      this.over.setAttribute('class', 'tab-art');
      this.over.setAttribute('aria-hidden', 'true');
      this.rim = document.createElementNS(SVG, 'path');
      this.rim.setAttribute('class', 'tab-rim');
      this.over.append(this.rim);
      this.line = document.createElement('i');
      this.line.className = 'tab-seam';
      host.append(this.art, this.clip, this.over, this.line);
      this.render();
    }

    get isOut() { return this.openness > 0 || (this.motion && this.motion.kind === 'opening'); }

    // Where the tab rests (in the host's own pixels), the edge it grows
    // from, and where along that edge the pointer is.
    place(shown, edge, anchor) {
      this.shown = shown;
      this.edge = edge;
      this.anchor = anchor;
      this.host.dataset.edge = edge;
      Object.assign(this.body.style, {
        left: `${shown.x}px`, top: `${shown.y}px`, width: `${shown.w}px`, height: `${shown.h}px`
      });
      this.render();
    }

    // The pointer rests on the edge: the seam under it lights up.
    hint() {
      if (this.openness > 0) return;
      this.start({ kind: 'hinting', start: now() });
    }

    unhint() {
      if (this.openness > 0 || this.seam === 0) return;
      this.start({ kind: 'fading', start: now(), from: this.seam });
    }

    open() {
      if (still.matches) return this.set(1);
      this.start({ kind: 'opening', start: now(), from: this.openness });
    }

    close() {
      if (this.openness === 0 && !this.motion) return;
      if (still.matches) {
        this.set(0);
        this.seam = 0;
        this.render();
        return this.onclosed && this.onclosed();
      }
      this.start({ kind: 'closing', start: now(), from: this.openness });
    }

    // Holds it still at `openness`.
    set(openness) {
      this.motion = null;
      this.openness = openness;
      this.seam = openness > 0 ? 1 : this.seam;
      this.render();
    }

    start(motion) {
      const running = !!this.motion;
      this.motion = motion;
      if (!running) requestAnimationFrame(() => this.step());
    }

    step() {
      const motion = this.motion;
      if (!motion) return;
      const elapsed = now() - motion.start;
      let done = false, closed = false;
      if (motion.kind === 'hinting') {
        const t = Math.min(1, elapsed / Math.max(0.05, this.dwell));
        this.seam = Math.max(this.seam, 1 - (1 - t) * (1 - t));
        done = t >= 1;
      } else if (motion.kind === 'fading') {
        const t = Math.min(1, elapsed / 0.12);
        this.seam = motion.from * (1 - t);
        done = t >= 1;
      } else if (motion.kind === 'opening') {
        this.openness = motion.from + (1 - motion.from) * opening(elapsed);
        this.seam = 1;
        if (elapsed >= OPEN) { this.openness = 1; done = true; }
      } else {
        this.openness = closing(elapsed, motion.from);
        this.seam = Math.min(1, Math.max(0, (1 - elapsed / CLOSE) / 0.35));
        if (elapsed >= CLOSE) { this.openness = 0; this.seam = 0; done = closed = true; }
      }
      // A newer motion may have replaced this one while it ran.
      if (done && this.motion === motion) this.motion = null;
      this.render();
      if (closed && this.onclosed) this.onclosed();
      if (this.motion) requestAnimationFrame(() => this.step());
    }

    render() {
      const leaving = !!this.motion && this.motion.kind === 'closing';
      const s = shape(this.shown, this.edge, this.anchor, this.openness);
      const d = outline(s);
      this.host.classList.toggle('is-showing', this.openness > 0 || this.seam > 0);
      this.host.classList.toggle('is-out', this.openness > 0.5 && !leaving);
      this.clip.style.clipPath = d ? `path("${d}")` : 'inset(50%)';
      this.shade.setAttribute('d', d);
      this.shade.style.opacity = Math.min(1, s.depth / 120);
      this.rim.setAttribute('d', d);
      this.rim.style.opacity = Math.min(1, s.depth / 28);

      // The content rides the tab's leading side out of the edge.
      const drift = (1 - this.openness) * s.full;
      const shift = { left: [-drift, 0], right: [drift, 0], top: [0, -drift], bottom: [0, drift] }[this.edge];
      this.body.style.transform = `translate(${shift[0].toFixed(2)}px,${shift[1].toFixed(2)}px)`;
      this.body.style.opacity = contentOpacity(this.openness, leaving).toFixed(3);

      // Before the tab opens the seam is all there is: short, and growing
      // while the pointer rests. Once out it runs the tab's length.
      const length = s.upper - s.lower;
      const inset = s.depth < 1 ? length * (1 - 0.3 - 0.7 * this.seam) / 2 : Math.min(12, length / 4);
      const a = point(s, s.lower + inset, 0), b = point(s, Math.max(s.lower + inset, s.upper - inset), 3);
      Object.assign(this.line.style, {
        left: `${Math.min(a[0], b[0])}px`, top: `${Math.min(a[1], b[1])}px`,
        width: `${Math.abs(a[0] - b[0])}px`, height: `${Math.abs(a[1] - b[1])}px`,
        opacity: this.seam.toFixed(3)
      });
    }
  }

  window.EdgeTab = EdgeTab;
})();
