// NetLock Custom JavaScript
(function() {
  'use strict';

  // Wait for DOM ready
  function ready(fn) {
    if (document.readyState !== 'loading') fn();
    else document.addEventListener('DOMContentLoaded', fn);
  }

  ready(function() {
    // Add custom branding
    const style = document.createElement('style');
    style.textContent = `
      .navbar-brand::before { content: "🔧 "; }
      .sidebar-brand::before { content: "🔧 "; }
    `;
    document.head.appendChild(style);

    // Console log for debugging
    console.log('[NetLock Custom] Injected successfully');

    // Example: Add custom menu item
    // const nav = document.querySelector('.nav-menu');
    // if (nav) {
    //   const li = document.createElement('li');
    //   li.innerHTML = '<a href="/custom-page">Custom Page</a>';
    //   nav.appendChild(li);
    // }
  });
})();