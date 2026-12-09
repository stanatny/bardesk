// bardesk v0.2.0 — 皮肤 B（点阵刻度）共享矢量组件库（对齐 design/codex/matrix-compact.html 视觉语言）
const MatrixV2 = (() => {
  const fmt = n => Number(n.toFixed(2));
  const P = {
    white: "#ececde",
    green: "#bcf485",
    yellow: "#ffd478",
    red: "#ff8471",
    net: "#bcacff",
    cyan: "#7ee8ff",
    pink: "#f59ec7",
    unlitCpu: "rgba(52,58,50,0.82)",
    unlitMem: "rgba(71,70,59,0.82)",
    unlitDisk: "rgba(59,54,50,0.84)",
    tray: "rgba(38,40,34,0.88)",
    axis: "#a6ab9c",
  };
  const loadColor = pct => (pct >= 85 ? P.red : pct >= 60 ? P.yellow : P.green);
  const tempColor = c => (c >= 85 ? P.red : c >= 65 ? P.yellow : P.green);
  const svg = (content, w = 320, h = 160) =>
    `<svg viewBox="0 0 ${w} ${h}" xmlns="http://www.w3.org/2000/svg">${content}</svg>`;

  const FONT = {
    "0": ["11111", "10001", "10001", "10001", "10001", "10001", "11111"],
    "1": ["00100", "01100", "00100", "00100", "00100", "00100", "01110"],
    "2": ["11111", "00001", "00001", "11111", "10000", "10000", "11111"],
    "3": ["11111", "00001", "00001", "11111", "00001", "00001", "11111"],
    "4": ["10001", "10001", "10001", "11111", "00001", "00001", "00001"],
    "5": ["11111", "10000", "10000", "11111", "00001", "00001", "11111"],
    "6": ["11111", "10000", "10000", "11111", "10001", "10001", "11111"],
    "7": ["11111", "00001", "00001", "00010", "00100", "00100", "00100"],
    "8": ["11111", "10001", "10001", "11111", "10001", "10001", "11111"],
    "9": ["11111", "10001", "10001", "11111", "00001", "00001", "11111"],
    ":": ["00000", "00000", "00100", "00000", "00100", "00000", "00000"],
  };

  function dotClock(str = "14:48") {
    let s = "", col = 0;
    for (const ch of str) {
      const rows = FONT[ch];
      const cols = ch === ":" ? 2 : 5;
      for (let r = 0; r < 7; r++) {
        if (ch === ":") {
          if (rows[r][2] === "1") s += `<rect x="${(col + 0.5) * 10}" y="${r * 10}" width="8.5" height="8.5" fill="${P.white}"/>`;
        } else {
          for (let c = 0; c < 5; c++) {
            if (rows[r][c] === "1") s += `<rect x="${(col + c) * 10}" y="${r * 10}" width="8.5" height="8.5" fill="${P.white}"/>`;
          }
        }
      }
      col += cols + 1;
    }
    const w = fmt((col - 1) * 10 - 1.5);
    return svg(s, w, 68.5);
  }

  function ruler24(hour = 14, minute = 48) {
    const frac = (hour * 60 + minute) / 1440;
    const elapsed = Math.round(frac * 96);
    let s = "";
    for (let i = 0; i <= 96; i++) {
      const x = fmt(2 + 316 * i / 96);
      const maj = i % 4 === 0;
      const past = i <= elapsed;
      const col = past ? (maj ? P.white : "rgba(236,236,222,0.82)") : (maj ? "rgba(255,255,255,0.46)" : "rgba(255,255,255,0.26)");
      s += `<line x1="${x}" y1="30" x2="${x}" y2="${maj ? 10 : 20}" stroke="${col}" stroke-width="${maj ? 1.7 : 1}"/>`;
    }
    const mx = fmt(2 + 316 * frac);
    s += `<polygon points="${mx - 4.5},1 ${mx + 4.5},1 ${mx},7" fill="${P.green}"/>`;
    s += `<text x="0" y="52" fill="${P.axis}" font-family="Menlo,monospace" font-size="14">00</text>`;
    s += `<text x="160" y="52" text-anchor="middle" fill="${P.axis}" font-family="Menlo,monospace" font-size="14">12</text>`;
    s += `<text x="320" y="52" text-anchor="end" fill="${P.axis}" font-family="Menlo,monospace" font-size="14">24</text>`;
    return svg(s, 320, 56);
  }

  function cpu(cores = [18, 21, 31, 27, 29, 39, 73, 62, 59, 32, 25, 30, 69, 35, 36, 22]) {
    const cols = cores.length, rows = 14, gapX = 4.2, gapY = 2.4;
    const cw = (314 - (cols - 1) * gapX) / cols, ch = (128 - (rows - 1) * gapY) / rows;
    let s = "";
    for (let c = 0; c < cols; c++) {
      const v = cores[c], lit = Math.max(1, Math.round(v / 100 * rows));
      const col = loadColor(v), x = 3 + c * (cw + gapX);
      for (let r = 0; r < rows; r++) {
        const fromBot = rows - 1 - r;
        const y = 6 + r * (ch + gapY);
        s += `<rect x="${fmt(x)}" y="${fmt(y)}" width="${fmt(cw)}" height="${fmt(ch)}" fill="${fromBot < lit ? col : P.unlitCpu}"/>`;
      }
    }
    s += `<line x1="3" y1="140" x2="317" y2="140" stroke="rgba(255,255,255,0.16)" stroke-width="1"/>`;
    s += `<text x="3" y="157" fill="${P.axis}" font-family="Menlo,monospace" font-size="14">01</text>`;
    s += `<text x="160" y="157" text-anchor="middle" fill="${P.axis}" font-family="PingFang SC,sans-serif" font-size="14">核心</text>`;
    s += `<text x="317" y="157" text-anchor="end" fill="${P.axis}" font-family="Menlo,monospace" font-size="14">${cols}</text>`;
    return svg(s);
  }

  function memory(used = 28, total = 48) {
    const pct = Math.round(used / total * 100);
    const col = loadColor(pct);
    const cols = total >= 96 ? 32 : 24, lit = Math.round((used / total) * 4 * cols);
    let s = "";
    for (let r = 0; r < 4; r++) {
      const ry = 8 + r * 32;
      s += `<rect x="2" y="${ry}" width="316" height="24" fill="${P.tray}"/>`;
      for (let k = 0; k < 22; k++) {
        if (k === 9) continue;
        s += `<rect x="${fmt(7 + k * 14)}" y="${ry + 23}" width="8.5" height="2.8" fill="${col}" fill-opacity="0.45"/>`;
      }
      const cw = (308 - (cols - 1) * 2.5) / cols;
      for (let c = 0; c < cols; c++) {
        const on = r * cols + c < lit;
        s += `<rect x="${fmt(6 + c * (cw + 2.5))}" y="${ry + 4}" width="${fmt(cw)}" height="15" fill="${on ? col : P.unlitMem}"/>`;
      }
    }
    s += `<text x="2" y="157" fill="${P.axis}" font-family="Menlo,monospace" font-size="14">0</text>`;
    s += `<text x="318" y="157" text-anchor="end" fill="${P.axis}" font-family="Menlo,monospace" font-size="14">${total} GB</text>`;
    return svg(s);
  }

  function network(down = [1.4, 2.2, 3.8, 5.1, 4.4, 6.2, 8.9, 10.2, 7.6, 5.4, 4.8, 7.1, 11.4, 14.2, 13.5, 9.8, 6.4, 5.2, 8.1, 11.9, 15.6, 14.8, 12.1, 10.4, 9.2, 11.5, 13.8, 12.6, 11.9, 12.3],
                   up = [0.8, 0.9, 1.1, 1.4, 1.2, 1.6, 2.1, 2.4, 1.9, 1.5, 1.3, 1.7, 2.6, 3.1, 2.9, 2.2, 1.6, 1.5, 2.1, 2.8, 3.9, 3.6, 3.1, 2.7, 2.5, 2.9, 3.4, 3.2, 3.1, 3.3]) {
    const y0 = 26, y1 = 136, h = y1 - y0;
    let s = `<text x="2" y="14" fill="${P.net}" font-family="PingFang SC,sans-serif" font-size="13.5" font-weight="600">有线</text>`;
    s += `<text x="318" y="14" text-anchor="end" fill="${P.axis}" font-family="Menlo,monospace" font-size="13">↓ 20.0 MB/s</text>`;
    for (let i = 0; i < 4; i++) {
      const y = fmt(y0 + h * i / 3);
      s += `<line x1="2" y1="${y}" x2="318" y2="${y}" stroke="rgba(61,66,61,0.88)" stroke-width="1"/>`;
    }
    const n = down.length, gap = 2.6, bw = (316 - (n - 1) * gap) / n;
    for (let i = 0; i < n; i++) {
      const ratio = Math.pow(Math.min(1, down[i] / 20), 0.72);
      const bh = Math.max(4, ratio * h), x = 2 + i * (bw + gap), y = y1 - bh;
      const last = i === n - 1;
      s += `<rect x="${fmt(x)}" y="${fmt(y)}" width="${fmt(bw)}" height="${fmt(bh)}" fill="${last ? P.net : "rgba(119,112,143,0.9)"}"/>`;
      if (!last) s += `<rect x="${fmt(x)}" y="${fmt(y)}" width="${fmt(bw)}" height="2.4" fill="${P.net}"/>`;
    }
    const uPts = up.map((v, i) => [fmt(2 + i * 316 / (n - 1)), fmt(y1 - Math.pow(Math.min(1, v / 16), 0.72) * h)]);
    s += `<path d="${uPts.map(([x, y], i) => (i ? "L" : "M") + x + " " + y).join(" ")}" fill="none" stroke="${P.pink}" stroke-width="1.6" stroke-linecap="round"/>`;
    s += `<text x="2" y="157" fill="${P.axis}" font-family="Menlo,monospace" font-size="14">−30 秒</text>`;
    s += `<text x="318" y="157" text-anchor="end" fill="${P.axis}" font-family="PingFang SC,sans-serif" font-size="14">现在</text>`;
    return svg(s);
  }

  function disk(pct = 78) {
    const col = loadColor(pct), rows = 5, cols = 20, gx = 2.6, gy = 4.6;
    const cw = (316 - (cols - 1) * gx) / cols, ch = (126 - (rows - 1) * gy) / rows;
    let s = "";
    for (let r = 0; r < rows; r++) {
      for (let c = 0; c < cols; c++) {
        const on = r * cols + c < pct;
        const x = 2 + c * (cw + gx), y = 8 + r * (ch + gy);
        s += `<rect x="${fmt(x)}" y="${fmt(y)}" width="${fmt(cw)}" height="${fmt(ch)}" fill="${on ? col : P.unlitDisk}"/>`;
        if (on) s += `<rect x="${fmt(x)}" y="${fmt(y)}" width="${fmt(cw)}" height="2" fill="rgba(255,255,255,0.25)"/>`;
      }
    }
    s += `<text x="2" y="157" fill="${P.axis}" font-family="Menlo,monospace" font-size="14">0%</text>`;
    s += `<text x="318" y="157" text-anchor="end" fill="${P.axis}" font-family="Menlo,monospace" font-size="14">100%</text>`;
    return svg(s);
  }

  // ===== v0.2.0 新增组件 1：GPU（4×8 着色器计算瓦片矩阵 + 下置 RND / TLR 双通道细条）=====
  function gpu(devicePct = 64, tilerPct = 24, vramText = "4.8 GB") {
    const col = loadColor(devicePct);
    const rows = 4, cols = 8, gx = 4.5, gy = 4.5;
    const cw = (316 - (cols - 1) * gx) / cols, ch = (88 - (rows - 1) * gy) / rows;
    const lit = Math.round(32 * devicePct / 100);
    let s = "";
    for (let r = 0; r < rows; r++) {
      for (let c = 0; c < cols; c++) {
        const idx = r * cols + c, on = idx < lit;
        const x = 2 + c * (cw + gx), y = 6 + r * (ch + gy);
        s += `<rect x="${fmt(x)}" y="${fmt(y)}" width="${fmt(cw)}" height="${fmt(ch)}" fill="${on ? col : P.unlitCpu}"/>`;
        if (on) s += `<rect x="${fmt(x)}" y="${fmt(y)}" width="${fmt(cw)}" height="2" fill="rgba(255,255,255,0.28)"/>`;
      }
    }
    // 底部双管道细分条（Renderer & Tiler）
    const drawMini = (y, label, pct, cHex) => {
      s += `<text x="2" y="${y + 9}" fill="${P.axis}" font-family="Menlo,monospace" font-size="11.5">${label}</text>`;
      const bx = 38, segs = 22, sg = 2.4, sw = (242 - (segs - 1) * sg) / segs;
      const onN = Math.round(segs * pct / 100);
      for (let i = 0; i < segs; i++) {
        s += `<rect x="${fmt(bx + i * (sw + sg))}" y="${y}" width="${fmt(sw)}" height="9.5" fill="${i < onN ? cHex : P.unlitCpu}"/>`;
      }
      s += `<text x="318" y="${y + 9}" text-anchor="end" fill="${cHex}" font-family="Menlo,monospace" font-size="11.5">${pct}%</text>`;
    };
    drawMini(106, "RND", devicePct, col);
    drawMini(123, "TLR", tilerPct, P.cyan);
    s += `<text x="2" y="157" fill="${P.axis}" font-family="Menlo,monospace" font-size="13.5">SHADERS</text>`;
    s += `<text x="318" y="157" text-anchor="end" fill="${P.axis}" font-family="Menlo,monospace" font-size="13.5">VRAM ${vramText}</text>`;
    return svg(s);
  }

  // ===== v0.2.0 新增组件 2：电池（工业风分段 LED 电池仓 + 像素闪电 + 健康度底条）=====
  function battery(pct = 84, charging = true, health = 96) {
    const col = pct <= 20 ? P.red : pct <= 40 ? P.yellow : P.green;
    let s = "";
    // 顶部外框（工业硬朗直切角）
    const bx = 2, by = 18, bw = 298, bh = 88;
    s += `<rect x="${bx}" y="${by}" width="${bw}" height="${bh}" fill="${P.tray}" stroke="${col}" stroke-opacity="0.65" stroke-width="2"/>`;
    // 右侧正极端子块
    s += `<rect x="${bx + bw + 3}" y="${by + 24}" width="13" height="40" fill="${col}" fill-opacity="0.72"/>`;
    // 16 根高密度竖直 LED 电量条
    const segs = 16, pad = 9, gap = 3.6;
    const sw = (bw - pad * 2 - (segs - 1) * gap) / segs, sh = bh - pad * 2;
    const lit = Math.round(segs * pct / 100);
    for (let i = 0; i < segs; i++) {
      const on = i < lit, x = bx + pad + i * (sw + gap), y = by + pad;
      s += `<rect x="${fmt(x)}" y="${y}" width="${fmt(sw)}" height="${sh}" fill="${on ? col : P.unlitMem}"/>`;
      if (on) s += `<rect x="${fmt(x)}" y="${y}" width="${fmt(sw)}" height="3" fill="rgba(255,255,255,0.32)"/>`;
    }
    // 像素闪电徽章（右中暗底框内）
    if (charging) {
      const cx = bx + bw - 34, cy = by + bh / 2;
      s += `<rect x="${cx - 17}" y="${cy - 20}" width="34" height="40" fill="rgba(20,23,19,0.92)" stroke="${col}" stroke-width="1.5"/>`;
      const bolt = [
        "..11.",
        ".11..",
        "11111",
        "..11.",
        ".11..",
        "11...",
      ];
      bolt.forEach((row, r) => {
        [...row].forEach((ch, c) => {
          if (ch === "1") s += `<rect x="${cx - 10 + c * 4}" y="${cy - 12 + r * 4}" width="3.3" height="3.3" fill="#f3fff0"/>`;
        });
      });
    }
    // 健康度像素细条
    s += `<text x="2" y="131" fill="${P.axis}" font-family="PingFang SC,sans-serif" font-size="12.5">电池健康 ${health}%</text>`;
    const hx = 104, hw = 214, hSegs = 20, hg = 2.2, hsw = (hw - (hSegs - 1) * hg) / hSegs;
    const hLit = Math.round(hSegs * health / 100);
    for (let i = 0; i < hSegs; i++) {
      s += `<rect x="${fmt(hx + i * (hsw + hg))}" y="122" width="${fmt(hsw)}" height="8" fill="${i < hLit ? P.cyan : P.unlitCpu}"/>`;
    }
    s += `<text x="2" y="157" fill="${P.axis}" font-family="Menlo,monospace" font-size="14">0%</text>`;
    s += `<text x="158" y="157" text-anchor="middle" fill="${P.axis}" font-family="Menlo,monospace" font-size="14">50%</text>`;
    s += `<text x="318" y="157" text-anchor="end" fill="${P.axis}" font-family="Menlo,monospace" font-size="14">100%</text>`;
    return svg(s);
  }

  // ===== v0.2.0 新增组件 3：功耗与温度（合并单格 · 三排分段 LED 监控条：温度 + 功耗 + 风扇）=====
  function thermalPowerCombined(tempC = 58, watts = 28.4, rpm = 1650, maxRpm = 4900) {
    const tCol = tempColor(tempC);
    const pCol = watts >= 70 ? P.red : watts >= 45 ? P.yellow : P.net;
    const segs = 24, gap = 2.6, sw = (316 - (segs - 1) * gap) / segs;
    let s = "";
    const drawStrip = (yLabel, yBar, title, valStr, ratio, barCol, barH, graded = false) => {
      s += `<text x="2" y="${yLabel}" fill="${P.axis}" font-family="PingFang SC,sans-serif" font-size="12.5">${title}</text>`;
      s += `<text x="318" y="${yLabel}" text-anchor="end" fill="${barCol}" font-family="Menlo,monospace" font-size="12.5" font-weight="600">${valStr}</text>`;
      const lit = Math.round(segs * Math.max(0, Math.min(1, ratio)));
      for (let i = 0; i < segs; i++) {
        const on = i < lit;
        const c = graded ? (i >= 19 ? P.red : i >= 13 ? P.yellow : P.green) : barCol;
        const x = 2 + i * (sw + gap);
        s += `<rect x="${fmt(x)}" y="${yBar}" width="${fmt(sw)}" height="${barH}" fill="${on ? c : P.unlitCpu}"/>`;
        if (on) s += `<rect x="${fmt(x)}" y="${yBar}" width="${fmt(sw)}" height="2" fill="rgba(255,255,255,0.25)"/>`;
      }
    };
    drawStrip(16, 23, "SoC 芯片温度", `${tempC}°C`, (tempC - 20) / 85, tCol, 22, true);
    drawStrip(64, 71, "整机实时功耗", `${watts.toFixed(1)} W`, watts / 90, pCol, 22, false);
    drawStrip(112, 119, "散热风扇转速", `${rpm} RPM`, rpm / maxRpm, P.cyan, 16, false);
    s += `<text x="2" y="157" fill="${P.axis}" font-family="Menlo,monospace" font-size="13.5">20°C / 0W</text>`;
    s += `<text x="318" y="157" text-anchor="end" fill="${P.green}" font-family="PingFang SC,sans-serif" font-size="13.5">热压力 · 正常</text>`;
    return svg(s);
  }

  // ===== v0.2.0 新增组件 4：整机功耗（独立格 · 30 柱功耗直方图 + 峰值上限标线）=====
  function powerStandalone(watts = 28.4, hist = [14, 15, 18, 22, 19, 25, 31, 29, 24, 21, 23, 27, 34, 38, 35, 30, 26, 24, 28, 32, 30, 27, 25, 29, 31, 28, 27, 29, 28, 28.4]) {
    const col = P.yellow;
    const y0 = 26, y1 = 136, h = y1 - y0, maxW = 60;
    let s = `<text x="2" y="14" fill="${col}" font-family="PingFang SC,sans-serif" font-size="13.5" font-weight="600">PSTR 整机</text>`;
    s += `<text x="318" y="14" text-anchor="end" fill="${P.axis}" font-family="Menlo,monospace" font-size="13">MAX ${maxW} W</text>`;
    for (let i = 0; i < 4; i++) {
      const y = fmt(y0 + h * i / 3);
      s += `<line x1="2" y1="${y}" x2="318" y2="${y}" stroke="rgba(61,66,61,0.88)" stroke-width="1"/>`;
    }
    const n = hist.length, gap = 2.6, bw = (316 - (n - 1) * gap) / n;
    for (let i = 0; i < n; i++) {
      const bh = Math.max(4, Math.min(1, hist[i] / maxW) * h);
      const x = 2 + i * (bw + gap), y = y1 - bh, last = i === n - 1;
      s += `<rect x="${fmt(x)}" y="${fmt(y)}" width="${fmt(bw)}" height="${fmt(bh)}" fill="${last ? col : "rgba(148,125,74,0.85)"}"/>`;
      if (!last) s += `<rect x="${fmt(x)}" y="${fmt(y)}" width="${fmt(bw)}" height="2.4" fill="${col}"/>`;
    }
    s += `<text x="2" y="157" fill="${P.axis}" font-family="Menlo,monospace" font-size="14">−30 秒</text>`;
    s += `<text x="318" y="157" text-anchor="end" fill="${P.axis}" font-family="PingFang SC,sans-serif" font-size="14">现在</text>`;
    return svg(s);
  }

  // ===== v0.2.0 新增组件 5：温度与风扇（独立格 · 6 路芯片分区温控矩阵 + 风扇通道）=====
  function thermalStandalone(rpm = 1650, maxRpm = 4900) {
    const channels = [
      ["CPU-P", 64, "64°", true],
      ["CPU-E", 52, "52°", true],
      ["GPU  ", 61, "61°", true],
      ["ANE  ", 46, "46°", true],
      ["PMU  ", 49, "49°", true],
      ["FAN  ", Math.round(rpm / maxRpm * 100), `${rpm}`, false],
    ];
    const segs = 18, gx = 2.6, bx = 54, bw = 212, sw = (bw - (segs - 1) * gx) / segs;
    let s = "";
    channels.forEach(([name, val, textVal, isTemp], idx) => {
      const y = 10 + idx * 21.5;
      const ratio = isTemp ? Math.max(0, Math.min(1, (val - 20) / 85)) : Math.max(0, Math.min(1, val / 100));
      const lit = Math.max(1, Math.round(segs * ratio));
      const rowCol = isTemp ? tempColor(val) : P.cyan;
      s += `<text x="2" y="${fmt(y + 10.5)}" fill="${P.axis}" font-family="Menlo,monospace" font-size="12.5">${name}</text>`;
      for (let i = 0; i < segs; i++) {
        const on = i < lit;
        const segCol = isTemp ? (i >= 14 ? P.red : i >= 10 ? P.yellow : P.green) : P.cyan;
        s += `<rect x="${fmt(bx + i * (sw + gx))}" y="${fmt(y)}" width="${fmt(sw)}" height="12.5" fill="${on ? segCol : P.unlitCpu}"/>`;
      }
      s += `<text x="318" y="${fmt(y + 10.5)}" text-anchor="end" fill="${rowCol}" font-family="Menlo,monospace" font-size="12.5" font-weight="600">${textVal}</text>`;
    });
    s += `<text x="2" y="157" fill="${P.axis}" font-family="Menlo,monospace" font-size="13.5">20°C</text>`;
    s += `<text x="160" y="157" text-anchor="middle" fill="${P.axis}" font-family="Menlo,monospace" font-size="13.5">60°C</text>`;
    s += `<text x="318" y="157" text-anchor="end" fill="${P.axis}" font-family="Menlo,monospace" font-size="13.5">105°C</text>`;
    return svg(s);
  }

  return { P, dotClock, ruler24, cpu, memory, network, disk, gpu, battery, thermalPowerCombined, powerStandalone, thermalStandalone, loadColor, tempColor };
})();
