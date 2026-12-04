// Dragon RMM Custom JavaScript
// Comprehensive visual and UX enhancements without breaking functionality
(function() {
  'use strict';

  // Wait for DOM ready
  function ready(fn) {
    if (document.readyState !== 'loading') fn();
    else document.addEventListener('DOMContentLoaded', fn);
  }

  ready(function() {
    console.log('[Dragon RMM Custom] Injected successfully');

    // 1. Add animated status badges
    function addStatusAnimations() {
      const badges = document.querySelectorAll('[class*="badge"], [class*="label"]');
      badges.forEach(badge => {
        const text = badge.textContent.toLowerCase();
        if (text.includes('online') || text.includes('active') || text.includes('connected')) {
          badge.classList.add('status-online');
          badge.innerHTML = '<span class="status-indicator status-online"></span>' + badge.textContent;
        } else if (text.includes('offline') || text.includes('inactive') || text.includes('disconnected')) {
          badge.classList.add('status-offline');
          badge.innerHTML = '<span class="status-indicator status-offline"></span>' + badge.textContent;
        } else if (text.includes('warning') || text.includes('pending') || text.includes('alert')) {
          badge.classList.add('status-warning');
          badge.innerHTML = '<span class="status-indicator status-warning"></span>' + badge.textContent;
        } else {
          badge.classList.add('status-unknown');
          badge.innerHTML = '<span class="status-indicator status-unknown"></span>' + badge.textContent;
        }
      });
    }

    // 2. Add smooth fade-in to cards on load
    function fadeInCards() {
      const cards = document.querySelectorAll('.card, .panel, .dashboard-card');
      cards.forEach((card, index) => {
        card.classList.add('fade-in');
        card.style.animationDelay = (index * 0.1) + 's';
      });
    }

    // 3. Add hover effects to buttons
    function enhanceButtons() {
      const buttons = document.querySelectorAll('button, .btn, [class*="btn"]');
      buttons.forEach(btn => {
        btn.classList.add('fade-in');
        btn.addEventListener('mouseenter', function() {
          this.style.transform = 'translateY(-2px)';
          this.style.boxShadow = '0 0 20px rgba(0, 245, 255, 0.4)';
        });
        btn.addEventListener('mouseleave', function() {
          this.style.transform = 'translateY(0)';
          this.style.boxShadow = '';
        });
      });
    }

    // 4. Add keyboard shortcuts
    function addKeyboardShortcuts() {
      document.addEventListener('keydown', function(e) {
        // Ctrl/Cmd + K to focus search
        if ((e.ctrlKey || e.metaKey) && e.key === 'k') {
          e.preventDefault();
          const search = document.querySelector('input[type="search"], input[placeholder*="search"], input[placeholder*="Search"]');
          if (search) search.focus();
        }
        // Escape to close modals
        if (e.key === 'Escape') {
          const modals = document.querySelectorAll('.modal.show, [class*="modal"].show');
          modals.forEach(modal => {
            const closeBtn = modal.querySelector('.btn-close, .close, [data-dismiss="modal"]');
            if (closeBtn) closeBtn.click();
          });
        }
      });
    }

    // 5. Add heartbeat animation to device status indicators
    function animateStatusIndicators() {
      const indicators = document.querySelectorAll('.status-indicator');
      indicators.forEach(indicator => {
        if (indicator.classList.contains('status-online')) {
          indicator.style.animation = 'pulse 2s infinite';
        }
      });
    }

    // Initialize everything with a small delay to ensure DOM is fully rendered
    setTimeout(() => {
      addStatusAnimations();
      fadeInCards();
      enhanceButtons();
      addKeyboardShortcuts();
      animateStatusIndicators();
    }, 500);

    // Re-apply animations when dynamic content loads (for SPAs)
    const observer = new MutationObserver(() => {
      setTimeout(() => {
        addStatusAnimations();
        fadeInCards();
        enhanceButtons();
        animateStatusIndicators();
      }, 100);
    });

    if (document.body) {
      observer.observe(document.body, {
        childList: true,
        subtree: true
      });
    }
  });
})();