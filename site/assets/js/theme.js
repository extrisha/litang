(function () {
  'use strict';

  var STORAGE_KEY = 'litang-site-theme';
  var root = document.documentElement;
  var mq = window.matchMedia ? window.matchMedia('(prefers-color-scheme: dark)') : null;

  function renderThemeIcon(isDark) {
    if (typeof window.LitangIcon === 'function') {
      return window.LitangIcon(isDark ? 'sun' : 'moon');
    }
    return isDark ? '☀' : '☾';
  }

  function getSavedTheme() {
    try {
      var v = localStorage.getItem(STORAGE_KEY);
      return v === 'light' || v === 'dark' ? v : null;
    } catch (_) {
      return null;
    }
  }

  function resolveTheme() {
    var saved = getSavedTheme();
    if (saved) return saved;
    return mq && mq.matches ? 'dark' : 'light';
  }

  function applyTheme(theme) {
    root.setAttribute('data-theme', theme);
    var btn = document.getElementById('theme-toggle');
    if (btn) {
      var isDark = theme === 'dark';
      btn.innerHTML = renderThemeIcon(isDark);
      btn.setAttribute('aria-label', isDark ? '切换到浅色模式' : '切换到深色模式');
      btn.setAttribute('title', isDark ? '切换到浅色模式' : '切换到深色模式');
      btn.setAttribute('aria-pressed', String(isDark));
    }
  }

  function toggleTheme() {
    var next = root.getAttribute('data-theme') === 'dark' ? 'light' : 'dark';
    try {
      localStorage.setItem(STORAGE_KEY, next);
    } catch (_) {}
    applyTheme(next);
  }

  function initHeaderScroll() {
    var header = document.querySelector('.site-header');
    if (!header || header.classList.contains('is-bordered')) return;
    function sync() {
      header.classList.toggle('is-scrolled', window.scrollY > 12);
    }
    sync();
    window.addEventListener('scroll', sync, { passive: true });
  }

  function init() {
    applyTheme(resolveTheme());
    var btn = document.getElementById('theme-toggle');
    if (btn) {
      btn.addEventListener('click', toggleTheme);
    }
    if (mq && mq.addEventListener) {
      mq.addEventListener('change', function () {
        if (!getSavedTheme()) {
          applyTheme(resolveTheme());
        }
      });
    }
    initHeaderScroll();
  }

  window.LitangCopyText = function (text, buttonEl) {
    if (!text) return;
    var done = function () {
      if (!buttonEl) return;
      var orig = buttonEl.getAttribute('data-label') || buttonEl.textContent;
      buttonEl.setAttribute('data-label', orig);
      buttonEl.textContent = '已复制';
      clearTimeout(buttonEl._copyTimer);
      buttonEl._copyTimer = setTimeout(function () {
        buttonEl.textContent = orig;
      }, 1500);
    };
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(text).then(done).catch(fallback);
    } else {
      fallback();
    }
    function fallback() {
      var ta = document.createElement('textarea');
      ta.value = text;
      ta.style.position = 'fixed';
      ta.style.opacity = '0';
      document.body.appendChild(ta);
      ta.select();
      try {
        document.execCommand('copy');
        done();
      } catch (_) {}
      document.body.removeChild(ta);
    }
  };

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', init);
  } else {
    init();
  }
})();
