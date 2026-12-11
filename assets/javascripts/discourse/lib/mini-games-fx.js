import { modifier } from "ember-modifier";


// Efeitos dos Jogos: sons sintetizados (Web Audio, sem arquivos), confete e utilidades de
// animação. Tudo aqui é só visual: resultados e pontos sempre vêm do servidor.

export const REDUCE =
  typeof window !== "undefined" &&
  window.matchMedia?.("(prefers-reduced-motion: reduce)").matches;

export const wait = (ms) =>
  new Promise((r) => setTimeout(r, REDUCE ? Math.min(ms, 60) : ms));

export const fmt = (n) => Number(n || 0).toLocaleString("pt-BR");

export const centerOf = (el) => {
  const r = el.getBoundingClientRect();
  return { x: r.left + r.width / 2, y: r.top + r.height / 2 };
};

// Reinicia uma animação CSS de classe (ex.: "shake") no elemento.
export function replay(el, cls) {
  if (!el) {
    return;
  }
  el.classList.remove(cls);
  void el.offsetWidth;
  el.classList.add(cls);
}

const MUTE_KEY = "mini-games-muted";

function readMuted() {
  try {
    return window.localStorage.getItem(MUTE_KEY) === "1";
  } catch {
    return false;
  }
}

export const Sound = (() => {
  let ctx = null;
  let master = null;
  let muted = readMuted();
  let engine = null;

  function ensure() {
    if (!ctx) {
      const AC = window.AudioContext || window.webkitAudioContext;
      if (!AC) {
        return null;
      }
      ctx = new AC();
      master = ctx.createGain();
      master.gain.value = 0.55;
      master.connect(ctx.destination);
    }
    if (ctx.state === "suspended") {
      ctx.resume();
    }
    return ctx;
  }

  function tone({ freq, dur = 0.12, type = "sine", vol = 0.2, at = 0, slide = null, attack = 0.005 }) {
    if (muted) {
      return;
    }
    const c = ensure();
    if (!c) {
      return;
    }
    const t = c.currentTime + at;
    const o = c.createOscillator();
    const g = c.createGain();
    o.type = type;
    o.frequency.setValueAtTime(freq, t);
    if (slide) {
      o.frequency.exponentialRampToValueAtTime(slide, t + dur);
    }
    g.gain.setValueAtTime(0.0001, t);
    g.gain.exponentialRampToValueAtTime(vol, t + attack);
    g.gain.exponentialRampToValueAtTime(0.0001, t + dur);
    o.connect(g).connect(master);
    o.start(t);
    o.stop(t + dur + 0.05);
  }

  function noise({ dur = 0.4, vol = 0.3, at = 0, freq = 1000, to = null, type = "lowpass", q = 0.8 }) {
    if (muted) {
      return;
    }
    const c = ensure();
    if (!c) {
      return;
    }
    const t = c.currentTime + at;
    const len = Math.floor(c.sampleRate * dur);
    const buf = c.createBuffer(1, len, c.sampleRate);
    const data = buf.getChannelData(0);
    for (let i = 0; i < len; i++) {
      data[i] = Math.random() * 2 - 1;
    }
    const src = c.createBufferSource();
    src.buffer = buf;
    const f = c.createBiquadFilter();
    f.type = type;
    f.Q.value = q;
    f.frequency.setValueAtTime(freq, t);
    if (to) {
      f.frequency.exponentialRampToValueAtTime(to, t + dur);
    }
    const g = c.createGain();
    g.gain.setValueAtTime(vol, t);
    g.gain.exponentialRampToValueAtTime(0.0001, t + dur);
    src.connect(f).connect(g).connect(master);
    src.start(t);
  }

  const notes = (list, { type = "triangle", vol = 0.16, step = 0.08, dur = 0.2 } = {}) =>
    list.forEach((f, i) => tone({ freq: f, dur, type, vol, at: i * step }));

  const sfx = {
    click: () => tone({ freq: 620, dur: 0.05, type: "triangle", vol: 0.12 }),
    key: () => tone({ freq: 780 + Math.random() * 60, dur: 0.035, type: "triangle", vol: 0.07 }),
    tick: () => tone({ freq: 1800, dur: 0.025, type: "square", vol: 0.045 }),
    bump: (i = 0) => tone({ freq: 220 + i * 40, dur: 0.12, type: "sine", vol: 0.3, slide: 140 + i * 30 }),
    flip: (i = 0) => tone({ freq: 420 + i * 70, dur: 0.09, type: "triangle", vol: 0.1 }),
    spend: () => tone({ freq: 500, dur: 0.08, type: "sine", vol: 0.12, slide: 380 }),
    coin: () => {
      tone({ freq: 988, dur: 0.07, type: "square", vol: 0.06 });
      tone({ freq: 1319, dur: 0.3, type: "square", vol: 0.06, at: 0.07 });
    },
    win: () => notes([523, 659, 784, 1047]),
    bigWin: () => {
      notes([523, 659, 784, 1047, 1319, 1568, 2093], { step: 0.07, vol: 0.15 });
      for (let i = 0; i < 6; i++) {
        tone({ freq: 2400 + Math.random() * 1600, dur: 0.08, type: "sine", vol: 0.05, at: 0.55 + i * 0.06 });
      }
    },
    tie: () => {
      tone({ freq: 587, dur: 0.12, type: "triangle", vol: 0.14 });
      tone({ freq: 587, dur: 0.2, type: "triangle", vol: 0.14, at: 0.14 });
    },
    lose: () => {
      tone({ freq: 392, dur: 0.16, type: "sawtooth", vol: 0.06 });
      tone({ freq: 311, dur: 0.4, type: "sawtooth", vol: 0.06, at: 0.15, slide: 196 });
    },
    invalid: () => {
      tone({ freq: 170, dur: 0.09, type: "square", vol: 0.07 });
      tone({ freq: 150, dur: 0.12, type: "square", vol: 0.07, at: 0.1 });
    },
    whoosh: () => noise({ dur: 0.6, vol: 0.18, freq: 300, to: 3200, type: "bandpass", q: 1.2 }),
    scratch: () => noise({ dur: 0.09, vol: 0.09, freq: 2600 + Math.random() * 900, type: "bandpass", q: 0.9 }),
    pencil: () => {
      for (let i = 0; i < 4; i++) {
        noise({ dur: 0.13, vol: 0.06, at: i * 0.15, freq: 3200 + (i % 2) * 900, type: "bandpass", q: 1.4 });
      }
    },
    explosion: () => {
      noise({ dur: 1.1, vol: 0.7, freq: 1400, to: 60 });
      tone({ freq: 110, dur: 0.7, type: "sine", vol: 0.5, slide: 35 });
    },
  };

  const rocket = {
    start() {
      if (muted || engine) {
        return;
      }
      const c = ensure();
      if (!c) {
        return;
      }
      const o = c.createOscillator();
      const o2 = c.createOscillator();
      const f = c.createBiquadFilter();
      const g = c.createGain();
      o.type = "sawtooth";
      o2.type = "sawtooth";
      o.frequency.value = 70;
      o2.frequency.value = 71.5;
      f.type = "lowpass";
      f.frequency.value = 350;
      g.gain.setValueAtTime(0.0001, c.currentTime);
      g.gain.exponentialRampToValueAtTime(0.07, c.currentTime + 0.3);
      o.connect(f);
      o2.connect(f);
      f.connect(g).connect(master);
      o.start();
      o2.start();
      engine = { o, o2, f, g };
    },
    update(m) {
      if (!engine || !ctx) {
        return;
      }
      const t = ctx.currentTime;
      const base = 70 + Math.min(m, 20) * 22;
      engine.o.frequency.setTargetAtTime(base, t, 0.1);
      engine.o2.frequency.setTargetAtTime(base * 1.02, t, 0.1);
      engine.f.frequency.setTargetAtTime(350 + Math.min(m, 20) * 120, t, 0.1);
    },
    stop() {
      if (!engine || !ctx) {
        return;
      }
      const e = engine;
      engine = null;
      const t = ctx.currentTime;
      e.g.gain.cancelScheduledValues(t);
      e.g.gain.setValueAtTime(Math.max(e.g.gain.value, 0.0001), t);
      e.g.gain.exponentialRampToValueAtTime(0.0001, t + 0.25);
      e.o.stop(t + 0.3);
      e.o2.stop(t + 0.3);
    },
  };

  return {
    sfx,
    rocket,
    get muted() {
      return muted;
    },
    toggle() {
      muted = !muted;
      try {
        window.localStorage.setItem(MUTE_KEY, muted ? "1" : "0");
      } catch {
        // sem localStorage: vale só nesta página
      }
      if (muted) {
        rocket.stop();
      } else {
        ensure();
        sfx.click();
      }
      return muted;
    },
  };
})();

export const Confetti = (() => {
  const COLORS = ["#681db0", "#f52481", "#fab2e6", "#ffd34d", "#8e44d6", "#ffffff"];
  let cv = null;
  let cx = null;
  let parts = [];
  let running = false;

  function setup() {
    if (cv?.isConnected) {
      return;
    }
    cv = document.createElement("canvas");
    cv.className = "mini-games-confetti";
    cv.setAttribute("aria-hidden", "true");
    document.body.appendChild(cv);
    cx = cv.getContext("2d");
  }

  function resize() {
    const d = window.devicePixelRatio || 1;
    cv.width = window.innerWidth * d;
    cv.height = window.innerHeight * d;
    cx.setTransform(d, 0, 0, d, 0, 0);
  }

  function tick() {
    cx.clearRect(0, 0, window.innerWidth, window.innerHeight);
    parts.forEach((p) => {
      p.vy += 0.32;
      p.vx *= 0.985;
      p.x += p.vx;
      p.y += p.vy;
      p.r += p.vr;
      p.life -= 0.006;
      cx.save();
      cx.globalAlpha = Math.max(0, Math.min(1, p.life * 2));
      cx.translate(p.x, p.y);
      cx.rotate(p.r);
      cx.fillStyle = p.c;
      cx.fillRect(-p.w / 2, -p.h / 2, p.w, p.h * Math.abs(Math.cos(p.r * 2)));
      cx.restore();
    });
    parts = parts.filter((p) => p.life > 0 && p.y < window.innerHeight + 40);
    if (parts.length) {
      requestAnimationFrame(tick);
    } else {
      running = false;
      cv.remove();
      cv = null;
    }
  }

  return {
    burst(power = 1, origin) {
      if (REDUCE) {
        return;
      }
      setup();
      resize();
      const ox = origin ? origin.x : window.innerWidth / 2;
      const oy = origin ? origin.y : window.innerHeight / 3;
      const n = Math.round(70 * power);
      for (let i = 0; i < n; i++) {
        const a = -Math.PI / 2 + (Math.random() - 0.5) * Math.PI * 1.1;
        const s = (6 + Math.random() * 9) * (0.8 + power * 0.25);
        parts.push({
          x: ox,
          y: oy,
          vx: Math.cos(a) * s,
          vy: Math.sin(a) * s,
          w: 6 + Math.random() * 6,
          h: 4 + Math.random() * 6,
          r: Math.random() * 6,
          vr: (Math.random() - 0.5) * 0.4,
          c: COLORS[i % COLORS.length],
          life: 1,
        });
      }
      if (!running) {
        running = true;
        requestAnimationFrame(tick);
      }
    },
  };
})();

// Liga/desliga uma classe sem reescrever o atributo class inteiro. Necessário nos elementos
// com fundo animado: o motor do tema adiciona classes próprias a eles.
export const classIf = modifier((el, [cls, on]) => {
  el.classList.toggle(cls, !!on);
});

// Guarda o elemento num campo do componente: {{ref this "nomeDoCampo"}}.
export const ref = modifier((el, [owner, name]) => {
  owner[name] = el;
});
