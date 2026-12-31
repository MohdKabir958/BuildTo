import '@fontsource-variable/bricolage-grotesque/index.css';
import '@fontsource-variable/plus-jakarta-sans/index.css';
import './pilot.css';
// Only name/tagline are imported, so the shared navy/orange primary/accent
// values are not even bundled into the landing page.
import { name as brandName, tagline as brandTagline } from '../../../branding/brand.json';

document.querySelectorAll('[data-brand]').forEach(node => {
  const logo = document.createElement('img');
  logo.src = '/brand/splyzo-logo.png';
  logo.alt = brandName;
  logo.className = 'brand-logo';
  logo.width = 80;
  logo.height = 80;
  node.replaceChildren(logo);
});
// Landing colours are Fresh Green tokens in pilot.css. Do not drive them
// from brand.json primary/accent: that file is shared with the apps and
// Admin Portal, and its navy/orange values would override the landing
// palette (and fail button contrast). Name/tagline/logo still come from it.
document.title = `${document.querySelector('h1')?.textContent ?? 'Construction materials marketplace'} | ${brandName}`;
document.querySelectorAll('[data-tagline]').forEach(node => { node.textContent = brandTagline; });
