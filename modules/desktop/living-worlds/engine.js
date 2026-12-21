// Living Worlds wallpaper engine: palette cycling + time-of-day palettes.
//
// The cycling maths (cycle rates, CYCLE_SPEED, the precision modulus, the
// "reverse" modes and BlendShift) follows Joseph Huckaby's canvascycle,
// MIT licensed: https://github.com/jhuckaby/canvascycle
// Copyright (c) 2010 - 2024 Joseph Huckaby and PixlCore.
//
// Scene format (one JSON per scene):
//   base:     { width, height, pixels[], colors[256][3], cycles[] }
//   palettes: { name: { colors[256][3], cycles[] } }
//   timeline: { "secondsSinceMidnight": paletteName }

(function (root) {
  "use strict";

  const PRECISION = 100;
  const CYCLE_SPEED = 280;
  const DAY = 86400;

  function floatMod(a, b) {
    return (Math.floor(a * PRECISION) % Math.floor(b * PRECISION)) / PRECISION;
  }

  // ── One palette's colours, cycled at a given time ────────────────────────
  // out: Uint8Array(256 * 3)
  function cyclePalette(colors, cycles, timeMs, blend, out, work) {
    for (let i = 0; i < 256; i++) {
      const c = colors[i] || [0, 0, 0];
      work[i * 3] = c[0]; work[i * 3 + 1] = c[1]; work[i * 3 + 2] = c[2];
    }

    for (const cy of cycles) {
      if (!cy.rate) continue;
      const low = cy.low, high = cy.high;
      const size = high - low + 1;
      if (size < 2) continue;
      const rate = cy.rate / CYCLE_SPEED;
      let amount;

      if (cy.reverse < 3) {
        amount = floatMod(timeMs / (1000 / rate), size);
      } else if (cy.reverse === 3) {                      // ping-pong
        amount = floatMod(timeMs / (1000 / rate), size * 2);
        if (amount >= size) amount = size * 2 - amount;
      } else {                                            // sine wave
        amount = floatMod(timeMs / (1000 / rate), size);
        amount = Math.sin((amount * Math.PI * 2) / size) + 1;
        amount *= cy.reverse === 4 ? size / 4 : size / 2;
      }

      if (cy.reverse === 2) reverseRange(work, low, high);
      shiftRange(work, low, high, amount, blend);
      if (cy.reverse === 2) reverseRange(work, low, high);
    }

    out.set(work);
  }

  function reverseRange(w, low, high) {
    for (let i = 0; i < (high - low + 1) / 2; i++) swap(w, low + i, high - i);
  }

  function swap(w, a, b) {
    for (let k = 0; k < 3; k++) {
      const t = w[a * 3 + k]; w[a * 3 + k] = w[b * 3 + k]; w[b * 3 + k] = t;
    }
  }

  // Rotate colours low..high upwards by `amount` (fraction used only in blend mode)
  function shiftRange(w, low, high, amount, blend) {
    const size = high - low + 1;
    const whole = Math.floor(amount) % size;
    const seg = w.slice(low * 3, (high + 1) * 3);
    for (let i = 0; i < size; i++) {
      const src = ((i - whole) % size + size) % size;
      w[(low + i) * 3]     = seg[src * 3];
      w[(low + i) * 3 + 1] = seg[src * 3 + 1];
      w[(low + i) * 3 + 2] = seg[src * 3 + 2];
    }
    if (!blend) return;

    // BlendShift: fade each colour towards its lower neighbour by the fraction
    const frame = Math.floor((amount - Math.floor(amount)) * PRECISION);
    const cur = w.slice(low * 3, (high + 1) * 3);
    for (let i = 0; i < size; i++) {
      const prev = (i - 1 + size) % size;
      for (let k = 0; k < 3; k++) {
        const a = cur[i * 3 + k], b = cur[prev * 3 + k];
        w[(low + i) * 3 + k] = Math.floor(a + ((b - a) * frame) / PRECISION);
      }
    }
  }

  // ── Sun: sunrise / sunset in local hours (NOAA approximation) ────────────
  function sunTimes(date, lat, lon) {
    const rad = Math.PI / 180;
    const start = new Date(date.getFullYear(), 0, 0);
    const dayOfYear = Math.floor((date - start) / 86400000);
    const g = (2 * Math.PI / 365) * (dayOfYear - 1);

    const eqTime = 229.18 * (0.000075 + 0.001868 * Math.cos(g) - 0.032077 * Math.sin(g)
      - 0.014615 * Math.cos(2 * g) - 0.040849 * Math.sin(2 * g));
    const decl = 0.006918 - 0.399912 * Math.cos(g) + 0.070257 * Math.sin(g)
      - 0.006758 * Math.cos(2 * g) + 0.000907 * Math.sin(2 * g)
      - 0.002697 * Math.cos(3 * g) + 0.00148 * Math.sin(3 * g);

    const cosHa = Math.cos(90.833 * rad) / (Math.cos(lat * rad) * Math.cos(decl))
      - Math.tan(lat * rad) * Math.tan(decl);
    const ha = Math.acos(Math.min(1, Math.max(-1, cosHa))) / rad;

    const tzMinutes = -date.getTimezoneOffset();               // includes DST
    const noon = 720 - 4 * lon - eqTime + tzMinutes;           // minutes
    return { sunrise: (noon - 4 * ha) / 60, sunset: (noon + 4 * ha) / 60 };
  }

  // Map real local time to scene time so the scene's dawn and dusk land on
  // the real sunrise and sunset. Returns seconds since the scene's midnight.
  function sceneSeconds(date, cfg) {
    const t = date.getHours() + date.getMinutes() / 60 + date.getSeconds() / 3600;
    const { sunrise: R, sunset: S } = sunTimes(date, cfg.latitude, cfg.longitude);
    const r = cfg.sceneSunrise, s = cfg.sceneSunset;
    let h;
    if (t >= R && t <= S) {
      h = r + ((t - R) / (S - R)) * (s - r);
    } else {
      const realNight = 24 - (S - R), sceneNight = 24 - (s - r);
      const into = ((t - S) % 24 + 24) % 24;
      h = (s + (into / realNight) * sceneNight) % 24;
    }
    return h * 3600;
  }

  // ── Scene ────────────────────────────────────────────────────────────────
  class Scene {
    constructor(data, blend) {
      this.width = data.base.width;
      this.height = data.base.height;
      this.pixels = Uint8Array.from(data.base.pixels);
      this.palettes = data.palettes;
      this.blend = blend;
      this.keys = Object.entries(data.timeline)
        .map(([sec, name]) => ({ sec: +sec, name }))
        .filter((k) => this.palettes[k.name])
        .sort((a, b) => a.sec - b.sec);
      if (!this.keys.length) {
        this.palettes = { base: data.base };
        this.keys = [{ sec: 0, name: "base" }];
      }
      this.a = new Uint8Array(768);
      this.b = new Uint8Array(768);
      this.work = new Uint8Array(768);
      this.rgb = new Uint32Array(256);
      this.pairKey = "";
      this.animated = null;
    }

    // Keyframes around scene time `sec`, plus the fade fraction between them
    keyframes(sec) {
      const k = this.keys;
      let i = k.length - 1;
      for (let j = 0; j < k.length; j++) if (k[j].sec <= sec) i = j;
      const from = k[i], to = k[(i + 1) % k.length];
      let span = to.sec - from.sec, pos = sec - from.sec;
      if (span <= 0) span += DAY;
      if (pos < 0) pos += DAY;
      return { from, to, f: k.length === 1 ? 0 : Math.min(1, pos / span) };
    }

    // Pixel offsets whose colour index is in any active cycle of either palette
    animatedPixels(p0, p1) {
      const mark = new Uint8Array(256);
      for (const p of [p0, p1])
        for (const c of p.cycles || [])
          if (c.rate) for (let i = c.low; i <= c.high; i++) mark[i] = 1;
      const list = [];
      for (let j = 0; j < this.pixels.length; j++) if (mark[this.pixels[j]]) list.push(j);
      return Uint32Array.from(list);
    }

    // Fill the 256-entry RGBA lookup for this moment
    computeColors(sceneSec, timeMs) {
      const { from, to, f } = this.keyframes(sceneSec);
      const p0 = this.palettes[from.name], p1 = this.palettes[to.name];
      cyclePalette(p0.colors, p0.cycles || [], timeMs, this.blend, this.a, this.work);
      cyclePalette(p1.colors, p1.cycles || [], timeMs, this.blend, this.b, this.work);

      const key = from.name + ">" + to.name;
      let pairChanged = false;
      if (key !== this.pairKey) {
        this.pairKey = key;
        this.animated = this.animatedPixels(p0, p1);
        pairChanged = true;
      }

      for (let i = 0; i < 256; i++) {
        const r = this.a[i * 3] + (this.b[i * 3] - this.a[i * 3]) * f;
        const g = this.a[i * 3 + 1] + (this.b[i * 3 + 1] - this.a[i * 3 + 1]) * f;
        const b = this.a[i * 3 + 2] + (this.b[i * 3 + 2] - this.a[i * 3 + 2]) * f;
        this.rgb[i] = (255 << 24) | ((b & 255) << 16) | ((g & 255) << 8) | (r & 255);
      }
      return pairChanged;
    }

    // Write pixels into a Uint32Array view of ImageData (little-endian RGBA)
    render(out32, full) {
      const px = this.pixels, rgb = this.rgb;
      if (full) {
        for (let j = 0; j < px.length; j++) out32[j] = rgb[px[j]];
      } else {
        const anim = this.animated;
        for (let n = 0; n < anim.length; n++) { const j = anim[n]; out32[j] = rgb[px[j]]; }
      }
    }
  }

  // ── Scene of the day ─────────────────────────────────────────────────────
  // Every scene once per round, in a shuffled order that's new each round.
  // Variants of the same world (rain, cloudy, snow, green) never land on
  // consecutive days, also across the boundary between rounds.
  const worldOf = (name) => name.replace(/_(rain|cloudy|snow|green)$/, "");

  function seededRandom(seed) {                       // mulberry32
    return function () {
      seed |= 0; seed = (seed + 0x6d2b79f5) | 0;
      let t = Math.imul(seed ^ (seed >>> 15), 1 | seed);
      t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
      return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
    };
  }

  function shuffled(scenes, seed) {
    const order = scenes.slice(), rand = seededRandom(seed);
    for (let i = order.length - 1; i > 0; i--) {
      const j = Math.floor(rand() * (i + 1));
      [order[i], order[j]] = [order[j], order[i]];
    }
    return order;
  }

  function spreadOut(order, before) {
    let prev = before;
    for (const name of order) {
      if (prev !== undefined && worldOf(name) === worldOf(prev)) return false;
      prev = name;
    }
    return true;
  }

  // Rounds are chained from round 0 (each one checks the previous round's last
  // scene), so the result depends only on the date: same after every reboot.
  const rounds = [];
  function roundOrder(round, scenes) {
    const sorted = scenes.slice().sort();
    for (let r = rounds.length; r <= round; r++) {
      const last = r > 0 ? rounds[r - 1][sorted.length - 1] : undefined;
      let order = shuffled(sorted, r * 7919 + 17);
      for (let attempt = 1; attempt < 500 && !spreadOut(order, last); attempt++)
        order = shuffled(sorted, r * 7919 + 17 + attempt * 104729);
      rounds.push(order);
    }
    return rounds[round];
  }

  function sceneForDate(date, scenes) {
    const days = Math.floor(Date.UTC(date.getFullYear(), date.getMonth(), date.getDate()) / 86400000);
    const n = scenes.length;
    const round = Math.floor(days / n);
    return roundOrder(round, scenes)[days - round * n];
  }

  const api = { Scene, sunTimes, sceneSeconds, sceneForDate, cyclePalette };
  if (typeof module !== "undefined" && module.exports) module.exports = api;
  else root.LivingWorlds = api;
})(this);