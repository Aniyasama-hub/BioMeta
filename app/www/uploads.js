(() => {
  let library = [];
  const zone = element => element.closest('.upload-zone');
  const input = area => area.querySelector('input[type=file]');
  const row = area => area.querySelector('.upload-file-row');
  const name = area => area.querySelector('.upload-filename');
  const remove = area => area.querySelector('.upload-remove');
  const feedback = (area, message, error = false) => {
    const status = area.querySelector('.upload-feedback');
    status.textContent = message;
    status.toggleAttribute('data-error', error);
  };
  const syncUploadButtons = () => {
    const uploading = Boolean(document.querySelector('.upload-zone.is-uploading'));
    document.querySelectorAll('#save_flow_exit, #sc_start, #metab_start, #bulk_start, #run_tool').forEach(button => {
      if (uploading && !button.disabled) {
        button.dataset.uploadLocked = 'true';
        button.disabled = true;
      } else if (!uploading && button.dataset.uploadLocked === 'true') {
        delete button.dataset.uploadLocked;
        if (button.getAttribute('aria-busy') !== 'true') button.disabled = false;
      }
    });
  };
  const busy = (area, value) => {
    area.classList.toggle('is-uploading', value);
    remove(area).disabled = value;
    area.querySelector('.upload-drop').disabled = value;
    syncUploadButtons();
  };
  const finish = (area, filename, error) => {
    busy(area, false);
    name(area).textContent = filename || '';
    row(area).hidden = !filename;
    area.classList.toggle('is-complete', Boolean(filename));
    const field = area.closest('.file-control').querySelector('.shiny-input-container');
    field.classList.toggle('upload-path-visible', !filename);
    feedback(area, error || (filename ? '已上传 · 100%' : ''), Boolean(error));
  };
  document.addEventListener('click', event => {
    const area = zone(event.target);
    if (!area) return;
    if (event.target.closest('.upload-drop')) input(area).click();
    const forget = event.target.closest('[data-upload-forget]');
    if (forget) Shiny.setInputValue('upload_library_remove', Number(forget.dataset.uploadForget), {priority: 'event'});
    const pick = event.target.closest('[data-upload-pick]');
    if (pick) Shiny.setInputValue('upload_pick', {key: area.dataset.key, id: Number(pick.dataset.uploadPick)}, {priority: 'event'});
    if (event.target.closest('.upload-local')) {
      const field = area.closest('.file-control').querySelector('.shiny-input-container');
      field.classList.toggle('upload-path-visible');
      if (field.classList.contains('upload-path-visible')) field.querySelector('input').focus();
    }
    if (event.target.closest('.upload-remove')) {
      input(area).value = '';
      input(area).removeAttribute('data-restore');
      area.dataset.saved = '';
      finish(area, '');
      Shiny.setInputValue('remove_upload_' + area.dataset.key, Date.now(), {priority:'event'});
    }
  });
  document.addEventListener('change', event => {
    if (event.target.id && event.target.id.startsWith('path_')) {
      const area = event.target.closest('.file-control')?.querySelector('.upload-zone');
      if (area) {
        area.dataset.saved = event.target.value.split(/[\\/]/).pop();
        finish(area, area.dataset.saved);
      }
    }
    const area = zone(event.target);
    if (!area || event.target !== input(area) || !event.target.files.length) return;
    const files = [...event.target.files];
    const valid = files.every(file =>
      event.target.accept.split(',').some(ext => file.name.toLowerCase().endsWith(ext.trim())) &&
      file.size <= Number(area.dataset.limit));
    if (!valid) {
      event.stopImmediatePropagation();
      event.target.value = '';
      feedback(area, '请选择符合类型要求且单个不超过 1 GiB 的文件。', true);
      return;
    }
    area.classList.remove('is-complete');
    busy(area, true);
    row(area).hidden = false;
    name(area).textContent = files.map(file => file.name).join("、");
    feedback(area, '正在上传 · 0%');
  }, true);
  document.addEventListener('dragover', event => {
    const area = zone(event.target);
    if (!area || !event.dataTransfer.types.includes('Files')) return;
    event.preventDefault();
    event.dataTransfer.dropEffect = area.classList.contains('is-uploading') ? 'none' : 'copy';
    area.classList.add('is-dragging');
  });
  document.addEventListener('dragleave', event => {
    const area = zone(event.target);
    if (area && !area.contains(event.relatedTarget)) area.classList.remove('is-dragging');
  });
  document.addEventListener('drop', event => {
    const area = zone(event.target);
    if (!area || !event.dataTransfer.files.length) return;
    event.preventDefault();
    event.stopPropagation();
    area.classList.remove('is-dragging');
    if (area.classList.contains('is-uploading')) return;
    input(area).files = event.dataTransfer.files;
    input(area).dispatchEvent(new Event('change', {bubbles:true}));
  }, true);
  function renderLibrary(area) {
    const list = area.querySelector('.upload-library');
    if (!list) return;
    const accept = input(area).accept.split(',');
    list.replaceChildren();
    library.forEach(entry => {
      const button = document.createElement('button');
      button.type = 'button';
      button.className = 'upload-choice small-button';
      button.dataset.uploadPick = entry.id;
      button.textContent = entry.name;
      button.disabled = !accept.includes(entry.extension);
      button.setAttribute('aria-pressed', String(entry.name === area.dataset.saved));
      const row = document.createElement('div');
      row.className = 'upload-library-row';
      row.append(button);
      if (entry.removable) {
        const forget = document.createElement('button');
        forget.type = 'button';
        forget.className = 'small-button';
        forget.dataset.uploadForget = entry.id;
        forget.textContent = '移除';
        forget.setAttribute('aria-label', '从文件库移除 ' + entry.name);
        row.append(forget);
      }
      list.append(row);
    });
  }
  document.addEventListener('DOMContentLoaded', () => {
    let pendingForm = {};
    function restoreForm() {
      Object.entries(pendingForm).forEach(([id, value]) => {
        const element = document.getElementById(id);
        const binding = element && window.jQuery(element).data('shiny-input-binding');
        if (!binding) return;
        delete pendingForm[id];
        binding.receiveMessage(element, {value});
      });
    }
    Shiny.addCustomMessageHandler('restore-flow-form', form => {
      pendingForm = form || {};
      restoreForm();
      setTimeout(restoreForm, 250);
      setTimeout(restoreForm, 750);
    });
    document.addEventListener('click', event => {
      const move = event.target.closest('[data-sc-order]');
      if (move) Shiny.setInputValue('sc_order_move', {i: Number(move.dataset.scOrder), delta: Number(move.dataset.scDelta)}, {priority: 'event'});
      const resume = event.target.closest('[data-flow-history-resume]');
      if (resume) Shiny.setInputValue('flow_history_resume', resume.dataset.flowHistoryResume, {priority: 'event'});
    });
    Shiny.addCustomMessageHandler('upload-library', entries => {
      library = Array.isArray(entries) ? entries : [];
      document.querySelectorAll('.upload-zone').forEach(renderLibrary);
    });
    Shiny.addCustomMessageHandler('upload-state', state => {
      const area = document.querySelector('.upload-zone[data-key="' + state.key + '"]');
      if (!area) return;
      if (!state.error) area.dataset.saved = state.name;
      finish(area, area.dataset.saved, state.error);
      renderLibrary(area);
    });
    const initialize = () => document.querySelectorAll('.upload-zone:not([data-ready])').forEach(area => {
      area.dataset.ready = 'true';
      area.dataset.saved = name(area).textContent;
      const field = area.closest('.file-control').querySelector('.shiny-input-container');
      field.classList.toggle('upload-path-visible', !area.dataset.saved);
      renderLibrary(area);
      Shiny.setInputValue('upload_library_ready', Date.now() + Math.random(), {priority: 'event'});
      if (area.dataset.saved) finish(area, area.dataset.saved);
      const bar = area.querySelector('.progress-bar');
      new MutationObserver(() => {
        if (!area.classList.contains('is-uploading')) return;
        if (bar.classList.contains('progress-bar-danger')) {
          finish(area, area.dataset.saved, '上传失败，请重新选择文件。');
        } else {
          feedback(area, '正在上传 · ' + (bar.style.width || '0%'));
        }
      }).observe(bar, {attributes:true, attributeFilter:['style','class']});
    });
    initialize();
    // Keep the upload lock when Shiny replaces controls or analysis-state updates them.
    new MutationObserver(() => {
      initialize();
      syncUploadButtons();
    }).observe(document.body, {childList:true, subtree:true, attributes:true, attributeFilter:['disabled', 'aria-busy']});
  });
})();
