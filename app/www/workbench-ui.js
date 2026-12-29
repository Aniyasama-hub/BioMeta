/* global Shiny */
(() => {
  const themes = new Set(['night', 'classic', 'eyecare']);
  let executionBusy = false;
  let refreshPending = false;
  let themeTimer = null;

  function applyTheme(value) {
    const next = themes.has(value) ? value : 'night';
    const root = document.documentElement;
    if (root.dataset.theme && root.dataset.theme !== next && !reduceMotion()) {
      root.classList.add('bm-theme-switching');
      if (themeTimer) window.clearTimeout(themeTimer);
      themeTimer = window.setTimeout(() => {
        root.classList.remove('bm-theme-switching');
        themeTimer = null;
      }, 360);
    }
    root.dataset.theme = next;
  }


  function applyPreferences(state) {
    const html = document.documentElement;
    html.dataset.motion = state.motion === 'reduced' ? 'reduced' : 'standard';
    html.dataset.density = state.density === 'compact' ? 'compact' : 'comfortable';
    html.dataset.tooltip = state.tooltip === 'off' ? 'off' : 'hover';
    html.dataset.collapseAdvanced = String(state.collapseAdvanced !== false);
    document.dispatchEvent(new Event('workbench:preferences'));
  }

  function reduceMotion() {
    return document.documentElement.dataset.motion === 'reduced' ||
      window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  }

  function syncExecutionButtons() {
    refreshPending = false;
    document.querySelectorAll('[data-rerun-current]').forEach((button) => {
      button.disabled = executionBusy;
      button.setAttribute('aria-disabled', String(executionBusy));
      button.setAttribute('aria-busy', String(executionBusy));
    });
    ['run_tool', 'redraw', 'bulk_start'].forEach((id) => {
      const button = document.getElementById(id);
      if (!button) {
        return;
      }
      if (!button.dataset.restLabel) {
        button.dataset.restLabel = button.textContent;
      }
      button.disabled = executionBusy;
      button.setAttribute('aria-disabled', String(executionBusy));
      button.setAttribute('aria-busy', String(executionBusy));
      const source = executionBusy ? '后台正在执行…' : button.dataset.restLabel;
      const label = window.BiometaI18n?.translate(source) ?? source;
      if (button.textContent !== label) {
        button.textContent = label;
      }
    });
  }

  // Shiny replaces control nodes when tools change; retain the latest worker state.
  function scheduleButtonSync() {
    if (!refreshPending) {
      refreshPending = true;
      window.requestAnimationFrame(syncExecutionButtons);
    }
  }

  applyTheme(document.documentElement.dataset.theme);
  const initial = document.documentElement.dataset;
  applyPreferences({
    motion: initial.motion,
    density: initial.density,
    tooltip: initial.tooltip,
    collapseAdvanced: initial.collapseAdvanced !== 'false',
  });
  function showPackageToast(payload) {
    if (!payload || !payload.title) return;
    let stack = document.getElementById('bm-toast-stack');
    if (!stack) {
      stack = document.createElement('div');
      stack.id = 'bm-toast-stack';
      stack.className = 'bm-toast-stack';
      stack.setAttribute('aria-live', 'polite');
      document.body.appendChild(stack);
    }
    const toast = document.createElement('div');
    const kind = payload.kind === 'error' ? 'error' : (payload.kind === 'info' ? 'info' : 'success');
    toast.className = `bm-toast bm-toast-${kind}`;
    const title = document.createElement('strong');
    title.className = 'bm-toast-title';
    title.textContent = String(payload.title);
    toast.appendChild(title);
    if (payload.detail) {
      const detail = document.createElement('span');
      detail.className = 'bm-toast-detail';
      detail.textContent = String(payload.detail);
      toast.appendChild(detail);
    }
    stack.appendChild(toast);
    while (stack.children.length > 6) {
      stack.firstElementChild.remove();
    }
    const duration = Math.max(1800, Number(payload.duration) || 3500);
    const fadeDelay = reduceMotion() ? 20 : 280;
    window.setTimeout(() => {
      toast.classList.add('bm-toast-leaving');
      window.setTimeout(() => toast.remove(), fadeDelay);
    }, duration);
  }

  document.addEventListener('DOMContentLoaded', () => {
    Shiny.addCustomMessageHandler('workbench-theme', (state) => applyTheme(state.theme));
    Shiny.addCustomMessageHandler('workbench-preferences', applyPreferences);
    Shiny.addCustomMessageHandler('bm-package-toast', showPackageToast);
    Shiny.addCustomMessageHandler('analysis-state', (state) => {
      executionBusy = Boolean(state.busy);
      syncExecutionButtons();
    });
    const workspace = document.querySelector('.main-shell');
    if (workspace) {
      new MutationObserver(scheduleButtonSync).observe(workspace, {
        childList: true,
        subtree: true,
      });
    }
  });

  // Observe only the rendered workspace root, excluding result and input updates.
  document.addEventListener('DOMContentLoaded', () => {
    const output = document.getElementById('workspace');
    if (!output) return;
    let current = null;
    function animateWorkspace() {
      const next = output.querySelector(':scope > .workspace');
      if (!next || next === current) return;
      current = next;
      if (reduceMotion()) return;
      next.classList.add('bm-entering');
      next.addEventListener('animationend', () => {
        next.classList.remove('bm-entering');
      }, { once: true });
    }
    new MutationObserver(animateWorkspace).observe(output, { childList: true });
    animateWorkspace();
  });

  const panelStates = new Map();

  function animateTabIndicator(event) {
    const next = event.target;
    const previous = event.relatedTarget;
    if (!previous || !next.closest('.nav-tabs') || reduceMotion()) {
      return;
    }
    next.querySelector('.bm-tab-indicator')?.remove();
    const offset = previous.getBoundingClientRect().left - next.getBoundingClientRect().left;
    const indicator = document.createElement('span');
    indicator.className = 'bm-tab-indicator';
    indicator.setAttribute('aria-hidden', 'true');
    next.append(indicator);
    const animation = indicator.animate([
      { transform: `translateX(${offset}px)` },
      { transform: 'translateX(0)' }
    ], { duration: 240, easing: 'cubic-bezier(0.16, 1, 0.3, 1)' });
    animation.onfinish = () => indicator.remove();
    animation.oncancel = () => indicator.remove();
  }
  document.addEventListener('DOMContentLoaded', () => {
    if (window.jQuery) {
      const $ = window.jQuery;
      function syncTabs(tablist) {
        tablist.setAttribute('role', 'tablist');
        tablist.querySelectorAll('a[data-toggle="tab"]').forEach((tab) => {
          const selected = tab.matches('.active, .active > a');
          tab.setAttribute('role', 'tab');
          tab.setAttribute('aria-selected', String(selected));
          tab.tabIndex = selected ? 0 : -1;

          const panel = document.getElementById(tab.hash.slice(1));
          if (!panel) return;
          if (!tab.id) tab.id = panel.id + '-tab';
          tab.setAttribute('aria-controls', panel.id);
          panel.setAttribute('role', 'tabpanel');
          panel.setAttribute('aria-labelledby', tab.id);
        });
      }

      document.querySelectorAll('.nav-tabs').forEach(syncTabs);
      new MutationObserver((changes) => {
        changes.forEach((change) => change.addedNodes.forEach((node) => {
          if (node.nodeType !== Node.ELEMENT_NODE) return;
          if (node.matches('.nav-tabs')) syncTabs(node);
          node.querySelectorAll('.nav-tabs').forEach(syncTabs);
        }));
      }).observe(document.body, { childList: true, subtree: true });

      $(document).on('shown.bs.tab', '.nav-tabs a', (event) => {
        syncTabs(event.target.closest('.nav-tabs'));
        animateTabIndicator(event);
      });

      // Bootstrap owns tab selection and Shiny's input bindings.
      $(document).on('keydown', '.nav-tabs a[data-toggle="tab"]', (event) => {
        const keys = ['ArrowLeft', 'ArrowRight', 'Home', 'End'];
        if (!keys.includes(event.key)) return;
        const tabs = [...event.currentTarget.closest('.nav-tabs').querySelectorAll('a[data-toggle="tab"]')]
          .filter(tab => tab.offsetWidth && !tab.closest('.disabled') && tab.getAttribute('aria-disabled') !== 'true');
        const index = tabs.indexOf(event.currentTarget);
        if (index < 0) return;
        event.preventDefault();
        let next = event.key === 'Home' ? 0 : tabs.length - 1;
        if (event.key === 'ArrowLeft') next = (index - 1 + tabs.length) % tabs.length;
        if (event.key === 'ArrowRight') next = (index + 1) % tabs.length;
        tabs[next].focus();
        $(tabs[next]).tab('show');
      });

      const modalOpeners = new WeakMap();
      $(document).on('show.bs.modal', '.modal', function () {
        modalOpeners.set(this, document.activeElement);
      });
      $(document).on('shown.bs.modal', '.modal', function () {
        this.setAttribute('aria-modal', 'true');
        if (!this.contains(document.activeElement)) this.focus();
      });
      $(document).on('hidden.bs.modal', '.modal', function () {
        this.removeAttribute('aria-modal');
        const opener = modalOpeners.get(this);
        if (opener?.isConnected) opener.focus();
      });
      $(document).on('keydown', '.modal', function (event) {
        if (event.isDefaultPrevented()) return;
        if (event.key === 'Tab') {
          const focusable = [...this.querySelectorAll('a[href], button, input, select, textarea, summary, [tabindex]')]
            .filter(node => node.tabIndex >= 0 && !node.matches(':disabled, [aria-disabled="true"]') &&
              node.getClientRects().length && getComputedStyle(node).visibility === 'visible');
          const first = focusable[0];
          const last = focusable[focusable.length - 1];
          if (first && event.shiftKey && (document.activeElement === first || document.activeElement === this)) {
            event.preventDefault();
            last.focus();
          } else if (last && !event.shiftKey && document.activeElement === last) {
            event.preventDefault();
            first.focus();
          }
          return;
        }
        if (event.key !== 'Escape') return;
        const dismiss = this.querySelector('[data-dismiss="modal"]:not(:disabled)');
        if (dismiss && !this.querySelector('.selectize-input.dropdown-active')) {
          event.preventDefault();
          dismiss.click();
        }
      });
    }
  });

  const panelSelector = 'details[data-panel-key], details.advanced-panel, details[data-panel-advanced]';
  const advancedSelector = '.advanced-panel, [data-panel-advanced]';
  const expectedPanelStates = new WeakMap();
  const manuallyChangedPanels = new WeakSet();
  let panelsPending = false;

  function restorePanels(preferencesChanged = false) {
    document.querySelectorAll(panelSelector).forEach((panel) => {
      if (expectedPanelStates.has(panel) && (!preferencesChanged || manuallyChangedPanels.has(panel))) return;
      const key = panel.dataset.panelKey;
      if (panelStates.has(key)) {
        panel.open = panelStates.get(key);
      } else if (panel.matches(advancedSelector)) {
        panel.open = document.documentElement.dataset.collapseAdvanced === 'false';
      }
      expectedPanelStates.set(panel, panel.open);
    });
  }

  document.addEventListener('toggle', (event) => {
    const panel = event.target;
    if (!expectedPanelStates.has(panel) || panel.open === expectedPanelStates.get(panel)) return;
    expectedPanelStates.set(panel, panel.open);
    manuallyChangedPanels.add(panel);
    const key = panel.dataset.panelKey;
    if (key) panelStates.set(key, panel.open);
  }, true);

  document.addEventListener('DOMContentLoaded', () => {
    const workspace = document.querySelector('.main-shell');
    if (!workspace) return;
    new MutationObserver(() => {
      if (panelsPending) return;
      panelsPending = true;
      window.requestAnimationFrame(() => {
        panelsPending = false;
        restorePanels();
      });
    }).observe(workspace, { childList: true, subtree: true });
    document.addEventListener('workbench:preferences', () => restorePanels(true));
    restorePanels();
  });
})();
