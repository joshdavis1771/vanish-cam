export const width = 960;
export const height = 540;
export const duration = 240;

export function surface() {
  const canvas = document.createElement('canvas');
  canvas.width = width;
  canvas.height = height;
  return canvas;
}

export function copyFrame(source) {
  const canvas = surface();
  canvas.getContext('2d', {willReadFrequently: true}).drawImage(source, 0, 0);
  return canvas;
}

export function silhouette(foreground, plate) {
  const canvas = copyFrame(foreground);
  const ctx = canvas.getContext('2d');
  const pixels = ctx.getImageData(0, 0, width, height);
  const room = plate.getContext('2d').getImageData(0, 0, width, height).data;
  const binSize = 16;
  const columns = new Uint32Array(Math.ceil(width / binSize));
  const rows = new Uint32Array(Math.ceil(height / binSize));
  let samples = 0;
  const rgba = pixels.data;
  for (let y = 0; y < height; y++) {
    const row = Math.floor(y / binSize);
    for (let x = 0; x < width; x++) {
      const i = (y * width + x) * 4;
      const delta = Math.max(Math.abs(rgba[i] - room[i]), Math.abs(rgba[i + 1] - room[i + 1]),
        Math.abs(rgba[i + 2] - room[i + 2]));
      const opacity = Math.min(255, Math.max(0, (delta - 12) * 9));
      rgba[i + 3] = opacity;
      if (opacity > 160) {
        columns[Math.floor(x / binSize)]++;
        rows[row]++;
        samples++;
      }
    }
  }
  if (samples < 400) return null;
  ctx.putImageData(pixels, 0, 0);

  function range(bins, size) {
    const margin = samples / 20;
    let start = 0;
    let count = 0;
    for (let i = 0; i < bins.length; i++) {
      count += bins[i];
      if (count <= margin) start = (i + 1) * binSize;
      if (count >= samples - margin) return [start, Math.min((i + 1) * binSize, size)];
    }
    return [0, size];
  }

  const [left, right] = range(columns, width);
  const [top, bottom] = range(rows, height);
  return {canvas, x: (left + right) / 2, y: (top + bottom) / 2, top,
    width: right - left, height: bottom - top};
}

const unit = (n) => Math.min(1, Math.max(0, n));
const center = {x: 480, y: 274, top: 110, width: 250, height: 350};

export function transition(ctx, live, plate, subject, amount) {
  if (amount <= .16 || amount >= 1) {
    ctx.drawImage(amount <= .16 ? live : plate, 0, 0);
    return;
  }
  ctx.drawImage(plate, 0, 0);
  const split = unit((amount - .16) / .34);
  const actor = subject ?? center;
  if (subject && split < 1) {
    const band = 5;
    for (let y = 0; y < height; y += band) {
      const index = y / band;
      const variation = ((index * 47 + 19) % 101) / 100;
      const offset = split ** 2 * (24 + 195 * variation) * (index % 3 ? 1 : -1);
      const stretch = 1 + split * (.08 + variation * .30);
      const thickness = band * (1 - split * (.30 + variation * .64));
      ctx.globalAlpha = 1 - split * (.38 + variation * .57);
      ctx.drawImage(subject.canvas, 0, y, width, thickness,
        actor.x * (1 - stretch) + offset, y, width * stretch, thickness);
    }
  }
  if (split < 1 && (!subject || split < .4)) {
    ctx.globalAlpha = subject ? 1 - split / .4 : 1 - split;
    ctx.drawImage(live, 0, 0);
  }
  ctx.globalAlpha = 1;

  const tail = unit((amount - .23) / .77);
  const strength = Math.min(1, tail * 7) * (1 - tail) ** 1.6;
  for (let i = 0; i < 43; i++) {
    const vertical = ((i * 47 + 9) % 103) / 102;
    const variation = ((i * 31 + 7) % 97) / 96;
    const direction = i % 4 ? 1 : -1;
    const y = actor.y + (vertical - .5) * Math.max(150, actor.height) * 1.12;
    const x = actor.x + (variation - .58) * Math.max(130, actor.width)
      + direction * tail * (35 + 60 * variation);
    const length = direction * (45 + variation * 150) * (.9 + .5 * tail);
    const weight = i % 6 ? 1.5 : 3.5;
    ctx.globalAlpha = strength * (.42 + variation * .58);
    ctx.fillStyle = i % 3 ? '#deefff' : '#071222';
    ctx.beginPath();
    ctx.moveTo(x, y);
    ctx.lineTo(x + length * .24, y - weight);
    ctx.lineTo(x + length, y - .4);
    ctx.lineTo(x + length * .20, y + weight * .45);
    ctx.fill();
  }
  ctx.globalAlpha = 1;

  const glint = Math.max(0, 1 - Math.abs(amount - .40) / .19);
  if (glint > 0) {
    const x = actor.x + Math.min(20, actor.width * .1);
    const y = Math.max(16, actor.top + actor.height * .12);
    const radius = 14 + 18 * glint;
    const glow = ctx.createRadialGradient(x, y, 0, x, y, radius);
    glow.addColorStop(0, `rgba(234, 247, 255, ${glint * .78})`);
    glow.addColorStop(1, 'rgba(107, 181, 255, 0)');
    ctx.fillStyle = glow;
    ctx.fillRect(x - radius, y - radius, radius * 2, radius * 2);
    ctx.fillStyle = `rgba(244, 252, 255, ${glint})`;
    ctx.beginPath();
    ctx.moveTo(x - radius * 1.4, y);
    ctx.quadraticCurveTo(x, y, x, y - radius * .52);
    ctx.quadraticCurveTo(x, y, x + radius * 1.4, y);
    ctx.quadraticCurveTo(x, y, x, y + radius * .52);
    ctx.quadraticCurveTo(x, y, x - radius * 1.4, y);
    ctx.fill();
  }
}

export function demoRoom(occupied) {
  const canvas = surface();
  const ctx = canvas.getContext('2d');
  function rect(color, x, y, w, h) {
    ctx.fillStyle = color;
    ctx.fillRect(x, y, w, h);
  }
  function oval(color, x, y, w, h) {
    ctx.fillStyle = color;
    ctx.beginPath();
    ctx.ellipse(x, y, w, h, 0, 0, Math.PI * 2);
    ctx.fill();
  }
  const wall = ctx.createLinearGradient(0, 0, width, height);
  wall.addColorStop(0, '#242443');
  wall.addColorStop(1, '#632e3d');
  rect(wall, 0, 0, width, height);
  rect('#21162d', 0, 420, width, 120);
  rect('#614568', 0, 416, width, 4);
  rect('#211a36', 68, 78, 250, 253);
  rect('#393860', 76, 86, 234, 237);
  oval('#efa68e', 177, 186, 42, 42);
  rect('#4a3e62', 76, 240, 234, 24);
  rect('#211a36', 188, 86, 6, 237);
  rect('#211a36', 76, 215, 234, 6);
  rect('#493352', 80, 395, 175, 55);
  for (let i = 0; i < 7; i++) oval('#477762', 123 + i * 12, 369 - i * 23 % 47, 13, 23);
  rect('#b17863', 784, 188, 7, 228);
  ctx.fillStyle = '#f3b285';
  ctx.beginPath();
  ctx.moveTo(727, 207); ctx.lineTo(845, 207); ctx.lineTo(822, 141); ctx.lineTo(750, 141);
  ctx.fill();
  if (occupied) {
    oval('#603c91', 483, 463, 151, 182);
    rect('#a96962', 453, 245, 61, 62);
    oval('#c07d69', 483, 209, 75, 85);
    oval('#221931', 483, 153, 84, 46);
    oval('#221931', 412, 201, 11, 36);
    oval('#221931', 554, 201, 11, 36);
    rect('#332640', 438, 229, 34, 5);
    rect('#332640', 497, 229, 34, 5);
    oval('#874a49', 483, 262, 13, 3);
  }
  return canvas;
}
