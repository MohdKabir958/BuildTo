#!/usr/bin/env node
/**
 * Landing palette / contrast gate (wired into splyzo-ui-guard.yml).
 *
 * The landing page follows the Splyzo Fresh Green palette decided for the
 * apps (packages/splyzo_ui SplyzoColors): background #F6FBF3, dark-green
 * text, brand #147A38. It must not fall back to the navy/orange values in
 * the shared branding/brand.json, whose orange button with white text is
 * only 3.37:1 (WCAG AA needs >= 4.5:1 for normal text).
 *
 * Run: node web/landing/scripts/check-palette.mjs
 */
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const landing = join(dirname(fileURLToPath(import.meta.url)), '..');
const read = (rel) => readFileSync(join(landing, rel), 'utf8');

const failures = [];
const check = (ok, message) => { if (!ok) failures.push(message); };

// --- WCAG 2.x relative-luminance contrast ratio ---
function luminance(hex) {
  const channels = [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16) / 255);
  const [r, g, b] = channels.map((c) =>
    c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4);
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}
function contrast(a, b) {
  const [hi, lo] = [luminance(a), luminance(b)].sort((x, y) => y - x);
  return (hi + 0.05) / (lo + 0.05);
}
// Self-test: the gate must reproduce known values, including the old
// orange button failure, or its PASS below means nothing.
check(Math.abs(contrast('#000000', '#FFFFFF') - 21) < 0.01,
  'contrast self-test: black/white should be 21:1');
check(contrast('#FFFFFF', '#F15A24') < 4.5,
  'contrast self-test: white on legacy orange #F15A24 must fail AA');

// --- Tokens in pilot.css ---
const css = read('src/pilot.css');
const tokens = {};
for (const m of css.matchAll(/(--[\w-]+)\s*:\s*(#[0-9A-Fa-f]{6})\s*;/g)) {
  tokens[m[1]] = m[2].toUpperCase();
}
const expected = {
  '--bg': '#F6FBF3',
  '--text': '#1B3320',
  '--brand': '#147A38',
  '--on-brand': '#FFFFFF',
};
for (const [name, value] of Object.entries(expected)) {
  check(tokens[name] === value,
    `pilot.css token ${name} should be ${value}, found ${tokens[name] ?? '(missing)'}`);
}

// Button must actually use the brand/on-brand pair (not a stray colour).
const button = css.match(/\.button\s*\{([^}]*)\}/)?.[1] ?? '';
check(/background:\s*var\(--brand\)/.test(button),
  '.button background must be var(--brand)');
check(/color:\s*var\(--on-brand\)/.test(button),
  '.button color must be var(--on-brand)');

// --- Contrast pairs that carry text (AA >= 4.5:1) ---
const pairs = [
  ['button text on brand', tokens['--on-brand'], tokens['--brand']],
  ['button text on brand-hover', tokens['--on-brand'], tokens['--brand-hover']],
  ['body text on background', tokens['--text'], tokens['--bg']],
  ['body text on surface', tokens['--text'], tokens['--surface']],
  ['body text on notice', tokens['--text'], tokens['--notice-bg']],
  ['link/eyebrow brand on background', tokens['--brand'], tokens['--bg']],
  ['link brand on surface', tokens['--brand'], tokens['--surface']],
];
for (const [label, fg, bg] of pairs) {
  if (!fg || !bg) { failures.push(`${label}: missing token (${fg} on ${bg})`); continue; }
  const ratio = contrast(fg, bg);
  console.log(`${label}: ${fg} on ${bg} = ${ratio.toFixed(2)}:1`);
  check(ratio >= 4.5, `${label} contrast ${ratio.toFixed(2)}:1 is below AA 4.5:1`);
}

// --- No legacy navy/orange palette anywhere in landing sources ---
const legacy = ['#0B2D67', '#F15A24', '#172D49', '#F5F8FC', '#D5E0EC', '#EAF1FB'];
const htmlFiles = [
  'index.html', '404.html', 'contact/index.html',
  'privacy/index.html', 'refunds/index.html', 'terms/index.html',
];
const sources = { 'src/pilot.css': css, 'src/main.js': read('src/main.js') };
for (const file of htmlFiles) sources[file] = read(file);
for (const [file, text] of Object.entries(sources)) {
  for (const hex of legacy) {
    check(!text.toUpperCase().includes(hex),
      `${file} still contains legacy colour ${hex}`);
  }
}

// main.js must not re-apply shared brand.json colours over the CSS tokens.
check(!/brand\.(primary|accent)/.test(sources['src/main.js']),
  'src/main.js must not use brand.primary/brand.accent (shared navy/orange)');
check(!/setProperty\(\s*['"]--(brand|accent)['"]/.test(sources['src/main.js']),
  'src/main.js must not set --brand/--accent at runtime');

// Every page advertises the Fresh Green brand as theme-color.
for (const file of htmlFiles) {
  const theme = sources[file].match(/name="theme-color" content="(#[0-9A-Fa-f]{6})"/)?.[1];
  check(theme?.toUpperCase() === '#147A38',
    `${file} theme-color should be #147A38, found ${theme ?? '(missing)'}`);
}

if (failures.length) {
  console.error(`\nLanding palette check FAILED (${failures.length}):`);
  for (const failure of failures) console.error(`- ${failure}`);
  process.exit(1);
}
console.log('Landing palette check passed: Fresh Green tokens, AA contrast, theme-color.');
