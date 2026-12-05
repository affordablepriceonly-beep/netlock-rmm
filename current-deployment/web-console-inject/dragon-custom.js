// Dragon RMM Custom JavaScript
// Minimal, non-breaking: only adds 🐉 emoji to brand elements
(function() {
  'use strict';

  // Wait for DOM ready
  function ready(fn) {
    if (document.readyState !== 'loading') fn();
    else document.addEventListener('DOMContentLoaded', fn);
  }

  ready(function() {
    // Add 🐉 emoji prefix to brand elements only
    const brandEls = document.querySelectorAll(
      '.navbar-brand, .sidebar-brand, .app-brand, [class*="navbar-brand"], [class*="app-brand"]'
    );
    brandEls.forEach(el => {
      // Only add once
      if (!el.classList.contains('dragon-brand-added')) {
        el.classList.add('dragon-brand-added');
        const emoji = document.createElement('span');
        emoji.textContent = '🐉 ';
        emoji.style.marginRight = '6px';
        emoji.style.fontSize = '0.95em';
        emoji.style.verticalAlign = 'middle';
        el.insertBefore(emoji, el.firstChild);
      }
    });

    console.log('[Dragon RMM Custom] Injected successfully');
  });
})();