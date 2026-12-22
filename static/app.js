// PostOfficeDB UI behaviour (no framework). The CSP forbids inline scripts and styles, so
// everything that needs JavaScript lives here and reads data-* attributes from the markup.
(function () {
  'use strict';

  // Bars and stacked segments: widths/heights come from data attributes (no inline style).
  function sizeBars(root) {
    root.querySelectorAll('[data-width]').forEach(function (el) {
      var v = parseFloat(el.getAttribute('data-width'));
      el.style.width = (isFinite(v) ? Math.max(0, Math.min(100, v)) : 0) + '%';
    });
    root.querySelectorAll('[data-height]').forEach(function (el) {
      var v = parseFloat(el.getAttribute('data-height'));
      el.style.height = (isFinite(v) ? Math.max(0, Math.min(100, v)) : 0) + '%';
    });
  }

  // Confirmation before destructive or state-changing forms.
  function confirmForms() {
    document.addEventListener('submit', function (event) {
      var form = event.target;
      var question = form.getAttribute('data-confirm');
      if (question && !window.confirm(question)) {
        event.preventDefault();
        return;
      }
      // Loading state: disable the submit button and show a thin progress bar.
      var button = form.querySelector('button:not([type=button])');
      if (button) {
        setTimeout(function () { button.disabled = true; button.classList.add('loading'); }, 0);
      }
      showLoading();
    });
  }

  function showLoading() {
    if (!document.querySelector('.loading-bar')) {
      var bar = document.createElement('div');
      bar.className = 'loading-bar';
      document.body.appendChild(bar);
    }
  }

  // Toasts: close button, success messages fade out by themselves.
  function toasts() {
    document.querySelectorAll('.toast').forEach(function (toast) {
      var close = function () {
        toast.classList.add('hide');
        setTimeout(function () { toast.remove(); }, 300);
      };
      var btn = toast.querySelector('.toast-close');
      if (btn) btn.addEventListener('click', close);
      if (toast.classList.contains('toast-success')) setTimeout(close, 7000);
    });
  }

  // Client-side filter of a list of links (e.g. the procedure list on /operations).
  function filters() {
    document.querySelectorAll('input[data-filter]').forEach(function (input) {
      var items = Array.prototype.slice.call(document.querySelectorAll(input.getAttribute('data-filter')));
      var normalize = function (s) { return s.replace(/ي/g, 'ی').replace(/ك/g, 'ک').replace(/‌/g, ' ').toLowerCase(); };
      input.addEventListener('input', function () {
        var q = normalize(input.value.trim());
        items.forEach(function (a) {
          var text = normalize(a.textContent + ' ' + (a.getAttribute('href') || ''));
          a.classList.toggle('hidden', q !== '' && text.indexOf(q) === -1);
        });
        // Hide group headings whose links are all hidden.
        input.parentNode.querySelectorAll('h3').forEach(function (h) {
          var el = h.nextElementSibling, any = false;
          while (el && el.tagName === 'A') { if (!el.classList.contains('hidden')) any = true; el = el.nextElementSibling; }
          h.classList.toggle('hidden', !any);
        });
      });
    });
  }

  // Persian/Arabic digits typed into numeric and date inputs are converted to ASCII.
  function digits() {
    var map = { '۰': '0', '۱': '1', '۲': '2', '۳': '3', '۴': '4', '۵': '5', '۶': '6', '۷': '7', '۸': '8', '۹': '9',
                '٠': '0', '١': '1', '٢': '2', '٣': '3', '٤': '4', '٥': '5', '٦': '6', '٧': '7', '٨': '8', '٩': '9' };
    document.addEventListener('input', function (event) {
      var el = event.target;
      if (el.tagName !== 'INPUT' || ['text', 'search', 'tel'].indexOf(el.type) === -1) return;
      var fixed = el.value.replace(/[۰-۹٠-٩]/g, function (d) { return map[d]; });
      if (fixed !== el.value) {
        var pos = el.selectionStart;
        el.value = fixed;
        try { el.setSelectionRange(pos, pos); } catch (e) { /* not all inputs support selection */ }
      }
    });
  }

  // Following a normal link also shows the loading bar (slow reports over a tunnel).
  function linkLoading() {
    document.addEventListener('click', function (event) {
      var a = event.target.closest && event.target.closest('a[href^="/"]');
      if (a && !event.ctrlKey && !event.metaKey && !event.shiftKey && a.target !== '_blank') showLoading();
    });
    window.addEventListener('pageshow', function () {
      var bar = document.querySelector('.loading-bar');
      if (bar) bar.remove();
    });
  }

  document.addEventListener('DOMContentLoaded', function () {
    sizeBars(document);
    confirmForms();
    toasts();
    filters();
    digits();
    linkLoading();
  });
})();
