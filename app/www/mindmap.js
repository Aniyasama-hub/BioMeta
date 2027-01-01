/* global Shiny */
(() => {
  const NODE_W = 184;
  const NODE_H = 52;
  const NODE_NOTE_EXTRA = 24;
  const MIN_SCALE = 0.4;
  const MAX_SCALE = 2.0;

  function createEl(tag, className, text) {
    const el = document.createElement(tag);
    if (className) el.className = className;
    if (text !== undefined) el.textContent = text;
    return el;
  }

  function createSvg(tag, attrs = {}) {
    const el = document.createElementNS('http://www.w3.org/2000/svg', tag);
    Object.entries(attrs).forEach(([k, v]) => el.setAttribute(k, String(v)));
    return el;
  }

  function nodeHeight(node) {
    return node.note && node.note.trim() ? NODE_H + NODE_NOTE_EXTRA : NODE_H;
  }

  function computeEdgeGeometry(fromNode, toNode) {
    const fh = nodeHeight(fromNode);
    const th = nodeHeight(toNode);
    let sx;
    let sy;
    let ex;
    let ey;
    let cp1x;
    let cp1y;
    let cp2x;
    let cp2y;

    {
      sx = fromNode.x + NODE_W;
      sy = fromNode.y + fh / 2;
      ex = toNode.x;
      ey = toNode.y + th / 2;
      const dx = Math.max(44, Math.abs(ex - sx) * 0.45);
      if (ex >= sx) {
        cp1x = sx + dx;
        cp1y = sy;
        cp2x = ex - dx;
        cp2y = ey;
      } else {
        const lift = ey >= sy ? 76 : -76;
        cp1x = sx + 64;
        cp1y = sy + lift;
        cp2x = ex - 64;
        cp2y = ey + lift;
      }
    }

    return { sx, sy, ex, ey, cp1x, cp1y, cp2x, cp2y };
  }

  function wrapLines(ctx, text, maxWidth) {
    const chars = Array.from(String(text || ''));
    const lines = [];
    let line = '';
    for (const ch of chars) {
      const candidate = line + ch;
      if (line && ctx.measureText(candidate).width > maxWidth) {
        lines.push(line);
        line = ch;
      } else {
        line = candidate;
      }
    }
    if (line) lines.push(line);
    return lines.slice(0, 2);
  }

  function drawRoundedBox(ctx, x, y, w, h, r) {
    ctx.beginPath();
    ctx.moveTo(x + r, y);
    ctx.lineTo(x + w - r, y);
    ctx.quadraticCurveTo(x + w, y, x + w, y + r);
    ctx.lineTo(x + w, y + h - r);
    ctx.quadraticCurveTo(x + w, y + h, x + w - r, y + h);
    ctx.lineTo(x + r, y + h);
    ctx.quadraticCurveTo(x, y + h, x, y + h - r);
    ctx.lineTo(x, y + r);
    ctx.quadraticCurveTo(x, y, x + r, y);
    ctx.closePath();
  }

  function renderMindmapPng(state) {
    const nodes = state.nodes;
    const edges = state.edges;
    const nodeById = new Map(nodes.map((n) => [n.id, n]));

    let minX = 0;
    let minY = 0;
    let maxX = 720;
    let maxY = 420;

    if (nodes.length) {
      minX = Infinity;
      minY = Infinity;
      maxX = -Infinity;
      maxY = -Infinity;
      nodes.forEach((n) => {
        const h = nodeHeight(n);
        minX = Math.min(minX, n.x);
        minY = Math.min(minY, n.y);
        maxX = Math.max(maxX, n.x + NODE_W);
        maxY = Math.max(maxY, n.y + h);
      });
      edges.forEach((edge) => {
        const from = nodeById.get(edge.from);
        const to = nodeById.get(edge.to);
        if (!from || !to) return;
        const g = computeEdgeGeometry(from, to);
        minX = Math.min(minX, g.sx, g.ex, g.cp1x, g.cp2x);
        minY = Math.min(minY, g.sy, g.ey, g.cp1y, g.cp2y);
        maxX = Math.max(maxX, g.sx, g.ex, g.cp1x, g.cp2x);
        maxY = Math.max(maxY, g.sy, g.ey, g.cp1y, g.cp2y);
      });
    }

    const pad = 56;
    const boxW = Math.max(480, maxX - minX + pad * 2);
    const boxH = Math.max(300, maxY - minY + pad * 2);
    const dpr = 2;
    const canvas = document.createElement('canvas');
    canvas.width = Math.round(boxW * dpr);
    canvas.height = Math.round(boxH * dpr);
    const ctx = canvas.getContext('2d');
    ctx.scale(dpr, dpr);

    // Clean white background with subtle monochrome dot-grid.
    ctx.fillStyle = '#FFFFFF';
    ctx.fillRect(0, 0, boxW, boxH);
    ctx.fillStyle = '#D4D4D8';
    for (let gx = 20; gx < boxW; gx += 20) {
      for (let gy = 20; gy < boxH; gy += 20) {
        ctx.beginPath();
        ctx.arc(gx, gy, 1, 0, Math.PI * 2);
        ctx.fill();
      }
    }

    const ox = pad - minX;
    const oy = pad - minY;

    // Draw edges and solid black arrowheads.
    edges.forEach((edge) => {
      const from = nodeById.get(edge.from);
      const to = nodeById.get(edge.to);
      if (!from || !to) return;
      const g = computeEdgeGeometry(from, to);
      const sx = g.sx + ox;
      const sy = g.sy + oy;
      const ex = g.ex + ox;
      const ey = g.ey + oy;
      const c1x = g.cp1x + ox;
      const c1y = g.cp1y + oy;
      const c2x = g.cp2x + ox;
      const c2y = g.cp2y + oy;

      let angle = Math.atan2(ey - c2y, ex - c2x);
      if (!Number.isFinite(angle) || (ey === c2y && ex === c2x)) {
        angle = Math.atan2(ey - sy, ex - sx);
      }
      const arrowLen = 10;
      const tipBack = 8;
      const lineEndX = ex - Math.cos(angle) * tipBack;
      const lineEndY = ey - Math.sin(angle) * tipBack;

      ctx.strokeStyle = '#09090B';
      ctx.lineWidth = 1.8;
      ctx.beginPath();
      ctx.moveTo(sx, sy);
      ctx.bezierCurveTo(c1x, c1y, c2x, c2y, lineEndX, lineEndY);
      ctx.stroke();

      ctx.fillStyle = '#09090B';
      ctx.beginPath();
      ctx.moveTo(ex, ey);
      ctx.lineTo(
        ex - arrowLen * Math.cos(angle - Math.PI / 6),
        ey - arrowLen * Math.sin(angle - Math.PI / 6),
      );
      ctx.lineTo(
        ex - arrowLen * Math.cos(angle + Math.PI / 6),
        ey - arrowLen * Math.sin(angle + Math.PI / 6),
      );
      ctx.closePath();
      ctx.fill();
    });

    // Draw nodes: black border, white background, black text, optional note badge.
    nodes.forEach((n) => {
      const x = n.x + ox;
      const y = n.y + oy;
      const h = nodeHeight(n);

      ctx.fillStyle = '#FFFFFF';
      ctx.strokeStyle = '#09090B';
      ctx.lineWidth = 1.5;
      drawRoundedBox(ctx, x, y, NODE_W, h, 2);
      ctx.fill();
      ctx.stroke();

      ctx.fillStyle = '#09090B';
      ctx.font = '600 13px "Segoe UI", "Microsoft YaHei", sans-serif';
      ctx.textBaseline = 'middle';
      const titleLines = wrapLines(ctx, n.title || n.tool, NODE_W - 24);
      const hasNote = Boolean(n.note && n.note.trim());
      const titleCenterY = hasNote ? y + 22 : y + h / 2;
      if (titleLines.length === 1) {
        ctx.fillText(titleLines[0], x + 12, titleCenterY);
      } else {
        ctx.fillText(titleLines[0], x + 12, titleCenterY - 8);
        ctx.fillText(titleLines[1], x + 12, titleCenterY + 8);
      }

      if (hasNote) {
        const noteText = n.note.trim();
        ctx.font = '500 11px "Segoe UI", "Microsoft YaHei", sans-serif';
        const noteWidth = Math.min(NODE_W - 24, ctx.measureText(noteText).width + 12);
        const noteY = y + h - 26;
        ctx.fillStyle = '#F4F4F5';
        ctx.strokeStyle = '#09090B';
        ctx.lineWidth = 1;
        drawRoundedBox(ctx, x + 12, noteY, noteWidth, 18, 2);
        ctx.fill();
        ctx.stroke();
        ctx.fillStyle = '#09090B';
        ctx.fillText(noteText, x + 18, noteY + 9, NODE_W - 36);
      }
    });

    return canvas.toDataURL('image/png');
  }

  function mountMindmap(shell) {
    if (shell.dataset.mindmapReady === 'true') return;
    shell.dataset.mindmapReady = 'true';

    const bootstrapEl = shell.querySelector('.sc-mindmap-bootstrap');
    if (!bootstrapEl) return;
    const bootstrap = JSON.parse(bootstrapEl.textContent);

    const canvasWrap = shell.querySelector('.sc-mindmap-canvas-wrap');
    const emptyHint = shell.querySelector('.sc-mindmap-canvas-empty');
    const edgesSvg = shell.querySelector('.sc-mindmap-edges');
    const edgeLayer = edgesSvg.querySelector('.sc-mindmap-edge-layer');
    const previewPath = edgesSvg.querySelector('.sc-mindmap-edge-preview');
    const nodeLayer = shell.querySelector('.sc-mindmap-node-layer');
    const metaBadge = shell.querySelector('.sc-mindmap-canvas-meta');
    const errorBox = shell.querySelector('#sc-mindmap-error');
    const noteInput = shell.querySelector('#sc-mindmap-note-input');
    const connectBtn = shell.querySelector('[data-mindmap-connect-mode]');
    const deleteBtn = shell.querySelector('[data-mindmap-delete]');
    const fitBtn = shell.querySelector('[data-mindmap-fit]');
    const templateBtn = shell.querySelector('[data-mindmap-template]');
    const clearBtn = shell.querySelector('[data-mindmap-clear]');
    const previewBtn = shell.querySelector('[data-mindmap-preview]');
    const confirmBtn = shell.querySelector('#sc_mindmap_confirm');
    const backBtn = shell.querySelector('#sc_mindmap_back');
    const categoriesBox = shell.querySelector('.sc-mindmap-categories');
    const paletteGrid = shell.querySelector('.sc-mindmap-palette-grid');
    const previewBackdrop = shell.querySelector('.sc-mindmap-preview-backdrop');
    const previewImg = shell.querySelector('.sc-mindmap-preview-img');
    const previewClose = shell.querySelector('[data-mindmap-preview-close]');
    const previewDownload = shell.querySelector('[data-mindmap-preview-download]');

    const state = {
      nodes: [],
      edges: [],
      selectedNodeId: null,
      selectedEdge: null,
      connectMode: false,
      connectFromId: null,
      activeCategory: 'all',
      panX: 0,
      panY: 0,
      scale: 1,
      seq: 1,
    };

    const nodeEls = new Map();

    function showError(msg) {
      if (!msg) {
        errorBox.textContent = '';
        errorBox.hidden = true;
      } else {
        errorBox.textContent = msg;
        errorBox.hidden = false;
      }
    }

    function nextId() {
      const id = 'node_' + state.seq;
      state.seq += 1;
      return id;
    }

    function clientToCanvas(clientX, clientY) {
      const rect = canvasWrap.getBoundingClientRect();
      return {
        x: (clientX - rect.left - state.panX) / state.scale,
        y: (clientY - rect.top - state.panY) / state.scale,
      };
    }

    function applyTransform() {
      nodeLayer.style.transform = `translate(${state.panX}px, ${state.panY}px) scale(${state.scale})`;
      edgeLayer.setAttribute('transform', `translate(${state.panX}, ${state.panY}) scale(${state.scale})`);
      previewPath.setAttribute('transform', `translate(${state.panX}, ${state.panY}) scale(${state.scale})`);
      metaBadge.textContent = `${state.nodes.length} 节点 · ${state.edges.length} 连线 · ${Math.round(state.scale * 100)}%`;
    }

    function syncControls() {
      connectBtn.setAttribute('aria-pressed', String(state.connectMode));
      emptyHint.hidden = state.nodes.length > 0;

      const selectedNode = state.nodes.find((n) => n.id === state.selectedNodeId) || null;
      if (selectedNode) {
        noteInput.disabled = false;
        if (noteInput.value !== selectedNode.note) noteInput.value = selectedNode.note;
      } else {
        noteInput.disabled = true;
        noteInput.value = '';
      }
      deleteBtn.disabled = !selectedNode && !state.selectedEdge;

      nodeEls.forEach((el, id) => {
        el.classList.toggle('is-selected', id === state.selectedNodeId);
        el.classList.toggle('is-connect-source', id === state.connectFromId);
      });
    }

    let graphTimer;
    function renderEdges() {
      clearTimeout(graphTimer);
      graphTimer = setTimeout(() => {
        if (window.Shiny && shell.isConnected) {
          Shiny.setInputValue('sc_mindmap_live', {nodes: state.nodes, edges: state.edges}, {priority: 'event'});
        }
      }, 150);
      const nodeById = new Map(state.nodes.map((n) => [n.id, n]));
      edgeLayer.replaceChildren();
      state.edges.forEach((edge) => {
        const from = nodeById.get(edge.from);
        const to = nodeById.get(edge.to);
        if (!from || !to) return;
        const g = computeEdgeGeometry(from, to);
        const d = `M ${g.sx} ${g.sy} C ${g.cp1x} ${g.cp1y}, ${g.cp2x} ${g.cp2y}, ${g.ex} ${g.ey}`;
        const isSel =
          state.selectedEdge &&
          state.selectedEdge.from === edge.from &&
          state.selectedEdge.to === edge.to;

        const group = createSvg('g', {
          class: `sc-mindmap-edge-group${isSel ? ' is-selected' : ''}`,
          'data-from': edge.from,
          'data-to': edge.to,
        });
        const hit = createSvg('path', { class: 'sc-mindmap-edge-hit', d });
        const line = createSvg('path', {
          class: 'sc-mindmap-edge-line',
          d,
          'marker-end': 'url(#sc-mindmap-arrow)',
        });
        hit.addEventListener('pointerdown', (e) => {
          e.stopPropagation();
          state.selectedNodeId = null;
          state.selectedEdge = { from: edge.from, to: edge.to };
          syncControls();
          renderEdges();
        });
        group.append(hit, line);
        edgeLayer.append(group);
      });
      applyTransform();
    }

    function createNodeElement(node) {
      const el = createEl('div', 'sc-mindmap-node');
      el.tabIndex = 0;
      el.dataset.nodeId = node.id;
      el.dataset.mindmapTool = node.tool;
      el.style.left = `${node.x}px`;
      el.style.top = `${node.y}px`;

      const titleEl = createEl('span', 'sc-mindmap-node-title', node.title);
      const noteEl = createEl('span', 'sc-mindmap-node-note', node.note);
      noteEl.hidden = !node.note;

      const inPort = createEl('button', 'sc-mindmap-port sc-mindmap-port-in');
      inPort.type = 'button';
      inPort.title = '输入端';
      inPort.setAttribute('aria-label', `${node.title} 输入端`);

      const outPort = createEl('button', 'sc-mindmap-port sc-mindmap-port-out');
      outPort.type = 'button';
      outPort.title = '拖拽或点击连出后续流程';
      outPort.setAttribute('aria-label', `${node.title} 输出端`);

      el.append(inPort, titleEl, noteEl, outPort);

      el.addEventListener('pointerdown', (e) => {
        if (e.target.closest('.sc-mindmap-port')) return;
        e.stopPropagation();
        showError('');

        if (state.connectMode) {
          if (!state.connectFromId) {
            state.connectFromId = node.id;
            state.selectedNodeId = node.id;
            state.selectedEdge = null;
            syncControls();
            return;
          }
          if (state.connectFromId !== node.id) {
            addEdge(state.connectFromId, node.id);
          }
          state.connectFromId = null;
          syncControls();
          return;
        }

        if (state.connectFromId && state.connectFromId !== node.id) {
          addEdge(state.connectFromId, node.id);
          state.connectFromId = null;
          syncControls();
          return;
        }

        state.selectedNodeId = node.id;
        state.selectedEdge = null;
        syncControls();
        el.focus();

        const startX = e.clientX;
        const startY = e.clientY;
        const origX = node.x;
        const origY = node.y;
        el.setPointerCapture(e.pointerId);

        const onMove = (moveEvent) => {
          node.x = Math.round(origX + (moveEvent.clientX - startX) / state.scale);
          node.y = Math.round(origY + (moveEvent.clientY - startY) / state.scale);
          el.style.left = `${node.x}px`;
          el.style.top = `${node.y}px`;
          renderEdges();
        };
        const onUp = () => {
          el.removeEventListener('pointermove', onMove);
          el.removeEventListener('pointerup', onUp);
          el.removeEventListener('pointercancel', onUp);
        };
        el.addEventListener('pointermove', onMove);
        el.addEventListener('pointerup', onUp);
        el.addEventListener('pointercancel', onUp);
      });

      outPort.addEventListener('pointerdown', (e) => {
        e.stopPropagation();
        showError('');
        const startClientX = e.clientX;
        const startClientY = e.clientY;
        let dragged = false;
        outPort.setPointerCapture(e.pointerId);

        const fromPoint = () => {
          const h = nodeHeight(node);
          return { x: node.x + NODE_W, y: node.y + h / 2 };
        };

        const onMove = (moveEvent) => {
          if (Math.hypot(moveEvent.clientX - startClientX, moveEvent.clientY - startClientY) > 5) {
            dragged = true;
          }
          if (!dragged) return;
          const p0 = fromPoint();
          const p1 = clientToCanvas(moveEvent.clientX, moveEvent.clientY);
          previewPath.setAttribute('d', `M ${p0.x} ${p0.y} L ${p1.x} ${p1.y}`);
          previewPath.hidden = false;
        };

        const onUp = (upEvent) => {
          outPort.removeEventListener('pointermove', onMove);
          outPort.removeEventListener('pointerup', onUp);
          outPort.removeEventListener('pointercancel', onUp);
          previewPath.hidden = true;
          previewPath.setAttribute('d', '');

          if (!dragged) {
            state.connectFromId = state.connectFromId === node.id ? null : node.id;
            state.selectedNodeId = node.id;
            syncControls();
            return;
          }
          const hit = document.elementFromPoint(upEvent.clientX, upEvent.clientY);
          const targetEl = hit ? hit.closest('.sc-mindmap-node') : null;
          if (targetEl && targetEl.dataset.nodeId && targetEl.dataset.nodeId !== node.id) {
            addEdge(node.id, targetEl.dataset.nodeId);
            state.connectFromId = null;
            syncControls();
          }
        };

        outPort.addEventListener('pointermove', onMove);
        outPort.addEventListener('pointerup', onUp);
        outPort.addEventListener('pointercancel', onUp);
      });

      return el;
    }

    function addNode(tool, title, x, y, note = '') {
      showError('');
      let nx = x;
      let ny = y;
      if (!Number.isFinite(nx) || !Number.isFinite(ny)) {
        const count = state.nodes.length;
        nx = 48 + (count % 4) * 225;
        ny = 56 + Math.floor(count / 4) * 100;
      }
      const node = {
        id: nextId(),
        tool,
        title: title || tool,
        x: Math.round(nx),
        y: Math.round(ny),
        note: note || '',
      };
      state.nodes.push(node);
      const el = createNodeElement(node);
      nodeEls.set(node.id, el);
      nodeLayer.append(el);
      state.selectedNodeId = node.id;
      state.selectedEdge = null;
      syncControls();
      renderEdges();
      return node;
    }

    function addEdge(fromId, toId) {
      if (!fromId || !toId || fromId === toId) return;
      const exists = state.edges.some((e) => e.from === fromId && e.to === toId);
      if (exists) return;
      state.edges.push({ from: fromId, to: toId });
      state.selectedEdge = { from: fromId, to: toId };
      state.selectedNodeId = null;
      syncControls();
      renderEdges();
    }

    function deleteSelected() {
      showError('');
      if (state.selectedNodeId) {
        const removeId = state.selectedNodeId;
        state.nodes = state.nodes.filter((n) => n.id !== removeId);
        state.edges = state.edges.filter((e) => e.from !== removeId && e.to !== removeId);
        const el = nodeEls.get(removeId);
        if (el) el.remove();
        nodeEls.delete(removeId);
        if (state.connectFromId === removeId) state.connectFromId = null;
        state.selectedNodeId = null;
      } else if (state.selectedEdge) {
        const { from, to } = state.selectedEdge;
        state.edges = state.edges.filter((e) => !(e.from === from && e.to === to));
        state.selectedEdge = null;
      }
      syncControls();
      renderEdges();
    }

    function clearCanvas() {
      state.nodes = [];
      state.edges = [];
      state.selectedNodeId = null;
      state.selectedEdge = null;
      state.connectFromId = null;
      nodeEls.forEach((el) => el.remove());
      nodeEls.clear();
      state.panX = 0;
      state.panY = 0;
      state.scale = 1;
      showError('');
      syncControls();
      renderEdges();
    }

    function fitView() {
      if (!state.nodes.length) {
        state.panX = 0;
        state.panY = 0;
        state.scale = 1;
        applyTransform();
        return;
      }
      let minX = Infinity;
      let minY = Infinity;
      let maxX = -Infinity;
      let maxY = -Infinity;
      state.nodes.forEach((n) => {
        minX = Math.min(minX, n.x);
        minY = Math.min(minY, n.y);
        maxX = Math.max(maxX, n.x + NODE_W);
        maxY = Math.max(maxY, n.y + nodeHeight(n));
      });
      const rect = canvasWrap.getBoundingClientRect();
      const vw = Math.max(320, rect.width || canvasWrap.clientWidth || 800);
      const vh = Math.max(240, rect.height || canvasWrap.clientHeight || 440);
      const pad = 44;
      const bw = Math.max(100, maxX - minX);
      const bh = Math.max(60, maxY - minY);
      const scale = Math.min(1.15, Math.max(MIN_SCALE, Math.min((vw - pad * 2) / bw, (vh - pad * 2) / bh)));
      state.scale = Number(scale.toFixed(3));
      state.panX = Math.round((vw - bw * state.scale) / 2 - minX * state.scale);
      state.panY = Math.round((vh - bh * state.scale) / 2 - minY * state.scale);
      applyTransform();
    }

    function loadDefaultTemplate() {
      clearCanvas();
      const cols = 4;
      const prevIds = [];
      (bootstrap.scTemplate || []).forEach((item, index) => {
        const col = index % cols;
        const row = Math.floor(index / cols);
        const x = 40 + col * 225;
        const y = 44 + row * 96;
        const created = addNode(item.tool, item.title, x, y, '');
        if (prevIds.length) {
          addEdge(prevIds[prevIds.length - 1], created.id);
        }
        prevIds.push(created.id);
      });
      state.selectedNodeId = null;
      state.selectedEdge = null;
      syncControls();
      fitView();
    }

    // Build category tabs ("全部" selected by default) & component library cards.
    const categories = ['全部', ...(bootstrap.categories || [])];
    categories.forEach((cat, idx) => {
      const value = idx === 0 ? 'all' : cat;
      const btn = createEl('button', 'sc-mindmap-cat-btn', cat);
      btn.type = 'button';
      btn.dataset.category = value;
      btn.setAttribute('aria-pressed', String(value === 'all'));
      btn.addEventListener('click', () => {
        state.activeCategory = value;
        categoriesBox.querySelectorAll('.sc-mindmap-cat-btn').forEach((b) => {
          b.setAttribute('aria-pressed', String(b.dataset.category === value));
        });
        paletteGrid.querySelectorAll('.sc-mindmap-palette-item').forEach((card) => {
          card.hidden = value !== 'all' && card.dataset.category !== value;
        });
      });
      categoriesBox.append(btn);
    });

    (bootstrap.catalog || []).forEach((tool) => {
      const card = createEl('button', 'sc-mindmap-palette-item', tool.title);
      card.type = 'button';
      card.draggable = true;
      card.dataset.mindmapTool = tool.id;
      card.dataset.title = tool.title;
      card.dataset.category = tool.category;
      card.setAttribute('data-help', `拖拽到上方画布，或点击添加「${tool.title}」`);
      card.addEventListener('dragstart', (e) => {
        if (e.dataTransfer) {
          e.dataTransfer.effectAllowed = 'copy';
          e.dataTransfer.setData('text/plain', JSON.stringify({ tool: tool.id, title: tool.title }));
        }
      });
      card.addEventListener('click', () => {
        addNode(tool.id, tool.title);
      });
      paletteGrid.append(card);
    });

    // Canvas drag-and-drop dropzone.
    canvasWrap.addEventListener('dragover', (e) => {
      e.preventDefault();
      if (e.dataTransfer) e.dataTransfer.dropEffect = 'copy';
      canvasWrap.classList.add('is-drop-target');
    });
    canvasWrap.addEventListener('dragleave', (e) => {
      if (!canvasWrap.contains(e.relatedTarget)) {
        canvasWrap.classList.remove('is-drop-target');
      }
    });
    canvasWrap.addEventListener('drop', (e) => {
      e.preventDefault();
      canvasWrap.classList.remove('is-drop-target');
      const raw = e.dataTransfer ? e.dataTransfer.getData('text/plain') : '';
      if (!raw) return;
      let payload = null;
      try {
        payload = JSON.parse(raw);
      } catch (_err) {
        return;
      }
      if (!payload || !payload.tool) return;
      const pos = clientToCanvas(e.clientX, e.clientY);
      addNode(payload.tool, payload.title || payload.tool, pos.x - NODE_W / 2, pos.y - NODE_H / 2);
    });

    // Canvas background pan & deselect.
    canvasWrap.addEventListener('pointerdown', (e) => {
      if (e.target.closest('.sc-mindmap-node') || e.target.closest('.sc-mindmap-edge-hit')) return;
      state.selectedNodeId = null;
      state.selectedEdge = null;
      if (!state.connectMode) state.connectFromId = null;
      syncControls();
      renderEdges();

      const startX = e.clientX;
      const startY = e.clientY;
      const origPanX = state.panX;
      const origPanY = state.panY;
      canvasWrap.setPointerCapture(e.pointerId);

      const onMove = (moveEvent) => {
        state.panX = origPanX + (moveEvent.clientX - startX);
        state.panY = origPanY + (moveEvent.clientY - startY);
        applyTransform();
      };
      const onUp = () => {
        canvasWrap.removeEventListener('pointermove', onMove);
        canvasWrap.removeEventListener('pointerup', onUp);
        canvasWrap.removeEventListener('pointercancel', onUp);
      };
      canvasWrap.addEventListener('pointermove', onMove);
      canvasWrap.addEventListener('pointerup', onUp);
      canvasWrap.addEventListener('pointercancel', onUp);
    });

    canvasWrap.addEventListener(
      'wheel',
      (e) => {
        e.preventDefault();
        const factor = e.deltaY < 0 ? 1.08 : 0.92;
        const nextScale = Math.min(MAX_SCALE, Math.max(MIN_SCALE, state.scale * factor));
        const rect = canvasWrap.getBoundingClientRect();
        const mx = e.clientX - rect.left;
        const my = e.clientY - rect.top;
        state.panX = mx - ((mx - state.panX) * nextScale) / state.scale;
        state.panY = my - ((my - state.panY) * nextScale) / state.scale;
        state.scale = Number(nextScale.toFixed(3));
        applyTransform();
      },
      { passive: false },
    );

    noteInput.addEventListener('input', () => {
      const node = state.nodes.find((n) => n.id === state.selectedNodeId);
      if (!node) return;
      node.note = noteInput.value;
      const el = nodeEls.get(node.id);
      if (el) {
        const noteEl = el.querySelector('.sc-mindmap-node-note');
        const trimmed = node.note.trim();
        noteEl.textContent = trimmed;
        noteEl.hidden = !trimmed;
      }
      renderEdges();
    });

    connectBtn.addEventListener('click', () => {
      state.connectMode = !state.connectMode;
      state.connectFromId = null;
      syncControls();
    });

    deleteBtn.addEventListener('click', deleteSelected);
    fitBtn.addEventListener('click', fitView);
    templateBtn.addEventListener('click', loadDefaultTemplate);
    clearBtn.addEventListener('click', clearCanvas);

    previewBtn.addEventListener('click', () => {
      showError('');
      fitView();
      const png = renderMindmapPng(state);
      previewImg.src = png;
      previewDownload.href = png;
      previewBackdrop.hidden = false;
    });

    previewClose.addEventListener('click', () => {
      previewBackdrop.hidden = true;
    });
    previewBackdrop.addEventListener('click', (e) => {
      if (e.target === previewBackdrop) previewBackdrop.hidden = true;
    });

    backBtn.addEventListener('click', () => {
      if (window.Shiny) {
        Shiny.setInputValue('sc_mindmap_back', Date.now(), { priority: 'event' });
      }
    });

    function submitGraph(eventId) {
      showError('');
      fitView();
      const png = renderMindmapPng(state);
      const graph = {
        nodes: state.nodes.map((n) => ({
          id: n.id,
          tool: n.tool,
          title: n.title,
          x: n.x,
          y: n.y,
          note: n.note || '',
        })),
        edges: state.edges.map((e) => ({ from: e.from, to: e.to })),
      };
      if (window.Shiny) {
        Shiny.setInputValue(
          eventId,
          { graph, png, nonce: Date.now() },
          { priority: 'event' },
        );
      }
    }
    confirmBtn.addEventListener('click', () => submitGraph('sc_mindmap_submit'));
    shell.querySelector('#sc_mindmap_save').addEventListener('click', () => submitGraph('sc_mindmap_save_draft'));

    shell.addEventListener('keydown', (e) => {
      if (e.key === 'Escape') {
        if (!previewBackdrop.hidden) {
          previewBackdrop.hidden = true;
          return;
        }
        state.connectMode = false;
        state.connectFromId = null;
        syncControls();
        return;
      }
      if ((e.key === 'Delete' || e.key === 'Backspace') && !e.target.closest('input, textarea')) {
        if (state.selectedNodeId || state.selectedEdge) {
          e.preventDefault();
          deleteSelected();
        }
      }
    });

    shell._mindmapError = showError;
    if (bootstrap.graph) {
      state.nodes = bootstrap.graph.nodes || [];
      state.edges = bootstrap.graph.edges || [];
      state.seq = state.nodes.length + 100;
      state.nodes.forEach(node => {
        const el = createNodeElement(node);
        nodeEls.set(node.id, el);
        nodeLayer.append(el);
      });
      renderEdges();
    }
    syncControls();
    renderEdges();
  }

  function hydrate() {
    document.querySelectorAll('.sc-mindmap-shell').forEach(mountMindmap);
  }

  document.addEventListener('DOMContentLoaded', () => {
    if (window.Shiny) {
      Shiny.addCustomMessageHandler('sc-mindmap-error', (payload) => {
        const msg = payload && payload.message ? String(payload.message) : '流程校验失败。';
        document.querySelectorAll('.sc-mindmap-shell').forEach((shell) => {
          if (typeof shell._mindmapError === 'function') shell._mindmapError(msg);
        });
      });
    }
    hydrate();
    new MutationObserver(hydrate).observe(document.body, { childList: true, subtree: true });
  });
})();
