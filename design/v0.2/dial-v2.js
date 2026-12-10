// bardesk v0.2.0 — 皮肤 A（刻度台）共享矢量组件库（对齐 design/codex/dial.js 视觉语言）
const DialV2 = (() => {
  const fmt = n => Number(n.toFixed(2));
  const pt = (cx, cy, r, deg) => [
    fmt(cx + r * Math.sin(deg * Math.PI / 180)),
    fmt(cy - r * Math.cos(deg * Math.PI / 180)),
  ];
  const line = (x1, y1, x2, y2, color, w = 1, extra = "") =>
    `<line x1="${fmt(x1)}" y1="${fmt(y1)}" x2="${fmt(x2)}" y2="${fmt(y2)}" stroke="${color}" stroke-width="${w}" ${extra}/>`;
  const circle = (x, y, r, fill, stroke = "none", w = 1, extra = "") =>
    `<circle cx="${fmt(x)}" cy="${fmt(y)}" r="${fmt(r)}" fill="${fill}" stroke="${stroke}" stroke-width="${w}" ${extra}/>`;
  const path = (d, stroke = "none", w = 1, fill = "none", extra = "") =>
    `<path d="${d}" fill="${fill}" stroke="${stroke}" stroke-width="${w}" ${extra}/>`;
  const text = (x, y, s, size = 12, fill = "#a5b2c8", anchor = "middle", extra = "") =>
    `<text x="${fmt(x)}" y="${fmt(y)}" font-size="${size}" fill="${fill}" text-anchor="${anchor}" ${extra}>${s}</text>`;
  const radial = (cx, cy, r0, r1, deg, color, w = 1, extra = "") => {
    const [x1, y1] = pt(cx, cy, r0, deg);
    const [x2, y2] = pt(cx, cy, r1, deg);
    return line(x1, y1, x2, y2, color, w, extra);
  };
  const arc = (cx, cy, r, a, b, color, w = 1, extra = "") => {
    const sweep = b - a;
    if (Math.abs(sweep) < 0.1) return "";
    const large = Math.abs(sweep) > 180 ? 1 : 0;
    const dir = sweep >= 0 ? 1 : 0;
    const [x1, y1] = pt(cx, cy, r, a);
    const [x2, y2] = pt(cx, cy, r, b);
    return path(`M${x1} ${y1} A${fmt(r)} ${fmt(r)} 0 ${large} ${dir} ${x2} ${y2}`, color, w, "none", extra);
  };
  const seq = (n, fn) => Array.from({ length: n }, (_, i) => fn(i)).join("");
  const loadColor = pct => (pct >= 85 ? "#ff908a" : pct >= 60 ? "#ffce72" : "#73e4b9");
  const tempColor = c => (c >= 85 ? "#ff908a" : c >= 65 ? "#ffce72" : "#73e4b9");
  const svg = (content, w = 300, h = 220) =>
    `<svg viewBox="0 0 ${w} ${h}" xmlns="http://www.w3.org/2000/svg">${content}</svg>`;

  // 12 小时三针表盘 + 外圈 24H 当日进度弧（v0.1.2 实装样式）
  function clock12(hour = 14, minute = 48, second = 32) {
    const cx = 150, cy = 110;
    const dayDeg = ((hour + minute / 60) / 24) * 360;
    const hrDeg = (((hour % 12) + minute / 60 + second / 3600) / 12) * 360;
    const minDeg = ((minute + second / 60) / 60) * 360;
    const secDeg = (second / 60) * 360;
    let s = circle(cx, cy, 87, "rgba(24,33,53,0.92)", "#72879f", 1.1);
    s += circle(cx, cy, 79, "none", "#485773", 0.8);
    s += seq(60, i =>
      radial(cx, cy, i % 5 === 0 ? 74.5 : 80.5, 85.5, i * 6, i % 5 === 0 ? "#c5d4e6" : "#647f99", i % 5 === 0 ? 1.8 : 1)
    );
    s += arc(cx, cy, 92, 0, dayDeg, "#a8d3ee", 2.8, 'stroke-linecap="round"');
    s += circle(...pt(cx, cy, 92, dayDeg), 3.1, "#edf8ff");
    s += text(150, 56, "12", 14, "#bfd0e2", "middle", 'font-weight="600"');
    s += text(209, 115, "3", 14, "#bfd0e2", "middle", 'font-weight="600"');
    s += text(150, 174, "6", 14, "#bfd0e2", "middle", 'font-weight="600"');
    s += text(91, 115, "9", 14, "#bfd0e2", "middle", 'font-weight="600"');
    s += text(150, 141, hour < 12 ? "AM" : "PM", 11.5, "#829db5");
    s += radial(cx, cy, -10, 42, hrDeg, "#edf5ff", 4.2, 'stroke-linecap="round"');
    s += radial(cx, cy, -13, 62, minDeg, "#cce6fc", 2.6, 'stroke-linecap="round"');
    s += radial(cx, cy, -18, 73, secDeg, "#5ee4f6", 1.5, 'stroke-linecap="round"');
    s += circle(cx, cy, 5.2, "#182135", "#d4e8fb", 1.8);
    s += circle(cx, cy, 2.2, "#5ee4f6");
    return svg(s);
  }

  // 既有 CPU 扇形表盘
  function cpu(cores = [18, 21, 31, 27, 29, 39, 73, 62, 59, 32, 25, 30, 69, 35, 36, 22]) {
    const cx = 150, cy = 144;
    const avg = Math.round(cores.reduce((a, b) => a + b, 0) / cores.length);
    let s = "";
    cores.forEach((v, i) => {
      const a = -112 + i * (224 / (cores.length - 1));
      s += radial(cx, cy, 50, 95, a, "rgba(53,75,81,0.75)", 8);
      const endR = 50 + 45 * v / 100;
      s += radial(cx, cy, 50, endR, a, loadColor(v), 8);
      s += radial(cx, cy, endR, Math.min(95, endR + 2.2), a, "#effff1", 8);
    });
    for (const r of [43, 55, 68, 81, 94, 100]) {
      s += arc(cx, cy, r, -115, 115, "#141e2e", 1.5);
      s += arc(cx, cy, r, -115, 115, r === 100 ? "#7a9f9d" : "#4f6f6e", r === 100 ? 1 : 0.75);
    }
    s += seq(47, i => radial(cx, cy, i % 5 === 0 ? 103 : 106, 110, -115 + i * 5, i % 5 === 0 ? "#b3cfc8" : "#597374", 1.1));
    const a = -115 + 230 * avg / 100;
    s += radial(cx, cy, -8, 93, a, "#e5ffef", 2.4, 'stroke-linecap="round"');
    s += circle(cx, cy, 7, "#29453e", "#c3f7de", 2);
    s += text(150, 182, `${cores.length} CORES`, 13.5, "#b6cfc7");
    return svg(s);
  }

  // 既有 3D 等距内存堆叠
  function memory(used = 28, total = 48) {
    const pct = Math.round(used / total * 100);
    const col = loadColor(pct);
    const tx = 34, ty = 108, sx = 14.6, sy = 3.0, dx = 4, dy = -2.6;
    const p = (i, j, z) => [fmt(tx + sx * i + dx * j), fmt(ty - sy * i + dy * j + z)];
    const poly = (pts, fill, stroke = "none", w = 0.65) =>
      `<polygon points="${pts.map(q => q.join(",")).join(" ")}" fill="${fill}" stroke="${stroke}" stroke-width="${w}"/>`;
    let s = "";
    const usedCells = (used / total) * 128;
    for (let layer = 0; layer < 4; layer++) {
      const z = 82 - layer * 26;
      const active = Math.max(0, Math.min(32, usedCells - 32 * layer));
      s += poly([p(0, 0, z), p(14, 0, z), p(14, 6, z), p(0, 6, z)], "rgba(51,49,71,0.92)", "#a191b6", 0.95);
      s += poly([p(0, 0, z), p(14, 0, z), p(14, 0, z + 6), p(0, 0, z + 6)], "#232237", "#9385a4", 0.9);
      s += poly([p(14, 0, z), p(14, 6, z), p(14, 6, z + 6), p(14, 0, z + 6)], "#52465a", "#9385a4", 0.9);
      for (let c = 0; c < 16; c++) {
        for (let r = 0; r < 2; r++) {
          const i = 0.55 + c * 0.817, j = 0.65 + r * 2.45;
          const on = c * 2 + r < Math.round(active);
          s += poly(
            [p(i, j, z - 0.3), p(i + 0.64, j, z - 0.3), p(i + 0.64, j + 1.83, z - 0.3), p(i, j + 1.83, z - 0.3)],
            on ? col : "#4c4863",
            on ? "rgba(255,255,255,0.28)" : "#7e728e",
            0.55
          );
        }
      }
      if (active > 0.2) {
        const f = active / 32;
        s += poly([p(0, 0, z + 1.4), p(14 * f, 0, z + 1.4), p(14 * f, 0, z + 4.2), p(0, 0, z + 4.2)], col);
      }
    }
    return svg(s);
  }

  // 既有双通道实时网络曲线
  function network(down = [1.4, 2.2, 3.8, 5.1, 4.4, 6.2, 8.9, 10.2, 7.6, 5.4, 4.8, 7.1, 11.4, 14.2, 13.5, 9.8, 6.4, 5.2, 8.1, 11.9, 15.6, 14.8, 12.1, 10.4, 9.2, 11.5, 13.8, 12.6, 11.9, 12.3],
                   up = [0.8, 0.9, 1.1, 1.4, 1.2, 1.6, 2.1, 2.4, 1.9, 1.5, 1.3, 1.7, 2.6, 3.1, 2.9, 2.2, 1.6, 1.5, 2.1, 2.8, 3.9, 3.6, 3.1, 2.7, 2.5, 2.9, 3.4, 3.2, 3.1, 3.3]) {
    const x0 = 16, x1 = 284, yTop = 52, yBot = 168, h = yBot - yTop;
    const pts = (arr, maxV) => arr.map((v, i) => [fmt(x0 + i * (x1 - x0) / (arr.length - 1)), fmt(yBot - Math.pow(Math.min(1, v / maxV), 0.72) * h)]);
    const dPts = pts(down, 20), uPts = pts(up, 16);
    const toD = a => a.map(([x, y], i) => (i ? "L" : "M") + x + " " + y).join(" ");
    let s = `<defs><linearGradient id="netA" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#22d3ee" stop-opacity=".38"/><stop offset="1" stop-color="#22d3ee" stop-opacity=".02"/></linearGradient></defs>`;
    s += text(x0, 32, "● 有线", 13, "#6be5f8", "start", 'font-family="-apple-system,PingFang SC,sans-serif" font-weight="600"');
    s += text(x1, 32, "↓ 20.0 MB/s", 12.5, "#94a6c2", "end");
    for (const f of [0, 0.5, 1]) s += line(x0, yTop + h * f, x1, yTop + h * f, "rgba(180,200,230,0.22)", 0.9, 'stroke-dasharray="2 5"');
    s += seq(31, i => line(x0 + (x1 - x0) * i / 30, yBot + 1, x0 + (x1 - x0) * i / 30, yBot + (i % 5 === 0 ? 7 : 4), "rgba(180,200,230,0.35)", 1));
    s += path(toD(dPts) + ` L${x1} ${yBot} L${x0} ${yBot} Z`, "none", 0, "url(#netA)");
    s += path(toD(dPts), "#22d3ee", 2.3, "none", 'stroke-linecap="round" stroke-linejoin="round"');
    s += path(toD(uPts), "rgba(244,114,182,0.88)", 1.5, "none", 'stroke-linecap="round" stroke-linejoin="round"');
    const [lx, ly] = dPts[dPts.length - 1];
    s += circle(lx, ly, 3.8, "#ffffff", "#22d3ee", 1.8);
    s += text(x0, 198, "−30 s", 12.5, "#94a6c2", "start");
    s += text(x1, 198, "NOW", 12.5, "#94a6c2", "end");
    return svg(s);
  }

  // 既有同心弧磁盘
  function disk(pct = 78) {
    const cx = 150, cy = 110, start = -149, sweep = 298;
    const col = loadColor(pct);
    let s = "";
    for (let i = 0; i < 6; i++) {
      const r = 45 + 7.2 * i;
      s += arc(cx, cy, r, start, start + sweep, "rgba(57,64,82,0.78)", 4.6);
      s += arc(cx, cy, r, start, start + sweep * pct / 100, i % 2 === 0 ? col : col + "c8", 4.6);
    }
    s += seq(61, i => radial(cx, cy, i % 5 === 0 ? 87 : 90, 95, start + i * sweep / 60, i % 5 === 0 ? "rgba(235,242,255,0.72)" : "rgba(180,195,215,0.34)", i % 5 === 0 ? 1.2 : 1));
    s += radial(cx, cy, 38, 88, start + sweep * pct / 100, "#fff4e6", 2.0, 'stroke-linecap="round"');
    s += circle(cx, cy, 33, "rgba(26,35,50,0.95)", "rgba(200,215,235,0.32)", 1);
    s += text(cx, cy + 5, "SSD", 15, "#d8c9c2", "middle", 'font-weight="600"');
    return svg(s);
  }

  // ===== v0.2.0 新增组件 1：GPU（双轨同心着色器环 + 中央 4×4 核心硅片阵列）=====
  function gpu(devicePct = 64, tilerPct = 24, vramText = "4.8 GB") {
    const cx = 150, cy = 112, start = -135, sweep = 270;
    const devCol = loadColor(devicePct);
    const tilCol = "#5ee4f6";
    let s = "";
    // 深海仪表面底
    s += circle(cx, cy, 90, "rgba(20,28,46,0.72)", "rgba(114,135,159,0.28)", 0.9);
    // 外圈 55 根精细刻度
    s += seq(55, i => {
      const a = start + i * sweep / 54;
      const major = i % 9 === 0;
      return radial(cx, cy, major ? 85 : 88, 93, a, major ? "#c4d3e6" : "#566a85", major ? 1.4 : 0.9);
    });
    // 外环：Device / Renderer 总负载（带发光渐变头）
    s += arc(cx, cy, 76, start, start + sweep, "rgba(56,70,96,0.68)", 8.5);
    s += arc(cx, cy, 76, start, start + sweep * devicePct / 100, devCol, 8.5);
    // 内环：Tiler 几何管线负载
    s += arc(cx, cy, 62, start, start + sweep, "rgba(56,70,96,0.55)", 4.2);
    s += arc(cx, cy, 62, start, start + sweep * tilerPct / 100, tilCol, 4.2);
    // 顶部外沿亮针
    const needleDeg = start + sweep * devicePct / 100;
    s += radial(cx, cy, 68, 84, needleDeg, "#ffffff", 2.2, 'stroke-linecap="round"');
    s += circle(...pt(cx, cy, 76, needleDeg), 3.2, "#ffffff", devCol, 1.6);

    // 中央 Apple Silicon GPU 芯片封装 + 4×4 Shader Cluster 矩阵
    const chip = 64;
    const ox = cx - chip / 2, oy = cy - chip / 2;
    // 芯片四周微引脚
    for (let k = 0; k < 4; k++) {
      const off = ox + 12 + k * 13;
      s += line(off, oy - 5, off, oy, "#647a99", 1.5);
      s += line(off, oy + chip, off, oy + chip + 5, "#647a99", 1.5);
      const offY = oy + 12 + k * 13;
      s += line(ox - 5, offY, ox, offY, "#647a99", 1.5);
      s += line(ox + chip, offY, ox + chip + 5, offY, "#647a99", 1.5);
    }
    s += `<rect x="${ox}" y="${oy}" width="${chip}" height="${chip}" rx="8" fill="#172034" stroke="rgba(165,185,215,0.45)" stroke-width="1.2"/>`;
    // 4×4 发光核心阵列（按 devicePct 点亮）
    const lit = Math.round(16 * devicePct / 100);
    const pad = 9, gap = 3.5, cell = (chip - pad * 2 - gap * 3) / 4;
    for (let r = 0; r < 4; r++) {
      for (let c = 0; c < 4; c++) {
        const idx = r * 4 + c;
        const on = idx < lit;
        const rx = ox + pad + c * (cell + gap);
        const ry = oy + pad + r * (cell + gap);
        s += `<rect x="${fmt(rx)}" y="${fmt(ry)}" width="${fmt(cell)}" height="${fmt(cell)}" rx="1.8" fill="${on ? devCol : "#2b3750"}" fill-opacity="${on ? (0.78 + (idx % 3) * 0.08) : 0.85}"/>`;
      }
    }
    // 底部开口双标签（显存 + 通道图例，避开 ±135° 刻度线）
    s += text(cx, cy + 84, `VRAM ${vramText}`, 12.5, "#b6c7de", "middle", 'font-weight="500"');
    s += text(cx - 72, cy + 78, "0", 11, "#70839e", "end");
    s += text(cx + 72, cy + 78, "100", 11, "#70839e", "start");
    return svg(s);
  }

  // ===== v0.2.0 新增组件 2：电池（精密仪表电池舱 + 10 格分立能量单元 + 底部健康度弧）=====
  function battery(pct = 84, charging = true, health = 96) {
    const cx = 150, cy = 104;
    const col = pct <= 20 ? "#ff908a" : pct <= 40 ? "#ffce72" : "#73e4b9";
    let s = "";
    // 顶部标尺刻度（0 / 50 / 100）
    const bw = 186, bh = 86, bx = cx - bw / 2 - 4, by = cy - bh / 2;
    s += seq(21, i => {
      const x = bx + 10 + (bw - 20) * i / 20;
      const major = i % 10 === 0;
      return line(x, by - 14, x, by - (major ? 22 : 18), major ? "#b5c6dd" : "#556882", major ? 1.4 : 1);
    });
    s += text(bx + 10, by - 27, "0%", 11, "#7e92ae", "start");
    s += text(bx + bw / 2, by - 27, "50%", 11, "#7e92ae", "middle");
    s += text(bx + bw - 10, by - 27, "100%", 11, "#7e92ae", "end");

    // 电池精密外壳 + 正极柱
    s += `<rect x="${bx}" y="${by}" width="${bw}" height="${bh}" rx="14" fill="rgba(22,31,50,0.92)" stroke="${col}" stroke-opacity="0.72" stroke-width="2"/>`;
    s += `<rect x="${bx + 4}" y="${by + 4}" width="${bw - 8}" height="${bh - 8}" rx="10" fill="none" stroke="rgba(165,188,218,0.18)" stroke-width="0.9"/>`;
    // 正极端子
    s += `<rect x="${bx + bw + 4}" y="${cy - 17}" width="9" height="34" rx="4" fill="rgba(22,31,50,0.9)" stroke="${col}" stroke-opacity="0.72" stroke-width="1.8"/>`;

    // 内部 10 格分立能量单元（每格 10%）
    const cells = 10, padX = 11, padY = 12, gap = 4.5;
    const cw = (bw - padX * 2 - gap * (cells - 1)) / cells;
    const ch = bh - padY * 2;
    const fullCells = Math.floor(pct / 10);
    const partial = (pct % 10) / 10;
    for (let i = 0; i < cells; i++) {
      const x = bx + padX + i * (cw + gap);
      const y = by + padY;
      s += `<rect x="${fmt(x)}" y="${y}" width="${fmt(cw)}" height="${ch}" rx="3" fill="#232f46"/>`;
      if (i < fullCells) {
        s += `<rect x="${fmt(x)}" y="${y}" width="${fmt(cw)}" height="${ch}" rx="3" fill="${col}" fill-opacity="0.92"/>`;
        s += `<rect x="${fmt(x)}" y="${y}" width="${fmt(cw)}" height="3" rx="1.5" fill="#effff8" fill-opacity="0.55"/>`;
      } else if (i === fullCells && partial > 0.05) {
        const ph = ch * partial;
        s += `<rect x="${fmt(x)}" y="${fmt(y + ch - ph)}" width="${fmt(cw)}" height="${fmt(ph)}" rx="2.5" fill="${col}" fill-opacity="0.58"/>`;
      }
    }

    // 充电闪电徽章（悬浮在电池中央深色圆底上，清晰不杂乱）
    if (charging) {
      s += circle(cx - 4, cy, 17, "rgba(18,26,42,0.92)", col, 1.5);
      s += path(`M${cx - 2} ${cy - 10} L${cx - 10} ${cy + 1} L${cx - 3.5} ${cy + 1} L${cx - 6} ${cy + 10} L${cx + 3} ${cy - 1.5} L${cx - 3.5} ${cy - 1.5} Z`, "none", 0, "#e9fff6");
    }

    // 下方健康度细条
    const hy = by + bh + 24;
    s += text(bx + 2, hy + 4, `健康度 ${health}%`, 12, "#9cb0cb", "start", 'font-family="-apple-system,PingFang SC,sans-serif"');
    const barX = bx + 78, barW = bw - 78;
    s += `<rect x="${barX}" y="${hy - 3}" width="${barW}" height="5" rx="2.5" fill="#26334a"/>`;
    s += `<rect x="${barX}" y="${hy - 3}" width="${fmt(barW * health / 100)}" height="5" rx="2.5" fill="#7ec9e8"/>`;
    return svg(s);
  }

  // ===== v0.2.0 新增组件 3：功耗与温度（合并单格 · 双半圆航空仪表 + 中央风扇涡轮）=====
  function thermalPowerCombined(tempC = 58, watts = 28.4, rpm = 1650, maxRpm = 4900) {
    const cx = 150, cy = 114;
    const tCol = tempColor(tempC);
    const pCol = watts >= 75 ? "#ff908a" : watts >= 45 ? "#ffce72" : "#c9a7ff";
    const tRatio = Math.max(0, Math.min(1, (tempC - 20) / 85));
    const pRatio = Math.max(0, Math.min(1, watts / 90));
    let s = "";
    s += circle(cx, cy, 88, "rgba(20,28,46,0.75)", "rgba(114,135,159,0.28)", 0.9);

    // 左半圆：温度弧（底左 -155° → 顶左 -25°，共 130°）
    const tStart = -155, tEnd = -25;
    s += arc(cx, cy, 74, tStart, tEnd, "rgba(54,68,92,0.7)", 9);
    s += arc(cx, cy, 74, tStart, tStart + (tEnd - tStart) * tRatio, tCol, 9);
    // 左外刻度
    s += seq(17, i => {
      const a = tStart + i * (tEnd - tStart) / 16;
      const maj = i % 4 === 0;
      return radial(cx, cy, maj ? 83 : 86, 91, a, maj ? "#c2d2e4" : "#566a85", maj ? 1.3 : 0.9);
    });
    const tTip = tStart + (tEnd - tStart) * tRatio;
    s += radial(cx, cy, 67, 81, tTip, "#ffffff", 2, 'stroke-linecap="round"');

    // 右半圆：功耗弧（底右 +155° → 顶右 +25°，逆时针向上扫）
    const pStart = 155, pEnd = 25;
    s += arc(cx, cy, 74, pEnd, pStart, "rgba(54,68,92,0.7)", 9);
    const pCur = pStart - (pStart - pEnd) * pRatio;
    s += arc(cx, cy, 74, pCur, pStart, pCol, 9);
    s += seq(17, i => {
      const a = pStart - i * (pStart - pEnd) / 16;
      const maj = i % 4 === 0;
      return radial(cx, cy, maj ? 83 : 86, 91, a, maj ? "#c2d2e4" : "#566a85", maj ? 1.3 : 0.9);
    });
    s += radial(cx, cy, 67, 81, pCur, "#ffffff", 2, 'stroke-linecap="round"');

    // 顶部左右符号标识（居中开口内，完全避开 ±25° 刻度）
    s += text(cx - 20, cy - 83, "°C", 12, tCol, "end", 'font-weight="600"');
    s += text(cx + 20, cy - 83, "W", 12, pCol, "start", 'font-weight="600"');

    // 中央风扇叶轮 + 转速环
    const fanRatio = Math.min(1, rpm / maxRpm);
    s += circle(cx, cy, 42, "rgba(18,26,42,0.95)", "rgba(145,168,198,0.28)", 1);
    s += arc(cx, cy, 38, -135, 135, "rgba(65,80,106,0.5)", 3);
    s += arc(cx, cy, 38, -135, -135 + 270 * fanRatio, "#7ec9e8", 3, 'stroke-linecap="round"');
    // 5 叶简约风扇图标
    const fcy = cy - 6;
    for (let b = 0; b < 5; b++) {
      const ang = b * 72 - 18;
      const [bx1, by1] = pt(cx, fcy, 15, ang);
      const [bx2, by2] = pt(cx, fcy, 10, ang + 42);
      s += `<path d="M${cx} ${fcy} Q${bx1} ${by1} ${bx2} ${by2} Z" fill="#9bc2df" fill-opacity="0.82"/>`;
    }
    s += circle(cx, fcy, 3.6, "#182135", "#d4e8fb", 1.3);
    s += text(cx, cy + 23, `${rpm}`, 12.5, "#d8e7f8", "middle", 'font-weight="600"');
    s += text(cx, cy + 34, "RPM", 8.5, "#8398b5", "middle");

    // 底部刻度说明（左右外推，完全避开 ±155° 刻度）
    s += text(cx - 48, cy + 91, "20°", 10.5, "#7488a3", "end");
    s += text(cx, cy + 87, "NORMAL", 10.5, "#73e4b9", "middle", 'letter-spacing="1.2"');
    s += text(cx + 48, cy + 91, "0W", 10.5, "#7488a3", "start");
    return svg(s);
  }

  // ===== v0.2.0 新增组件 4：整机功耗（独立格 · 180° 瓦特仪表 + 下置 30s 功耗走势微图）=====
  function powerStandalone(watts = 28.4, maxW = 90, hist = [14, 15, 18, 22, 19, 25, 31, 29, 24, 21, 23, 27, 34, 38, 35, 30, 26, 24, 28, 32, 30, 27, 25, 29, 31, 28, 27, 29, 28, 28.4]) {
    const cx = 150, cy = 126, start = -90, sweep = 180;
    const ratio = Math.max(0, Math.min(1, watts / maxW));
    const col = watts >= 70 ? "#ff908a" : watts >= 45 ? "#ffce72" : "#ffb878";
    let s = "";
    // 上半圆瓦特表
    s += seq(37, i => {
      const a = start + i * sweep / 36;
      const maj = i % 6 === 0;
      return radial(cx, cy, maj ? 86 : 90, 96, a, maj ? "#c5d3e6" : "#566a85", maj ? 1.4 : 0.9);
    });
    s += arc(cx, cy, 76, start, start + sweep, "rgba(56,70,96,0.68)", 10);
    s += arc(cx, cy, 76, start, start + sweep * ratio, col, 10);
    // 分段阈值提示弧（60% / 85%）
    s += arc(cx, cy, 65, start + sweep * 0.60, start + sweep * 0.85, "rgba(255,206,114,0.32)", 2);
    s += arc(cx, cy, 65, start + sweep * 0.85, start + sweep, "rgba(255,144,138,0.40)", 2);
    // 指针
    const a = start + sweep * ratio;
    s += radial(cx, cy, -6, 82, a, "#fff5eb", 2.4, 'stroke-linecap="round"');
    s += circle(cx, cy, 6.5, "#232a3d", col, 2);
    s += text(cx - 88, cy + 14, "0W", 11, "#7c90ac", "middle");
    s += text(cx, cy - 102, `${Math.round(maxW / 2)}W`, 11, "#7c90ac", "middle");
    s += text(cx + 88, cy + 14, `${maxW}W`, 11, "#7c90ac", "middle");
    // 下方 30 秒微走势条
    const x0 = 36, x1 = 264, y0 = 152, y1 = 192;
    s += `<defs><linearGradient id="pwrG" x1="0" y1="0" x2="0" y2="1"><stop stop-color="${col}" stop-opacity=".35"/><stop offset="1" stop-color="${col}" stop-opacity=".02"/></linearGradient></defs>`;
    s += line(x0, y1, x1, y1, "rgba(180,200,230,0.22)", 0.9);
    const pts = hist.map((v, i) => [fmt(x0 + i * (x1 - x0) / (hist.length - 1)), fmt(y1 - Math.min(1, v / 60) * (y1 - y0))]);
    const d = pts.map(([x, y], i) => (i ? "L" : "M") + x + " " + y).join(" ");
    s += path(d + ` L${x1} ${y1} L${x0} ${y1} Z`, "none", 0, "url(#pwrG)");
    s += path(d, col, 1.9, "none", 'stroke-linecap="round" stroke-linejoin="round"');
    s += text(x0, 206, "−30 s", 10.5, "#7c90ac", "start");
    s += text(x1, 206, "NOW", 10.5, "#7c90ac", "end");
    return svg(s);
  }

  // ===== v0.2.0 新增组件 5：温度与风扇（独立格 · 270° 芯片温控表 + 中央涡轮转速环）=====
  function thermalStandalone(tempC = 58, peakC = 64, rpm = 1650, maxRpm = 4900) {
    const cx = 150, cy = 112, start = -135, sweep = 270;
    const tCol = tempColor(tempC);
    const tRatio = Math.max(0, Math.min(1, (tempC - 20) / 85));
    const pRatio = Math.max(0, Math.min(1, (peakC - 20) / 85));
    const fanRatio = Math.max(0, Math.min(1, rpm / maxRpm));
    let s = "";
    s += circle(cx, cy, 90, "rgba(20,28,46,0.72)", "rgba(114,135,159,0.28)", 0.9);
    // 外圈三段色区细弧（绿 / 黄 / 红）
    s += arc(cx, cy, 85, start, start + sweep * 0.53, "rgba(115,228,185,0.45)", 2.2);
    s += arc(cx, cy, 85, start + sweep * 0.53, start + sweep * 0.76, "rgba(255,206,114,0.55)", 2.2);
    s += arc(cx, cy, 85, start + sweep * 0.76, start + sweep, "rgba(255,144,138,0.65)", 2.2);
    // 主温度弧
    s += arc(cx, cy, 72, start, start + sweep, "rgba(56,70,96,0.68)", 9.5);
    s += arc(cx, cy, 72, start, start + sweep * tRatio, tCol, 9.5);
    // 峰值小标记点
    const peakDeg = start + sweep * pRatio;
    s += radial(cx, cy, 65, 81, peakDeg, "#ffce72", 2, 'stroke-linecap="round"');
    // 当前均温亮针
    const curDeg = start + sweep * tRatio;
    s += radial(cx, cy, 64, 83, curDeg, "#ffffff", 2.4, 'stroke-linecap="round"');
    // 刻度
    s += seq(37, i => {
      const a = start + i * sweep / 36;
      const maj = i % 6 === 0;
      return radial(cx, cy, maj ? 88 : 90, 94, a, maj ? "#c2d2e4" : "#566a85", maj ? 1.3 : 0.9);
    });
    // 中央风扇核心
    s += circle(cx, cy, 46, "rgba(17,24,40,0.95)", "rgba(145,168,198,0.25)", 1);
    s += arc(cx, cy, 41, -135, 135, "rgba(65,80,106,0.5)", 3.2);
    s += arc(cx, cy, 41, -135, -135 + 270 * fanRatio, "#7ec9e8", 3.2, 'stroke-linecap="round"');
    const fcy = cy - 7;
    for (let b = 0; b < 5; b++) {
      const ang = b * 72 - 10;
      const [bx1, by1] = pt(cx, fcy, 17, ang);
      const [bx2, by2] = pt(cx, fcy, 11, ang + 42);
      s += `<path d="M${cx} ${fcy} Q${bx1} ${by1} ${bx2} ${by2} Z" fill="#9bc2df" fill-opacity="0.86"/>`;
    }
    s += circle(cx, fcy, 4, "#182135", "#d4e8fb", 1.4);
    s += text(cx, cy + 25, `${rpm} RPM`, 11.5, "#cfe2f7", "middle", 'font-weight="600"');
    s += text(cx - 72, cy + 78, "20°", 11, "#7488a3", "end");
    s += text(cx, cy + 84, "SoC", 11.5, "#9cb0cb", "middle");
    s += text(cx + 72, cy + 78, "105°", 11, "#7488a3", "start");
    return svg(s);
  }

  return { clock12, cpu, memory, network, disk, gpu, battery, thermalPowerCombined, powerStandalone, thermalStandalone, loadColor, tempColor };
})();
