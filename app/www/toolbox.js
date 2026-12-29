document.addEventListener('click', function (event) {
  if (event.target.closest('button:disabled, .btn.disabled, [aria-disabled="true"]')) {
    return;
  }
  const reduceMotion = document.documentElement.dataset.motion === 'reduced' ||
    window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  if (event.target.closest('#show_home')) {
    window.scrollTo({ top: 0, behavior: reduceMotion ? 'auto' : 'smooth' });
  }
  const tool = event.target.closest('[data-tool]');
  if (tool && window.Shiny) {
    Shiny.setInputValue('tool_id', tool.dataset.tool, { priority: 'event' });
    window.scrollTo({ top: 0, behavior: reduceMotion ? 'auto' : 'smooth' });
  }
  const page = event.target.closest('[data-history-page]');
  if (page && window.Shiny) Shiny.setInputValue('history_page', Number(page.dataset.historyPage), {priority: 'event'});
  const remove = event.target.closest('[data-run-delete]');
  if (remove && window.Shiny) Shiny.setInputValue('history_delete', remove.dataset.runDelete, {priority: 'event'});
  const run = event.target.closest('[data-run]');
  if (run && window.Shiny) {
    Shiny.setInputValue('history_run', run.dataset.run, { priority: 'event' });
  }
});

// Keep a single tooltip outside the panels so sticky and scrollable containers cannot clip it.
(() => {
  const tip = document.createElement('div');
  tip.id = 'context-tooltip';
  tip.className = 'context-tooltip';
  tip.setAttribute('role', 'tooltip');
  tip.setAttribute('data-no-translate', '');
  tip.hidden = true;

  const helpSelector = '[data-help]';
  const controls = 'button, a[href], input, select, textarea, summary, [tabindex]';
  let hovered = null;
  let focused = null;
  let current = null;
  let showTimer;
  let leaveTimer;
  let tipBounds = null;

  function describedBy(element) {
    return (element.getAttribute('aria-describedby') || '').split(/\s+/).filter(Boolean);
  }

  function hide() {
    clearTimeout(showTimer);
    tip.hidden = true;
    tipBounds = null;
    if (current?.ownsDescription) {
      const subject = current.subject;
      const remaining = describedBy(subject).filter((id) => id !== tip.id);
      if (remaining.length) {
        subject.setAttribute('aria-describedby', remaining.join(' '));
      } else {
        subject.removeAttribute('aria-describedby');
      }
    }
    current = null;
  }

  function cancelLeave() {
    clearTimeout(leaveTimer);
    leaveTimer = undefined;
  }

  function dismiss() {
    cancelLeave();
    hovered = null;
    focused = null;
    hide();
  }

  function place({ subject, point }) {
    const margin = 12;
    const gap = 10;
    const rect = subject.getBoundingClientRect();
    const x = point ? point.x + gap : rect.left;
    const below = point ? point.y + gap : rect.bottom + gap;
    const above = (point ? point.y : rect.top) - tip.offsetHeight - gap;
    const y = below + tip.offsetHeight <= innerHeight - margin ? below : above;
    tip.style.left = Math.max(margin, Math.min(x, innerWidth - tip.offsetWidth - margin)) + 'px';
    tip.style.top = Math.max(margin, y) + 'px';
    tipBounds = tip.getBoundingClientRect();
  }

  function refresh() {
    const next = focused?.host === hovered?.host ? focused : hovered || focused;
    if (next && current?.entry === next) return;
    hide();
    if (!next || document.documentElement.dataset.tooltip === 'off') return;

    const { host, subject, point } = next;
    current = { entry: next, subject, ownsDescription: false };
    const show = () => {
      if (!host.isConnected || !subject.getClientRects().length ||
          host.querySelector('.selectize-input.dropdown-active')) {
        hide();
        return;
      }
      const translate = window.BiometaI18n?.translate ?? ((value) => value);
      tip.textContent = host.dataset.help.split('\n\n').map(translate).join('\n\n');
      tip.hidden = false;
      const descriptions = describedBy(subject);
      if (!descriptions.includes(tip.id)) {
        subject.setAttribute('aria-describedby', [...descriptions, tip.id].join(' '));
        current.ownsDescription = true;
      }
      place({ subject, point });
    };
    if (point) showTimer = setTimeout(show, 180);
    else show();
  }

  function hydrate(root) {
    if (root.nodeType !== Node.ELEMENT_NODE || !root.isConnected) return;
    const elements = (selector) => {
      const matches = [...root.querySelectorAll(selector)];
      if (root.matches(selector)) matches.unshift(root);
      return matches;
    };
    elements('.context-note:not([data-ready])').forEach((note) => {
      note.dataset.ready = 'true';
      if (!note.dataset.note) return;
      let host = note.previousElementSibling;
      if (!host || host.classList.contains('context-note')) host = note.parentElement;
      if (host.classList.contains('shiny-html-output')) host = host.closest('.panel') || host;
      host.dataset.help = [host.dataset.help, note.dataset.note].filter(Boolean).join('\n\n');
      prepare(host);
    });
    elements(helpSelector).forEach(prepare);
  }

  function prepare(host) {
    if (host.dataset.helpReady) return;
    host.dataset.helpReady = 'true';
    if (!host.matches(controls) && !host.querySelector(controls) && !host.closest(controls)) {
      host.tabIndex = 0;
    }
    if (!host.matches('.control-help, .file-control')) return;
    const label = host.querySelector('label.control-label');
    if (!label) return;
    const mark = document.createElement('span');
    mark.className = 'help-mark context-mark';
    mark.textContent = '?';
    mark.setAttribute('aria-hidden', 'true');
    label.append(mark);
  }

  document.addEventListener('DOMContentLoaded', () => {
    document.body.append(tip);
    hydrate(document.body);
    new MutationObserver((changes) => {
      if (current && !current.entry.host.isConnected) dismiss();
      changes.forEach((change) => change.addedNodes.forEach(hydrate));
    }).observe(document.body, { childList: true, subtree: true });
  });

  function leaveSoon() {
    if (!hovered || leaveTimer !== undefined) return;
    leaveTimer = setTimeout(() => {
      leaveTimer = undefined;
      hovered = null;
      refresh();
    }, 160);
  }

  function overTooltip({ clientX, clientY }) {
    return tipBounds && clientX >= tipBounds.left && clientX <= tipBounds.right &&
      clientY >= tipBounds.top && clientY <= tipBounds.bottom;
  }

  // Retain help under the pointer while letting clicks reach the actual control below it.
  document.addEventListener('pointermove', (event) => {
    if (event.pointerType === 'touch' || document.documentElement.dataset.tooltip === 'off') return;
    if (overTooltip(event)) {
      cancelLeave();
      return;
    }
    const host = event.target.closest(helpSelector);
    if (!host?.dataset.help) {
      leaveSoon();
      return;
    }

    cancelLeave();
    if (host === hovered?.host) return;
    hovered = { host, subject: host, point: { x: event.clientX, y: event.clientY } };
    refresh();
  }, { passive: true });
  document.addEventListener('pointerout', (event) => {
    if (!event.relatedTarget && event.pointerType !== 'touch') leaveSoon();
  });
  document.addEventListener('focusin', (event) => {
    cancelLeave();
    hovered = null;
    const subject = event.target;
    const host = subject.closest(helpSelector) || subject.querySelector?.(':scope > [data-help]');
    focused = host?.dataset.help ? { host, subject } : null;
    refresh();
  });
  document.addEventListener('focusout', () => {
    focused = null;
    refresh();
  });
  document.addEventListener('keydown', (event) => {
    if (event.key !== 'Escape') return;
    if (!tip.hidden && !document.querySelector('.selectize-input.dropdown-active')) {
      event.preventDefault();
      event.stopPropagation();
    }
    dismiss();
  }, true);
  document.addEventListener('scroll', dismiss, true);
  window.addEventListener('resize', dismiss);
  document.addEventListener('workbench:preferences', dismiss);

  // The label mark also exposes help on touch without changing the input value.
  document.addEventListener('pointerdown', (event) => {
    if (event.pointerType !== 'touch') {
      if (event.target.closest('.selectize-input')) dismiss();
      return;
    }
    const host = event.target.closest('.context-mark')?.closest(helpSelector);
    if (host && host !== hovered?.host) {
      hovered = { host, subject: host };
      refresh();
    } else {
      dismiss();
    }
  });
  document.addEventListener('click', (event) => {
    if (event.target.closest('.context-mark')) event.preventDefault();
  });
})();
(() => {
  const normalize = token => {
    token = token.trim();
    if (/^#[\da-f]{3}$/i.test(token)) return '#' + [...token.slice(1)].map(c => c + c).join('');
    if (/^#[\da-f]{6}$/i.test(token)) return token;
    const rgb = /^rgb\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*\)$/i.exec(token);
    if (rgb && rgb.slice(1).every(value => Number(value) <= 255))
      return '#' + rgb.slice(1).map(value => Number(value).toString(16).padStart(2, '0')).join('');
    return null;
  };
  const input = panel => panel.querySelector('#style_gradient');
  const stops = panel => (input(panel).value || panel.dataset.defaultColors).split(';').map(normalize);
  const render = panel => {
    const colors = stops(panel);
    const ramp = panel.querySelector('.palette-current');
    if (!colors.length || colors.length > 8 || colors.some(color => !color)) {
      ramp.style.background = '';
      ramp.textContent = '请检查颜色格式';
      return;
    }
    ramp.textContent = '';
    ramp.style.background = colors.length === 1 ? colors[0] : 'linear-gradient(90deg,' + colors.join(',') + ')';
    ramp.title = colors.join(' · ');
    panel.querySelector('.palette-mode').value = String(Math.min(colors.length, 4));
    const controls = colors.map((color, index) => {
      const picker = document.createElement('input');
      picker.type = 'color';
      picker.value = color;
      picker.dataset.stop = index;
      picker.setAttribute('aria-label', '颜色 ' + (index + 1));
      return picker;
    });
    panel.querySelector('.palette-pickers').replaceChildren(...controls);
  };
  const setColors = (panel, colors) => {
    const target = input(panel);
    target.value = colors.join('; ');
    target.dispatchEvent(new Event('change', {bubbles: true}));
    render(panel);
  };
  document.addEventListener('click', event => {
    const button = event.target.closest('.palette-option');
    if (!button) return;
    const panel = button.closest('.palette-tool');
    setColors(panel, button.dataset.colors.split(';'));
    const summary = panel.querySelector('summary');
    summary.textContent = button.querySelector('span').textContent;
    button.closest('details').open = false;
    summary.focus();
  });
  document.addEventListener('input', event => {
    const panel = event.target.closest('.palette-tool');
    if (panel && event.target === input(panel)) render(panel);
  });
  document.addEventListener('change', event => {
    const panel = event.target.closest('.palette-tool');
    if (!panel) return;
    if (event.target.matches('.palette-mode')) {
      const colors = stops(panel).filter(Boolean);
      const fallback = ['#245F67', '#EFEBD9', '#A95A46', '#704B80'];
      const n = Number(event.target.value);
      setColors(panel, Array.from({length:n}, (_, i) => colors[i] || fallback[i]));
    } else if (event.target.matches('input[data-stop]')) {
      const colors = stops(panel);
      colors[Number(event.target.dataset.stop)] = event.target.value;
      setColors(panel, colors);
    }
  });
  const initialize = () => document.querySelectorAll('.palette-tool:not([data-ready])').forEach(panel => {
    panel.dataset.ready = 'true';
    render(panel);
  });
  document.addEventListener('DOMContentLoaded', () => {
    initialize();
    new MutationObserver(initialize).observe(document.body, {childList:true, subtree:true});
  });
})();

// Reuse the bound Shiny run action from the workflow toolbar.
document.addEventListener('click', (event) => {
  const rerun = event.target.closest('[data-rerun-current]');
  const run = document.getElementById('run_tool');
  if (rerun && run && !run.disabled) {
    run.click();
  }
});
