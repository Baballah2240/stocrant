// Generates the Island Desk icon (the two green logo bars on the island's navy-to-green, with its
// purple-to-green edge) as PNG + ICO, with no dependencies.
import { writeFileSync, mkdirSync } from "node:fs";
import { deflateSync } from "node:zlib";
const crcTable = Array.from({ length: 256 }, (_, n) => { let c = n; for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1; return c >>> 0; });
const crc = buf => { let c = 0xffffffff; for (const b of buf) c = crcTable[(c ^ b) & 255] ^ (c >>> 8); return (c ^ 0xffffffff) >>> 0; };
const chunk = (type, data) => { const len = Buffer.alloc(4); len.writeUInt32BE(data.length); const td = Buffer.concat([Buffer.from(type), data]); const c = Buffer.alloc(4); c.writeUInt32BE(crc(td)); return Buffer.concat([len, td, c]); };
function png(size) {
  const raw = Buffer.alloc((size * 4 + 1) * size);
  const small = size <= 24, half = size / 2, corner = size * 0.25, rim = small ? 1 : size * 0.028;
  const clamp = v => Math.max(0, Math.min(1, v)), mix = (a, b, t) => a.map((v, i) => v + (b[i] - v) * t);
  const ramp = (stops, t) => { const n = stops.findIndex(([at]) => at >= t); if (n <= 0) return stops.at(n)[1]; const [a, from] = stops[n - 1], [b, to] = stops[n]; return mix(from, to, (t - a) / (b - a)); };
  const back = [[0, [17, 21, 40]], [0.55, [31, 41, 75]], [1, [36, 72, 63]]], edge = [[0, [139, 124, 246]], [0.5, [111, 182, 208]], [1, [134, 239, 172]]], green = [134, 239, 172];
  // Distance to the rounded square, and to a logo bar (a slanted capsule), in pixels.
  const square = (x, y) => { const qx = Math.abs(x - half) - half + corner, qy = Math.abs(y - half) - half + corner; return Math.hypot(Math.max(qx, 0), Math.max(qy, 0)) + Math.min(Math.max(qx, qy), 0) - corner; };
  const unit = size * (small ? 0.66 : 0.56) / 20, sin = Math.sin(0.38), cos = Math.cos(0.38);
  const bar = (x, y, centre, reach) => { const dx = x - half - centre * unit, dy = y - half, along = Math.max(-reach * unit, Math.min(reach * unit, dx * sin - dy * cos)); return Math.hypot(dx - along * sin, dy + along * cos) - 3.5 * unit; };
  for (let y = 0; y < size; y++) for (let x = 0; x < size; x++) {
    const i = y * (size * 4 + 1) + 1 + x * 4, px = x + 0.5, py = y + 0.5, d = square(px, py);
    let c = ramp(back, (px + py) / (2 * size));
    c = mix(c, green, clamp(0.5 - bar(px, py, -5, 6.5)));
    c = mix(c, green, 0.62 * clamp(0.5 - bar(px, py, 5, 3)));
    c = mix(c, ramp(edge, px / size), clamp(d + rim + 0.5) * (small ? 0.7 : 1));
    raw[i] = c[0]; raw[i + 1] = c[1]; raw[i + 2] = c[2]; raw[i + 3] = Math.round(clamp(0.5 - d) * 255);
  }
  const ihdr = Buffer.alloc(13); ihdr.writeUInt32BE(size, 0); ihdr.writeUInt32BE(size, 4); ihdr[8] = 8; ihdr[9] = 6;
  return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk("IHDR", ihdr), chunk("IDAT", deflateSync(raw)), chunk("IEND", Buffer.alloc(0))]);
}
mkdirSync("public", { recursive: true }); mkdirSync("assets", { recursive: true });
writeFileSync("public/tray.png", png(32));
const sizes = [16, 20, 24, 32, 40, 48, 64, 256], images = sizes.map(png);
const header = Buffer.alloc(6 + 16 * sizes.length); header.writeUInt16LE(1, 2); header.writeUInt16LE(sizes.length, 4);
let offset = header.length;
sizes.forEach((s, n) => { const e = 6 + n * 16; header[e] = s % 256; header[e + 1] = s % 256; header.writeUInt16LE(1, e + 4); header.writeUInt16LE(32, e + 6); header.writeUInt32LE(images[n].length, e + 8); header.writeUInt32LE(offset, e + 12); offset += images[n].length; });
for (const path of ["assets/icon.ico", "flutter_app/windows/runner/resources/app_icon.ico"]) writeFileSync(path, Buffer.concat([header, ...images])); writeFileSync("assets/icon.png", png(256));
console.log("Icons written.");
