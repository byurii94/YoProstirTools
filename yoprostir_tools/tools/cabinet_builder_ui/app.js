const MAX_PART_LEN = 2760.0;
const STANDARD_SEAM_GAP = 3.0;
const SYNC_DEBOUNCE_MS = 150;
let syncTimer = null;

// Єдиний безпечний парсер чисел (підтримує кому «,», пробіли та порожні поля)
function parseNum(val, fallback = 0) {
  if (val === null || val === undefined) return fallback;
  const s = String(val).trim().replace(',', '.');
  if (s === '') return fallback;
  const n = parseFloat(s);
  return Number.isFinite(n) ? n : fallback;
}

// Універсальний степер для будь-якого <input type="number"> всередині .dr-edge-step
function stepNumEl(btn, delta, minVal, maxVal) {
  const wrap = btn && btn.parentElement;
  const inp = wrap ? wrap.querySelector('input[type="number"]') : null;
  if (!inp || inp.disabled) return;
  const cur = parseNum(inp.value, 0);
  let next = Math.round((cur + delta) * 100) / 100;
  if (minVal !== null && minVal !== undefined && next < minVal) next = minVal;
  if (maxVal !== null && maxVal !== undefined && next > maxVal) next = maxVal;
  inp.value = next;
  inp.dispatchEvent(new Event(inp.getAttribute('onchange') ? 'change' : 'input', { bubbles: true }));
}

function stepWrapHtml(inputHtml, step = 0.5, minVal = 0, maxVal = null, disabled = false) {
  const minArg = (minVal === null || minVal === undefined) ? 'null' : String(minVal);
  const maxArg = (maxVal === null || maxVal === undefined) ? 'null' : String(maxVal);
  const dis = disabled ? ' disabled' : '';
  const unit = step === 1 ? ' шт' : ' мм';
  return `<div class="dr-edge-step"><button type="button"${dis} onclick="stepNumEl(this, -${step}, ${minArg}, ${maxArg})" title="−${step}${unit}">−</button>${inputHtml}<button type="button"${dis} onclick="stepNumEl(this, ${step}, ${minArg}, ${maxArg})" title="+${step}${unit}">+</button></div>`;
}

const EDGE_BOX_LEGEND_HTML = '<div class="dr-edge-legend"><span><i class="dr-edge-swatch on"></i>накл.</span><span><i class="dr-edge-swatch off"></i>вкл.</span></div>';

function renderEdgeBoxHtml({ top, left, centerTitle, centerSub = '', right, bottom, isFrame = false, attrs = {} }) {
  const attrStr = key => (attrs[key] ? ` ${attrs[key]}` : '');
  return `
    <div class="dr-edge-box${isFrame ? ' is-frame' : ''}">
      <div class="dr-edge-top"${attrStr('top')}>${top}</div>
      <div class="dr-edge-left"${attrStr('left')}>${left}</div>
      <div class="dr-edge-center">
        <b>${centerTitle}</b>
        ${centerSub}
      </div>
      <div class="dr-edge-right"${attrStr('right')}>${right}</div>
      <div class="dr-edge-bottom"${attrStr('bottom')}>${bottom}</div>
    </div>
  `;
}

const DRAWER_BRANDS = {
  blum_tandem: {
    label: 'Blum Tandem',
    shortLabel: 'Blum Tandem',
    sklDiff: 10,
    widthMode: 'tandem',      // SKW = LW - 49
    bottomDrop: 12,
    facadeBotToBottom: true,
    facadeBotOff: 27.5,
    facadeTopOff: 27.5,
    ovGapBlumotion: 2.5,
    ovGapTipOn: 3.5,
    supportsHdfGroove: false
  },
  muller_telescopic: {
    label: 'Muller телескопічні',
    shortLabel: 'Muller телескоп.',
    sklDiff: 0,
    widthMode: 'side_13',     // box_w = LW - 26, SKW = box_w - 2 * box_dsp_t
    bottomDrop: 1,
    facadeBotToBottom: false,
    facadeBotOff: 10.0,
    facadeTopOff: 10.0,
    ovGapBlumotion: 2.5,
    ovGapTipOn: 6.0,
    supportsHdfGroove: true
  }
};

function getDrawerBrandCfg() {
  const dm = state.drawer_mod;
  return DRAWER_BRANDS[dm && dm.brand] || DRAWER_BRANDS.blum_tandem;
}

// ---------------------------------------------------------------
// СПІЛЬНЕ ПРАВИЛО ПІДСВІЧУВАННЯ РЕДАГОВАНОГО ЕЛЕМЕНТА У ВЬЮПОРТІ
// ---------------------------------------------------------------
let currentHighlightTag = '';
let conflictBackZone = null;

function setViewportHighlight(tag) {
  const cleanTag = tag || '';
  if (currentHighlightTag === cleanTag) return;
  currentHighlightTag = cleanTag;
  if (window.sketchup && typeof window.sketchup.highlight_part === 'function') {
    window.sketchup.highlight_part(cleanTag);
  }
}

function getHighlightTagFromTarget(target) {
  if (!target || typeof target.closest !== 'function') return '';
  const el = target.closest('[data-highlight]');
  return el ? (el.getAttribute('data-highlight') || '') : '';
}

document.addEventListener('focusin', function(e) {
  const tag = getHighlightTagFromTarget(e.target);
  if (tag) setViewportHighlight(tag);
});

document.addEventListener('focusout', function(e) {
  const nextTag = getHighlightTagFromTarget(e.relatedTarget);
  setViewportHighlight(nextTag);
});

document.addEventListener('mouseover', function(e) {
  const activeEl = document.activeElement;
  if (activeEl && ['INPUT', 'SELECT', 'TEXTAREA'].includes(activeEl.tagName)) {
    const focusedTag = getHighlightTagFromTarget(activeEl);
    if (focusedTag) return;
  }
  const tag = getHighlightTagFromTarget(e.target);
  setViewportHighlight(tag);
});

document.addEventListener('mouseleave', function() {
  const activeEl = document.activeElement;
  if (activeEl && ['INPUT', 'SELECT', 'TEXTAREA'].includes(activeEl.tagName)) {
    const focusedTag = getHighlightTagFromTarget(activeEl);
    if (focusedTag) return;
  }
  setViewportHighlight('');
});

document.addEventListener('keydown', function(e) {
  if (e.key === 'Escape' || e.keyCode === 27) {
    const modal = document.getElementById('conflict_modal_backdrop');
    if (modal && !modal.classList.contains('hidden')) {
      e.preventDefault();
      closeConflictModal();
      return;
    }
    e.preventDefault();
    setViewportHighlight('');
    sketchup.exit_tool();
  }
});

// ---------------------------------------------------------------
// МОДАЛЬНЕ ПОПЕРЕДЖЕННЯ ПРИ КОНФЛІКТІ ФАСАДІВ ІЗ ЗАДНЬОЮ СТІНКОЮ
// ---------------------------------------------------------------
function checkZoneFacadeBackConflict(zone) {
  return null;
}

function triggerFacadeBackConflictWarning(zone) {
  const msg = checkZoneFacadeBackConflict(zone);
  if (!msg) return;

  conflictBackZone = zone;
  setViewportHighlight(`back_${zone}`);

  const textEl = document.getElementById('conflict_modal_text');
  if (textEl) textEl.textContent = msg;

  const modal = document.getElementById('conflict_modal_backdrop');
  if (modal) modal.classList.remove('hidden');
}

function closeConflictModal() {
  const modal = document.getElementById('conflict_modal_backdrop');
  if (modal) modal.classList.add('hidden');
  setViewportHighlight('');
}

function goToCarcassFromConflict() {
  const targetZone = conflictBackZone || 'main';
  closeConflictModal();
  const carcassTab = document.getElementById('tab_carcass');
  switchMainTab('carcass', carcassTab);
  if (state.entresol_on) {
    state.active_carcass_zone = targetZone;
    const czTabs = document.getElementById('carcass_zone_tabs');
    if (czTabs) {
      Array.from(czTabs.children).forEach(t => {
        t.classList.toggle('active', t.getAttribute('data-zone') === targetZone);
      });
    }
    renderCarcassZone();
  }
  setViewportHighlight(`back_${targetZone}`);
}

function makeDefaultCarcassZone() {
  return {
    bottom_type: 'inset',
    bottom_left_joint: 'inset',
    bottom_right_joint: 'inset',
    bottom_joints_linked: true,
    bottom_inset_depth: 0,
    bottom_stretchers: false,
    bottom_stretcher_orient: 'horiz',
    bottom_stretcher_w: 70,
    bottom_stretcher_front: true,
    bottom_stretcher_back: true,
    bottom_stretcher_front_recess: 1,
    bottom_stretcher_back_recess: 0,
    top_type: 'inset',
    top_left_joint: 'inset',
    top_right_joint: 'inset',
    top_joints_linked: true,
    top_inset_depth: 0,
    top_stretchers: false,
    top_stretcher_orient: 'horiz',
    stretcher_w: 70,
    top_stretcher_front: true,
    top_stretcher_back: true,
    top_stretcher_front_recess: 1,
    top_stretcher_back_recess: 0
  };
}

function makeDefaultBackConfig() {
  return {
    mode: 'hdf_overlay',
    groove_setback: 15,
    hdf_slats_on: false,
    dsp_inset_depth: 0,
    slat_count: 2,
    slat_height: 100,
    slat_raw_gaps: ['', '', ''],
    split_h: false,
    rebate_left: true,
    rebate_right: true,
    rebate_top: true,
    rebate_bottom: true,
    dsp_over_left: false,
    dsp_over_right: false,
    dsp_over_top: false,
    dsp_over_bottom: false,
    dsp_over_left_ext: 0,
    dsp_over_right_ext: 0,
    dsp_over_top_ext: 0,
    dsp_over_bottom_ext: 0
  };
}

function makeDefaultFacadeConfig() {
  return {
    enabled: false,
    split_by_sections: false,
    inset_depth: 0,
    over_left: true,
    over_right: true,
    over_top: true,
    over_bottom: true,
    direction: 'Width',
    thickness: 18,
    num_facades: 2,
    gap_between: 3,
    gap_divider: 3,
    gap_left: 1.5,
    gap_right: 1.5,
    gap_top: 1.5,
    gap_bottom: 1.5,
    fixed_sizes: [null, null],
    custom_names: ['', ''],
    col_splits: [
      { count: 1, gap: 3, fixed_sizes: [null], custom_names: [''] },
      { count: 1, gap: 3, fixed_sizes: [null], custom_names: [''] }
    ]
  };
}

function deepClone(obj) {
  return JSON.parse(JSON.stringify(obj));
}

function makeDefaultSectionDrawer(activeByDefault) {
  return {
    enabled: !!activeByDefault,
    z_start: 0,
    z_top: 800,
    full_height: true,
    has_left: false,
    has_right: false,
    has_top: false,
    has_bottom: false,
    side_left_t: 18,
    side_right_t: 18,
    front_recess: 100,
    num_drawers: 1,
    opening_system: 'handle',
    gap_between: 30,
    gap_top: 30,
    gap_bottom: 3,
    nl_mode: 'auto',
    box_side_h: null,
    fixed_sizes: [null]
  };
}

function makeDefaultSectionShelf(num) {
  return {
    num_items: num,
    raw_gaps: new Array(num + 1).fill(''),
    rib_enabled: new Array(num).fill(true),
    rib_pos: new Array(num).fill('bottom'),
    tipon_enabled: new Array(num).fill(false),
    tipon_gaps: new Array(num).fill(3.5),
    below_num_items: 0,
    below_raw_gaps: [''],
    below_rib_enabled: [],
    below_rib_pos: [],
    below_tipon_enabled: [],
    below_tipon_gaps: []
  };
}

const state = {
  active_carcass_zone: 'main',
  active_divider_zone: 'main',
  copy_main_to_ent: false,
  carcass_main: makeDefaultCarcassZone(),
  carcass_ent: makeDefaultCarcassZone(),
  back_main: makeDefaultBackConfig(),
  back_ent: makeDefaultBackConfig(),
  side_left_on: false,
  side_left_base: 'floor',
  side_right_on: false,
  side_right_base: 'floor',
  plinth_on: false,
  plinth_mode: 'under',
  entresol_on: false,
  entresol_align: 'front',
  div_main: 0,
  div_entresol: 0,
  div_main_widths: ['', '', ''],
  div_ent_widths: ['', '', ''],
  div_main_offsets: [],
  div_ent_offsets: [],
  div_main_seams: [],
  div_ent_seams: [],
  active_drawer_sec: 0,
  active_shelf_zone: 'main',
  active_shelf_sec: 0,
  active_facade_zone: 'main',
  drawer_mod: {
    enabled: false,
    brand: 'blum_tandem',
    drawer_mount: 'inset',
    ov_inset_depth: 0,
    ov_over_left: true,
    ov_over_right: true,
    ov_over_top: true,
    ov_over_bottom: true,
    overlay_system: 'blumotion',
    ov_gap_left: 1.5,
    ov_gap_right: 1.5,
    ov_gap_top: 1.5,
    ov_gap_bottom: 1.5,
    box_dsp_t: 18,
    bottom_mode: 'dsp_inset',
    bottom_t: 18,
    hdf_groove_setback: 15,
    facade_t: 18,
    side_gap_lr: 3,
    sections: [
      makeDefaultSectionDrawer(true),
      makeDefaultSectionDrawer(false),
      makeDefaultSectionDrawer(false),
      makeDefaultSectionDrawer(false)
    ]
  },
  shelves_main: {
    enabled: false,
    thickness: 18,
    recess_enabled: true,
    recess_mm: 20,
    rib_enabled: false,
    rib_default_pos: 'bottom',
    rib_height: 70,
    rib_thickness: 18,
    sections: [
      makeDefaultSectionShelf(3),
      makeDefaultSectionShelf(3),
      makeDefaultSectionShelf(3)
    ]
  },
  shelves_ent: {
    enabled: false,
    thickness: 18,
    recess_enabled: true,
    recess_mm: 20,
    rib_enabled: false,
    rib_default_pos: 'bottom',
    rib_height: 70,
    rib_thickness: 18,
    sections: [
      makeDefaultSectionShelf(1),
      makeDefaultSectionShelf(1),
      makeDefaultSectionShelf(1)
    ]
  },
  facades_main: makeDefaultFacadeConfig(),
  facades_ent: makeDefaultFacadeConfig()
};

function applyCopyMainToEnt() {
  state.carcass_ent = deepClone(state.carcass_main);
  state.back_ent    = deepClone(state.back_main);
}

function maybeMirrorMainToEnt(editedZone) {
  if (!state.entresol_on || !state.copy_main_to_ent) return;
  if (editedZone === 'main') {
    applyCopyMainToEnt();
  } else if (editedZone === 'ent') {
    state.copy_main_to_ent = false;
    const chk = document.getElementById('copy_main_to_ent_chk');
    if (chk) chk.checked = false;
  }
}

function toggleCopyMainToEnt(checked) {
  state.copy_main_to_ent = !!checked;
  if (state.copy_main_to_ent) {
    applyCopyMainToEnt();
    enforcePartLimits();
  }
  renderCarcassZone();
  renderDividerSections();
  renderDrawerModule();
  renderShelfZone();
  sync();
}

function switchMainTab(tabId, el) {
  setViewportHighlight('');
  document.querySelectorAll('#nav_tabs .nav-tab').forEach(t => t.classList.remove('active'));
  if (el) el.classList.add('active');
  document.querySelectorAll('.workspace .tab-pane').forEach(p => p.classList.remove('active'));
  const pane = document.getElementById('pane_' + tabId);
  if (pane) pane.classList.add('active');
  if (typeof refreshDrawerStickyBar === 'function') refreshDrawerStickyBar();
}

function switchCarcassZone(zone, el) {
  state.active_carcass_zone = zone;
  if (el && el.parentElement) {
    Array.from(el.parentElement.children).forEach(t => t.classList.remove('active'));
    el.classList.add('active');
  }
  renderCarcassZone();
}

function switchDividerZone(zone, el) {
  state.active_divider_zone = zone;
  if (el && el.parentElement) {
    Array.from(el.parentElement.children).forEach(t => t.classList.remove('active'));
    el.classList.add('active');
  }
  updateVisibility();
}

function setEntresolDepth(val) {
  const input = document.getElementById('entresol_d');
  if (input) input.value = val;
  onEntresolDepthChange();
}

function onEntresolDepthChange() {
  const input = document.getElementById('entresol_d');
  if (input && parseFloat(input.value) > MAX_PART_LEN) {
    input.value = MAX_PART_LEN;
  }
  renderDrawerModule();
  sync();
}

function setEntresolAlign(alignVal, btn) {
  state.entresol_align = alignVal;
  if (btn && btn.parentElement) {
    Array.from(btn.parentElement.children).forEach(b => b.classList.remove('active'));
    btn.classList.add('active');
  }
  renderDrawerModule();
  sync();
}

function togglePlinthSide(side, checked) {
  const inp = document.getElementById(`plinth_${side}_recess`);
  if (inp) inp.disabled = !checked;
  const btn = document.getElementById(`plinth_btn_${side}`);
  if (btn) btn.classList.toggle('is-on', !!checked);
  const stepBox = document.getElementById(`plinth_step_${side}`);
  if (stepBox) {
    stepBox.querySelectorAll('button').forEach(b => { b.disabled = !checked; });
  }
  sync();
}

function togglePlinthSideBtn(side) {
  const chk = document.getElementById(`plinth_${side}_on`);
  if (!chk) return;
  chk.checked = !chk.checked;
  togglePlinthSide(side, chk.checked);
}

function stepPlinthRecess(side, delta) {
  const inp = document.getElementById(`plinth_${side}_recess`);
  if (!inp || inp.disabled) return;
  const cur = parseFloat(inp.value) || 0;
  let next = Math.round((cur + delta) * 10) / 10;
  if (next < 0) next = 0;
  inp.value = next;
  sync();
}

function setSidePanelOn(side, isOn, btn) {
  if (btn && btn.disabled) return;
  if (side === 'left') {
    state.side_left_on = !!isOn;
  } else {
    state.side_right_on = !!isOn;
  }
  if (btn && btn.parentElement) {
    Array.from(btn.parentElement.children).forEach(b => b.classList.remove('active'));
    btn.classList.add('active');
  }
  updateVisibility();
  renderDividerSections();
  renderDrawerModule();
  renderShelfZone();
  renderFacadeZone();
  sync();
}

function setSidePanelW(side, val) {
  const inp = document.getElementById(`side_${side}_w`);
  if (inp) inp.value = val;
  sync();
}

function setSidePanelBase(side, baseVal, btn) {
  if (side === 'left') {
    state.side_left_base = baseVal;
  } else {
    state.side_right_base = baseVal;
  }
  if (btn && btn.parentElement) {
    Array.from(btn.parentElement.children).forEach(b => b.classList.remove('active'));
    btn.classList.add('active');
  }
  sync();
}

function toggleSideLShape(side, checked) {
  const row = document.getElementById(`side_${side}_strip_row`);
  if (row) row.classList.toggle('hidden', !checked);
  renderDividerSections();
  renderDrawerModule();
  renderShelfZone();
  renderFacadeZone();
  sync();
}

function onSideStripWidthChange() {
  renderDividerSections();
  renderDrawerModule();
  renderShelfZone();
  renderFacadeZone();
  sync();
}

function getSideStripDeductionJS(side) {
  const on = side === 'left' ? state.side_left_on : state.side_right_on;
  const chk = document.getElementById(`side_${side}_l_shape`);
  if (!on || !chk || !chk.checked) return 0;
  const inp = document.getElementById(`side_${side}_strip_w`);
  const val = inp ? parseFloat(inp.value) : 70;
  return (!isNaN(val) && val > 0) ? val : 70;
}

// ---------------------------------------------------------------
// РОЗРАХУНОК ВИСТУПІВ ЗАДНЬОЇ СТІНКИ ДСП / ПЕРЕМИЧОК У МЕЖАХ ГАБАРИТУ
// ---------------------------------------------------------------
function getBackVerticalOffsetsJS() {
  const bm = state.back_main;
  const be = state.back_ent;
  const mainIsDsp = (bm && (bm.mode === 'dsp' || bm.mode === 'dsp_slats'));
  const entIsDsp  = (state.entresol_on && be && (be.mode === 'dsp' || be.mode === 'dsp_slats'));

  const extBot = (mainIsDsp && bm.dsp_over_bottom) ? Math.max(0, parseFloat(bm.dsp_over_bottom_ext) || 0) : 0;
  let extTopMain = 0;
  let extTopEnt  = 0;

  if (state.entresol_on) {
    extTopEnt = (entIsDsp && be.dsp_over_top) ? Math.max(0, parseFloat(be.dsp_over_top_ext) || 0) : 0;
  } else {
    extTopMain = (mainIsDsp && bm.dsp_over_top) ? Math.max(0, parseFloat(bm.dsp_over_top_ext) || 0) : 0;
  }

  return { extBot, extTopMain, extTopEnt };
}

function getZoneEffectiveHeightJS(zone) {
  const t = parseFloat(document.getElementById('thickness').value) || 18;
  const ph = state.plinth_on ? (parseFloat(document.getElementById('plinth_h').value) || 0) : 0;
  const vOff = getBackVerticalOffsetsJS();

  if (zone === 'ent') {
    const rawEh = parseFloat(document.getElementById('entresol_h').value) || 500;
    return Math.max(2 * t + 20, rawEh - vOff.extTopEnt);
  }
  const rawH = parseFloat(document.getElementById('h').value) || 2100;
  return Math.max(2 * t + 20, rawH - ph - vOff.extBot - vOff.extTopMain);
}

function getBackSlatSpanHJS(zone) {
  const bCfg = zone === 'ent' ? state.back_ent : state.back_main;
  const cCfg = zone === 'ent' ? state.carcass_ent : state.carcass_main;
  const t = parseFloat(document.getElementById('thickness').value) || 18;
  const zoneH = getZoneEffectiveHeightJS(zone);
  const isHdfSlats = (bCfg.mode === 'hdf_groove' && !!bCfg.hdf_slats_on);
  if (bCfg.mode !== 'dsp_slats' && !isHdfSlats) return Math.max(0, zoneH);

  const hasBot = cCfg.bottom_type !== 'none';
  const hasTop = cCfg.top_type !== 'none';
  const botHasInset = hasBot && (cCfg.bottom_left_joint === 'inset' || cCfg.bottom_right_joint === 'inset');
  const topHasInset = hasTop && (cCfg.top_left_joint === 'inset' || cCfg.top_right_joint === 'inset');
  const botIn = botHasInset ? (parseFloat(cCfg.bottom_inset_depth) || 0) : 0;
  const topIn = topHasInset ? (parseFloat(cCfg.top_inset_depth) || 0) : 0;

  if (isHdfSlats) {
    const subBot = hasBot ? t : 0;
    const subTop = hasTop ? t : 0;
    return Math.max(0, zoneH - botIn - topIn - subBot - subTop);
  }

  const subBot = !hasBot ? 0 : (bCfg.dsp_over_bottom ? 0 : t);
  const subTop = !hasTop ? 0 : (bCfg.dsp_over_top ? 0 : t);
  const extB = bCfg.dsp_over_bottom ? Math.max(0, parseFloat(bCfg.dsp_over_bottom_ext) || 0) : 0;
  const extT = bCfg.dsp_over_top ? Math.max(0, parseFloat(bCfg.dsp_over_top_ext) || 0) : 0;

  return Math.max(0, zoneH - botIn - topIn - subBot - subTop + extB + extT);
}

function refreshBackSlatBadges(zone) {
  const bCfg = zone === 'ent' ? state.back_ent : state.back_main;
  const el = document.getElementById('back_zone_block');
  if (!el) return;
  const isHdfSlats = (bCfg.mode === 'hdf_groove' && !!bCfg.hdf_slats_on);
  const spanH = getBackSlatSpanHJS(zone);
  const scount = Math.max(1, Math.min(20, parseInt(bCfg.slat_count, 10) || 2));
  const sh = Math.max(20, parseFloat(bCfg.slat_height) || 100);
  const allowNegBot = isHdfSlats ? false : !!bCfg.dsp_over_bottom;
  const allowNegTop = isHdfSlats ? false : !!bCfg.dsp_over_top;
  const calc = computeShelfGapsJS(spanH, scount, sh, bCfg.slat_raw_gaps, allowNegBot, allowNegTop);
  const badges = el.querySelectorAll('.gap-badge');
  calc.gaps.forEach((g, idx) => {
    if (badges[idx]) badges[idx].textContent = g + ' мм';
  });
  const errEl = el.querySelector('.err-msg');
  if (errEl) {
    errEl.textContent = calc.err || '';
    errEl.style.display = calc.err ? 'block' : 'none';
  }
  const spanInfoEl = document.getElementById('back_slat_span_info');
  if (spanInfoEl) {
    spanInfoEl.textContent = `Просвіт: ${Math.round(spanH)} мм`;
  }
}

function buildBackZoneHTML(zone) {
  const cfg = zone === 'ent' ? state.back_ent : state.back_main;
  const labelTitle = zone === 'ent' ? 'Задня стінка (антресоль)' : 'Задня стінка (основна шафа)';
  const hdfT = parseFloat(document.getElementById('hdf_thick').value) || 3;
  const boardT = parseFloat(document.getElementById('thickness').value) || 18;
  const isDsp = (cfg.mode === 'dsp' || cfg.mode === 'dsp_slats');
  const isSlats = (cfg.mode === 'dsp_slats');
  const isHdfSlats = (cfg.mode === 'hdf_groove' && !!cfg.hdf_slats_on);

  let html = `
    <div class="zebra-band zebra-white" id="back_zone_block" data-highlight="back_${zone}">
      <div class="row">
        <label>${labelTitle}</label>
        <div class="seg">
          <button class="${cfg.mode === 'none' ? 'active' : ''}" onclick="setBackMode('${zone}', 'none')">Без</button>
          <button class="${cfg.mode === 'hdf_overlay' ? 'active' : ''}" onclick="setBackMode('${zone}', 'hdf_overlay')">ХДФ накл.</button>
          <button class="${cfg.mode === 'hdf_inset' ? 'active' : ''}" onclick="setBackMode('${zone}', 'hdf_inset')">ХДФ чверть</button>
          <button class="${cfg.mode === 'hdf_groove' ? 'active' : ''}" onclick="setBackMode('${zone}', 'hdf_groove')">ХДФ паз</button>
          <button class="${cfg.mode === 'dsp' ? 'active' : ''}" onclick="setBackMode('${zone}', 'dsp')">ДСП</button>
          <button class="${cfg.mode === 'dsp_slats' ? 'active' : ''}" onclick="setBackMode('${zone}', 'dsp_slats')">Перемички</button>
        </div>
      </div>
  `;

  if (cfg.mode === 'hdf_groove') {
    const safeSb = Math.round((boardT + 3.2 - hdfT) * 10) / 10;
    html += `
      <div class="row" style="margin-top:6px;">
        <label>Глибина вкладання (від заднього торця, мм)</label>
        ${stepWrapHtml(`<input type="number" min="0" step="0.5" value="${cfg.groove_setback}" oninput="setBackGrooveSetback('${zone}', this.value)">`, 0.5, 0)}
      </div>
      <div class="row" style="margin-top:4px;">
        <label class="chk">
          <input type="checkbox" ${cfg.hdf_slats_on ? 'checked' : ''} onchange="setBackHdfSlats('${zone}', this.checked)">
          <span>Додати перемички підсилення (відступ пазу ${safeSb} мм)</span>
        </label>
      </div>
    `;
  }

  if (isDsp) {
    html += `
      <div class="row" style="margin-top:6px;">
        <label>Глибина вкладання (занурення площини від заднього торця, мм)</label>
        ${stepWrapHtml(`<input type="number" min="0" step="0.5" value="${cfg.dsp_inset_depth}" oninput="setBackDspInsetDepth('${zone}', this.value)">`, 0.5, 0)}
      </div>
    `;
  }

  if (cfg.mode === 'hdf_inset' || cfg.mode === 'hdf_groove') {
    let hint = '';
    if (cfg.mode === 'hdf_groove') {
      const sb = parseNum(cfg.groove_setback);
      const totalShort = Math.round((sb + hdfT) * 10) / 10;
      hint = `Сторони з пазом (відступ ${sb} мм; без галочки — деталь під ХДФ коротша на ${totalShort} мм):`;
    } else {
      hint = `Сторони в чверть (3.2 мм; без галочки — деталь коротша на ${hdfT} мм):`;
    }
    html += `
      <div id="back_rebate_hint" class="hint-edge-top">${hint}</div>
      ${renderEdgeBoxHtml({
        top: `<button type="button" class="dr-edge-toggle ${cfg.rebate_top ? 'is-on' : ''}" onclick="setBackFlag('${zone}', 'rebate_top', ${!cfg.rebate_top})">Кришка</button>`,
        left: `<button type="button" class="dr-edge-toggle ${cfg.rebate_left ? 'is-on' : ''}" onclick="setBackFlag('${zone}', 'rebate_left', ${!cfg.rebate_left})">Ліва</button>`,
        centerTitle: cfg.mode === 'hdf_groove' ? 'Паз ХДФ' : 'Чверть',
        right: `<button type="button" class="dr-edge-toggle ${cfg.rebate_right ? 'is-on' : ''}" onclick="setBackFlag('${zone}', 'rebate_right', ${!cfg.rebate_right})">Права</button>`,
        bottom: `<button type="button" class="dr-edge-toggle ${cfg.rebate_bottom ? 'is-on' : ''}" onclick="setBackFlag('${zone}', 'rebate_bottom', ${!cfg.rebate_bottom})">Дно</button>`
      })}
    `;
  }

  if (isDsp) {
    const dIn = parseNum(cfg.dsp_inset_depth);
    const totalShort = Math.round((dIn + boardT) * 10) / 10;
    const elemName = cfg.mode === 'dsp' ? 'задньою стінкою ДСП' : 'перемичкою';
    const hint = `Накладати на сторони (увімкнено — вкорочує деталь на ${totalShort} мм і перекриває ${elemName}; внизу — виступ за корпус, мм):`;
    const dspSideHtml = (flag, ext, name) => {
      const on = !!cfg[flag];
      const extVal = parseNum(cfg[ext]);
      return `
        <button type="button" class="dr-edge-toggle ${on ? 'is-on' : ''}" onclick="setBackFlag('${zone}', '${flag}', ${!on})">${name}</button>
        ${on ? `
          <div class="dr-edge-step">
            <button type="button" onclick="stepBackDspOverExt('${zone}', '${ext}', -0.5)" title="−0.5 мм">−</button>
            <input type="number" id="back_${zone}_${ext}" min="0" step="0.5" value="${extVal}" title="Виступ за корпус (мм)" oninput="setBackDspOverExt('${zone}', '${ext}', this.value)">
            <button type="button" onclick="stepBackDspOverExt('${zone}', '${ext}', 0.5)" title="+0.5 мм">+</button>
          </div>
        ` : ''}
      `;
    };
    html += `
      <div id="back_dsp_hint" class="hint-edge-top">${hint}</div>
      ${renderEdgeBoxHtml({
        top: dspSideHtml('dsp_over_top', 'dsp_over_top_ext', 'Кришка'),
        left: dspSideHtml('dsp_over_left', 'dsp_over_left_ext', 'Ліва'),
        centerTitle: cfg.mode === 'dsp' ? 'ДСП' : 'Планки',
        centerSub: EDGE_BOX_LEGEND_HTML,
        right: dspSideHtml('dsp_over_right', 'dsp_over_right_ext', 'Права'),
        bottom: dspSideHtml('dsp_over_bottom', 'dsp_over_bottom_ext', 'Дно')
      })}
    `;
  }

  if (isSlats || isHdfSlats) {
    const scount = Math.max(1, Math.min(20, parseInt(cfg.slat_count, 10) || 2));
    const sh = Math.max(20, parseFloat(cfg.slat_height) || 100);
    while (cfg.slat_raw_gaps.length < scount + 1) cfg.slat_raw_gaps.push('');
    cfg.slat_raw_gaps.length = scount + 1;
    const spanH = getBackSlatSpanHJS(zone);
    const allowNegBot = isHdfSlats ? false : !!cfg.dsp_over_bottom;
    const allowNegTop = isHdfSlats ? false : !!cfg.dsp_over_top;
    const calc = computeShelfGapsJS(spanH, scount, sh, cfg.slat_raw_gaps, allowNegBot, allowNegTop);

    html += `
      <div class="sub-panel">
        <div class="row">
          <label>${isHdfSlats ? 'Перемички підсилення: к-ть / висота (мм)' : 'Кількість / Висота перемички (мм)'}</label>
          <div style="display:flex; gap:8px; align-items:center;">
            ${stepWrapHtml(`<input type="number" min="1" max="20" step="1" value="${scount}" onchange="changeBackSlatCount('${zone}', this.value)">`, 1, 1, 20)}
            <input type="number" min="20" step="1" value="${sh}" style="width:68px;" oninput="setBackSlatHeight('${zone}', this.value)">
          </div>
        </div>
        <div class="sub-title" style="margin-top:6px;">
          <span>Проміжки по висоті (${(allowNegBot || allowNegTop) ? 'при накладанні доступний мінус' : 'min = 0 при вкладанні'})</span>
          <span id="back_slat_span_info" style="font-weight:500; color:#64748b;">Просвіт: ${Math.round(spanH)} мм</span>
        </div>
    `;
    for (let i = 0; i <= scount; i++) {
      const gLabel = i === 0 ? 'Від низу:' : (i === scount ? 'Від верху:' : `Між ${i} і ${i + 1}:`);
      const slatHl = i < scount ? `data-highlight="back_slat_${zone}_${i + 1}"` : '';
      html += `
        <div class="gap-row" ${slatHl}>
          <span style="font-size:12px;">${gLabel}</span>
          <input type="text" placeholder="Авто" value="${cfg.slat_raw_gaps[i] || ''}" oninput="updateBackSlatGap('${zone}', ${i}, this.value)">
          <span class="gap-badge">${calc.gaps[i]} мм</span>
        </div>
      `;
    }
    html += `<div class="err-msg" style="display:${calc.err ? 'block' : 'none'};">${calc.err || ''}</div></div>`;
  }

  if (cfg.mode === 'dsp') {
    html += `
      <div class="row" style="margin-top:6px;">
        <label class="chk">
          <input type="checkbox" ${cfg.split_h ? 'checked' : ''} onchange="setBackFlag('${zone}', 'split_h', this.checked)">
          <span>Поділити по ширині навпіл (вертикальний шов)</span>
        </label>
      </div>
    `;
  }

  html += `</div>`;
  return html;
}

function renderCarcassZone() {
  const container = document.getElementById('carcass_zone_container');
  if (!container) return;

  const zone = state.entresol_on ? state.active_carcass_zone : 'main';
  const cCfg = zone === 'ent' ? state.carcass_ent : state.carcass_main;
  const zoneTitle = zone === 'ent' ? ' (антресоль)' : '';

  const hasBot = cCfg.bottom_type !== 'none';
  const botLinked = !!cCfg.bottom_joints_linked;
  const botHasInset = hasBot && (cCfg.bottom_left_joint === 'inset' || cCfg.bottom_right_joint === 'inset');

  let html = `
    <div class="zebra-band zebra-white" style="padding-top: 2px;" data-highlight="bottom_${zone}">
      <div class="row">
        <label>Дно${zoneTitle}</label>
        <div class="seg">
          <button class="${hasBot ? 'active' : ''}" onclick="setHorizontalPresence('${zone}', 'bottom', true)">З дном</button>
          <button class="${!hasBot ? 'active' : ''}" onclick="setHorizontalPresence('${zone}', 'bottom', false)">Без дна</button>
        </div>
      </div>
  `;

  if (hasBot) {
    html += `
      <div class="row">
        <label>Тип дна (царги)</label>
        <div class="seg">
          <button class="${!cCfg.bottom_stretchers ? 'active' : ''}" onclick="setCarcassZoneField('${zone}', 'bottom_stretchers', false, true)">Суцільне</button>
          <button class="${cCfg.bottom_stretchers ? 'active' : ''}" onclick="setCarcassZoneField('${zone}', 'bottom_stretchers', true, true)">2 перемички</button>
        </div>
      </div>
    `;

    if (cCfg.bottom_stretchers) {
      const bVert = (cCfg.bottom_stretcher_orient === 'vert');
      html += `
        <div class="sub-panel">
          <div class="row">
            <label>Орієнтація перемичок дна</label>
            <div class="seg">
              <button class="${!bVert ? 'active' : ''}" onclick="setCarcassZoneField('${zone}', 'bottom_stretcher_orient', 'horiz', true)">Горизонтальні</button>
              <button class="${bVert ? 'active' : ''}" onclick="setCarcassZoneField('${zone}', 'bottom_stretcher_orient', 'vert', true)">Вертикальні (18 мм)</button>
            </div>
          </div>
          <div class="row">
            <label>${bVert ? 'Висота вертикальної царги дна (мм)' : 'Ширина перемички дна (мм)'}</label>
            <input type="number" value="${cCfg.bottom_stretcher_w}" min="20" step="1" oninput="setCarcassZoneField('${zone}', 'bottom_stretcher_w', Math.max(20, parseFloat(this.value)||70), false)">
          </div>
          <div class="rebate-grid">
            <label class="chk" data-highlight="bottom_${zone}_front"><input type="checkbox" ${cCfg.bottom_stretcher_front ? 'checked' : ''} onchange="setStretcherPresence('${zone}', 'bottom', 'front', this.checked)"> Передня перемичка</label>
            <label class="chk" data-highlight="bottom_${zone}_back"><input type="checkbox" ${cCfg.bottom_stretcher_back ? 'checked' : ''} onchange="setStretcherPresence('${zone}', 'bottom', 'back', this.checked)"> Задня перемичка</label>
          </div>
      `;
      if (bVert) {
        html += `
          <div class="row" style="margin-top:6px;">
            <label>Втопленість спереду / ззаду (мм)</label>
            <div style="display:flex; gap:8px; align-items:center;">
              ${stepWrapHtml(`<input type="number" data-highlight="bottom_${zone}_front" value="${cCfg.bottom_stretcher_front_recess}" min="0" step="0.5" title="Втопленість передньої царги від стійки (стандарт 1 мм)" ${!cCfg.bottom_stretcher_front ? 'disabled' : ''} oninput="setCarcassZoneField('${zone}', 'bottom_stretcher_front_recess', Math.max(0, parseFloat(this.value)||0), false)">`, 0.5, 0, null, !cCfg.bottom_stretcher_front)}
              ${stepWrapHtml(`<input type="number" data-highlight="bottom_${zone}_back" value="${cCfg.bottom_stretcher_back_recess}" min="0" step="0.5" title="Втопленість задньої царги (стандарт 0 мм)" ${!cCfg.bottom_stretcher_back ? 'disabled' : ''} oninput="setCarcassZoneField('${zone}', 'bottom_stretcher_back_recess', Math.max(0, parseFloat(this.value)||0), false)">`, 0.5, 0, null, !cCfg.bottom_stretcher_back)}
            </div>
          </div>
        `;
      }
      html += `</div>`;
    }

    html += `
      <div class="joint-split-box">
        <div class="joint-side-col">
          <div class="joint-side-label">Лівий край дна</div>
          <div class="seg">
            <button class="${cCfg.bottom_left_joint === 'inset' ? 'active' : ''}" onclick="setHorizontalSideJoint('${zone}', 'bottom', 'left', 'inset')">Вкладне</button>
            <button class="${cCfg.bottom_left_joint === 'overlay' ? 'active' : ''}" onclick="setHorizontalSideJoint('${zone}', 'bottom', 'left', 'overlay')">Накладне</button>
          </div>
        </div>
        <button type="button" class="link-chain-btn ${botLinked ? 'linked' : ''}" onclick="toggleHorizontalJointLink('${zone}', 'bottom')" title="${botLinked ? 'Стики зліва і справа синхронізовані (натисніть, щоб розділити)' : 'Стики налаштовуються окремо (натисніть, щоб синхронізувати)'}">
          ${botLinked ? '🔗' : '⛓️‍💥'}
        </button>
        <div class="joint-side-col">
          <div class="joint-side-label">Правий край дна</div>
          <div class="seg">
            <button class="${cCfg.bottom_right_joint === 'inset' ? 'active' : ''}" onclick="setHorizontalSideJoint('${zone}', 'bottom', 'right', 'inset')">Вкладне</button>
            <button class="${cCfg.bottom_right_joint === 'overlay' ? 'active' : ''}" onclick="setHorizontalSideJoint('${zone}', 'bottom', 'right', 'overlay')">Накладне</button>
          </div>
        </div>
      </div>
    `;

    if (botHasInset) {
      html += `
        <div class="row">
          <label>Глибина вкладання дна (занурення площини, мм)</label>
          ${stepWrapHtml(`<input type="number" value="${cCfg.bottom_inset_depth}" min="0" step="0.5" oninput="setCarcassZoneField('${zone}', 'bottom_inset_depth', parseFloat(this.value)||0, false)">`, 0.5, 0)}
        </div>
      `;
    }
  }
  html += `</div>`;

  const hasTop = cCfg.top_type !== 'none';
  const topLinked = !!cCfg.top_joints_linked;
  const topHasInset = hasTop && (cCfg.top_left_joint === 'inset' || cCfg.top_right_joint === 'inset');

  html += `
    <div class="zebra-band zebra-gray" data-highlight="top_${zone}">
      <div class="row">
        <label>Кришка${zoneTitle}</label>
        <div class="seg">
          <button class="${hasTop ? 'active' : ''}" onclick="setHorizontalPresence('${zone}', 'top', true)">З кришкою</button>
          <button class="${!hasTop ? 'active' : ''}" onclick="setHorizontalPresence('${zone}', 'top', false)">Без кришки</button>
        </div>
      </div>
  `;

  if (hasTop) {
    html += `
      <div class="row">
        <label>Тип кришки (царги)</label>
        <div class="seg">
          <button class="${!cCfg.top_stretchers ? 'active' : ''}" onclick="setCarcassZoneField('${zone}', 'top_stretchers', false, true)">Суцільна</button>
          <button class="${cCfg.top_stretchers ? 'active' : ''}" onclick="setCarcassZoneField('${zone}', 'top_stretchers', true, true)">2 перемички</button>
        </div>
      </div>
    `;

    if (cCfg.top_stretchers) {
      const tVert = (cCfg.top_stretcher_orient === 'vert');
      html += `
        <div class="sub-panel">
          <div class="row">
            <label>Орієнтація перемичок кришки</label>
            <div class="seg">
              <button class="${!tVert ? 'active' : ''}" onclick="setCarcassZoneField('${zone}', 'top_stretcher_orient', 'horiz', true)">Горизонтальні</button>
              <button class="${tVert ? 'active' : ''}" onclick="setCarcassZoneField('${zone}', 'top_stretcher_orient', 'vert', true)">Вертикальні (18 мм)</button>
            </div>
          </div>
          <div class="row">
            <label>${tVert ? 'Висота вертикальної царги кришки (мм)' : 'Ширина перемички кришки (мм)'}</label>
            <input type="number" value="${cCfg.stretcher_w}" min="20" step="1" oninput="setCarcassZoneField('${zone}', 'stretcher_w', Math.max(20, parseFloat(this.value)||70), false)">
          </div>
          <div class="rebate-grid">
            <label class="chk" data-highlight="top_${zone}_front"><input type="checkbox" ${cCfg.top_stretcher_front ? 'checked' : ''} onchange="setStretcherPresence('${zone}', 'top', 'front', this.checked)"> Передня перемичка</label>
            <label class="chk" data-highlight="top_${zone}_back"><input type="checkbox" ${cCfg.top_stretcher_back ? 'checked' : ''} onchange="setStretcherPresence('${zone}', 'top', 'back', this.checked)"> Задня перемичка</label>
          </div>
      `;
      if (tVert) {
        html += `
          <div class="row" style="margin-top:6px;">
            <label>Втопленість спереду / ззаду (мм)</label>
            <div style="display:flex; gap:8px; align-items:center;">
              ${stepWrapHtml(`<input type="number" data-highlight="top_${zone}_front" value="${cCfg.top_stretcher_front_recess}" min="0" step="0.5" title="Втопленість передньої царги від стійки (стандарт 1 мм)" ${!cCfg.top_stretcher_front ? 'disabled' : ''} oninput="setCarcassZoneField('${zone}', 'top_stretcher_front_recess', Math.max(0, parseFloat(this.value)||0), false)">`, 0.5, 0, null, !cCfg.top_stretcher_front)}
              ${stepWrapHtml(`<input type="number" data-highlight="top_${zone}_back" value="${cCfg.top_stretcher_back_recess}" min="0" step="0.5" title="Втопленість задньої царги (стандарт 0 мм)" ${!cCfg.top_stretcher_back ? 'disabled' : ''} oninput="setCarcassZoneField('${zone}', 'top_stretcher_back_recess', Math.max(0, parseFloat(this.value)||0), false)">`, 0.5, 0, null, !cCfg.top_stretcher_back)}
            </div>
          </div>
        `;
      }
      html += `</div>`;
    }

    html += `
      <div class="joint-split-box">
        <div class="joint-side-col">
          <div class="joint-side-label">Лівий край кришки</div>
          <div class="seg">
            <button class="${cCfg.top_left_joint === 'inset' ? 'active' : ''}" onclick="setHorizontalSideJoint('${zone}', 'top', 'left', 'inset')">Вкладна</button>
            <button class="${cCfg.top_left_joint === 'overlay' ? 'active' : ''}" onclick="setHorizontalSideJoint('${zone}', 'top', 'left', 'overlay')">Накладна</button>
          </div>
        </div>
        <button type="button" class="link-chain-btn ${topLinked ? 'linked' : ''}" onclick="toggleHorizontalJointLink('${zone}', 'top')" title="${topLinked ? 'Стики зліва і справа синхронізовані (натисніть, щоб розділити)' : 'Стики налаштовуються окремо (натисніть, щоб синхронізувати)'}">
          ${topLinked ? '🔗' : '⛓️‍💥'}
        </button>
        <div class="joint-side-col">
          <div class="joint-side-label">Правий край кришки</div>
          <div class="seg">
            <button class="${cCfg.top_right_joint === 'inset' ? 'active' : ''}" onclick="setHorizontalSideJoint('${zone}', 'top', 'right', 'inset')">Вкладна</button>
            <button class="${cCfg.top_right_joint === 'overlay' ? 'active' : ''}" onclick="setHorizontalSideJoint('${zone}', 'top', 'right', 'overlay')">Накладна</button>
          </div>
        </div>
      </div>
    `;

    if (topHasInset) {
      html += `
        <div class="row">
          <label>Глибина вкладання кришки (занурення площини, мм)</label>
          ${stepWrapHtml(`<input type="number" value="${cCfg.top_inset_depth}" min="0" step="0.5" oninput="setCarcassZoneField('${zone}', 'top_inset_depth', parseFloat(this.value)||0, false)">`, 0.5, 0)}
        </div>
      `;
    }
  }
  html += `</div>`;

  html += buildBackZoneHTML(zone);
  container.innerHTML = html;
}

function setHorizontalPresence(zone, part, isPresent) {
  const cCfg = zone === 'ent' ? state.carcass_ent : state.carcass_main;
  const typeKey = part === 'bottom' ? 'bottom_type' : 'top_type';
  const lKey    = part === 'bottom' ? 'bottom_left_joint' : 'top_left_joint';
  const rKey    = part === 'bottom' ? 'bottom_right_joint' : 'top_right_joint';

  if (!isPresent) {
    cCfg[typeKey] = 'none';
  } else {
    cCfg[typeKey] = (cCfg[lKey] === 'overlay' && cCfg[rKey] === 'overlay') ? 'overlay' : 'inset';
  }
  maybeMirrorMainToEnt(zone);
  enforcePartLimits();
  renderCarcassZone();
  renderDrawerModule();
  renderShelfZone();
  sync();
}

function setHorizontalSideJoint(zone, part, side, jointVal) {
  const cCfg = zone === 'ent' ? state.carcass_ent : state.carcass_main;
  const typeKey   = part === 'bottom' ? 'bottom_type' : 'top_type';
  const lKey      = part === 'bottom' ? 'bottom_left_joint' : 'top_left_joint';
  const rKey      = part === 'bottom' ? 'bottom_right_joint' : 'top_right_joint';
  const linkedKey = part === 'bottom' ? 'bottom_joints_linked' : 'top_joints_linked';

  if (cCfg[linkedKey]) {
    cCfg[lKey] = jointVal;
    cCfg[rKey] = jointVal;
  } else {
    if (side === 'left') cCfg[lKey] = jointVal;
    else cCfg[rKey] = jointVal;
  }

  cCfg[typeKey] = (cCfg[lKey] === 'overlay' && cCfg[rKey] === 'overlay') ? 'overlay' : 'inset';
  maybeMirrorMainToEnt(zone);
  enforcePartLimits();
  renderCarcassZone();
  renderDrawerModule();
  renderShelfZone();
  sync();
}

function toggleHorizontalJointLink(zone, part) {
  const cCfg = zone === 'ent' ? state.carcass_ent : state.carcass_main;
  const typeKey   = part === 'bottom' ? 'bottom_type' : 'top_type';
  const lKey      = part === 'bottom' ? 'bottom_left_joint' : 'top_left_joint';
  const rKey      = part === 'bottom' ? 'bottom_right_joint' : 'top_right_joint';
  const linkedKey = part === 'bottom' ? 'bottom_joints_linked' : 'top_joints_linked';

  cCfg[linkedKey] = !cCfg[linkedKey];
  if (cCfg[linkedKey]) {
    cCfg[rKey] = cCfg[lKey];
    cCfg[typeKey] = (cCfg[lKey] === 'overlay') ? 'overlay' : 'inset';
  }
  maybeMirrorMainToEnt(zone);
  enforcePartLimits();
  renderCarcassZone();
  renderDrawerModule();
  renderShelfZone();
  sync();
}

function setStretcherPresence(zone, part, side, checked) {
  const cCfg = zone === 'ent' ? state.carcass_ent : state.carcass_main;
  const fKey = part === 'bottom' ? 'bottom_stretcher_front' : 'top_stretcher_front';
  const bKey = part === 'bottom' ? 'bottom_stretcher_back'  : 'top_stretcher_back';
  if (side === 'front') {
    cCfg[fKey] = !!checked;
    if (!cCfg[fKey] && !cCfg[bKey]) cCfg[bKey] = true;
  } else {
    cCfg[bKey] = !!checked;
    if (!cCfg[fKey] && !cCfg[bKey]) cCfg[fKey] = true;
  }
  maybeMirrorMainToEnt(zone);
  renderCarcassZone();
  sync();
}

function setCarcassZoneField(zone, field, val, rerender) {
  const cCfg = zone === 'ent' ? state.carcass_ent : state.carcass_main;
  cCfg[field] = val;
  maybeMirrorMainToEnt(zone);
  enforcePartLimits();
  if (rerender) {
    renderCarcassZone();
  } else {
    const bCfg = zone === 'ent' ? state.back_ent : state.back_main;
    if (bCfg && (bCfg.mode === 'dsp_slats' || (bCfg.mode === 'hdf_groove' && bCfg.hdf_slats_on))) refreshBackSlatBadges(zone);
  }
  renderDrawerModule();
  renderShelfZone();
  sync();
}

function setBackMode(zone, mode) {
  const bCfg = zone === 'ent' ? state.back_ent : state.back_main;
  bCfg.mode = mode;
  if (mode === 'dsp_slats') {
    bCfg.split_h = false;
    sanitizeBackSlatGaps(bCfg);
  } else if (mode === 'none') {
    bCfg.split_h = false;
  }
  maybeMirrorMainToEnt(zone);
  enforcePartLimits();
  renderCarcassZone();
  renderDividerSections();
  renderDrawerModule();
  renderShelfZone();
  renderFacadeZone();
  sync();
}

function setBackHdfSlats(zone, enabled) {
  const bCfg = zone === 'ent' ? state.back_ent : state.back_main;
  const boardT = parseFloat(document.getElementById('thickness').value) || 18;
  const hdfT = parseFloat(document.getElementById('hdf_thick').value) || 3;
  const safeSetback = Math.round((boardT + 3.2 - hdfT) * 10) / 10; // 18.2 мм для ДСП 18 + ХДФ 3

  bCfg.hdf_slats_on = !!enabled;
  if (enabled) {
    bCfg.groove_setback = safeSetback;
    sanitizeBackSlatGaps(bCfg);
  } else if (Math.abs((parseFloat(bCfg.groove_setback) || 0) - safeSetback) < 0.05) {
    bCfg.groove_setback = 15;
  }
  maybeMirrorMainToEnt(zone);
  enforcePartLimits();
  renderCarcassZone();
  renderDividerSections();
  renderDrawerModule();
  renderShelfZone();
  renderFacadeZone();
  sync();
}

function sanitizeBackSlatGaps(bCfg) {
  if (!bCfg || !Array.isArray(bCfg.slat_raw_gaps)) return;
  const lastIdx = bCfg.slat_raw_gaps.length - 1;
  bCfg.slat_raw_gaps = bCfg.slat_raw_gaps.map((raw, i) => {
    const s = String(raw || '').trim().replace(',', '.');
    const num = /^[+-]?\d+(\.\d+)?$/.test(s) ? parseNum(s, NaN) : NaN;
    if (!isNaN(num) && num < 0) {
      if (i === 0 && !bCfg.dsp_over_bottom) return '0';
      if (i === lastIdx && !bCfg.dsp_over_top) return '0';
    }
    return raw;
  });
}

function setBackGrooveSetback(zone, val) {
  const bCfg = zone === 'ent' ? state.back_ent : state.back_main;
  const parsed = parseNum(val, NaN);
  bCfg.groove_setback = (!isNaN(parsed) && parsed >= 0) ? parsed : 0;
  maybeMirrorMainToEnt(zone);
  const hdfT = parseNum(document.getElementById('hdf_thick').value, 3) || 3;
  const totalShort = Math.round((bCfg.groove_setback + hdfT) * 10) / 10;
  const hintEl = document.getElementById('back_rebate_hint');
  if (hintEl) {
    hintEl.textContent = `Сторони з пазом (відступ ${bCfg.groove_setback} мм; без галочки — деталь під ХДФ коротша на ${totalShort} мм):`;
  }
  renderDrawerModule();
  sync();
}

function setBackDspInsetDepth(zone, val) {
  const bCfg = zone === 'ent' ? state.back_ent : state.back_main;
  const parsed = parseNum(val, NaN);
  bCfg.dsp_inset_depth = (!isNaN(parsed) && parsed >= 0) ? parsed : 0;
  maybeMirrorMainToEnt(zone);
  const boardT = parseNum(document.getElementById('thickness').value, 18) || 18;
  const totalShort = Math.round((bCfg.dsp_inset_depth + boardT) * 10) / 10;
  const elemName = bCfg.mode === 'dsp' ? 'задньою стінкою ДСП' : 'перемичкою';
  const hintEl = document.getElementById('back_dsp_hint');
  if (hintEl) {
    hintEl.textContent = `Накладати на сторони (за замовчуванням — вкладна; при виборі галочки деталь корпусу вкорочується ззаду на ${totalShort} мм і перекривається ${elemName}, а сам корпус стискається на величину виступу в межах габариту):`;
  }
  if (bCfg.mode === 'dsp_slats') refreshBackSlatBadges(zone);
  renderDrawerModule();
  sync();
}

function setBackDspOverExt(zone, extField, val) {
  const bCfg = zone === 'ent' ? state.back_ent : state.back_main;
  const parsed = parseNum(val, NaN);
  bCfg[extField] = (!isNaN(parsed) && parsed >= 0) ? parsed : 0;
  maybeMirrorMainToEnt(zone);
  enforcePartLimits();
  if (bCfg.mode === 'dsp_slats') refreshBackSlatBadges(zone);
  renderDividerSections();
  renderDrawerModule();
  renderShelfZone();
  renderFacadeZone();
  sync();
}

function stepBackDspOverExt(zone, extField, delta) {
  const bCfg = zone === 'ent' ? state.back_ent : state.back_main;
  const cur = parseNum(bCfg[extField]);
  let next = Math.round((cur + delta) * 10) / 10;
  if (next < 0) next = 0;
  const inp = document.getElementById(`back_${zone}_${extField}`);
  if (inp) inp.value = next;
  setBackDspOverExt(zone, extField, next);
}

function changeBackSlatCount(zone, val) {
  const bCfg = zone === 'ent' ? state.back_ent : state.back_main;
  const n = Math.max(1, Math.min(20, parseInt(val, 10) || 2));
  bCfg.slat_count = n;
  if (!bCfg.slat_raw_gaps) bCfg.slat_raw_gaps = [];
  while (bCfg.slat_raw_gaps.length < n + 1) bCfg.slat_raw_gaps.push('');
  bCfg.slat_raw_gaps.length = n + 1;
  sanitizeBackSlatGaps(bCfg);
  maybeMirrorMainToEnt(zone);
  renderCarcassZone();
  sync();
}

function setBackSlatHeight(zone, val) {
  const bCfg = zone === 'ent' ? state.back_ent : state.back_main;
  const parsed = parseNum(val, NaN);
  bCfg.slat_height = (!isNaN(parsed) && parsed >= 20) ? parsed : 100;
  maybeMirrorMainToEnt(zone);
  refreshBackSlatBadges(zone);
  sync();
}

function updateBackSlatGap(zone, idx, val) {
  const bCfg = zone === 'ent' ? state.back_ent : state.back_main;
  const lastIdx = bCfg.slat_raw_gaps.length - 1;
  const trimmed = String(val || '').trim().replace(',', '.');
  const parsed = /^[+-]?\d+(\.\d+)?$/.test(trimmed) ? parseNum(trimmed, NaN) : NaN;
  const canNeg = (idx === 0 && !!bCfg.dsp_over_bottom) || (idx === lastIdx && !!bCfg.dsp_over_top);
  if (!isNaN(parsed) && parsed < 0 && !canNeg) {
    val = '0';
    const inputs = document.querySelectorAll('#back_zone_block .gap-row input');
    if (inputs[idx]) inputs[idx].value = '0';
  }
  bCfg.slat_raw_gaps[idx] = val;
  maybeMirrorMainToEnt(zone);
  refreshBackSlatBadges(zone);
  sync();
}

function setBackFlag(zone, flag, val) {
  const bCfg = zone === 'ent' ? state.back_ent : state.back_main;
  bCfg[flag] = !!val;
  if (flag === 'dsp_over_bottom' || flag === 'dsp_over_top') {
    sanitizeBackSlatGaps(bCfg);
  }
  maybeMirrorMainToEnt(zone);
  enforcePartLimits();
  renderCarcassZone();
  renderDividerSections();
  renderDrawerModule();
  renderShelfZone();
  renderFacadeZone();
  sync();
}

function computeShelfGapsJS(totalLen, numItems, itemT, rawInputs, allowNegStart = false, allowNegEnd = false) {
  const numGaps = numItems + 1;
  const netSpan = totalLen - (numItems * itemT);
  const fixedVals = new Array(numGaps).fill(null);
  const autoIndices = [];
  let fixedSum = 0;

  for (let i = 0; i < numGaps; i++) {
    const raw = ((rawInputs && rawInputs[i]) || '').trim().replace(',', '.');
    let val = /^[+-]?\d+(\.\d+)?$/.test(raw) ? parseFloat(raw) : NaN;
    if (!isNaN(val)) {
      const canNeg = (i === 0 && allowNegStart) || (i === numGaps - 1 && allowNegEnd);
      if (val < 0 && !canNeg) val = 0;
      const r = Math.round(val * 10) / 10;
      fixedVals[i] = r;
      fixedSum = Math.round((fixedSum + r) * 10) / 10;
    } else {
      autoIndices.push(i);
    }
  }

  if (netSpan < -0.01) {
    return { gaps: fixedVals.map(v => v !== null ? v : 0), err: 'Сумарна товщина деталей більша за вільний просвіт!' };
  }
  if (autoIndices.length === 0) {
    const allF = fixedVals.map(v => v !== null ? v : 0);
    const sumAll = allF.reduce((a, b) => a + b, 0);
    if (sumAll > netSpan + 0.01) return { gaps: allF, err: 'Сума розмірів (' + sumAll + ' мм) перевищує просвіт (' + Math.round(netSpan) + ' мм)!' };
    return { gaps: allF, err: '' };
  }
  const rem = netSpan - fixedSum;
  if (rem < -0.01) return { gaps: fixedVals.map(v => v !== null ? v : 0), err: 'Фіксовані розміри більші за вільний просвіт!' };

  const eachAuto = Math.round((Math.max(0, rem) / autoIndices.length) * 10) / 10;
  const res = new Array(numGaps).fill(0);
  let sumBefore = 0;
  const lastAuto = autoIndices[autoIndices.length - 1];
  for (let i = 0; i < numGaps; i++) {
    if (fixedVals[i] !== null) res[i] = fixedVals[i];
    else if (i !== lastAuto) res[i] = eachAuto;
    if (i !== lastAuto) sumBefore = Math.round((sumBefore + res[i]) * 10) / 10;
  }
  res[lastAuto] = Math.round(Math.max(0, netSpan - sumBefore) * 10) / 10;
  return { gaps: res, err: '' };
}

function computeSegmentSizesJS(totalAvail, numItems, gapBetween, fixedSizes) {
  if (numItems <= 0) return null;
  const totalGaps = (numItems - 1) * gapBetween;
  const netSpan = totalAvail - totalGaps;
  if (netSpan <= 0) return null;

  let fixedSum = 0;
  const freeIndices = [];
  for (let i = 0; i < numItems; i++) {
    const fv = fixedSizes ? fixedSizes[i] : null;
    if (fv !== null && fv !== undefined && parseFloat(fv) > 0) {
      fixedSum += parseFloat(fv);
    } else {
      freeIndices.push(i);
    }
  }

  if (freeIndices.length === 0) {
    if (fixedSum > netSpan + 0.01) return null;
    return Array.from({ length: numItems }, (_, i) => parseFloat(fixedSizes[i]));
  }

  const rem = netSpan - fixedSum;
  if (rem <= 0.01) return null;

  const eachFree = rem / freeIndices.length;
  return Array.from({ length: numItems }, (_, i) => {
    const fv = fixedSizes ? fixedSizes[i] : null;
    return (fv !== null && fv !== undefined && parseFloat(fv) > 0) ? parseFloat(fv) : eachFree;
  });
}

function drawerModHasAnyActiveSectionJS() {
  const dm = state.drawer_mod;
  if (!dm || !dm.enabled) return false;
  const numSecs = state.div_main + 1;
  for (let i = 0; i < numSecs; i++) {
    if (dm.sections[i] && dm.sections[i].enabled) return true;
  }
  return false;
}

// ---------------------------------------------------------------
// УНІФІКОВАНА ЛОГІКА ПОСАДКИ ФАСАДІВ ТА НАКЛАДНИХ ШУХЛЯД (4 ГАЛОЧКИ)
// ---------------------------------------------------------------
function getZoneDepthCoordsJS() {
  const fm = state.facades_main;
  const fe = state.entresol_on ? state.facades_ent : null;
  const dm = state.drawer_mod;
  const dmAny = drawerModHasAnyActiveSectionJS();
  const totalMainD = parseFloat(document.getElementById('d').value) || 600.0;
  const rawEntD = document.getElementById('entresol_d') ? document.getElementById('entresol_d').value : '';
  const parsedEntD = parseFloat(rawEntD);
  const totalEntD = (state.entresol_on && !isNaN(parsedEntD) && parsedEntD > 0) ? parsedEntD : totalMainD;

  let mainOv = 0.0;
  if (fm && fm.enabled && fm.over_left && fm.over_right && fm.over_top && fm.over_bottom) {
    mainOv = Math.max(mainOv, (parseFloat(fm.thickness) || 18.0) + 2.5);
  }
  const effDrOvL = (fm && fm.enabled) ? !!fm.over_left   : !!dm.ov_over_left;
  const effDrOvR = (fm && fm.enabled) ? !!fm.over_right  : !!dm.ov_over_right;
  const effDrOvT = (fm && fm.enabled) ? !!fm.over_top    : !!dm.ov_over_top;
  const effDrOvB = (fm && fm.enabled) ? !!fm.over_bottom : !!dm.ov_over_bottom;
  if (dmAny && dm.drawer_mount === 'overlay' && effDrOvL && effDrOvR && effDrOvT && effDrOvB) {
    const bCfg = getDrawerBrandCfg();
    const ovGap = dm.overlay_system === 'tip_on' ? bCfg.ovGapTipOn : bCfg.ovGapBlumotion;
    mainOv = Math.max(mainOv, (parseFloat(dm.facade_t) || 18.0) + ovGap);
  }
  const entOv = (fe && fe.enabled && fe.over_left && fe.over_right && fe.over_top && fe.over_bottom)
    ? ((parseFloat(fe.thickness) || 18.0) + 2.5)
    : 0.0;

  const mainD = Math.max(50.0, totalMainD - mainOv);
  const entD  = Math.max(50.0, totalEntD  - entOv);

  if (state.entresol_on) {
    if (state.entresol_align === 'back') {
      const maxTotalD = Math.max(totalMainD, totalEntD);
      const mainY1 = maxTotalD;
      const carcassY0 = mainY1 - mainD;
      const entY1 = maxTotalD;
      const entY0 = entY1 - entD;
      return { carcassY0, mainY1, entY0, entY1 };
    } else {
      const carcassY0 = mainOv;
      const mainY1 = carcassY0 + mainD;
      const entY0 = entOv;
      const entY1 = entY0 + entD;
      return { carcassY0, mainY1, entY0, entY1 };
    }
  }
  return { carcassY0: mainOv, mainY1: mainOv + mainD, entY0: mainOv, entY1: mainOv + mainD };
}

function analyzeZoneFacadeIntrusionJS(zone) {
  const fCfg = zone === 'ent' ? state.facades_ent : state.facades_main;
  const dm = state.drawer_mod;
  const { carcassY0, entY0 } = getZoneDepthCoordsJS();
  const baseCarcassY0 = zone === 'ent' ? entY0 : carcassY0;

  const hasFac = !!(fCfg && fCfg.enabled);
  const hasDm = (zone === 'main' && drawerModHasAnyActiveSectionJS() && dm && dm.drawer_mount === 'overlay');

  if (!hasFac && !hasDm) {
    return {
      enabled: false,
      allOverlay: false,
      fy0: baseCarcassY0,
      safeInnerY: baseCarcassY0,
      overLeft: false,
      overRight: false,
      overTop: false,
      overBottom: false,
      coversBottom: false,
      coversTop: false,
      coversLeft: false,
      coversRight: false
    };
  }

  let ft = 18.0;
  let gap = 2.5;
  let ovL = false;
  let ovR = false;
  let ovT = false;
  let ovB = false;
  let inDepth = 0.0;

  if (hasFac) {
    ft = parseFloat(fCfg.thickness) || 18.0;
    gap = 2.5;
    ovL = !!fCfg.over_left;
    ovR = !!fCfg.over_right;
    ovT = !!fCfg.over_top;
    ovB = !!fCfg.over_bottom;
    inDepth = Math.max(0.0, parseFloat(fCfg.inset_depth) || 0.0);
  } else {
    const bCfg = getDrawerBrandCfg();
    ft = parseFloat(dm.facade_t) || 18.0;
    gap = dm.overlay_system === 'tip_on' ? bCfg.ovGapTipOn : bCfg.ovGapBlumotion;
    ovL = !!dm.ov_over_left;
    ovR = !!dm.ov_over_right;
    ovT = !!dm.ov_over_top;
    ovB = !!dm.ov_over_bottom;
    inDepth = Math.max(0.0, parseFloat(dm.ov_inset_depth) || 0.0);
  }

  const allOv = ovL && ovR && ovT && ovB;
  const fy0 = allOv ? (baseCarcassY0 - (ft + gap)) : (baseCarcassY0 + inDepth);
  const safeY = allOv ? baseCarcassY0 : (fy0 + ft + gap);

  return {
    enabled: true,
    allOverlay: allOv,
    fy0,
    safeInnerY: safeY,
    overLeft: ovL,
    overRight: ovR,
    overTop: ovT,
    overBottom: ovB,
    coversBottom: ovB,
    coversTop: ovT,
    coversLeft: ovL,
    coversRight: ovR
  };
}

function getZoneEffectiveCarcassFrontJS(zone) {
  const cCfg = zone === 'ent' ? state.carcass_ent : state.carcass_main;
  const { carcassY0, entY0 } = getZoneDepthCoordsJS();
  const baseCarcassY0 = zone === 'ent' ? entY0 : carcassY0;
  const stepOn = document.getElementById('inset_step_on') && document.getElementById('inset_step_on').checked;
  const stepMm = stepOn ? 1.0 : 0.0;

  const facInfo = analyzeZoneFacadeIntrusionJS(zone);
  const safeY = facInfo.safeInnerY;

  const sideY0Left  = (facInfo.enabled && facInfo.overLeft)   ? safeY : baseCarcassY0;
  const sideY0Right = (facInfo.enabled && facInfo.overRight)  ? safeY : baseCarcassY0;
  const rawBotY0    = (facInfo.enabled && facInfo.overBottom) ? safeY : baseCarcassY0;
  const rawTopY0    = (facInfo.enabled && facInfo.overTop)    ? safeY : baseCarcassY0;

  const forceBetweenBot = (zone === 'main' && state.plinth_on && state.plinth_mode === 'between');
  const botInsetL = forceBetweenBot || (cCfg.bottom_left_joint !== 'overlay');
  const botInsetR = forceBetweenBot || (cCfg.bottom_right_joint !== 'overlay');
  const topInsetL = (cCfg.top_left_joint !== 'overlay');
  const topInsetR = (cCfg.top_right_joint !== 'overlay');

  const leftOverlayStep  = ((!botInsetL && Math.abs(sideY0Left - rawBotY0) < 0.1) || (!topInsetL && Math.abs(sideY0Left - rawTopY0) < 0.1)) ? stepMm : 0.0;
  const rightOverlayStep = ((!botInsetR && Math.abs(sideY0Right - rawBotY0) < 0.1) || (!topInsetR && Math.abs(sideY0Right - rawTopY0) < 0.1)) ? stepMm : 0.0;

  const finalSideY0Left  = sideY0Left  + leftOverlayStep;
  const finalSideY0Right = sideY0Right + rightOverlayStep;

  let botStep = 0.0;
  if (botInsetL && Math.abs(rawBotY0 - finalSideY0Left) < 0.1)  botStep = Math.max(botStep, stepMm);
  if (botInsetR && Math.abs(rawBotY0 - finalSideY0Right) < 0.1) botStep = Math.max(botStep, stepMm);
  const finalBotY0 = rawBotY0 + botStep;

  let topStep = 0.0;
  if (topInsetL && Math.abs(rawTopY0 - finalSideY0Left) < 0.1)  topStep = Math.max(topStep, stepMm);
  if (topInsetR && Math.abs(rawTopY0 - finalSideY0Right) < 0.1) topStep = Math.max(topStep, stepMm);
  const finalTopY0 = rawTopY0 + topStep;

  return {
    botInsetL,
    botInsetR,
    topInsetL,
    topInsetR,
    sideY0Left: finalSideY0Left,
    sideY0Right: finalSideY0Right,
    botY0: finalBotY0,
    topY0: finalTopY0,
    horizDeepest: Math.max(finalBotY0, finalTopY0),
    safeInnerY: safeY
  };
}

function getZoneVerticalBoundsJS(zone) {
  const t = parseFloat(document.getElementById('thickness').value) || 18;
  const ph = state.plinth_on ? (parseFloat(document.getElementById('plinth_h').value) || 0) : 0;
  const vOff = getBackVerticalOffsetsJS();

  if (zone === 'ent') {
    const ce = state.carcass_ent;
    const rawEh = parseFloat(document.getElementById('entresol_h').value) || 500;
    const eh = Math.max(2 * t + 20, rawEh - vOff.extTopEnt);
    const hasEBot = ce.bottom_type !== 'none';
    const hasETop = ce.top_type !== 'none';
    const eBotHasInset = hasEBot && (ce.bottom_left_joint === 'inset' || ce.bottom_right_joint === 'inset');
    const eTopHasInset = hasETop && (ce.top_left_joint === 'inset' || ce.top_right_joint === 'inset');
    const eBotIn = eBotHasInset ? (parseFloat(ce.bottom_inset_depth) || 0) : 0;
    const eTopIn = eTopHasInset ? (parseFloat(ce.top_inset_depth) || 0) : 0;
    const eBotEff = hasEBot ? ((ce.bottom_stretchers && ce.bottom_stretcher_orient === 'vert') ? Math.max(20, parseFloat(ce.bottom_stretcher_w) || 70) : t) : 0;
    const eTopEff = hasETop ? ((ce.top_stretchers && ce.top_stretcher_orient === 'vert') ? Math.max(20, parseFloat(ce.stretcher_w) || 70) : t) : 0;
    return {
      zoneH: eh,
      insetZ0Rel: eBotIn + eBotEff,
      insetZ1Rel: eh - eTopIn - eTopEff
    };
  }

  const cm = state.carcass_main;
  const rawH = parseFloat(document.getElementById('h').value) || 2100;
  const h = Math.max(2 * t + 20, rawH - ph - vOff.extBot - vOff.extTopMain);
  const hasMBot = cm.bottom_type !== 'none';
  const hasMTop = cm.top_type !== 'none';
  const mBotHasInset = hasMBot && (cm.bottom_left_joint === 'inset' || cm.bottom_right_joint === 'inset');
  const mTopHasInset = hasMTop && (cm.top_left_joint === 'inset' || cm.top_right_joint === 'inset');
  const mBotIn = mBotHasInset ? (parseFloat(cm.bottom_inset_depth) || 0) : 0;
  const mTopIn = mTopHasInset ? (parseFloat(cm.top_inset_depth) || 0) : 0;
  const mBotEff = hasMBot ? ((cm.bottom_stretchers && cm.bottom_stretcher_orient === 'vert') ? Math.max(20, parseFloat(cm.bottom_stretcher_w) || 70) : t) : 0;
  const mTopEff = hasMTop ? ((cm.top_stretchers && cm.top_stretcher_orient === 'vert') ? Math.max(20, parseFloat(cm.stretcher_w) || 70) : t) : 0;
  return {
    zoneH: h,
    insetZ0Rel: mBotIn + mBotEff,
    insetZ1Rel: h - mTopIn - mTopEff
  };
}

function resolveFrontOpeningJS(ovL, ovR, ovT, ovB, baseW, baseH, tBoard, insetZ0Rel, insetZ1Rel) {
  const inZ0 = (insetZ0Rel !== null && insetZ0Rel !== undefined) ? insetZ0Rel : tBoard;
  const inZ1 = (insetZ1Rel !== null && insetZ1Rel !== undefined) ? insetZ1Rel : (baseH - tBoard);

  const x0 = ovL ? 0.0 : tBoard;
  const x1 = ovR ? baseW : (baseW - tBoard);
  const z0 = ovB ? 0.0 : inZ0;
  const z1 = ovT ? baseH : inZ1;
  return { x0, w: x1 - x0, z0, h: z1 - z0 };
}

function getEffectiveCarcassWidthJS() {
  const totalW = parseFloat(document.getElementById('w').value) || 1000;
  const t = parseFloat(document.getElementById('thickness').value) || 18;
  const bm = state.back_main;
  const be = state.back_ent;

  const mainIsDsp = (bm && (bm.mode === 'dsp' || bm.mode === 'dsp_slats'));
  const entIsDsp  = (state.entresol_on && be && (be.mode === 'dsp' || be.mode === 'dsp_slats'));

  const extLMain = (mainIsDsp && bm.dsp_over_left)  ? Math.max(0, parseFloat(bm.dsp_over_left_ext) || 0)  : 0;
  const extRMain = (mainIsDsp && bm.dsp_over_right) ? Math.max(0, parseFloat(bm.dsp_over_right_ext) || 0) : 0;
  const extLEnt  = (entIsDsp && be.dsp_over_left)   ? Math.max(0, parseFloat(be.dsp_over_left_ext) || 0)  : 0;
  const extREnt  = (entIsDsp && be.dsp_over_right)  ? Math.max(0, parseFloat(be.dsp_over_right_ext) || 0) : 0;

  const backExtL = Math.max(extLMain, extLEnt);
  const backExtR = Math.max(extRMain, extREnt);

  const stripL = getSideStripDeductionJS('left');
  const stripR = getSideStripDeductionJS('right');
  const leftDeduct  = Math.max(state.side_left_on  ? t : 0, backExtL, stripL);
  const rightDeduct = Math.max(state.side_right_on ? t : 0, backExtR, stripR);

  return Math.max(2 * t + 20, totalW - leftDeduct - rightDeduct);
}

function resolveZoneDividersJS(zone) {
  const t = parseFloat(document.getElementById('thickness').value) || 18;
  const w = getEffectiveCarcassWidthJS();
  const innerW = Math.max(20, w - 2 * t);
  const divCount = zone === 'ent' ? state.div_entresol : state.div_main;
  if (divCount <= 0) {
    return { divX: [], sections: [{ w: innerW, x0: t, x1: t + innerW }], seams: [], facSeams: [], seamIndices: [], seamGap: STANDARD_SEAM_GAP, matched: [], mode: 'none' };
  }

  const rawArr = zone === 'ent' ? state.div_ent_widths : state.div_main_widths;
  const offArr = zone === 'ent' ? state.div_ent_offsets : state.div_main_offsets;
  const pickArr = zone === 'ent' ? state.div_ent_seams : state.div_main_seams;
  const hasManual = rawArr.slice(0, divCount + 1).some(v => String(v || '').trim() !== '');

  const buildSections = (divXs) => {
    const secs = [];
    let sx = t;
    divXs.forEach(dx => {
      secs.push({ w: dx - sx, x0: sx, x1: dx });
      sx = dx + t;
    });
    secs.push({ w: (w - t) - sx, x0: sx, x1: w - t });
    return secs;
  };

  if (hasManual) {
    const res = computeShelfGapsJS(innerW, divCount, t, rawArr);
    const divXs = [];
    let cx = t;
    for (let i = 0; i < divCount; i++) {
      cx += res.gaps[i];
      divXs.push(cx);
      cx += t;
    }
    return {
      divX: divXs,
      sections: buildSections(divXs),
      seams: null,
      facSeams: [],
      seamIndices: new Array(divCount).fill(null),
      seamGap: STANDARD_SEAM_GAP,
      matched: new Array(divCount).fill(false),
      mode: 'manual'
    };
  }

  const fCfg = zone === 'ent' ? state.facades_ent : state.facades_main;
  const dm = state.drawer_mod;
  const hasFac = !!(fCfg && fCfg.enabled);
  const hasOvDm = (zone === 'main' && dm && dm.enabled && dm.drawer_mount === 'overlay' && drawerModHasAnyActiveSectionJS());

  let seamGap = STANDARD_SEAM_GAP;
  if (hasOvDm && !hasFac) {
    seamGap = STANDARD_SEAM_GAP;
  } else if (hasFac && !!fCfg.split_by_sections) {
    seamGap = Math.max(0, parseFloat(fCfg.gap_divider) || 0);
  } else if (hasFac) {
    seamGap = Math.max(0, parseFloat(fCfg.gap_between) || 0);
  }

  let openX0 = 0;
  let openW = w;
  let gLeft = 1.5;
  let gRight = 1.5;
  let hasOpening = false;

  if (hasFac) {
    const vB = getZoneVerticalBoundsJS(zone);
    const op = resolveFrontOpeningJS(!!fCfg.over_left, !!fCfg.over_right, !!fCfg.over_top, !!fCfg.over_bottom, w, vB.zoneH, t, vB.insetZ0Rel, vB.insetZ1Rel);
    openX0 = op.x0;
    openW = op.w;
    gLeft = fCfg.over_left ? (parseFloat(fCfg.gap_left) || 0) : Math.max(0, parseFloat(fCfg.gap_left) || 0);
    gRight = fCfg.over_right ? (parseFloat(fCfg.gap_right) || 0) : Math.max(0, parseFloat(fCfg.gap_right) || 0);
    hasOpening = true;
  } else if (hasOvDm) {
    const vB = getZoneVerticalBoundsJS('main');
    const op = resolveFrontOpeningJS(!!dm.ov_over_left, !!dm.ov_over_right, !!dm.ov_over_top, !!dm.ov_over_bottom, w, vB.zoneH, t, vB.insetZ0Rel, vB.insetZ1Rel);
    openX0 = op.x0;
    openW = op.w;
    gLeft = dm.ov_over_left ? (parseFloat(dm.ov_gap_left) || 0) : Math.max(0, parseFloat(dm.ov_gap_left) || 0);
    gRight = dm.ov_over_right ? (parseFloat(dm.ov_gap_right) || 0) : Math.max(0, parseFloat(dm.ov_gap_right) || 0);
    hasOpening = true;
  }

  const eqSecW = (innerW - divCount * t) / (divCount + 1);
  const autoDivX = Array.from({ length: divCount }, (_, i) => t + (i + 1) * eqSecW + i * t);
  const divXs = autoDivX.slice();
  let seams = null;
  let facSeamsOut = [];
  const seamIndices = new Array(divCount).fill(null);
  const matched = new Array(divCount).fill(false);
  let mode = 'equal_inner';

  const nFacCfg = hasFac ? Math.max(1, Math.min(12, parseInt(fCfg.num_facades, 10) || 1)) : 1;
  const isSplitMode = (hasFac && !!fCfg.split_by_sections) || (hasOvDm && (!hasFac || nFacCfg === 1));

  if (hasOpening && isSplitMode) {
    const numSecs = divCount + 1;
    const spanX0 = openX0 + gLeft;
    const spanW = (openX0 + openW - gRight) - spanX0;
    const eqFacW = (spanW - divCount * seamGap) / numSecs;
    if (eqFacW > 10) {
      seams = Array.from({ length: divCount }, (_, i) => spanX0 + (i + 1) * eqFacW + i * seamGap + seamGap * 0.5);
      for (let i = 0; i < divCount; i++) {
        const off = parseFloat(offArr[i]) || 0;
        divXs[i] = seams[i] - t * 0.5 + off;
        matched[i] = true;
        seamIndices[i] = i;
      }
      facSeamsOut = seams.slice();
      mode = 'equal_sections';
    }
  } else if (hasOpening && hasFac) {
    const nFac = Math.max(1, Math.min(12, parseInt(fCfg.num_facades, 10) || 1));
    const spanX0 = openX0 + gLeft;
    const spanW = (openX0 + openW - gRight) - spanX0;
    const segSizes = computeSegmentSizesJS(spanW, nFac, seamGap, fCfg.fixed_sizes || []);
    if (segSizes && nFac > 1) {
      const facSeams = [];
      let cx = spanX0;
      for (let k = 0; k < nFac - 1; k++) {
        cx += segSizes[k];
        facSeams.push(cx + seamGap * 0.5);
        cx += seamGap;
      }
      facSeamsOut = facSeams;
      const threshold = Math.max(120, eqSecW * 0.45);
      const matchedSeams = new Array(divCount).fill(null);
      let lastSeamIdx = -1;
      for (let i = 0; i < divCount; i++) {
        const rawPick = pickArr && pickArr[i];
        const picked = (rawPick === null || rawPick === undefined || rawPick === '') ? null : parseInt(rawPick, 10);
        let chosenIdx = null;
        if (picked !== null && !isNaN(picked) && picked >= 0 && picked < facSeams.length && picked > lastSeamIdx) {
          chosenIdx = picked;
        } else {
          const autoCenter = autoDivX[i] + t * 0.5;
          let bestIdx = null;
          let bestDist = Infinity;
          facSeams.forEach((s, k) => {
            if (k <= lastSeamIdx) return;
            const d = Math.abs(s - autoCenter);
            if (d < bestDist) { bestDist = d; bestIdx = k; }
          });
          if (bestIdx !== null && bestDist <= threshold) chosenIdx = bestIdx;
        }
        if (chosenIdx !== null) {
          const off = parseFloat(offArr[i]) || 0;
          matchedSeams[i] = facSeams[chosenIdx];
          seamIndices[i] = chosenIdx;
          divXs[i] = facSeams[chosenIdx] - t * 0.5 + off;
          matched[i] = true;
          lastSeamIdx = chosenIdx;
        }
      }
      let i = 0;
      while (i < divCount) {
        if (matched[i]) { i++; continue; }
        let j = i;
        while (j < divCount && !matched[j]) j++;
        const leftBound = (i === 0) ? t : (divXs[i - 1] + t);
        const rightBound = (j === divCount) ? (w - t) : divXs[j];
        const cnt = j - i;
        const gapW = ((rightBound - leftBound) - cnt * t) / (cnt + 1);
        for (let k = 0; k < cnt; k++) {
          divXs[i + k] = leftBound + (k + 1) * gapW + k * t;
        }
        i = j;
      }
      mode = 'matched_facades';
      seams = matchedSeams;
    }
  }

  let minX = t + 1;
  for (let i = 0; i < divCount; i++) {
    const maxX = w - t - (divCount - i) * t - (divCount - 1 - i) * 1 - 1;
    divXs[i] = Math.min(Math.max(divXs[i], minX), maxX);
    minX = divXs[i] + t + 1;
  }

  return {
    divX: divXs,
    sections: buildSections(divXs),
    seams,
    facSeams: facSeamsOut,
    seamIndices,
    seamGap,
    matched,
    mode
  };
}

function getZoneSectionsJS(zone) {
  return resolveZoneDividersJS(zone).sections;
}

function getZoneInnerBackYJS(zone) {
  const bCfg = zone === 'ent' ? state.back_ent : state.back_main;
  const { mainY1, entY1 } = getZoneDepthCoordsJS();
  const zoneY1 = zone === 'ent' ? entY1 : mainY1;
  const hdfT = parseFloat(document.getElementById('hdf_thick').value) || 3;
  const boardT = parseFloat(document.getElementById('thickness').value) || 18;
  const mode = (bCfg && bCfg.mode) || 'hdf_overlay';

  if (mode === 'none') return zoneY1;
  if (mode === 'hdf_overlay') return zoneY1 - hdfT;
  if (mode === 'hdf_inset') return zoneY1 - 3.2;
  if (mode === 'hdf_groove') {
    const sb = Math.max(0, parseFloat(bCfg.groove_setback) || 0);
    return zoneY1 - sb - hdfT;
  }
  if (mode === 'dsp' || mode === 'dsp_slats') {
    const dIn = Math.max(0, parseFloat(bCfg.dsp_inset_depth) || 0);
    return zoneY1 - dIn - boardT;
  }
  return zoneY1 - hdfT;
}

function getZoneInnerDepthJS(zone) {
  const t = parseFloat(document.getElementById('thickness').value) || 18;
  const { carcassY0, entY0 } = getZoneDepthCoordsJS();
  const baseCarcassY0 = zone === 'ent' ? entY0 : carcassY0;
  const cfront = getZoneEffectiveCarcassFrontJS(zone);
  const divCount = zone === 'ent' ? state.div_entresol : state.div_main;
  const divRec = Math.max(0, parseFloat(document.getElementById('div_recess').value) || 0);
  const fCfg = zone === 'ent' ? state.facades_ent : state.facades_main;
  const facInfo = analyzeZoneFacadeIntrusionJS(zone);
  const splitFac = fCfg && fCfg.enabled && !!fCfg.split_by_sections && divCount > 0;
  const ovDm = (zone === 'main' && drawerModHasAnyActiveSectionJS() && state.drawer_mod.drawer_mount === 'overlay' && divCount > 0);

  let anchorY = cfront.horizDeepest;
  if (divCount > 0) {
    if (splitFac) {
      anchorY = facInfo.coversLeft ? facInfo.safeInnerY : baseCarcassY0;
    } else if (ovDm) {
      anchorY = facInfo.safeInnerY;
    } else {
      anchorY = cfront.horizDeepest + divRec;
    }
  }
  const frontRefY = Math.max(anchorY, facInfo.safeInnerY);
  const backY = getZoneInnerBackYJS(zone);
  return Math.max(t, backY - frontRefY);
}

// ---------------------------------------------------------------
// РОЗРАХУНОК МОДУЛЯ ШУХЛЯД ПО СЕКЦІЯХ У JS
// ---------------------------------------------------------------
function computeSectionDrawerSummary(secIdx) {
  const dm = state.drawer_mod;
  const scfg = dm.sections[secIdx];
  if (!dm.enabled || !scfg || !scfg.enabled) return null;

  const bCfg = getDrawerBrandCfg();
  const isOverlay = dm.drawer_mount === 'overlay';
  const t = parseFloat(document.getElementById('thickness').value) || 18;
  const hdfT = parseFloat(document.getElementById('hdf_thick').value) || 3;
  const w = getEffectiveCarcassWidthJS();
  const vBounds = getZoneVerticalBoundsJS('main');
  const h = vBounds.zoneH;
  const chamberH = Math.max(100, vBounds.insetZ1Rel - vBounds.insetZ0Rel);

  const secs = getZoneSectionsJS('main');
  const sec = secs[secIdx] || secs[0];
  const secW = sec.w;

  const fullHeight = !!scfg.full_height;
  const zStart = fullHeight ? 0 : Math.max(0, Math.min(parseFloat(scfg.z_start) || 0, chamberH));
  const zTop = fullHeight ? chamberH : Math.max(50, Math.min(parseFloat(scfg.z_top) || 800, chamberH));
  const modH = zTop - zStart;

  const leftT = (!isOverlay && scfg.has_left) ? (parseFloat(scfg.side_left_t) || 18) : 0;
  const rightT = (!isOverlay && scfg.has_right) ? (parseFloat(scfg.side_right_t) || 18) : 0;
  const capT = (!isOverlay && scfg.has_top) ? t : 0;
  const botT = (!isOverlay && scfg.has_bottom) ? t : 0;

  const lw = Math.max(0, secW - leftT - rightT);
  const openingH = Math.max(0, modH - capT - botT);

  let skw, boxW;
  if (bCfg.widthMode === 'side_13') {
    boxW = Math.max(0, lw - 26);
    skw = Math.max(0, boxW - 2 * (parseFloat(dm.box_dsp_t) || 18));
  } else {
    skw = Math.max(0, lw - 49);
    boxW = skw + 2 * (parseFloat(dm.box_dsp_t) || 18);
  }

  const innerBackY = getZoneInnerBackYJS('main');
  const { carcassY0 } = getZoneDepthCoordsJS();
  const cfront = getZoneEffectiveCarcassFrontJS('main');
  const facInfo = analyzeZoneFacadeIntrusionJS('main');
  const divCount = state.div_main;
  const divRec = Math.max(0, parseFloat(document.getElementById('div_recess').value) || 0);
  const fm = state.facades_main;
  const splitMainFac = fm && fm.enabled && !!fm.split_by_sections && divCount > 0;
  const ovDmMain = isOverlay && drawerModHasAnyActiveSectionJS() && divCount > 0;

  let mainAnchorY = cfront.horizDeepest;
  if (divCount > 0) {
    if (splitMainFac) {
      mainAnchorY = facInfo.coversLeft ? facInfo.safeInnerY : carcassY0;
    } else if (ovDmMain) {
      mainAnchorY = facInfo.safeInnerY;
    } else {
      mainAnchorY = cfront.horizDeepest + divRec;
    }
  }
  const chamberFrontY = Math.max(mainAnchorY, facInfo.safeInnerY);

  const stepMm = document.getElementById('inset_step_on').checked ? 1.0 : 0.0;
  const recess = isOverlay ? 0 : Math.max(0, parseFloat(scfg.front_recess) || 0);
  const modY0 = chamberFrontY + recess;
  const modDepth = Math.max(0, innerBackY - modY0);
  const facadeT = Math.max(10, parseFloat(dm.facade_t) || 18);
  const n = Math.max(1, Math.min(12, parseInt(scfg.num_drawers, 10) || 1));
  const gBetween = Math.max(0, parseFloat(scfg.gap_between) || 0);

  let facW = 0;
  let facHeights = null;
  let boxY0 = 0;
  let ovExtraBot = 0;
  let ovExtraTop = 0;
  let err = '';

  if (isOverlay) {
    const useFmEdges = !!(fm && fm.enabled);
    const dOvL = useFmEdges ? !!fm.over_left   : !!dm.ov_over_left;
    const dOvR = useFmEdges ? !!fm.over_right  : !!dm.ov_over_right;
    const dOvT = useFmEdges ? !!fm.over_top    : !!dm.ov_over_top;
    const dOvB = useFmEdges ? !!fm.over_bottom : !!dm.ov_over_bottom;
    const dGL  = useFmEdges ? fm.gap_left   : dm.ov_gap_left;
    const dGR  = useFmEdges ? fm.gap_right  : dm.ov_gap_right;
    const dGT  = useFmEdges ? fm.gap_top    : dm.ov_gap_top;
    const dGB  = useFmEdges ? fm.gap_bottom : dm.ov_gap_bottom;
    const opening = resolveFrontOpeningJS(
      dOvL, dOvR, dOvT, dOvB,
      w, h, t, vBounds.insetZ0Rel, vBounds.insetZ1Rel
    );
    const gLeft  = dOvL ? (parseFloat(dGL) || 0) : Math.max(0, parseFloat(dGL) || 0);
    const gRight = dOvR ? (parseFloat(dGR) || 0) : Math.max(0, parseFloat(dGR) || 0);
    const gTop   = dOvT ? (parseFloat(dGT) || 0) : Math.max(0, parseFloat(dGT) || 0);
    const gBot   = dOvB ? (parseFloat(dGB) || 0) : Math.max(0, parseFloat(dGB) || 0);

    const numSecs = secs.length;
    const divResMain = resolveZoneDividersJS('main');
    const seamsArr = divResMain.seams;
    const hasSeamsArr = seamsArr && seamsArr.length === (numSecs - 1);
    const halfSeam = (hasSeamsArr ? divResMain.seamGap : 3.0) * 0.5;
    const seamL = (hasSeamsArr && secIdx > 0) ? seamsArr[secIdx - 1] : null;
    const seamR = (hasSeamsArr && secIdx < numSecs - 1) ? seamsArr[secIdx] : null;
    const facX0 = (secIdx === 0)
      ? (opening.x0 + gLeft)
      : (seamL != null ? (seamL + halfSeam) : (sec.x0 - t * 0.5 + halfSeam));
    const facX1 = (secIdx === numSecs - 1)
      ? (opening.x0 + opening.w - gRight)
      : (seamR != null ? (seamR - halfSeam) : (sec.x1 + t * 0.5 - halfSeam));
    facW = Math.max(0, facX1 - facX0);

    const zoneZ0 = (zStart <= 0.1) ? (opening.z0 + gBot) : (vBounds.insetZ0Rel + zStart + 1.5);
    const zoneZ1 = ((chamberH - zTop) <= 0.1) ? (opening.z0 + opening.h - gTop) : (vBounds.insetZ0Rel + zTop - 1.5);
    const availFacH = zoneZ1 - zoneZ0;
    facHeights = computeSegmentSizesJS(availFacH, n, gBetween, scfg.fixed_sizes);

    if (zStart <= 0.1 && dOvB) {
      ovExtraBot = Math.max(0, vBounds.insetZ0Rel - zoneZ0);
    }
    if ((chamberH - zTop) <= 0.1 && dOvT) {
      ovExtraTop = Math.max(0, zoneZ1 - vBounds.insetZ1Rel);
    }

    boxY0 = facInfo.fy0 + facadeT;
  } else {
    const gTop = Math.max(0, parseFloat(scfg.gap_top) || 0);
    const gBot = Math.max(0, parseFloat(scfg.gap_bottom) || 0);
    const availFacH = openingH - gBot - gTop;
    facHeights = computeSegmentSizesJS(availFacH, n, gBetween, scfg.fixed_sizes);

    const hasAnyPost = (!isOverlay && ((scfg.has_left && leftT > 0) || (scfg.has_right && rightT > 0)));
    const postY0 = modY0 + ((scfg.has_top || scfg.has_bottom) ? stepMm : 0);
    const facY0 = postY0 + (hasAnyPost ? stepMm : 0);
    boxY0 = facY0 + facadeT;

    const sideGap = Math.max(0, parseFloat(dm.side_gap_lr) || 0);
    facW = Math.max(0, lw - 2 * sideGap);

    if (!facHeights) err = 'Недостатньо висоти просвіту для заданої кількості шухляд та зазорів.';
    else if (Math.min(...facHeights) <= 35) err = 'Один із фасадів занадто низький (≤ 35 мм).';
  }

  // Якщо над шухлядами є полиця з мінусовим відступом (наприклад -18), вона стає найближчою перепоною зверху
  const sm = state.shelves_main;
  const shSec = (sm && sm.enabled && sm.sections) ? sm.sections[secIdx] : null;
  if (shSec && (parseInt(shSec.num_items, 10) || 0) > 0 && Array.isArray(shSec.raw_gaps)) {
    const st = Math.max(1, parseFloat(sm.thickness) || 18);
    const aSpan = Math.max(0, chamberH - zTop);
    const aCount = Math.max(0, Math.min(20, parseInt(shSec.num_items, 10) || 0));
    if (aCount > 0 && aSpan > (aCount * st + 10.0)) {
      const aRes = computeShelfGapsJS(aSpan, aCount, st, shSec.raw_gaps, true, false);
      if (aRes && aRes.gaps && aRes.gaps[0] < 0) {
        const shelfBotRel = zTop + aRes.gaps[0];
        let facZ1Rel;
        if (isOverlay) {
          const useFmE = !!(fm && fm.enabled);
          const dOvT = useFmE ? !!fm.over_top : !!dm.ov_over_top;
          const dGT = useFmE ? fm.gap_top : dm.ov_gap_top;
          const gTop = dOvT ? (parseFloat(dGT) || 0) : Math.max(0, parseFloat(dGT) || 0);
          facZ1Rel = ((chamberH - zTop) <= 0.1)
            ? (vBounds.zoneH - gTop - vBounds.insetZ0Rel)
            : (zTop - 1.5);
          if ((chamberH - zTop) <= 0.1 && !dOvT) facZ1Rel = chamberH - gTop;
        } else {
          const gTop = Math.max(0, parseFloat(scfg.gap_top) || 0);
          const capT2 = scfg.has_top ? t : 0;
          facZ1Rel = zTop - capT2 - gTop;
        }
        ovExtraTop = Math.max(ovExtraTop, facZ1Rel - shelfBotRel);
      }
    }
  }

  const sklDiff = bCfg.sklDiff;
  const availBoxD = innerBackY - boxY0 - 5.0;
  let nl = 250;
  if (scfg.nl_mode === 'auto') {
    const std = [550, 500, 450, 400, 350, 300, 270, 250];
    nl = std.find(len => (len - sklDiff) <= availBoxD) || 250;
  } else {
    nl = Math.max(250, parseFloat(scfg.nl_mode) || 250);
  }
  const skl = nl - sklDiff;

  const isHdfGroove = bCfg.supportsHdfGroove && dm.bottom_mode === 'hdf_groove';
  const grooveSb = isHdfGroove ? Math.max(0, parseFloat(dm.hdf_groove_setback) || 0) : 0;
  const bottomDrop = isHdfGroove ? Math.max(bCfg.bottomDrop, grooveSb) : bCfg.bottomDrop;
  const manualSideH = parseFloat(scfg.box_side_h) || 0;
  let boxSideHeights = [];
  if (facHeights && facHeights.length > 0) {
    if (manualSideH > 0) {
      const fixedH = Math.max(30, manualSideH);
      boxSideHeights = facHeights.map(() => fixedH);
    } else {
      const botDropComp = bCfg.facadeBotToBottom ? bCfg.bottomDrop : 0;
      boxSideHeights = facHeights.map((fh, i) => {
        const effBotOff = bCfg.facadeBotOff + (i === 0 ? ovExtraBot : 0);
        const effTopOff = bCfg.facadeTopOff + (i === n - 1 ? ovExtraTop : 0);
        return Math.max(45, fh - effBotOff - effTopOff + botDropComp);
      });
    }
  }

  const boxDspT = Math.max(12, parseFloat(dm.box_dsp_t) || 18);
  const botDx = isHdfGroove ? (skw + 18) : skw;
  const botDy = isHdfGroove ? skl : (skl - boxDspT);
  const botDz = isHdfGroove ? hdfT : (parseFloat(dm.bottom_t) || 18);

  if (modDepth <= 150) err = 'Недостатня глибина шафи для модуля шухляд (потрібно > 150 мм).';
  else if (skw <= 20) err = 'Замала ширина секції для ящика шухляди.';
  else if (skl > availBoxD + 0.1) err = `Глибина ящика (${skl} мм) не поміщається за фасадом (доступно ${Math.max(0, Math.floor(availBoxD))} мм)!`;

  return {
    brandLabel: bCfg.shortLabel,
    isOverlay,
    isHdfGroove,
    zStart,
    zTop,
    chamberH,
    lw: Math.round(lw * 10) / 10,
    skw: Math.round(skw * 10) / 10,
    boxW: Math.round(boxW * 10) / 10,
    nl,
    skl,
    availBoxD: Math.max(0, Math.floor(availBoxD)),
    facW: Math.round(facW * 10) / 10,
    facHeights,
    boxSideHeights,
    bottomDrop,
    botDx: Math.round(botDx * 10) / 10,
    botDy: Math.round(botDy * 10) / 10,
    botDz: Math.round(botDz * 10) / 10,
    err
  };
}

function getAllActiveDrawerBoundsJS() {
  const dm = state.drawer_mod;
  if (!dm || !dm.enabled) return {};
  const vBounds = getZoneVerticalBoundsJS('main');
  const chamberH = Math.max(100, vBounds.insetZ1Rel - vBounds.insetZ0Rel);
  const numSecs = state.div_main + 1;
  const map = {};

  for (let i = 0; i < numSecs; i++) {
    const scfg = dm.sections[i];
    if (!scfg || !scfg.enabled) continue;
    const fullH = !!scfg.full_height;
    const z0 = fullH ? 0 : Math.max(0, Math.min(parseFloat(scfg.z_start) || 0, chamberH));
    const z1 = fullH ? chamberH : Math.max(50, Math.min(parseFloat(scfg.z_top) || 800, chamberH));
    if (z1 > z0 + 40) {
      map[i] = { z0, z1 };
    }
  }
  return map;
}

const drawerUi = {
  materialsOpen: false,
  summaryOpen: false,
  copyOpen: false
};

function toggleDrawerMaterials() {
  drawerUi.materialsOpen = !drawerUi.materialsOpen;
  renderDrawerModule();
}

function toggleDrawerSummaryDetails() {
  drawerUi.summaryOpen = !drawerUi.summaryOpen;
  refreshDrawerStickyBar();
}

function toggleDrawerCopyBar() {
  drawerUi.copyOpen = !drawerUi.copyOpen;
  renderDrawerModule();
}

function renderDrawerModule() {
  const container = document.getElementById('drawer_mod_container');
  if (!container) return;

  const dm = state.drawer_mod;
  const bCfg = getDrawerBrandCfg();
  const isOverlay = dm.drawer_mount === 'overlay';
  const vBounds = getZoneVerticalBoundsJS('main');
  const chamberH = Math.max(100, vBounds.insetZ1Rel - vBounds.insetZ0Rel);
  const numSecs = state.div_main + 1;
  while (dm.sections.length < numSecs) dm.sections.push(makeDefaultSectionDrawer(false));
  if (state.active_drawer_sec >= numSecs) state.active_drawer_sec = 0;
  const sIdx = state.active_drawer_sec;
  const scfg = dm.sections[sIdx];

  const isHdfBot = bCfg.supportsHdfGroove && dm.bottom_mode === 'hdf_groove';
  const matMeta = isHdfBot
    ? `${dm.facade_t} / ${dm.box_dsp_t} / ЛХДФ`
    : `${dm.facade_t} / ${dm.box_dsp_t} / ${dm.bottom_t} мм`;

  let html = `
    <div data-highlight="drawers_all">
      <div class="zebra-band zebra-white zebra-band-tight">
        <div class="row">
          <label class="main-toggle-lbl">Шухляди в шафі</label>
          <div class="seg">
            <button class="${!dm.enabled ? 'active' : ''}" onclick="setDrawerModField('enabled', false, true)">Вимкнено</button>
            <button class="${dm.enabled ? 'active' : ''}" onclick="setDrawerModField('enabled', true, true)">Увімкнено</button>
          </div>
        </div>
      </div>
  `;

  if (dm.enabled) {
    html += `
      <div class="zebra-band zebra-gray">
        <div class="dr-group-card" style="margin-top:0;">
          <div class="dr-group-title">
            <span>1. Загальне (на всю шафу)</span>
            <span class="muted-meta">${bCfg.shortLabel}</span>
          </div>

          <div class="row">
            <label>Направляючі</label>
            <div class="seg">
              <button class="${dm.brand === 'blum_tandem' ? 'active' : ''}" onclick="setDrawerBrand('blum_tandem')">Blum Tandem</button>
              <button class="${dm.brand === 'muller_telescopic' ? 'active' : ''}" onclick="setDrawerBrand('muller_telescopic')">Muller телескоп.</button>
            </div>
          </div>

          <div class="row">
            <label>Розташування</label>
            <div class="seg">
              <button class="${!isOverlay ? 'active' : ''}" title="Внутрішні шухляди, сховані за дверцятами/фасадами шафи" onclick="setDrawerMount('inset')">За фасадами</button>
              <button class="${isOverlay ? 'active' : ''}" title="Зовнішні шухляди, розташовані спереду разом із фасадами" onclick="setDrawerMount('overlay')">Зовнішні</button>
            </div>
          </div>
    `;

    if (isOverlay) {
      const fmLinked = !!(state.facades_main && state.facades_main.enabled);
      const ovAllOverlay = fmLinked
        ? (state.facades_main.over_left && state.facades_main.over_right && state.facades_main.over_top && state.facades_main.over_bottom)
        : (dm.ov_over_left && dm.ov_over_right && dm.ov_over_top && dm.ov_over_bottom);
      const ovGapLabel = dm.overlay_system === 'tip_on' ? `${bCfg.ovGapTipOn} мм` : `${bCfg.ovGapBlumotion} мм`;

      const edgeBtn = (sideKey, gapKey, name) => {
        const on = !!dm[sideKey];
        const gVal = dm[gapKey];
        const tip = on
          ? `${name}: накладається на край корпусу (клік — зробити вкладним)`
          : `${name}: вкладний усередину корпусу (клік — накласти на край)`;
        return `
          <button type="button" class="dr-edge-toggle ${on ? 'is-on' : ''}" title="${tip}" onclick="setDrawerOverlaySide('${sideKey}', ${!on})">${name}</button>
          <div class="dr-edge-step">
            <button type="button" onclick="stepDrawerOvGap('${gapKey}', -0.5, ${!on})" title="−0.5 мм">−</button>
            <input type="number" id="dr_ov_inp_${gapKey}" ${on ? '' : 'min="0"'} step="0.5" value="${gVal}" title="${on ? 'Відступ / виступ (мм)' : 'Зазор (мм)'}" oninput="setDrawerModField('${gapKey}', ${on ? 'parseNum(this.value,0)' : 'Math.max(0, parseNum(this.value,0))'}, false)">
            <button type="button" onclick="stepDrawerOvGap('${gapKey}', 0.5, ${!on})" title="+0.5 мм">+</button>
          </div>
        `;
      };

      html += `<div style="margin-top:8px; padding-top:6px; border-top:1px solid #f1f5f9;">`;
      if (fmLinked) {
        html += `
          <div class="dr-linked-note" style="margin-top:0;">
            <span>✓ Краї та зазори (Кришка / Ліва / Права / Дно) беруться із вкладки <b>«Фасади»</b></span>
            <button type="button" class="dr-mini-btn" onclick="switchMainTab('facades', document.getElementById('tab_facades'))">Фасади →</button>
          </div>
        `;
      } else {
        html += `
          <div class="dr-preset-strip">
            <span style="font-size:11px; font-weight:600; color:#475569;">Як фасад лягає на край корпусу:</span>
            <div class="inline-row-sm">
              <button type="button" class="dr-mini-btn" onclick="setDrawerOvAllSides(true)">Усі накл.</button>
              <button type="button" class="dr-mini-btn" onclick="setDrawerOvAllSides(false)">Усі вкладн.</button>
            </div>
          </div>

          ${renderEdgeBoxHtml({
            top: edgeBtn('ov_over_top', 'ov_gap_top', 'Кришка'),
            left: edgeBtn('ov_over_left', 'ov_gap_left', 'Ліва'),
            centerTitle: 'Корпус',
            centerSub: EDGE_BOX_LEGEND_HTML,
            right: edgeBtn('ov_over_right', 'ov_gap_right', 'Права'),
            bottom: edgeBtn('ov_over_bottom', 'ov_gap_bottom', 'Дно')
          })}
        `;
      }
      html += `
          <div class="row" style="margin-top:7px;">
            <label>Зазор за фасадом (${ovGapLabel})</label>
            <div class="seg">
              <button class="${dm.overlay_system === 'blumotion' ? 'active' : ''}" onclick="setDrawerOverlaySystem('blumotion')">Доводчик</button>
              <button class="${dm.overlay_system === 'tip_on' ? 'active' : ''}" onclick="setDrawerOverlaySystem('tip_on')">Tip-On</button>
            </div>
          </div>
      `;

      if (!ovAllOverlay) {
        html += `
          <div class="row" style="margin-top:6px;">
            <label>Глибина вкладання від торця (мм)</label>
            ${stepWrapHtml(`<input type="number" min="0" step="0.5" value="${dm.ov_inset_depth}" oninput="setDrawerModField('ov_inset_depth', Math.max(0, parseFloat(this.value)||0), false)">`, 0.5, 0)}
          </div>
        `;
      }

      if (state.facades_main && state.facades_main.enabled && drawerModHasAnyActiveSectionJS()) {
        html += `<div class="dr-hint-ok">✓ Основні фасади автоматично обходять секції із зовнішніми шухлядами</div>`;
      }

      html += `</div>`;
    }

    // Згортаний блок: матеріали та товщини
    html += `
      <button type="button" class="dr-acc-btn ${drawerUi.materialsOpen ? 'open' : ''}" onclick="toggleDrawerMaterials()">
        <span>Матеріали та товщини</span>
        <span class="dr-acc-meta">${matMeta}</span>
        <span>${drawerUi.materialsOpen ? '▴' : '▾'}</span>
      </button>
    `;

    if (drawerUi.materialsOpen) {
      html += `
        <div class="dr-acc-body">
          <div class="dr-3gaps" style="margin-top:0;">
            <div class="dr-gap-cell">
              <span>Фасад (мм)</span>
              <input type="number" min="10" step="0.5" value="${dm.facade_t}" oninput="setDrawerModField('facade_t', Math.max(10, parseFloat(this.value)||18), false)">
            </div>
            <div class="dr-gap-cell">
              <span>Боковини (мм)</span>
              <input type="number" min="12" step="0.5" value="${dm.box_dsp_t}" oninput="setDrawerModField('box_dsp_t', Math.max(12, parseFloat(this.value)||18), false)">
            </div>
            <div class="dr-gap-cell">
              <span>${isHdfBot ? 'Паз ЛХДФ' : 'Дно ДСП'} (мм)</span>
              ${isHdfBot
                ? stepWrapHtml(`<input type="number" min="0" step="0.5" value="${dm.hdf_groove_setback}" title="Відступ пазу під ЛХДФ знизу" oninput="setDrawerModField('hdf_groove_setback', Math.max(0, parseFloat(this.value)||0), false)">`, 0.5, 0)
                : `<input type="number" min="10" step="0.5" value="${dm.bottom_t}" oninput="setDrawerModField('bottom_t', Math.max(10, parseFloat(this.value)||18), false)">`}
            </div>
          </div>
      `;

      if (bCfg.supportsHdfGroove) {
        html += `
          <div class="row" style="margin-top:7px;">
            <label>Дно ящика</label>
            <div class="seg">
              <button class="${!isHdfBot ? 'active' : ''}" onclick="setDrawerModField('bottom_mode', 'dsp_inset', true)">Вкладне (ДСП)</button>
              <button class="${isHdfBot ? 'active' : ''}" onclick="setDrawerModField('bottom_mode', 'hdf_groove', true)">ЛХДФ у паз</button>
            </div>
          </div>
        `;
      }

      if (!isOverlay) {
        html += `
          <div class="row" style="margin-top:7px;">
            <label>Бічний зазор фасаду (мм)</label>
            ${stepWrapHtml(`<input type="number" min="0" step="0.5" value="${dm.side_gap_lr}" oninput="setDrawerModField('side_gap_lr', Math.max(0, parseFloat(this.value)||0), false)">`, 0.5, 0)}
          </div>
        `;
      }

      html += `</div>`;
    }

    html += `</div></div>`;

    // КРОК 2: СЕКЦІЯ
    html += `<div class="zebra-band zebra-white">`;
    if (numSecs > 1) {
      html += `<div class="sec-tabs" style="margin-top:0;">`;
      for (let i = 0; i < numSecs; i++) {
        const sActive = dm.sections[i] && dm.sections[i].enabled;
        const badge = sActive ? ' ✓' : '';
        html += `<div class="sec-tab ${i === sIdx ? 'active' : ''}" onclick="switchDrawerSection(${i}, this)">Секція ${i + 1}${badge}</div>`;
      }
      html += `</div>`;
    }

    const secTitle = numSecs > 1 ? `Секція ${sIdx + 1}` : 'Секція шухляд';
    const secTag = `drawers_sec_${sIdx + 1}`;
    html += `
      <div class="sub-panel" style="margin-top:0;" data-highlight="${secTag}">
        <div class="row">
          <label><b>2. ${secTitle}</b></label>
          <div style="display:flex; align-items:center; gap:6px;">
            ${(numSecs > 1 && scfg.enabled)
              ? `<button type="button" class="dr-mini-btn accent" onclick="toggleDrawerCopyBar()" title="Скопіювати налаштування цієї секції в іншу">Копія ▾</button>`
              : ''}
            <div class="seg">
              <button class="${!scfg.enabled ? 'active' : ''}" onclick="setDrawerSecField(${sIdx}, 'enabled', false, true)">Немає</button>
              <button class="${scfg.enabled ? 'active' : ''}" onclick="setDrawerSecField(${sIdx}, 'enabled', true, true)">Є шухляди</button>
            </div>
          </div>
        </div>
    `;

    if (numSecs > 1 && scfg.enabled && drawerUi.copyOpen) {
      let targetsHtml = '';
      for (let j = 0; j < numSecs; j++) {
        if (j === sIdx) continue;
        targetsHtml += `<button type="button" class="dr-mini-btn" onclick="copyDrawerSectionTo(${sIdx}, ${j})">→ Секція ${j + 1}</button>`;
      }
      html += `
        <div class="dr-copy-bar">
          <span>Скопіювати в:</span>
          ${targetsHtml}
        </div>
      `;
    }

    if (scfg.enabled) {
      const fullH = !!scfg.full_height;
      const zStartVal = fullH ? 0 : Math.min(parseFloat(scfg.z_start) || 0, chamberH);
      const zTopVal = fullH ? Math.round(chamberH) : Math.min(parseFloat(scfg.z_top) || 800, chamberH);
      const n = Math.max(1, Math.min(12, parseInt(scfg.num_drawers, 10) || 1));
      while (scfg.fixed_sizes.length < n) scfg.fixed_sizes.push(null);
      scfg.fixed_sizes.length = n;

      // Кількість шухляд (зручний степер) + висота зони
      html += `
        <div class="dr-group-card">
          <div class="row">
            <label>Кількість шухляд</label>
            <div class="dr-stepper">
              <button type="button" ${n <= 1 ? 'disabled' : ''} onclick="stepDrawerSecCount(${sIdx}, -1)">−</button>
              <span class="dr-stepper-val">${n}</span>
              <button type="button" ${n >= 12 ? 'disabled' : ''} onclick="stepDrawerSecCount(${sIdx}, 1)">+</button>
            </div>
          </div>

          <div class="row" style="margin-top:4px; padding-top:6px; border-top:1px solid #f1f5f9;">
            <label class="chk" style="flex:none;">
              <input type="checkbox" ${fullH ? 'checked' : ''} onchange="setDrawerSecFullHeight(${sIdx}, this.checked)">
              <span>Вся висота (${Math.round(chamberH)} мм)</span>
            </label>
            <div style="display:flex; align-items:center; gap:4px;">
              <span style="font-size:11px; color:#64748b;">Від</span>
              <input type="number" min="0" max="${Math.round(chamberH)}" step="1" value="${zStartVal}" style="width:58px;" ${fullH ? 'disabled' : ''} oninput="setDrawerSecField(${sIdx}, 'z_start', Math.max(0, parseFloat(this.value)||0), false)">
              <span style="font-size:11px; color:#64748b;">до</span>
              <input type="number" min="50" max="${Math.round(chamberH)}" step="1" value="${zTopVal}" style="width:58px;" ${fullH ? 'disabled' : ''} oninput="setDrawerSecField(${sIdx}, 'z_top', Math.max(50, parseFloat(this.value)||800), false)">
            </div>
          </div>
        </div>
      `;

      // Внутрішній каркас (квадратиком!) — лише для шухляд «За фасадами»
      if (!isOverlay) {
        const slT = parseFloat(scfg.side_left_t) || 18;
        const srT = parseFloat(scfg.side_right_t) || 18;

        html += `
          <div class="dr-group-card" data-highlight="${secTag}_frame">
            <div class="dr-group-title">
              <span>3. Внутрішній каркас (за фасадами)</span>
              <span class="muted-meta">клік по стороні</span>
            </div>

            ${renderEdgeBoxHtml({
              isFrame: true,
              top: `<button type="button" class="dr-edge-toggle ${scfg.has_top ? 'is-on' : ''}" onclick="setDrawerSecField(${sIdx}, 'has_top', ${!scfg.has_top}, true)">Кришка</button>`,
              left: `
                <button type="button" class="dr-edge-toggle ${scfg.has_left ? 'is-on' : ''}" onclick="setDrawerSecField(${sIdx}, 'has_left', ${!scfg.has_left}, true)">Ліва</button>
                ${scfg.has_left ? `
                  <div class="seg" style="width:80px;">
                    <button style="padding:2px 4px; font-size:10px;" class="${slT === 18 ? 'active' : ''}" onclick="setDrawerSecField(${sIdx}, 'side_left_t', 18, true)">18</button>
                    <button style="padding:2px 4px; font-size:10px;" class="${slT === 36 ? 'active' : ''}" onclick="setDrawerSecField(${sIdx}, 'side_left_t', 36, true)">36</button>
                  </div>
                ` : ''}
              `,
              centerTitle: 'Каркас',
              right: `
                <button type="button" class="dr-edge-toggle ${scfg.has_right ? 'is-on' : ''}" onclick="setDrawerSecField(${sIdx}, 'has_right', ${!scfg.has_right}, true)">Права</button>
                ${scfg.has_right ? `
                  <div class="seg" style="width:80px;">
                    <button style="padding:2px 4px; font-size:10px;" class="${srT === 18 ? 'active' : ''}" onclick="setDrawerSecField(${sIdx}, 'side_right_t', 18, true)">18</button>
                    <button style="padding:2px 4px; font-size:10px;" class="${srT === 36 ? 'active' : ''}" onclick="setDrawerSecField(${sIdx}, 'side_right_t', 36, true)">36</button>
                  </div>
                ` : ''}
              `,
              bottom: `<button type="button" class="dr-edge-toggle ${scfg.has_bottom ? 'is-on' : ''}" onclick="setDrawerSecField(${sIdx}, 'has_bottom', ${!scfg.has_bottom}, true)">Дно</button>`
            })}

            <div class="row" style="margin-top:7px;">
              <label>Уступ спереду від площини (мм)</label>
              ${stepWrapHtml(`<input type="number" min="0" step="0.5" value="${scfg.front_recess}" oninput="setDrawerSecField(${sIdx}, 'front_recess', Math.max(0, parseNum(this.value,0)), false)">`, 0.5, 0)}
            </div>
          </div>
        `;
      }

      // КРОК 3/4: Ящики, зазори та висоти
      const sum = computeSectionDrawerSummary(sIdx);
      const nlOptions = ['auto', '550', '500', '450', '400', '350', '300', '270', '250'];
      const nlSelectHtml = nlOptions.map(opt => {
        const lbl = opt === 'auto' ? `Авто (${sum ? sum.nl + ' мм' : ''})` : `${opt} мм (SKL ${parseInt(opt, 10) - bCfg.sklDiff})`;
        return `<option value="${opt}" ${String(scfg.nl_mode) === opt ? 'selected' : ''}>${lbl}</option>`;
      }).join('');
      const sideHVal = (scfg.box_side_h !== null && scfg.box_side_h !== undefined && parseFloat(scfg.box_side_h) > 0) ? scfg.box_side_h : '';
      const hasManualHeights = scfg.fixed_sizes.some(v => v !== null && v !== undefined && parseFloat(v) > 0);

      html += `
        <div class="dr-group-card">
          <div class="dr-group-title">
            <span>${isOverlay ? '3' : '4'}. Ящики, зазори та висоти</span>
          </div>

          <div class="dr-2inputs" style="margin-top:0;">
            <div class="dr-field-stack">
              <label>Довжина направляючої (NL)</label>
              <select onchange="setDrawerSecField(${sIdx}, 'nl_mode', this.value, true)">
                ${nlSelectHtml}
              </select>
            </div>
            <div class="dr-field-stack">
              <label>Висота боковини (мм)</label>
              <input type="number" min="30" step="1" placeholder="Авто" value="${sideHVal}" oninput="setDrawerSecBoxSideH(${sIdx}, this.value)">
            </div>
          </div>
      `;

      if (isOverlay) {
        html += `
          <div class="row" style="margin-top:8px;">
            <label>Зазор між фасадами шухляд (мм)</label>
            ${stepWrapHtml(`<input type="number" min="0" step="0.5" value="${scfg.gap_between}" oninput="setDrawerSecField(${sIdx}, 'gap_between', Math.max(0, parseFloat(this.value)||0), false)">`, 0.5, 0)}
          </div>
        `;
      } else {
        const isTipOn = (scfg.opening_system === 'tip_on');
        html += `
          <div class="row" style="margin-top:8px;">
            <label>Відкривання (зазори)</label>
            <div class="seg">
              <button class="${!isTipOn ? 'active' : ''}" onclick="setDrawerSecOpening(${sIdx}, 'handle')">За фасад</button>
              <button class="${isTipOn ? 'active' : ''}" onclick="setDrawerSecOpening(${sIdx}, 'tip_on')">Tip-On</button>
            </div>
          </div>
          <div class="row" style="margin-top:6px;">
            <label>Над верхньою шухлядою (мм)</label>
            ${stepWrapHtml(`<input type="number" min="0" step="0.5" value="${scfg.gap_top}" oninput="setDrawerSecField(${sIdx}, 'gap_top', Math.max(0, parseNum(this.value,0)), false)">`, 0.5, 0)}
          </div>
          <div class="row">
            <label>Між шухлядами (мм)</label>
            ${stepWrapHtml(`<input type="number" min="0" step="0.5" value="${scfg.gap_between}" oninput="setDrawerSecField(${sIdx}, 'gap_between', Math.max(0, parseNum(this.value,0)), false)">`, 0.5, 0)}
          </div>
          <div class="row">
            <label>Під нижньою шухлядою (мм)</label>
            ${stepWrapHtml(`<input type="number" min="0" step="0.5" value="${scfg.gap_bottom}" oninput="setDrawerSecField(${sIdx}, 'gap_bottom', Math.max(0, parseNum(this.value,0)), false)">`, 0.5, 0)}
          </div>
        `;
      }

      html += `
          <div style="margin-top:8px; padding-top:6px; border-top:1px solid #f1f5f9;">
            <div class="sub-title">
              <span>Висота кожного фасаду (знизу вгору)</span>
              ${hasManualHeights
                ? `<button type="button" class="dr-mini-btn accent" onclick="resetDrawerSecFixedSizes(${sIdx})">Порівну (Авто)</button>`
                : `<span style="font-weight:500; color:#64748b;">пусто = Авто</span>`}
            </div>
      `;

      for (let i = 0; i < n; i++) {
        const fVal = (scfg.fixed_sizes[i] !== null && scfg.fixed_sizes[i] !== undefined) ? scfg.fixed_sizes[i] : '';
        const calcH = (sum && sum.facHeights && sum.facHeights[i]) ? Math.round(sum.facHeights[i] * 10) / 10 : '—';
        const subTag = `drawer_s${sIdx + 1}_${i + 1}`;
        html += `
          <div class="dr-fac-row" data-highlight="${subTag}">
            <span style="font-size:12px;">Шухляда ${i + 1}:</span>
            <input type="number" min="36" step="1" placeholder="Авто" value="${fVal}" style="width:68px;" oninput="setDrawerSecFixedSize(${sIdx}, ${i}, this.value)">
            <span class="gap-badge">${calcH} мм</span>
          </div>
        `;
      }

      html += `</div></div>`;
    }

    html += `</div></div>`;
  }

  html += `</div>`;
  container.innerHTML = html;
  refreshDrawerStickyBar();
}

function refreshDrawerStickyBar() {
  const bar = document.getElementById('drawer_sticky_bar');
  if (!bar) return;

  const drawersPane = document.getElementById('pane_drawers');
  const isDrawersTabActive = !!(drawersPane && drawersPane.classList.contains('active'));
  const dm = state.drawer_mod;
  const sIdx = state.active_drawer_sec;
  const scfg = dm && dm.sections ? dm.sections[sIdx] : null;

  if (!isDrawersTabActive || !dm.enabled || !scfg || !scfg.enabled) {
    bar.classList.add('hidden');
    bar.innerHTML = '';
    return;
  }

  const sum = computeSectionDrawerSummary(sIdx);
  if (!sum) {
    bar.classList.add('hidden');
    bar.innerHTML = '';
    return;
  }

  bar.classList.remove('hidden');
  if (sum.err) {
    bar.classList.add('is-error');
    bar.innerHTML = `
      <div class="dr-sticky-head">
        <span class="dr-sticky-text">⚠️ ${sum.err}</span>
      </div>
    `;
    return;
  }

  bar.classList.remove('is-error');
  const boxHList = sum.boxSideHeights.map(h => Math.round(h)).join(' / ');
  const botLabel = sum.isHdfGroove ? 'Дно ящика (ЛХДФ в паз)' : 'Дно ящика (ДСП)';
  const roundedHs = sum.boxSideHeights.map(h => Math.round(h));
  const uniqueHs = [...new Set(roundedHs)];
  const boxHDisp = uniqueHs.length === 1 ? `${uniqueHs[0]}` : roundedHs.join('/');
  const summaryShort = `NL ${sum.nl} • Бок ${sum.skl}×${boxHDisp} • Фасад ${sum.facW} мм`;

  bar.innerHTML = `
    <div class="dr-sticky-head">
      <span class="dr-sticky-text">${summaryShort}</span>
      <button type="button" class="dr-mini-btn accent" onclick="toggleDrawerSummaryDetails()">${drawerUi.summaryOpen ? 'Сховати ▴' : 'Деталі ▾'}</button>
    </div>
    ${drawerUi.summaryOpen ? `
      <div class="dr-sticky-details">
        • <b>${sum.brandLabel}</b> • ${sum.isOverlay ? 'Зовнішні' : 'За фасадами'} | Просвіт (LW): <b>${sum.lw} мм</b><br>
        • Направляюча NL: <b>${sum.nl} мм</b> (SKL = ${sum.skl} мм; доступно: ${sum.availBoxD} мм)<br>
        • Боковини: <b>${sum.skl} × ${boxHList} мм</b> | Задня стінка: <b>${sum.skw} мм</b><br>
        • ${botLabel}: <b>${sum.botDx} × ${sum.botDy} × ${sum.botDz} мм</b><br>
        • Ширина фасаду: <b>${sum.facW} мм</b>
      </div>
    ` : ''}
  `;
}

function refreshDrawerSummaryOnly() {
  const sIdx = state.active_drawer_sec;
  const sum = computeSectionDrawerSummary(sIdx);
  const scfg = state.drawer_mod.sections[sIdx];

  if (sum && sum.facHeights) {
    const badges = document.querySelectorAll('#drawer_mod_container .dr-fac-row .gap-badge');
    sum.facHeights.forEach((fh, idx) => {
      if (badges[idx]) badges[idx].textContent = (Math.round(fh * 10) / 10) + ' мм';
    });
  }

  if (scfg && scfg.nl_mode === 'auto' && sum) {
    const nlAutoOpt = document.querySelector('#drawer_mod_container select option[value="auto"]');
    if (nlAutoOpt) nlAutoOpt.textContent = `Авто (${sum.nl} мм)`;
  }

  refreshDrawerStickyBar();
}

function setDrawerModField(field, val, rerender) {
  state.drawer_mod[field] = val;
  renderDividerSections();
  renderShelfZone();
  if (typeof renderFacadeZone === 'function') renderFacadeZone();
  if (rerender) renderDrawerModule();
  else refreshDrawerSummaryOnly();
  sync();
}

function setDrawerBrand(brandKey) {
  state.drawer_mod.brand = brandKey;
  const bCfg = getDrawerBrandCfg();
  if (!bCfg.supportsHdfGroove) {
    state.drawer_mod.bottom_mode = 'dsp_inset';
  }
  renderDrawerModule();
  sync();
}

function setDrawerMount(mountType) {
  state.drawer_mod.drawer_mount = mountType;
  renderDividerSections();
  renderDrawerModule();
  renderShelfZone();
  if (typeof renderFacadeZone === 'function') renderFacadeZone();
  sync();
  if (mountType === 'overlay') {
    triggerFacadeBackConflictWarning('main');
  }
}

function setDrawerOverlaySide(sideKey, checked) {
  state.drawer_mod[sideKey] = !!checked;
  const gapMap = {
    ov_over_left: 'ov_gap_left',
    ov_over_right: 'ov_gap_right',
    ov_over_top: 'ov_gap_top',
    ov_over_bottom: 'ov_gap_bottom'
  };
  const gKey = gapMap[sideKey];
  if (!checked && gKey && (parseFloat(state.drawer_mod[gKey]) || 0) < 0) {
    state.drawer_mod[gKey] = 0;
  }
  renderDividerSections();
  renderDrawerModule();
  renderShelfZone();
  sync();
  triggerFacadeBackConflictWarning('main');
}

function setDrawerOvAllSides(overlayOn) {
  const dm = state.drawer_mod;
  ['ov_over_left', 'ov_over_right', 'ov_over_top', 'ov_over_bottom'].forEach(k => {
    dm[k] = !!overlayOn;
  });
  if (!overlayOn) {
    ['ov_gap_left', 'ov_gap_right', 'ov_gap_top', 'ov_gap_bottom'].forEach(gk => {
      if ((parseFloat(dm[gk]) || 0) < 0) dm[gk] = 0;
    });
  }
  renderDividerSections();
  renderDrawerModule();
  renderShelfZone();
  sync();
  triggerFacadeBackConflictWarning('main');
}

function setDrawerOvGapPreset(gapKey, val) {
  state.drawer_mod[gapKey] = val;
  renderDividerSections();
  renderDrawerModule();
  sync();
}

function stepDrawerOvGap(gapKey, delta, clampZero) {
  const cur = parseFloat(state.drawer_mod[gapKey]) || 0;
  let next = Math.round((cur + delta) * 10) / 10;
  if (clampZero && next < 0) next = 0;
  state.drawer_mod[gapKey] = next;
  const inp = document.getElementById(`dr_ov_inp_${gapKey}`);
  if (inp) inp.value = next;
  renderDividerSections();
  renderShelfZone();
  refreshDrawerSummaryOnly();
  sync();
}

function setDrawerOverlaySystem(sys) {
  state.drawer_mod.overlay_system = sys;
  const targetGap = (sys === 'tip_on') ? 3 : 30;
  if (Array.isArray(state.drawer_mod.sections)) {
    state.drawer_mod.sections.forEach(sec => {
      sec.gap_between = targetGap;
    });
  }
  renderDrawerModule();
  sync();
}

function switchDrawerSection(secIdx, el) {
  state.active_drawer_sec = secIdx;
  drawerUi.copyOpen = false;
  if (el && el.parentElement) {
    Array.from(el.parentElement.children).forEach(t => t.classList.remove('active'));
    el.classList.add('active');
  }
  renderDrawerModule();
}

function copyDrawerSectionTo(fromIdx, toIdx) {
  const src = state.drawer_mod.sections[fromIdx];
  if (!src) return;
  const clone = JSON.parse(JSON.stringify(src));
  clone.enabled = true;
  state.drawer_mod.sections[toIdx] = clone;
  state.active_drawer_sec = toIdx;
  drawerUi.copyOpen = false;
  renderDividerSections();
  renderShelfZone();
  if (typeof renderFacadeZone === 'function') renderFacadeZone();
  renderDrawerModule();
  sync();
}

function setDrawerSecField(secIdx, field, val, rerender) {
  state.drawer_mod.sections[secIdx][field] = val;
  if (field === 'enabled') renderDividerSections();
  renderShelfZone();
  if (typeof renderFacadeZone === 'function') renderFacadeZone();
  if (rerender) renderDrawerModule();
  else refreshDrawerSummaryOnly();
  sync();
}

function setDrawerSecFullHeight(secIdx, isFull) {
  const scfg = state.drawer_mod.sections[secIdx];
  scfg.full_height = !!isFull;
  if (isFull) {
    const vBounds = getZoneVerticalBoundsJS('main');
    const chamberH = Math.max(100, vBounds.insetZ1Rel - vBounds.insetZ0Rel);
    scfg.z_start = 0;
    scfg.z_top = Math.round(chamberH);
  }
  renderShelfZone();
  if (typeof renderFacadeZone === 'function') renderFacadeZone();
  renderDrawerModule();
  sync();
}

function setDrawerSecBoxSideH(secIdx, val) {
  const parsed = parseFloat(val);
  state.drawer_mod.sections[secIdx].box_side_h = (!isNaN(parsed) && parsed >= 30) ? parsed : null;
  refreshDrawerSummaryOnly();
  sync();
}

function setDrawerSecOpening(secIdx, sys) {
  const scfg = state.drawer_mod.sections[secIdx];
  scfg.opening_system = sys;
  if (sys === 'tip_on') {
    scfg.gap_between = 3.0;
    scfg.gap_top = 3.0;
    scfg.gap_bottom = 3.0;
  } else {
    scfg.gap_between = 30.0;
    scfg.gap_top = 30.0;
    scfg.gap_bottom = 3.0;
  }
  renderDrawerModule();
  sync();
}

function stepDrawerSecCount(secIdx, delta) {
  const scfg = state.drawer_mod.sections[secIdx];
  changeDrawerSecCount(secIdx, (parseInt(scfg.num_drawers, 10) || 1) + delta);
}

function changeDrawerSecCount(secIdx, val) {
  const scfg = state.drawer_mod.sections[secIdx];
  const n = Math.max(1, Math.min(12, parseInt(val, 10) || 1));
  scfg.num_drawers = n;
  while (scfg.fixed_sizes.length < n) scfg.fixed_sizes.push(null);
  scfg.fixed_sizes.length = n;
  renderDrawerModule();
  sync();
}

function setDrawerSecFixedSize(secIdx, itemIdx, val) {
  const scfg = state.drawer_mod.sections[secIdx];
  const parsed = parseFloat(val);
  scfg.fixed_sizes[itemIdx] = (!isNaN(parsed) && parsed > 0) ? parsed : null;
  refreshDrawerSummaryOnly();
  sync();
}

function resetDrawerSecFixedSizes(secIdx) {
  const scfg = state.drawer_mod.sections[secIdx];
  if (!scfg) return;
  scfg.fixed_sizes = scfg.fixed_sizes.map(() => null);
  renderDrawerModule();
  sync();
}

// ---------------------------------------------------------------
// РЕНДЕРИНГ ВНУТРІШНІХ СТІЙОК
// ---------------------------------------------------------------
function renderDividerSections() {
  ['main', 'ent'].forEach(zone => {
    const container = document.getElementById(zone === 'main' ? 'div_main_secs_container' : 'div_ent_secs_container');
    if (!container) return;

    const divCount = zone === 'main' ? state.div_main : state.div_entresol;
    if (divCount <= 0) {
      container.innerHTML = '';
      return;
    }

    const t = parseFloat(document.getElementById('thickness').value) || 18;
    const w = getEffectiveCarcassWidthJS();
    const innerW = Math.max(20, w - 2 * t);
    const rawArr = zone === 'main' ? state.div_main_widths : state.div_ent_widths;
    const offArr = zone === 'main' ? state.div_main_offsets : state.div_ent_offsets;
    const numSecs = divCount + 1;
    while (rawArr.length < numSecs) rawArr.push('');
    rawArr.length = numSecs;
    while (offArr.length < divCount) offArr.push(0);
    offArr.length = divCount;

    const divRes = resolveZoneDividersJS(zone);
    const manualCalc = divRes.mode === 'manual' ? computeShelfGapsJS(innerW, divCount, t, rawArr) : null;
    const narrowWarn = divRes.sections.some(s => s.w < 60);
    const hlTag = zone === 'main' ? 'dividers_main' : 'dividers_ent';

    let html = `
      <div class="sub-panel" data-highlight="${hlTag}">
        <div class="sub-title">
          <span>Ширина секцій зліва направо (пусто = Авто)</span>
          <span style="font-weight:500; color:#64748b;">Просвіт: ${Math.round(innerW)} мм</span>
        </div>
    `;
    for (let i = 0; i < numSecs; i++) {
      const dispW = Math.round(divRes.sections[i].w * 10) / 10;
      html += `
        <div class="gap-row">
          <span style="font-size:12px;">Секція ${i + 1}:</span>
          <input type="text" placeholder="Авто" value="${rawArr[i] || ''}" oninput="updateDivSectionWidth('${zone}', ${i}, this.value)">
          <span class="gap-badge">${dispW} мм</span>
        </div>
      `;
    }
    if (manualCalc && manualCalc.err) {
      html += `<div class="err-msg">${manualCalc.err}</div>`;
    } else if (narrowWarn) {
      html += `<div class="warn-bar">⚠️ Одна із секцій вужча за 60 мм — перевірте зсув стійок.</div>`;
    }
    html += `</div>`;

    // Накладання фасадів на внутрішні стійки (зсув стійки відносно шва)
    html += `<div class="sub-panel" id="div_off_panel_${zone}" data-mode="${divRes.mode}" style="margin-top:6px;" data-highlight="${hlTag}">`;
    html += buildDividerOffsetPanelInnerHtml(zone, divRes, t, divCount, offArr);
    html += `</div>`;
    container.innerHTML = html;
  });
}

function buildDividerOffsetPanelInnerHtml(zone, divRes, t, divCount, offArr) {
  let html = `
    <div class="sub-title">
      <span>Накладання на внутрішні стійки</span>
      <span style="font-weight:500; color:#64748b;">крок 0.5 мм</span>
    </div>
  `;

  if (divRes.mode === 'manual') {
    html += `<div style="font-size:11px; color:#64748b;">Ширини секцій задані вручну — налаштування накладання працює в режимі «Авто».</div>`;
  } else if (divRes.mode === 'equal_inner') {
    html += `<div style="font-size:11px; color:#64748b;">Увімкніть фасади або зовнішні шухляди, щоб привʼязати стійки до швів.</div>`;
  } else {
    const sg = Math.round(divRes.seamGap * 10) / 10;
    const facSeamsCount = Array.isArray(divRes.facSeams) ? divRes.facSeams.length : 0;
    const canSwitchSeams = (divRes.mode === 'matched_facades' && facSeamsCount > 1);
    const seamIndices = Array.isArray(divRes.seamIndices) ? divRes.seamIndices : [];
    for (let i = 0; i < divCount; i++) {
      if (!divRes.matched[i]) {
        html += `
          <div style="display:flex; align-items:center; justify-content:space-between; font-size:11.5px; color:#64748b; padding:4px 0;">
            <span>Стійка ${i + 1}:</span>
            <span>за фасадом (немає шва)</span>
          </div>
        `;
        continue;
      }
      const off = Math.round((parseFloat(offArr[i]) || 0) * 10) / 10;
      const leftOv = Math.round(((t - sg) * 0.5 - off) * 10) / 10;
      const rightOv = Math.round(((t - sg) * 0.5 + off) * 10) / 10;
      let seamSwitchHtml = '';
      if (canSwitchSeams && seamIndices[i] != null) {
        const curK = seamIndices[i];
        let minK = 0;
        let maxK = facSeamsCount - 1;
        for (let p = i - 1; p >= 0; p--) {
          if (seamIndices[p] != null) { minK = seamIndices[p] + 1; break; }
        }
        for (let n = i + 1; n < divCount; n++) {
          if (seamIndices[n] != null) { maxK = seamIndices[n] - 1; break; }
        }
        if (maxK > minK) {
          seamSwitchHtml = `
            <div class="div-seam-switch" title="Перекинути стійку під інший шов фасадів">
              <button type="button" ${curK <= minK ? 'disabled' : ''} onclick="stepDividerSeam('${zone}', ${i}, -1)" title="Попередній шов">◀</button>
              <span>${curK + 1}–${curK + 2}</span>
              <button type="button" ${curK >= maxK ? 'disabled' : ''} onclick="stepDividerSeam('${zone}', ${i}, 1)" title="Наступний шов">▶</button>
            </div>
          `;
        }
      }
      html += `
        <div class="div-ov-row">
          <div style="display:flex; flex-direction:column; align-items:flex-start;">
            <span style="font-size:12px; font-weight:600; white-space:nowrap;">Стійка ${i + 1}:</span>
            ${seamSwitchHtml}
          </div>
          <div class="div-ov-ctrl">
            <div class="div-ov-side">
              <span class="div-ov-lbl">Л:</span>
              <div class="div-ov-stack">
                <button type="button" onclick="stepDividerOverlaySide('${zone}', ${i}, 'L', 0.5)" title="Збільшити накладання лівого фасаду (+0.5 мм)">+</button>
                <input type="number" id="div_ov_l_${zone}_${i}" step="0.5" value="${leftOv}" title="Накладання лівого фасаду на стійку (мм)" oninput="setDividerOverlaySide('${zone}', ${i}, 'L', this.value)">
                <button type="button" onclick="stepDividerOverlaySide('${zone}', ${i}, 'L', -0.5)" title="Зменшити накладання лівого фасаду (−0.5 мм)">−</button>
              </div>
            </div>
            <span class="div-ov-sep">/</span>
            <span class="div-ov-seam" id="div_ov_seam_${zone}_${i}" title="Зазор між фасадами (змінюється у вкладці «Фасади»)">${sg} мм</span>
            <span class="div-ov-sep">/</span>
            <div class="div-ov-side">
              <span class="div-ov-lbl">П:</span>
              <div class="div-ov-stack">
                <button type="button" onclick="stepDividerOverlaySide('${zone}', ${i}, 'R', 0.5)" title="Збільшити накладання правого фасаду (+0.5 мм)">+</button>
                <input type="number" id="div_ov_r_${zone}_${i}" step="0.5" value="${rightOv}" title="Накладання правого фасаду на стійку (мм)" oninput="setDividerOverlaySide('${zone}', ${i}, 'R', this.value)">
                <button type="button" onclick="stepDividerOverlaySide('${zone}', ${i}, 'R', -0.5)" title="Зменшити накладання правого фасаду (−0.5 мм)">−</button>
              </div>
            </div>
            <span class="div-ov-reset-slot">
              ${off !== 0 ? `<button type="button" class="dr-mini-btn" style="padding:2px 6px;" title="Повернути по центру шва" onclick="resetDividerOffset('${zone}', ${i})">⇄</button>` : ''}
            </span>
          </div>
        </div>
      `;
    }
    html += `<div style="font-size:10.5px; color:#64748b; margin-top:4px;">Л + зазор + П = товщина стійки (${t} мм). Сіра цифра — зазор із вкладки «Фасади». Ширина фасадів не змінюється.</div>`;
  }
  return html;
}

function stepDividerSeam(zone, idx, delta) {
  const divRes = resolveZoneDividersJS(zone);
  if (!divRes.facSeams || divRes.facSeams.length <= 1) return;
  const seamIndices = divRes.seamIndices || [];
  const curK = seamIndices[idx];
  if (curK == null) return;
  const divCount = zone === 'main' ? state.div_main : state.div_entresol;
  let minK = 0;
  let maxK = divRes.facSeams.length - 1;
  for (let p = idx - 1; p >= 0; p--) {
    if (seamIndices[p] != null) { minK = seamIndices[p] + 1; break; }
  }
  for (let n = idx + 1; n < divCount; n++) {
    if (seamIndices[n] != null) { maxK = seamIndices[n] - 1; break; }
  }
  const nextK = Math.max(minK, Math.min(maxK, curK + delta));
  const pickArr = zone === 'main' ? state.div_main_seams : state.div_ent_seams;
  while (pickArr.length < divCount) pickArr.push(null);
  pickArr[idx] = nextK;
  renderDividerSections();
  renderDrawerModule();
  renderShelfZone();
  renderFacadeZone();
  sync();
}

function updateDivSectionWidth(zone, idx, val) {
  const rawArr = zone === 'main' ? state.div_main_widths : state.div_ent_widths;
  const offArr = zone === 'main' ? state.div_main_offsets : state.div_ent_offsets;
  rawArr[idx] = val;

  const divRes = resolveZoneDividersJS(zone);
  const t = parseFloat(document.getElementById('thickness').value) || 18;
  const w = getEffectiveCarcassWidthJS();
  const innerW = Math.max(20, w - 2 * t);
  const divCount = zone === 'main' ? state.div_main : state.div_entresol;
  const manualCalc = divRes.mode === 'manual' ? computeShelfGapsJS(innerW, divCount, t, rawArr) : null;

  const container = document.getElementById(zone === 'main' ? 'div_main_secs_container' : 'div_ent_secs_container');
  if (container) {
    const badges = container.querySelectorAll('.gap-row .gap-badge');
    divRes.sections.forEach((s, i) => {
      if (badges[i]) badges[i].textContent = (Math.round(s.w * 10) / 10) + ' мм';
    });
    const errEl = container.querySelector('.err-msg');
    if (errEl) {
      errEl.textContent = (manualCalc && manualCalc.err) ? manualCalc.err : '';
      errEl.style.display = (manualCalc && manualCalc.err) ? 'block' : 'none';
    }
    const offPanel = document.getElementById(`div_off_panel_${zone}`);
    if (offPanel && offPanel.dataset.mode !== divRes.mode) {
      offPanel.dataset.mode = divRes.mode;
      offPanel.innerHTML = buildDividerOffsetPanelInnerHtml(zone, divRes, t, divCount, offArr);
    }
  }

  renderDrawerModule();
  renderShelfZone();
  renderFacadeZone();
  sync();
}

function setDividerOverlaySide(zone, idx, side, val) {
  const offArr = zone === 'main' ? state.div_main_offsets : state.div_ent_offsets;
  const parsed = parseNum(val, NaN);
  if (isNaN(parsed)) return;

  const t = parseFloat(document.getElementById('thickness').value) || 18;
  const divResBefore = resolveZoneDividersJS(zone);
  const sg = divResBefore.seamGap;
  const halfOv = (t - sg) * 0.5;
  const nextOff = side === 'L' ? (halfOv - parsed) : (parsed - halfOv);
  offArr[idx] = Math.round(nextOff * 10) / 10;

  const divRes = resolveZoneDividersJS(zone);
  const container = document.getElementById(zone === 'main' ? 'div_main_secs_container' : 'div_ent_secs_container');
  if (container) {
    const badges = container.querySelectorAll('.gap-row .gap-badge');
    divRes.sections.forEach((s, i) => {
      if (badges[i]) badges[i].textContent = (Math.round(s.w * 10) / 10) + ' мм';
    });
  }

  const otherEl = document.getElementById(side === 'L' ? `div_ov_r_${zone}_${idx}` : `div_ov_l_${zone}_${idx}`);
  if (otherEl) {
    const otherVal = side === 'L'
      ? Math.round((halfOv + offArr[idx]) * 10) / 10
      : Math.round((halfOv - offArr[idx]) * 10) / 10;
    otherEl.value = otherVal;
  }

  renderDrawerModule();
  renderShelfZone();
  renderFacadeZone();
  sync();
}

function stepDividerOverlaySide(zone, idx, side, delta) {
  const offArr = zone === 'main' ? state.div_main_offsets : state.div_ent_offsets;
  const cur = parseFloat(offArr[idx]) || 0;
  // +Л або −П зсуває стійку вліво (−off); −Л або +П зсуває вправо (+off)
  const offDelta = side === 'L' ? -delta : delta;
  offArr[idx] = Math.round((cur + offDelta) * 10) / 10;
  renderDividerSections();
  renderDrawerModule();
  renderShelfZone();
  renderFacadeZone();
  sync();
}

function resetDividerOffset(zone, idx) {
  const offArr = zone === 'main' ? state.div_main_offsets : state.div_ent_offsets;
  offArr[idx] = 0;
  renderDividerSections();
  renderDrawerModule();
  renderShelfZone();
  renderFacadeZone();
  sync();
}

// ---------------------------------------------------------------
// РЕНДЕРИНГ ВКЛАДНИХ ПОЛИЦЬ ПО ЗОНАХ ТА СЕКЦІЯХ (НАД І ПІД ШУХЛЯДАМИ + ПЕРЕМИЧКИ)
// ---------------------------------------------------------------
function renderShelfZone() {
  const container = document.getElementById('shelf_zone_container');
  if (!container) return;

  const zone = state.entresol_on ? state.active_shelf_zone : 'main';
  const cfg = zone === 'ent' ? state.shelves_ent : state.shelves_main;
  const vBounds = getZoneVerticalBoundsJS(zone);
  const spanH = Math.max(20, vBounds.insetZ1Rel - vBounds.insetZ0Rel);
  const st = Math.max(1, parseFloat(cfg.thickness) || 18);
  const maxDepth = Math.round(getZoneInnerDepthJS(zone));
  const recVal = cfg.recess_enabled ? (parseFloat(cfg.recess_mm) || 0) : 0;
  const shelfDepth = Math.max(0, maxDepth - recVal);

  const divCount = zone === 'ent' ? state.div_entresol : state.div_main;
  const numSecs = divCount + 1;
  const defaultShelfNum = zone === 'ent' ? 1 : 3;
  while (cfg.sections.length < numSecs) cfg.sections.push(makeDefaultSectionShelf(defaultShelfNum));
  if (state.active_shelf_sec >= numSecs) state.active_shelf_sec = 0;
  const sIdx = state.active_shelf_sec;
  const secCfg = cfg.sections[sIdx];

  const zoneLabel = zone === 'ent' ? 'Вкладні полиці (антресоль)' : 'Вкладні полиці (основна шафа)';
  const ribPos = cfg.rib_default_pos === 'top' ? 'top' : 'bottom';
  const ribH = Math.max(20, parseFloat(cfg.rib_height) || 70);
  const ribT = Math.max(1, parseFloat(cfg.rib_thickness) || 18);

  let html = `
    <div data-highlight="shelves_${zone}">
      <div class="zebra-band zebra-white zebra-band-tight">
        <div class="row">
          <label class="main-toggle-lbl">${zoneLabel}</label>
          <div class="seg">
            <button class="${!cfg.enabled ? 'active' : ''}" onclick="setShelfField('${zone}', 'enabled', false, true)">Без полиць</button>
            <button class="${cfg.enabled ? 'active' : ''}" onclick="setShelfField('${zone}', 'enabled', true, true)">З полицями</button>
          </div>
        </div>
      </div>
  `;

  if (cfg.enabled) {
    html += `
      <div class="zebra-band zebra-gray">
        <div class="row">
          <label>Товщина полиці (мм)</label>
          <input type="number" value="${st}" min="1" step="0.5" oninput="setShelfField('${zone}', 'thickness', parseNum(this.value,18), false)">
        </div>
        <div class="row">
          <label class="chk">
            <input type="checkbox" ${cfg.recess_enabled ? 'checked' : ''} onchange="setShelfField('${zone}', 'recess_enabled', this.checked, true)">
            <span>Відступ спереду від краю (мм; «-» виступ за стійку)</span>
          </label>
          ${stepWrapHtml(`<input type="number" value="${cfg.recess_mm}" step="0.5" ${!cfg.recess_enabled ? 'disabled' : ''} oninput="setShelfField('${zone}', 'recess_mm', parseNum(this.value,0), false)">`, 0.5, null, null, !cfg.recess_enabled)}
        </div>
        <div style="font-size:11px; color:#64748b; text-align:right; margin-top:-4px; margin-bottom:0;">
          Глибина полиці: <b id="shelf_depth_val">${shelfDepth} мм</b> (від площини до задньої стінки: ${maxDepth} мм)
        </div>
      </div>

      <div class="zebra-band zebra-white" data-highlight="shelf_ribs_${zone}">
        <div class="row">
          <label class="chk">
            <input type="checkbox" ${cfg.rib_enabled ? 'checked' : ''} onchange="setShelfField('${zone}', 'rib_enabled', this.checked, true)">
            <span>Ребро жорсткості (перемичка біля задньої стінки)</span>
          </label>
          <div class="seg" style="width:155px;">
            <button class="${ribPos === 'bottom' ? 'active' : ''}" ${!cfg.rib_enabled ? 'disabled' : ''} onclick="setShelfRibDefaultPos('${zone}', 'bottom')">Під полицею</button>
            <button class="${ribPos === 'top' ? 'active' : ''}" ${!cfg.rib_enabled ? 'disabled' : ''} onclick="setShelfRibDefaultPos('${zone}', 'top')">Над полицею</button>
          </div>
        </div>
    `;

    if (cfg.rib_enabled) {
      html += `
        <div class="row" style="margin-top:6px;">
          <label style="font-size:12px; color:#475569;">Висота / Товщина перемички (мм)</label>
          <div class="inline-row-md">
            <input type="number" min="20" step="1" value="${ribH}" style="width:62px;" title="Висота перемички" oninput="setShelfField('${zone}', 'rib_height', Math.max(20, parseNum(this.value,70)), false)">
            <input type="number" min="1" step="0.5" value="${ribT}" style="width:54px;" title="Товщина перемички" oninput="setShelfField('${zone}', 'rib_thickness', Math.max(1, parseNum(this.value,18)), false)">
          </div>
        </div>
      `;
    }
    html += `</div>`;

    html += `<div class="zebra-band zebra-gray">`;
    if (numSecs > 1) {
      html += `<div class="sec-tabs" style="margin-top:0;">`;
      for (let i = 0; i < numSecs; i++) {
        html += `<div class="sec-tab ${i === sIdx ? 'active' : ''}" onclick="switchShelfSection(${i}, this)">Секція ${i + 1}</div>`;
      }
      html += `</div>`;
    }

    const drawerBoundsMap = (zone === 'main') ? getAllActiveDrawerBoundsJS() : {};
    const dBounds = drawerBoundsMap[sIdx] || null;
    const secLabel = numSecs > 1 ? ` (Секція ${sIdx + 1})` : '';
    const fZoneCfg = zone === 'ent' ? state.facades_ent : state.facades_main;
    const facOnForZone = !!(fZoneCfg && fZoneCfg.enabled);

    const ensureTipOnArrs = (band, cnt) => {
      const enKey = band === 'below' ? 'below_tipon_enabled' : 'tipon_enabled';
      const gpKey = band === 'below' ? 'below_tipon_gaps' : 'tipon_gaps';
      if (!Array.isArray(secCfg[enKey])) secCfg[enKey] = [];
      if (!Array.isArray(secCfg[gpKey])) secCfg[gpKey] = [];
      while (secCfg[enKey].length < cnt) secCfg[enKey].push(false);
      while (secCfg[gpKey].length < cnt) secCfg[gpKey].push(3.5);
      secCfg[enKey].length = cnt;
      secCfg[gpKey].length = cnt;
    };

    const renderShelfTipOnInline = (band, itemIdx, shelfNum, hlKey) => {
      const enArr = band === 'below' ? secCfg.below_tipon_enabled : secCfg.tipon_enabled;
      const gpArr = band === 'below' ? secCfg.below_tipon_gaps : secCfg.tipon_gaps;
      const tOn = !!enArr[itemIdx];
      const tGap = parseNum(gpArr[itemIdx], 3.5);
      const disAttr = facOnForZone ? '' : 'disabled';
      const tipTitle = facOnForZone
        ? 'Висунути полицю вперед під вбудований Tip-On'
        : 'Спершу увімкніть фасади в цій зоні';
      return `
        <div class="shelf-rib-inline" data-highlight="${hlKey}" title="${tipTitle}" style="${facOnForZone ? '' : 'opacity:0.55;'}">
          <label class="chk" style="font-size:11px;">
            <input type="checkbox" ${tOn ? 'checked' : ''} ${disAttr} onchange="setShelfItemTipOnEnabled('${zone}', '${band}', ${itemIdx}, this.checked)">
            <span>Висунути під Tip-On (полиця ${shelfNum})</span>
          </label>
          ${tOn && facOnForZone
            ? `<div style="display:inline-flex; align-items:center; gap:3px; font-size:10.5px; color:#475569;">
                ${stepWrapHtml(`<input type="number" min="0" step="0.5" value="${tGap}" title="Відступ від внутрішньої площини фасаду (мм)" oninput="setShelfItemTipOnGap('${zone}', '${band}', ${itemIdx}, this.value)">`, 0.5, 0)}
                <span>мм</span>
              </div>`
            : `<span style="font-size:10.5px; color:#94a3b8;">${facOnForZone ? 'звичайна' : 'потрібні фасади'}</span>`}
        </div>
      `;
    };

    const renderShelfBandHtml = ({ panelId, panelStyle = '', band, countKey, rawKey, ribEnKey, ribPosKey, bandSpan, countLabel, spanNoteHtml = '', gapsTitle, firstLabel, lastLabel, firstPlaceholder = 'Авто', numOffset = 0, allowNegStart = false }) => {
      const cnt = Math.max(0, Math.min(20, parseInt(secCfg[countKey], 10) || 0));
      while (secCfg[rawKey].length < cnt + 1) secCfg[rawKey].push('');
      secCfg[rawKey].length = cnt + 1;
      while (secCfg[ribEnKey].length < cnt) secCfg[ribEnKey].push(true);
      secCfg[ribEnKey].length = cnt;
      while (secCfg[ribPosKey].length < cnt) secCfg[ribPosKey].push(ribPos);
      secCfg[ribPosKey].length = cnt;
      ensureTipOnArrs(band, cnt);

      let out = `
        <div class="sub-panel" id="${panelId}"${panelStyle ? ` style="${panelStyle}"` : ''}>
          <div class="row">
            <label>${countLabel}</label>
            ${stepWrapHtml(`<input type="number" min="0" max="20" step="1" value="${cnt}" onchange="changeShelfCount('${zone}', '${band}', this.value)">`, 1, 0, 20)}
          </div>
          ${spanNoteHtml}
      `;
      if (cnt > 0) {
        const calc = computeShelfGapsJS(bandSpan, cnt, st, secCfg[rawKey], allowNegStart, false);
        out += `<div class="sub-title"><span>${gapsTitle}</span><span class="sec-count-lbl">пусто = Авто</span></div>`;
        for (let i = 0; i <= cnt; i++) {
          const gLabel = i === 0 ? firstLabel : (i === cnt ? lastLabel : `Між ${i} і ${i + 1}:`);
          const shelfNum = numOffset + i + 1;
          const shelfHl = i < cnt ? `data-highlight="shelf_${zone}_s${sIdx + 1}_${shelfNum}"` : '';
          out += `
            <div class="gap-row" ${shelfHl}>
              <span style="font-size:12px;">${gLabel}</span>
              <input type="text" placeholder="${i === 0 ? firstPlaceholder : 'Авто'}" value="${secCfg[rawKey][i] || ''}" oninput="updateShelfGap('${zone}', '${band}', ${i}, this.value)">
              <span class="gap-badge">${calc.gaps[i]} мм</span>
            </div>
          `;
          if (i < cnt) {
            out += renderShelfTipOnInline(band, i, shelfNum, `shelf_${zone}_s${sIdx + 1}_${shelfNum}`);
          }
          if (i < cnt && cfg.rib_enabled) {
            const rOn = secCfg[ribEnKey][i] !== false;
            const rPos = secCfg[ribPosKey][i] === 'top' ? 'top' : 'bottom';
            out += `
              <div class="shelf-rib-inline" data-highlight="shelf_rib_${zone}_s${sIdx + 1}_${shelfNum}">
                <label class="chk" style="font-size:11px;">
                  <input type="checkbox" ${rOn ? 'checked' : ''} onchange="setShelfItemRibEnabled('${zone}', '${band}', ${i}, this.checked)">
                  <span>Перемичка полиці ${shelfNum}</span>
                </label>
                ${rOn ? `<button type="button" class="rib-pos-btn ${rPos === 'top' ? 'is-top' : ''}" onclick="toggleShelfItemRibPos('${zone}', '${band}', ${i})">${rPos === 'top' ? 'Над полицею' : 'Під полицею'}</button>` : '<span style="font-size:10.5px; color:#94a3b8;">Без перемички</span>'}
              </div>
            `;
          }
        }
        out += `<div class="err-msg" style="display:${calc.err ? 'block' : 'none'};">${calc.err || ''}</div>`;
      }
      out += `</div>`;
      return { html: out, count: cnt };
    };

    if (dBounds) {
      const belowSpan = Math.max(0, dBounds.z0);
      const aboveSpan = Math.max(0, spanH - dBounds.z1);
      const belowBand = renderShelfBandHtml({
        panelId: 'shelf_below_band',
        panelStyle: 'margin-top:0;',
        band: 'below',
        countKey: 'below_num_items',
        rawKey: 'below_raw_gaps',
        ribEnKey: 'below_rib_enabled',
        ribPosKey: 'below_rib_pos',
        bandSpan: belowSpan,
        countLabel: `Полиць <b>ПІД</b> модулем шухляд${secLabel} (шт)`,
        spanNoteHtml: `<div class="hint-xs" style="margin-bottom:6px;">Вільний просвіт під модулем шухляд: <b>${Math.round(belowSpan)} мм</b> (від дна до ${Math.round(dBounds.z0)} мм)</div>`,
        gapsTitle: 'Проміжки під шухлядами (знизу вгору)',
        firstLabel: 'Від дна:',
        lastLabel: 'До шухляд:'
      });
      const aboveBand = renderShelfBandHtml({
        panelId: 'shelf_above_band',
        panelStyle: 'margin-bottom:0;',
        band: 'above',
        countKey: 'num_items',
        rawKey: 'raw_gaps',
        ribEnKey: 'rib_enabled',
        ribPosKey: 'rib_pos',
        bandSpan: aboveSpan,
        countLabel: `Полиць <b>НАД</b> модулем шухляд${secLabel} (шт)`,
        spanNoteHtml: `<div class="hint-xs" style="margin-bottom:6px;">Вільний просвіт над модулем шухляд: <b>${Math.round(aboveSpan)} мм</b> (від ${Math.round(dBounds.z1)} мм до кришки)</div>`,
        gapsTitle: 'Проміжки над шухлядами (знизу вгору)',
        firstLabel: 'Від шухляд:',
        lastLabel: 'Від верху:',
        firstPlaceholder: 'Авто / −18',
        numOffset: belowBand.count,
        allowNegStart: true
      });
      html += belowBand.html + aboveBand.html;
    } else {
      html += renderShelfBandHtml({
        panelId: 'shelf_above_band',
        panelStyle: 'margin-top:0; margin-bottom:0;',
        band: 'above',
        countKey: 'num_items',
        rawKey: 'raw_gaps',
        ribEnKey: 'rib_enabled',
        ribPosKey: 'rib_pos',
        bandSpan: spanH,
        countLabel: `Кількість полиць у секції${secLabel} (шт)`,
        gapsTitle: 'Проміжки по висоті (знизу вгору)',
        firstLabel: 'Від низу:',
        lastLabel: 'Від верху:'
      }).html;
    }
    html += `</div>`;
  }

  html += `</div>`;
  container.innerHTML = html;
}

function refreshShelfNumbersOnly(zone) {
  const cfg = zone === 'ent' ? state.shelves_ent : state.shelves_main;
  const maxDepth = Math.round(getZoneInnerDepthJS(zone));
  const recVal = cfg.recess_enabled ? (parseFloat(cfg.recess_mm) || 0) : 0;
  const depthEl = document.getElementById('shelf_depth_val');
  if (depthEl) depthEl.textContent = Math.max(0, maxDepth - recVal) + ' мм';

  const vBounds = getZoneVerticalBoundsJS(zone);
  const spanH = Math.max(20, vBounds.insetZ1Rel - vBounds.insetZ0Rel);
  const st = Math.max(1, parseFloat(cfg.thickness) || 18);
  const sIdx = state.active_shelf_sec;
  const secCfg = cfg.sections[sIdx];
  const drawerBoundsMap = (zone === 'main') ? getAllActiveDrawerBoundsJS() : {};
  const dBounds = drawerBoundsMap[sIdx] || null;

  if (dBounds) {
    const belowSpan = Math.max(0, dBounds.z0);
    const aboveSpan = Math.max(0, spanH - dBounds.z1);

    const belowPanel = document.getElementById('shelf_below_band');
    if (belowPanel && secCfg.below_num_items > 0) {
      const calcB = computeShelfGapsJS(belowSpan, secCfg.below_num_items, st, secCfg.below_raw_gaps);
      const badges = belowPanel.querySelectorAll('.gap-badge');
      calcB.gaps.forEach((g, idx) => { if (badges[idx]) badges[idx].textContent = g + ' мм'; });
      const errEl = belowPanel.querySelector('.err-msg');
      if (errEl) {
        errEl.textContent = calcB.err || '';
        errEl.style.display = calcB.err ? 'block' : 'none';
      }
    }

    const abovePanel = document.getElementById('shelf_above_band');
    if (abovePanel && secCfg.num_items > 0) {
      const calcA = computeShelfGapsJS(aboveSpan, secCfg.num_items, st, secCfg.raw_gaps, true, false);
      const badges = abovePanel.querySelectorAll('.gap-badge');
      calcA.gaps.forEach((g, idx) => { if (badges[idx]) badges[idx].textContent = g + ' мм'; });
      const errEl = abovePanel.querySelector('.err-msg');
      if (errEl) {
        errEl.textContent = calcA.err || '';
        errEl.style.display = calcA.err ? 'block' : 'none';
      }
    }
  } else {
    const abovePanel = document.getElementById('shelf_above_band');
    if (abovePanel && secCfg.num_items > 0) {
      const calc = computeShelfGapsJS(spanH, secCfg.num_items, st, secCfg.raw_gaps);
      const badges = abovePanel.querySelectorAll('.gap-badge');
      calc.gaps.forEach((g, idx) => { if (badges[idx]) badges[idx].textContent = g + ' мм'; });
      const errEl = abovePanel.querySelector('.err-msg');
      if (errEl) {
        errEl.textContent = calc.err || '';
        errEl.style.display = calc.err ? 'block' : 'none';
      }
    }
  }
}

function setShelfField(zone, field, val, rerender) {
  const cfg = zone === 'ent' ? state.shelves_ent : state.shelves_main;
  cfg[field] = val;
  if (rerender) renderShelfZone();
  else refreshShelfNumbersOnly(zone);
  sync();
}

function setShelfRibDefaultPos(zone, pos) {
  const cfg = zone === 'ent' ? state.shelves_ent : state.shelves_main;
  cfg.rib_default_pos = pos;
  cfg.sections.forEach(sec => {
    if (Array.isArray(sec.rib_pos)) sec.rib_pos = sec.rib_pos.map(() => pos);
    if (Array.isArray(sec.below_rib_pos)) sec.below_rib_pos = sec.below_rib_pos.map(() => pos);
  });
  renderShelfZone();
  sync();
}

function setShelfItemRibEnabled(zone, band, itemIdx, checked) {
  const cfg = zone === 'ent' ? state.shelves_ent : state.shelves_main;
  const secCfg = cfg.sections[state.active_shelf_sec];
  const arr = (band === 'below') ? secCfg.below_rib_enabled : secCfg.rib_enabled;
  arr[itemIdx] = !!checked;
  renderShelfZone();
  sync();
}

function toggleShelfItemRibPos(zone, band, itemIdx) {
  const cfg = zone === 'ent' ? state.shelves_ent : state.shelves_main;
  const secCfg = cfg.sections[state.active_shelf_sec];
  const arr = (band === 'below') ? secCfg.below_rib_pos : secCfg.rib_pos;
  arr[itemIdx] = (arr[itemIdx] === 'top') ? 'bottom' : 'top';
  renderShelfZone();
  sync();
}

function setShelfItemTipOnEnabled(zone, band, itemIdx, checked) {
  const cfg = zone === 'ent' ? state.shelves_ent : state.shelves_main;
  const secCfg = cfg.sections[state.active_shelf_sec];
  const enKey = band === 'below' ? 'below_tipon_enabled' : 'tipon_enabled';
  const gpKey = band === 'below' ? 'below_tipon_gaps' : 'tipon_gaps';
  if (!Array.isArray(secCfg[enKey])) secCfg[enKey] = [];
  if (!Array.isArray(secCfg[gpKey])) secCfg[gpKey] = [];
  secCfg[enKey][itemIdx] = !!checked;
  if (secCfg[gpKey][itemIdx] === undefined || secCfg[gpKey][itemIdx] === null || isNaN(parseFloat(secCfg[gpKey][itemIdx]))) {
    secCfg[gpKey][itemIdx] = 3.5;
  }
  renderShelfZone();
  sync();
}

function setShelfItemTipOnGap(zone, band, itemIdx, val) {
  const cfg = zone === 'ent' ? state.shelves_ent : state.shelves_main;
  const secCfg = cfg.sections[state.active_shelf_sec];
  const gpKey = band === 'below' ? 'below_tipon_gaps' : 'tipon_gaps';
  if (!Array.isArray(secCfg[gpKey])) secCfg[gpKey] = [];
  const parsed = parseNum(val, NaN);
  secCfg[gpKey][itemIdx] = isNaN(parsed) ? 3.5 : Math.max(0, parsed);
  sync();
}

function switchShelfZone(zone, el) {
  state.active_shelf_zone = zone;
  state.active_shelf_sec = 0;
  if (el && el.parentElement) {
    Array.from(el.parentElement.children).forEach(t => t.classList.remove('active'));
    el.classList.add('active');
  }
  renderShelfZone();
}

function switchShelfSection(secIdx, el) {
  state.active_shelf_sec = secIdx;
  if (el && el.parentElement) {
    Array.from(el.parentElement.children).forEach(t => t.classList.remove('active'));
    el.classList.add('active');
  }
  renderShelfZone();
}

function changeShelfCount(zone, band, val) {
  const cfg = zone === 'ent' ? state.shelves_ent : state.shelves_main;
  const secCfg = cfg.sections[state.active_shelf_sec];
  const n = Math.max(0, Math.min(20, parseInt(val, 10) || 0));
  const defPos = cfg.rib_default_pos === 'top' ? 'top' : 'bottom';

  if (band === 'below') {
    secCfg.below_num_items = n;
    while (secCfg.below_raw_gaps.length < n + 1) secCfg.below_raw_gaps.push('');
    secCfg.below_raw_gaps.length = n + 1;
    while (secCfg.below_rib_enabled.length < n) secCfg.below_rib_enabled.push(true);
    secCfg.below_rib_enabled.length = n;
    while (secCfg.below_rib_pos.length < n) secCfg.below_rib_pos.push(defPos);
    secCfg.below_rib_pos.length = n;
    if (!Array.isArray(secCfg.below_tipon_enabled)) secCfg.below_tipon_enabled = [];
    if (!Array.isArray(secCfg.below_tipon_gaps)) secCfg.below_tipon_gaps = [];
    while (secCfg.below_tipon_enabled.length < n) secCfg.below_tipon_enabled.push(false);
    while (secCfg.below_tipon_gaps.length < n) secCfg.below_tipon_gaps.push(3.5);
    secCfg.below_tipon_enabled.length = n;
    secCfg.below_tipon_gaps.length = n;
  } else {
    secCfg.num_items = n;
    while (secCfg.raw_gaps.length < n + 1) secCfg.raw_gaps.push('');
    secCfg.raw_gaps.length = n + 1;
    while (secCfg.rib_enabled.length < n) secCfg.rib_enabled.push(true);
    secCfg.rib_enabled.length = n;
    while (secCfg.rib_pos.length < n) secCfg.rib_pos.push(defPos);
    secCfg.rib_pos.length = n;
    if (!Array.isArray(secCfg.tipon_enabled)) secCfg.tipon_enabled = [];
    if (!Array.isArray(secCfg.tipon_gaps)) secCfg.tipon_gaps = [];
    while (secCfg.tipon_enabled.length < n) secCfg.tipon_enabled.push(false);
    while (secCfg.tipon_gaps.length < n) secCfg.tipon_gaps.push(3.5);
    secCfg.tipon_enabled.length = n;
    secCfg.tipon_gaps.length = n;
  }
  renderShelfZone();
  if (zone === 'main') refreshDrawerSummaryOnly();
  sync();
}

function updateShelfGap(zone, band, idx, val) {
  const cfg = zone === 'ent' ? state.shelves_ent : state.shelves_main;
  const secCfg = cfg.sections[state.active_shelf_sec];
  if (band === 'below') {
    secCfg.below_raw_gaps[idx] = val;
  } else {
    secCfg.raw_gaps[idx] = val;
  }
  refreshShelfNumbersOnly(zone);
  if (zone === 'main' && band === 'above' && idx === 0) refreshDrawerSummaryOnly();
  sync();
}

// ---------------------------------------------------------------
// РОЗРАХУНОК ТА РЕНДЕРИНГ ФАСАДІВ (4 ГАЛОЧКИ СТОРІН + ПОДІЛ ПО СЕКЦІЯХ + РОЗБИВКА ПО ВИСОТІ)
// ---------------------------------------------------------------
function ensureFacadeColSplits(fCfg, n) {
  if (!Array.isArray(fCfg.col_splits)) fCfg.col_splits = [];
  while (fCfg.col_splits.length < n) {
    fCfg.col_splits.push({ count: 1, gap: 3, fixed_sizes: [null], custom_names: [''] });
  }
  fCfg.col_splits.length = n;
  for (let i = 0; i < n; i++) {
    const cs = fCfg.col_splits[i] || { count: 1, gap: 3, fixed_sizes: [null], custom_names: [''] };
    const rc = Math.max(1, Math.min(12, parseInt(cs.count, 10) || 1));
    cs.count = rc;
    if (cs.gap === undefined || cs.gap === null || isNaN(parseFloat(cs.gap))) cs.gap = 3;
    if (!Array.isArray(cs.fixed_sizes)) cs.fixed_sizes = [];
    if (!Array.isArray(cs.custom_names)) cs.custom_names = [];
    while (cs.fixed_sizes.length < rc) cs.fixed_sizes.push(null);
    while (cs.custom_names.length < rc) cs.custom_names.push('');
    cs.fixed_sizes.length = rc;
    cs.custom_names.length = rc;
    fCfg.col_splits[i] = cs;
  }
}

function computeFacadeDimsArray(zone) {
  const fCfg = zone === 'ent' ? state.facades_ent : state.facades_main;
  const w = getEffectiveCarcassWidthJS();
  const t = parseFloat(document.getElementById('thickness').value) || 18;
  const vBounds = getZoneVerticalBoundsJS(zone);
  const baseH = vBounds.zoneH;

  const ovL = !!fCfg.over_left;
  const ovR = !!fCfg.over_right;
  const ovT = !!fCfg.over_top;
  const ovB = !!fCfg.over_bottom;

  const opening = resolveFrontOpeningJS(ovL, ovR, ovT, ovB, w, baseH, t, vBounds.insetZ0Rel, vBounds.insetZ1Rel);
  const gLeft   = ovL ? (parseFloat(fCfg.gap_left) || 0)   : Math.max(0, parseFloat(fCfg.gap_left) || 0);
  const gRight  = ovR ? (parseFloat(fCfg.gap_right) || 0)  : Math.max(0, parseFloat(fCfg.gap_right) || 0);
  const gTop    = ovT ? (parseFloat(fCfg.gap_top) || 0)    : Math.max(0, parseFloat(fCfg.gap_top) || 0);
  const gBottom = ovB ? (parseFloat(fCfg.gap_bottom) || 0) : Math.max(0, parseFloat(fCfg.gap_bottom) || 0);
  const gDivider = Math.max(0, parseFloat(fCfg.gap_divider) || 0);

  const divCount = zone === 'ent' ? state.div_entresol : state.div_main;
  const splitSecs = !!fCfg.split_by_sections && divCount > 0;
  let availW = opening.w - (gLeft + gRight);

  if (splitSecs) {
    const secs = getZoneSectionsJS(zone);
    const s0 = secs[0];
    availW = (s0.x1 - gDivider) - (opening.x0 + gLeft);
  }

  const availH = opening.h - (gTop + gBottom);
  const n = Math.max(1, Math.min(12, parseInt(fCfg.num_facades, 10) || 1));
  ensureFacadeColSplits(fCfg, n);

  const gBet = Math.max(0, parseFloat(fCfg.gap_between) || 0);
  const isWidth = fCfg.direction === 'Width';
  const totalAvail = isWidth ? availW : availH;

  const segSizes = computeSegmentSizesJS(totalAvail, n, gBet, fCfg.fixed_sizes);
  if (!segSizes) {
    return Array.from({ length: n }, () => ({ w: 0, h: 0, err: true, rows: [] }));
  }

  return segSizes.map((seg, idx) => {
    const itemW = Math.round((isWidth ? seg : availW) * 10) / 10;
    const itemH = Math.round((isWidth ? availH : seg) * 10) / 10;
    const rows = [];

    if (isWidth) {
      const cs = fCfg.col_splits[idx];
      const rc = cs ? cs.count : 1;
      if (rc > 1) {
        const rGap = Math.max(0, parseFloat(cs.gap) || 0);
        const rHeights = computeSegmentSizesJS(availH, rc, rGap, cs.fixed_sizes);
        if (!rHeights) {
          for (let r = 0; r < rc; r++) rows.push({ w: itemW, h: 0, err: true });
        } else {
          for (let r = 0; r < rc; r++) {
            rows.push({ w: itemW, h: Math.round(rHeights[r] * 10) / 10, err: false });
          }
        }
      }
    }

    return {
      w: itemW,
      h: itemH,
      err: false,
      rows: rows
    };
  });
}

function renderFacadeZone() {
  const container = document.getElementById('facade_zone_container');
  if (!container) return;

  const zone = state.entresol_on ? state.active_facade_zone : 'main';
  const fCfg = zone === 'ent' ? state.facades_ent : state.facades_main;
  const n = Math.max(1, Math.min(12, parseInt(fCfg.num_facades, 10) || 1));
  while (fCfg.fixed_sizes.length < n) fCfg.fixed_sizes.push(null);
  while (fCfg.custom_names.length < n) fCfg.custom_names.push('');
  fCfg.fixed_sizes.length = n;
  fCfg.custom_names.length = n;
  ensureFacadeColSplits(fCfg, n);

  const zoneLabel = zone === 'ent' ? 'Фасади (антресоль)' : 'Фасади (основна шафа)';
  const divCount = zone === 'ent' ? state.div_entresol : state.div_main;
  const dimsArr = computeFacadeDimsArray(zone);
  const isWidth = fCfg.direction === 'Width';

  const allOverlay = fCfg.over_left && fCfg.over_right && fCfg.over_top && fCfg.over_bottom;

  let html = `
    <div data-highlight="facades_${zone}">
      <div class="zebra-band zebra-white zebra-band-tight">
        <div class="row">
          <label class="main-toggle-lbl">${zoneLabel}</label>
          <div class="seg">
            <button class="${!fCfg.enabled ? 'active' : ''}" onclick="setFacadeField('${zone}', 'enabled', false, true)">Вимкнено</button>
            <button class="${fCfg.enabled ? 'active' : ''}" onclick="setFacadeField('${zone}', 'enabled', true, true)">Увімкнено</button>
          </div>
        </div>
      </div>
  `;

  if (fCfg.enabled) {
    let extDrNoticeHtml = '';
    if (zone === 'main' && state.drawer_mod && state.drawer_mod.enabled && state.drawer_mod.drawer_mount === 'overlay') {
      const secCount = state.div_main + 1;
      const activeList = [];
      for (let i = 0; i < secCount; i++) {
        const sd = state.drawer_mod.sections && state.drawer_mod.sections[i];
        if (sd && sd.enabled) {
          const spanTxt = sd.full_height ? 'на всю висоту' : `${Math.round(parseNum(sd.z_start))}–${Math.round(parseNum(sd.z_top, 800))} мм`;
          activeList.push(secCount > 1 ? `Секц. ${i + 1} (${spanTxt})` : spanTxt);
        }
      }
      if (activeList.length > 0) {
        extDrNoticeHtml = `
          <div class="dr-hint-info" style="margin-top:0; margin-bottom:8px;">
            ℹ️ Зовнішні шухляди: <b>${activeList.join(', ')}</b>. Основні фасади автоматично обходять/підрізаються під них без перекриття.
          </div>
        `;
      }
    }

    html += `
      <div class="zebra-band zebra-gray">
        ${extDrNoticeHtml}
    `;

    const facEdgeHtml = (key, gap, name) => {
      const on = !!fCfg[key];
      const gVal = fCfg[gap];
      const tip = on
        ? `${name}: накладається на край (клік — зробити вкладним)`
        : `${name}: вкладний усередину (клік — накласти на край)`;
      return `
        <button type="button" class="dr-edge-toggle ${on ? 'is-on' : ''}" title="${tip}" onclick="setFacadeOverlaySide('${zone}', '${key}', ${!on})">${name}</button>
        <div class="dr-edge-step">
          <button type="button" onclick="stepFacadeGap('${zone}', '${gap}', -0.5, ${!on})" title="−0.5 мм">−</button>
          <input type="number" id="fac_inp_${zone}_${gap}" ${on ? '' : 'min="0"'} step="0.5" value="${gVal}" title="${on ? 'Відступ / виступ (мм)' : 'Зазор (мм)'}" oninput="setFacadeField('${zone}', '${gap}', ${on ? 'parseNum(this.value,0)' : 'Math.max(0, parseNum(this.value,0))'}, false)">
          <button type="button" onclick="stepFacadeGap('${zone}', '${gap}', 0.5, ${!on})" title="+0.5 мм">+</button>
        </div>
      `;
    };

    html += `
      <div class="dr-preset-strip" style="margin-top:0;">
        <span style="font-size:11px; font-weight:600; color:#475569;">Як фасад лягає на край корпусу:</span>
        <div class="inline-row-sm">
          <button type="button" class="dr-mini-btn" onclick="setFacadeOvAllSides('${zone}', true)">Усі накл.</button>
          <button type="button" class="dr-mini-btn" onclick="setFacadeOvAllSides('${zone}', false)">Усі вкладн.</button>
        </div>
      </div>
      ${renderEdgeBoxHtml({
        top: facEdgeHtml('over_top', 'gap_top', 'Кришка'),
        left: facEdgeHtml('over_left', 'gap_left', 'Ліва'),
        centerTitle: 'Корпус',
        centerSub: EDGE_BOX_LEGEND_HTML,
        right: facEdgeHtml('over_right', 'gap_right', 'Права'),
        bottom: facEdgeHtml('over_bottom', 'gap_bottom', 'Дно')
      })}
    `;

    if (divCount > 0) {
      html += `
        <div class="row" style="margin-top:8px;">
          <label class="chk">
            <input type="checkbox" ${fCfg.split_by_sections ? 'checked' : ''} onchange="setFacadeField('${zone}', 'split_by_sections', this.checked, true)">
            <span>Окремі фасади в кожній секції (${divCount + 1} секц.)</span>
          </label>
        </div>
      `;
      if (fCfg.split_by_sections) {
        html += `
          <div class="row">
            <label>Зазор від внутрішньої стійки (мм)</label>
            <div style="display:flex; gap:6px; align-items:center;">
              ${stepWrapHtml(`<input type="number" min="0" step="0.5" value="${fCfg.gap_divider}" oninput="setFacadeField('${zone}', 'gap_divider', Math.max(0, parseFloat(this.value)||0), false)">`, 0.5, 0)}
              <button type="button" class="preset-btn" onclick="setFacadeGapPreset('${zone}', 'gap_divider', 1.5)">1.5</button>
              <button type="button" class="preset-btn" onclick="setFacadeGapPreset('${zone}', 'gap_divider', 3)">3</button>
            </div>
          </div>
        `;
      }
    }
    html += `</div>`;

    html += `
      <div class="zebra-band zebra-white">
        <div class="row">
          <label>Кількість фасадів</label>
          ${stepWrapHtml(`<input type="number" min="1" max="12" step="1" value="${n}" onchange="changeFacadeCount('${zone}', this.value)">`, 1, 1, 12)}
        </div>
        <div class="row">
          <label>Товщина фасадів (мм)</label>
          <input type="number" min="4" step="0.5" value="${fCfg.thickness}" style="width:75px;" oninput="setFacadeField('${zone}', 'thickness', parseNum(this.value,18), false)">
        </div>
        <div class="row">
          <label>Зазор між фасадами (мм)</label>
          ${stepWrapHtml(`<input type="number" min="0" step="0.5" value="${fCfg.gap_between}" oninput="setFacadeField('${zone}', 'gap_between', parseNum(this.value,0), false)">`, 0.5, 0)}
        </div>
        <div class="row">
          <label>Глибина вкладання фасаду від торця (мм)</label>
          ${stepWrapHtml(`<input type="number" min="0" step="0.5" value="${fCfg.inset_depth}" ${allOverlay ? 'disabled' : ''} oninput="setFacadeField('${zone}', 'inset_depth', Math.max(0, parseNum(this.value,0)), false)">`, 0.5, 0, null, allOverlay)}
        </div>
      </div>

      <div class="zebra-band zebra-gray">
        <div class="sub-panel" style="margin-top:0; margin-bottom:0;">
          <div class="sub-title">
            <span>Індивідуальні розміри та назви (${isWidth ? 'Ширина' : 'Висота'}, мм)${fCfg.split_by_sections && divCount > 0 ? ' — секція 1' : ''}</span>
          </div>
    `;

    for (let i = 0; i < n; i++) {
      const fVal = (fCfg.fixed_sizes[i] !== null && fCfg.fixed_sizes[i] !== undefined) ? fCfg.fixed_sizes[i] : '';
      const fName = fCfg.custom_names[i] || '';
      const placeholderDim = isWidth ? 'Ш: Авто' : 'В: Авто';
      const dimInfo = dimsArr[i];
      const cs = fCfg.col_splits[i];
      const rc = isWidth ? cs.count : 1;

      const dimBadgeText = dimInfo.err
        ? '<span style="color:#dc2626;">Помилка розміру!</span>'
        : (rc > 1
          ? `Колонка Ш: <b>${dimInfo.w} мм</b> × В: <b>${dimInfo.h} мм</b> (${rc} фас. по висоті)`
          : `Розрахунок Ш: <b>${dimInfo.w} мм</b> × В: <b>${dimInfo.h} мм</b>`);

      html += `
        <div style="margin-bottom: 8px; ${isWidth ? 'padding-bottom:6px; border-bottom:1px dashed #e2e8f0;' : ''}" data-highlight="facade_${zone}_${i + 1}">
          <div class="fac-item-row" style="margin-bottom: 2px;">
            <span style="font-size:12px;">Фасад ${i + 1}</span>
            <input type="number" min="1" step="1" placeholder="${placeholderDim}" value="${fVal}" oninput="setFacadeFixedSize('${zone}', ${i}, this.value)">
            <input type="text" placeholder="Назва (Фасад ${i + 1})" value="${fName}" oninput="setFacadeCustomName('${zone}', ${i}, this.value)">
          </div>
      `;

      if (isWidth) {
        html += `
          <div style="display:flex; align-items:center; justify-content:space-between; margin-top:4px; gap:6px;">
            <span style="font-size:11px; color:#475569;">Поділ по висоті (фасадів):</span>
            <div style="display:flex; align-items:center; gap:6px; flex-wrap:wrap; justify-content:flex-end;">
              ${stepWrapHtml(`<input type="number" min="1" max="12" step="1" value="${rc}" title="Кількість фасадів по висоті у цій колонці" onchange="setFacadeColSplitCount('${zone}', ${i}, this.value)">`, 1, 1, 12)}
              ${rc > 1 ? `
                <span style="font-size:11px; color:#64748b;">Зазор:</span>
                ${stepWrapHtml(`<input type="number" min="0" step="0.5" value="${cs.gap}" title="Зазор по висоті між фасадами" oninput="setFacadeColSplitGap('${zone}', ${i}, this.value)">`, 0.5, 0)}
              ` : ''}
            </div>
          </div>
        `;

        if (rc > 1) {
          html += `<div style="margin-top:5px; margin-left:8px; padding:5px 7px; background:#f8fafc; border-left:2px solid #86efac; border-radius:4px;">`;
          for (let r = 0; r < rc; r++) {
            const rVal = (cs.fixed_sizes[r] !== null && cs.fixed_sizes[r] !== undefined) ? cs.fixed_sizes[r] : '';
            const rName = cs.custom_names[r] || '';
            const rDim = dimInfo.rows[r];
            const rDimText = (!rDim || rDim.err)
              ? '<span style="color:#dc2626;">Помилка!</span>'
              : `Ш: <b>${rDim.w}</b> × В: <b>${rDim.h} мм</b>`;
            const defaultRowPlaceholder = fName.trim() ? `${fName.trim()} - Фасад ${r + 1}` : `Фасад ${i + 1} - Фасад ${r + 1}`;

            html += `
              <div style="margin-bottom:4px;" data-highlight="facade_${zone}_${i + 1}_${r + 1}">
                <div class="fac-item-row" style="margin-bottom:1px;">
                  <span style="font-size:11px; color:#334155;">Фасад ${r + 1} (знизу)</span>
                  <input type="number" min="1" step="1" placeholder="В: Авто" value="${rVal}" oninput="setFacadeColRowFixedSize('${zone}', ${i}, ${r}, this.value)">
                  <input type="text" placeholder="${defaultRowPlaceholder}" value="${rName}" oninput="setFacadeColRowName('${zone}', ${i}, ${r}, this.value)">
                </div>
                <div class="fac-row-calc-info" data-col="${i}" data-row="${r}" style="font-size:10.5px; color:#15803d; text-align:right;">
                  ${rDimText}
                </div>
              </div>
            `;
          }
          html += `</div>`;
        }
      }

      html += `
          <div class="fac-calc-info" style="font-size: 11px; color: #15803d; text-align: right; padding-right: 2px; margin-top:2px;">
            ${dimBadgeText}
          </div>
        </div>
      `;
    }
    html += `</div></div>`;
  }

  html += `</div>`;
  container.innerHTML = html;
}

function refreshFacadeCalculatedDims(zone) {
  const container = document.getElementById('facade_zone_container');
  if (!container) return;
  const fCfg = zone === 'ent' ? state.facades_ent : state.facades_main;
  const isWidth = fCfg.direction === 'Width';
  const infoEls = container.querySelectorAll('.fac-calc-info');
  if (!infoEls.length) return;
  const dimsArr = computeFacadeDimsArray(zone);

  infoEls.forEach((el, idx) => {
    const dimInfo = dimsArr[idx];
    if (!dimInfo) return;
    const cs = fCfg.col_splits && fCfg.col_splits[idx];
    const rc = (isWidth && cs) ? cs.count : 1;
    el.innerHTML = dimInfo.err
      ? '<span style="color:#dc2626;">Помилка розміру!</span>'
      : (rc > 1
        ? `Колонка Ш: <b>${dimInfo.w} мм</b> × В: <b>${dimInfo.h} мм</b> (${rc} фас. по висоті)`
        : `Розрахунок Ш: <b>${dimInfo.w} мм</b> × В: <b>${dimInfo.h} мм</b>`);
  });

  const rowInfoEls = container.querySelectorAll('.fac-row-calc-info');
  rowInfoEls.forEach(el => {
    const cIdx = parseInt(el.getAttribute('data-col'), 10);
    const rIdx = parseInt(el.getAttribute('data-row'), 10);
    const dimInfo = dimsArr[cIdx];
    const rDim = dimInfo && dimInfo.rows ? dimInfo.rows[rIdx] : null;
    el.innerHTML = (!rDim || rDim.err)
      ? '<span style="color:#dc2626;">Помилка!</span>'
      : `Ш: <b>${rDim.w}</b> × В: <b>${rDim.h} мм</b>`;
  });
}

function setFacadeField(zone, field, val, rerender) {
  const fCfg = zone === 'ent' ? state.facades_ent : state.facades_main;
  fCfg[field] = val;
  renderDividerSections();
  if (zone === 'main') renderDrawerModule();
  renderShelfZone();
  if (rerender) renderFacadeZone();
  else refreshFacadeCalculatedDims(zone);
  sync();
}

function setFacadeOverlaySide(zone, sideKey, checked) {
  const fCfg = zone === 'ent' ? state.facades_ent : state.facades_main;
  fCfg[sideKey] = !!checked;
  const gapMap = {
    over_left: 'gap_left',
    over_right: 'gap_right',
    over_top: 'gap_top',
    over_bottom: 'gap_bottom'
  };
  const gKey = gapMap[sideKey];
  if (!checked && gKey && (parseFloat(fCfg[gKey]) || 0) < 0) {
    fCfg[gKey] = 0;
  }
  renderDividerSections();
  if (zone === 'main') renderDrawerModule();
  renderShelfZone();
  renderFacadeZone();
  sync();
  triggerFacadeBackConflictWarning(zone);
}

function setFacadeOvAllSides(zone, overlayOn) {
  const fCfg = zone === 'ent' ? state.facades_ent : state.facades_main;
  ['over_left', 'over_right', 'over_top', 'over_bottom'].forEach(k => {
    fCfg[k] = !!overlayOn;
  });
  if (!overlayOn) {
    ['gap_left', 'gap_right', 'gap_top', 'gap_bottom'].forEach(gk => {
      if ((parseFloat(fCfg[gk]) || 0) < 0) fCfg[gk] = 0;
    });
  }
  renderDividerSections();
  if (zone === 'main') renderDrawerModule();
  renderShelfZone();
  renderFacadeZone();
  sync();
  triggerFacadeBackConflictWarning(zone);
}

function stepFacadeGap(zone, gapKey, delta, clampZero) {
  const fCfg = zone === 'ent' ? state.facades_ent : state.facades_main;
  const cur = parseFloat(fCfg[gapKey]) || 0;
  let next = Math.round((cur + delta) * 10) / 10;
  if (clampZero && next < 0) next = 0;
  fCfg[gapKey] = next;
  const inp = document.getElementById(`fac_inp_${zone}_${gapKey}`);
  if (inp) inp.value = next;
  renderDividerSections();
  renderShelfZone();
  refreshFacadeCalculatedDims(zone);
  sync();
}

function setFacadeGapPreset(zone, gapField, val) {
  const fCfg = zone === 'ent' ? state.facades_ent : state.facades_main;
  fCfg[gapField] = val;
  renderDividerSections();
  renderFacadeZone();
  sync();
}

function switchFacadeZone(zone, el) {
  state.active_facade_zone = zone;
  if (el && el.parentElement) {
    Array.from(el.parentElement.children).forEach(t => t.classList.remove('active'));
    el.classList.add('active');
  }
  renderFacadeZone();
}

function changeFacadeCount(zone, val) {
  const fCfg = zone === 'ent' ? state.facades_ent : state.facades_main;
  const n = Math.max(1, Math.min(12, parseInt(val, 10) || 1));
  fCfg.num_facades = n;
  while (fCfg.fixed_sizes.length < n) fCfg.fixed_sizes.push(null);
  while (fCfg.custom_names.length < n) fCfg.custom_names.push('');
  fCfg.fixed_sizes.length = n;
  fCfg.custom_names.length = n;
  ensureFacadeColSplits(fCfg, n);
  renderDividerSections();
  renderFacadeZone();
  sync();
}

function setFacadeFixedSize(zone, idx, val) {
  const fCfg = zone === 'ent' ? state.facades_ent : state.facades_main;
  const parsed = parseFloat(val);
  fCfg.fixed_sizes[idx] = (!isNaN(parsed) && parsed > 0) ? parsed : null;
  renderDividerSections();
  refreshFacadeCalculatedDims(zone);
  sync();
}

function setFacadeCustomName(zone, idx, val) {
  const fCfg = zone === 'ent' ? state.facades_ent : state.facades_main;
  fCfg.custom_names[idx] = val;
  sync();
}

function setFacadeColSplitCount(zone, colIdx, val) {
  const fCfg = zone === 'ent' ? state.facades_ent : state.facades_main;
  const n = Math.max(1, Math.min(12, parseInt(fCfg.num_facades, 10) || 1));
  ensureFacadeColSplits(fCfg, n);
  const rc = Math.max(1, Math.min(12, parseInt(val, 10) || 1));
  const cs = fCfg.col_splits[colIdx];
  cs.count = rc;
  while (cs.fixed_sizes.length < rc) cs.fixed_sizes.push(null);
  while (cs.custom_names.length < rc) cs.custom_names.push('');
  cs.fixed_sizes.length = rc;
  cs.custom_names.length = rc;
  renderFacadeZone();
  sync();
}

function setFacadeColSplitGap(zone, colIdx, val) {
  const fCfg = zone === 'ent' ? state.facades_ent : state.facades_main;
  const n = Math.max(1, Math.min(12, parseInt(fCfg.num_facades, 10) || 1));
  ensureFacadeColSplits(fCfg, n);
  fCfg.col_splits[colIdx].gap = Math.max(0, parseFloat(val) || 0);
  refreshFacadeCalculatedDims(zone);
  sync();
}

function setFacadeColRowFixedSize(zone, colIdx, rowIdx, val) {
  const fCfg = zone === 'ent' ? state.facades_ent : state.facades_main;
  const n = Math.max(1, Math.min(12, parseInt(fCfg.num_facades, 10) || 1));
  ensureFacadeColSplits(fCfg, n);
  const parsed = parseFloat(val);
  fCfg.col_splits[colIdx].fixed_sizes[rowIdx] = (!isNaN(parsed) && parsed > 0) ? parsed : null;
  refreshFacadeCalculatedDims(zone);
  sync();
}

function setFacadeColRowName(zone, colIdx, rowIdx, val) {
  const fCfg = zone === 'ent' ? state.facades_ent : state.facades_main;
  const n = Math.max(1, Math.min(12, parseInt(fCfg.num_facades, 10) || 1));
  ensureFacadeColSplits(fCfg, n);
  fCfg.col_splits[colIdx].custom_names[rowIdx] = val;
  sync();
}

// ---------------------------------------------------------------
// ОБМЕЖЕННЯ 2760 ММ, ІНДИКАТОРИ ВКЛАДОК ТА ЗАГАЛЬНА СИНХРОНІЗАЦІЯ
// ---------------------------------------------------------------
function enforcePartLimits() {
  const wInput = document.getElementById('w');
  const hInput = document.getElementById('h');
  const dInput = document.getElementById('d');
  const ehInput = document.getElementById('entresol_h');
  const edInput = document.getElementById('entresol_d');

  if (parseFloat(wInput.value) > MAX_PART_LEN) wInput.value = MAX_PART_LEN;
  if (parseFloat(dInput.value) > MAX_PART_LEN) dInput.value = MAX_PART_LEN;
  if (edInput && parseFloat(edInput.value) > MAX_PART_LEN) edInput.value = MAX_PART_LEN;

  const h = parseFloat(hInput.value) || 0;
  const eh = state.entresol_on ? (parseFloat(ehInput.value) || 0) : 0;
  const totalH = h + eh;
  const sidesAllowed = totalH <= MAX_PART_LEN;

  const warnEl = document.getElementById('side_limit_warn');
  const segLeftBtns = document.querySelectorAll('#seg_side_left_on button');
  const segRightBtns = document.querySelectorAll('#seg_side_right_on button');

  if (!sidesAllowed) {
    warnEl.classList.remove('hidden');
    if (state.side_left_on) {
      state.side_left_on = false;
      segLeftBtns[0].classList.add('active');
      segLeftBtns[1].classList.remove('active');
    }
    if (state.side_right_on) {
      state.side_right_on = false;
      segRightBtns[0].classList.add('active');
      segRightBtns[1].classList.remove('active');
    }
    segLeftBtns[1].disabled = true;
    segRightBtns[1].disabled = true;
  } else {
    warnEl.classList.add('hidden');
    segLeftBtns[1].disabled = false;
    segRightBtns[1].disabled = false;
  }

  return sidesAllowed;
}

function updateTabIndicators() {
  const hasCarcassCustom =
    state.carcass_main.bottom_type !== 'inset' ||
    state.carcass_main.top_type !== 'inset' ||
    state.carcass_main.bottom_left_joint !== state.carcass_main.bottom_right_joint ||
    state.carcass_main.top_left_joint !== state.carcass_main.top_right_joint ||
    state.carcass_main.bottom_stretchers ||
    state.carcass_main.top_stretchers ||
    state.back_main.mode !== 'hdf_overlay' ||
    (state.entresol_on && (
      state.carcass_ent.bottom_type !== 'inset' ||
      state.carcass_ent.top_type !== 'inset' ||
      state.carcass_ent.bottom_left_joint !== state.carcass_ent.bottom_right_joint ||
      state.carcass_ent.top_left_joint !== state.carcass_ent.top_right_joint ||
      state.carcass_ent.bottom_stretchers ||
      state.carcass_ent.top_stretchers ||
      state.back_ent.mode !== 'hdf_overlay'
    ));

  const hasDividers = state.div_main > 0 || (state.entresol_on && state.div_entresol > 0);
  const hasDrawers = drawerModHasAnyActiveSectionJS();
  const hasShelves = state.shelves_main.enabled || (state.entresol_on && state.shelves_ent.enabled);
  const hasFacades = state.facades_main.enabled || (state.entresol_on && state.facades_ent.enabled);

  const map = {
    tab_carcass: hasCarcassCustom,
    tab_dividers: hasDividers,
    tab_drawers: hasDrawers,
    tab_shelves: hasShelves,
    tab_facades: hasFacades
  };

  Object.keys(map).forEach(id => {
    const el = document.getElementById(id);
    if (el) el.classList.toggle('has-active', !!map[id]);
  });
}

function setVal(id, v) {
  document.getElementById(id).value = v;
  onDimChange();
}

function onDimChange() {
  enforcePartLimits();
  updateVisibility();
  renderCarcassZone();
  renderDividerSections();
  renderDrawerModule();
  renderShelfZone();
  renderFacadeZone();
  sync();
}

function setSeg(key, val, btn) {
  state[key] = val;
  Array.from(btn.parentElement.children).forEach(b => b.classList.remove('active'));
  btn.classList.add('active');
  updateVisibility();
  if (key === 'div_main' || key === 'div_entresol') {
    renderDividerSections();
    renderDrawerModule();
    renderShelfZone();
    renderFacadeZone();
  }
  sync();
}

function stepDividerCount(key, delta) {
  const next = Math.max(0, (parseInt(state[key], 10) || 0) + delta);
  state[key] = next;
  const valEl = document.getElementById(`${key}_val`);
  if (valEl) valEl.textContent = next;
  const decEl = document.getElementById(`${key}_dec`);
  if (decEl) decEl.disabled = (next <= 0);
  const lblEl = document.getElementById(`${key}_sec_lbl`);
  if (lblEl) lblEl.textContent = `(${next + 1} секц.)`;
  updateVisibility();
  renderDividerSections();
  renderDrawerModule();
  renderShelfZone();
  renderFacadeZone();
  sync();
}

function setToggle(key, val, boxId, btn) {
  state[key] = val;
  Array.from(btn.parentElement.children).forEach(b => b.classList.remove('active'));
  btn.classList.add('active');
  document.getElementById(boxId).classList.toggle('hidden', !val);

  if (key === 'entresol_on' && val && state.copy_main_to_ent) {
    applyCopyMainToEnt();
  }

  enforcePartLimits();
  updateVisibility();
  renderCarcassZone();
  renderDividerSections();
  renderDrawerModule();
  renderShelfZone();
  renderFacadeZone();
  sync();
}

function updateVisibility() {
  const sidesAllowed = enforcePartLimits();
  document.getElementById('side_left_opts').classList.toggle('hidden', !(state.side_left_on && sidesAllowed));
  document.getElementById('side_right_opts').classList.toggle('hidden', !(state.side_right_on && sidesAllowed));
  document.getElementById('side_left_base_row').classList.toggle('hidden', !state.plinth_on);
  document.getElementById('side_right_base_row').classList.toggle('hidden', !state.plinth_on);

  document.getElementById('carcass_zone_tabs').classList.toggle('hidden', !state.entresol_on);
  document.getElementById('divider_zone_tabs').classList.toggle('hidden', !state.entresol_on);
  document.getElementById('shelf_zone_tabs').classList.toggle('hidden', !state.entresol_on);
  document.getElementById('facade_zone_tabs').classList.toggle('hidden', !state.entresol_on);

  const activeDivZone = state.entresol_on ? state.active_divider_zone : 'main';
  document.getElementById('div_main_block').classList.toggle('hidden', activeDivZone !== 'main');
  document.getElementById('div_ent_block').classList.toggle('hidden', !state.entresol_on || activeDivZone !== 'ent');

  const showDivRec = state.div_main > 0 || (state.entresol_on && state.div_entresol > 0);
  document.getElementById('div_recess_row').classList.toggle('hidden', !showDivRec);
}

function getPayloadObject() {
  enforcePartLimits();
  const w  = parseFloat(document.getElementById('w').value) || 1000;
  const h  = parseFloat(document.getElementById('h').value) || 2100;
  const d  = parseFloat(document.getElementById('d').value) || 600;
  const eh = parseFloat(document.getElementById('entresol_h').value) || 500;

  const rawEd = document.getElementById('entresol_d') ? document.getElementById('entresol_d').value.trim() : '';
  const ed = rawEd !== '' ? (parseFloat(rawEd) || null) : null;

  const rawSlw = document.getElementById('side_left_w') ? document.getElementById('side_left_w').value.trim() : '';
  const slw = rawSlw !== '' ? (parseFloat(rawSlw) || null) : null;

  const rawSrw = document.getElementById('side_right_w') ? document.getElementById('side_right_w').value.trim() : '';
  const srw = rawSrw !== '' ? (parseFloat(rawSrw) || null) : null;

  const totalH = state.entresol_on ? (h + eh) : h;
  const entDText = (state.entresol_on && ed && ed !== d) ? ` (антр. Г:${ed})` : '';
  document.getElementById('total_info').textContent = `Габарит: ${w} × ${totalH} × ${d}${entDText} мм`;
  updateTabIndicators();

  return {
    name: document.getElementById('name').value,
    w: w,
    h: h,
    d: d,
    thickness: parseFloat(document.getElementById('thickness').value) || 18,
    hdf_thick: parseFloat(document.getElementById('hdf_thick').value) || 3,
    inset_step_on: document.getElementById('inset_step_on').checked,
    gava_grooves_on: document.getElementById('gava_grooves_on') ? document.getElementById('gava_grooves_on').checked : true,
    gava_auto_recognize_on: document.getElementById('gava_auto_recognize_on') ? document.getElementById('gava_auto_recognize_on').checked : false,
    copy_mats_by_tag_on: document.getElementById('copy_mats_by_tag_on') ? document.getElementById('copy_mats_by_tag_on').checked : true,
    carcass_main: state.carcass_main,
    carcass_ent: state.carcass_ent,
    back_main: state.back_main,
    back_ent: state.back_ent,
    side_left_on: state.side_left_on,
    side_left_w: slw,
    side_left_base: state.side_left_base,
    side_left_l_shape: document.getElementById('side_left_l_shape').checked,
    side_left_strip_w: Math.max(10, parseFloat(document.getElementById('side_left_strip_w').value) || 70),
    side_right_on: state.side_right_on,
    side_right_w: srw,
    side_right_base: state.side_right_base,
    side_right_l_shape: document.getElementById('side_right_l_shape').checked,
    side_right_strip_w: Math.max(10, parseFloat(document.getElementById('side_right_strip_w').value) || 70),
    plinth_on: state.plinth_on,
    plinth_h: parseFloat(document.getElementById('plinth_h').value) || 100,
    plinth_mode: state.plinth_mode,
    plinth_recess: parseFloat(document.getElementById('plinth_front_recess').value) || 0,
    plinth_front_on: document.getElementById('plinth_front_on').checked,
    plinth_front_recess: Math.max(0, parseFloat(document.getElementById('plinth_front_recess').value) || 0),
    plinth_back_on: document.getElementById('plinth_back_on').checked,
    plinth_back_recess: Math.max(0, parseFloat(document.getElementById('plinth_back_recess').value) || 0),
    plinth_left_on: document.getElementById('plinth_left_on').checked,
    plinth_left_recess: Math.max(0, parseFloat(document.getElementById('plinth_left_recess').value) || 0),
    plinth_right_on: document.getElementById('plinth_right_on').checked,
    plinth_right_recess: Math.max(0, parseFloat(document.getElementById('plinth_right_recess').value) || 0),
    entresol_on: state.entresol_on,
    entresol_h: eh,
    entresol_d: ed,
    entresol_align: state.entresol_align,
    div_main: state.div_main,
    div_entresol: state.div_entresol,
    div_main_widths: state.div_main_widths,
    div_ent_widths: state.div_ent_widths,
    div_main_offsets: state.div_main_offsets,
    div_ent_offsets: state.div_ent_offsets,
    div_main_seams: state.div_main_seams,
    div_ent_seams: state.div_ent_seams,
    div_recess: parseFloat(document.getElementById('div_recess').value) || 0,
    drawer_mod: state.drawer_mod,
    shelves_main: state.shelves_main,
    shelves_ent: state.shelves_ent,
    facades_main: state.facades_main,
    facades_ent: state.facades_ent
  };
}

function flushSync() {
  if (syncTimer) {
    clearTimeout(syncTimer);
    syncTimer = null;
  }
  const payload = getPayloadObject();
  sketchup.update_params(JSON.stringify(payload));
}

function sync() {
  const payload = getPayloadObject();
  if (syncTimer) clearTimeout(syncTimer);
  syncTimer = setTimeout(() => {
    syncTimer = null;
    sketchup.update_params(JSON.stringify(payload));
  }, SYNC_DEBOUNCE_MS);
}

function createCab() {
  if (syncTimer) {
    clearTimeout(syncTimer);
    syncTimer = null;
  }
  const payload = getPayloadObject();
  sketchup.create_cabinet(JSON.stringify(payload));
}

function setSegActiveByOnclick(selector, matchText) {
  const btns = document.querySelectorAll(selector);
  btns.forEach(b => {
    const attr = b.getAttribute('onclick') || '';
    b.classList.toggle('active', attr.includes(matchText));
  });
}

function setSegActiveByDataVal(parentId, val) {
  const parent = document.getElementById(parentId);
  if (!parent) return;
  Array.from(parent.children).forEach(b => {
    b.classList.toggle('active', b.getAttribute('data-val') === String(val));
  });
}

function applyPlinthSideDom(side, on, recess) {
  const chk = document.getElementById(`plinth_${side}_on`);
  const btn = document.getElementById(`plinth_btn_${side}`);
  const inp = document.getElementById(`plinth_${side}_recess`);
  const step = document.getElementById(`plinth_step_${side}`);
  const active = !!on;
  if (chk) chk.checked = active;
  if (btn) btn.classList.toggle('is-on', active);
  if (inp) {
    inp.disabled = !active;
    if (recess !== undefined && recess !== null) inp.value = recess;
  }
  if (step) {
    step.querySelectorAll('button').forEach(b => { b.disabled = !active; });
  }
}

function loadCabinetState(data, displayName) {
  if (!data || typeof data !== 'object') return;

  const setValById = (id, val) => {
    const el = document.getElementById(id);
    if (el && val !== undefined && val !== null) el.value = val;
  };
  const setChkById = (id, val) => {
    const el = document.getElementById(id);
    if (el) el.checked = !!val;
  };

  setValById('name', data.name);
  setValById('w', data.w);
  setValById('h', data.h);
  setValById('d', data.d);
  setValById('thickness', data.thickness);
  setValById('hdf_thick', data.hdf_thick);
  setChkById('inset_step_on', data.inset_step_on !== false);
  setChkById('gava_grooves_on', data.gava_grooves_on !== false);
  setChkById('gava_auto_recognize_on', !!data.gava_auto_recognize_on);
  setChkById('copy_mats_by_tag_on', data.copy_mats_by_tag_on !== false);
  const copyMatsRow = document.getElementById('copy_mats_by_tag_row');
  if (copyMatsRow) copyMatsRow.classList.remove('hidden');

  state.entresol_on = !!data.entresol_on;
  setValById('entresol_h', data.entresol_h || 500);
  setValById('entresol_d', data.entresol_d === null || data.entresol_d === undefined ? '' : data.entresol_d);
  state.entresol_align = data.entresol_align === 'back' ? 'back' : 'front';
  setSegActiveByDataVal('seg_entresol_align', state.entresol_align);
  setSegActiveByOnclick('[data-highlight="entresol"] .seg button', state.entresol_on ? 'true' : 'false');
  const entBox = document.getElementById('entresol_box');
  if (entBox) entBox.classList.toggle('hidden', !state.entresol_on);

  state.plinth_on = !!data.plinth_on;
  state.plinth_mode = data.plinth_mode === 'between' ? 'between' : 'under';
  setValById('plinth_h', data.plinth_h !== undefined ? data.plinth_h : 100);
  setSegActiveByOnclick('[data-highlight="plinth"] > .row .seg button', state.plinth_on ? 'true' : 'false');
  setSegActiveByOnclick('#plinth_box > .row .seg button', `'${state.plinth_mode}'`);
  const plinthBox = document.getElementById('plinth_box');
  if (plinthBox) plinthBox.classList.toggle('hidden', !state.plinth_on);
  applyPlinthSideDom('front', data.plinth_front_on !== false, data.plinth_front_recess);
  applyPlinthSideDom('back', !!data.plinth_back_on, data.plinth_back_recess);
  applyPlinthSideDom('left', !!data.plinth_left_on, data.plinth_left_recess);
  applyPlinthSideDom('right', !!data.plinth_right_on, data.plinth_right_recess);

  state.side_left_on = !!data.side_left_on;
  state.side_left_base = data.side_left_base === 'plinth' ? 'plinth' : 'floor';
  setValById('side_left_w', data.side_left_w === null || data.side_left_w === undefined ? '' : data.side_left_w);
  setChkById('side_left_l_shape', !!data.side_left_l_shape);
  setValById('side_left_strip_w', data.side_left_strip_w || 70);
  const sllRow = document.getElementById('side_left_strip_row');
  if (sllRow) sllRow.classList.toggle('hidden', !data.side_left_l_shape);
  setSegActiveByDataVal('seg_side_left_on', state.side_left_on ? '1' : '0');
  setSegActiveByDataVal('side_left_base_row', state.side_left_base);
  const slBaseSeg = document.querySelector('#side_left_base_row .seg');
  if (slBaseSeg) Array.from(slBaseSeg.children).forEach(b => b.classList.toggle('active', b.getAttribute('data-val') === state.side_left_base));

  state.side_right_on = !!data.side_right_on;
  state.side_right_base = data.side_right_base === 'plinth' ? 'plinth' : 'floor';
  setValById('side_right_w', data.side_right_w === null || data.side_right_w === undefined ? '' : data.side_right_w);
  setChkById('side_right_l_shape', !!data.side_right_l_shape);
  setValById('side_right_strip_w', data.side_right_strip_w || 70);
  const srlRow = document.getElementById('side_right_strip_row');
  if (srlRow) srlRow.classList.toggle('hidden', !data.side_right_l_shape);
  setSegActiveByDataVal('seg_side_right_on', state.side_right_on ? '1' : '0');
  const srBaseSeg = document.querySelector('#side_right_base_row .seg');
  if (srBaseSeg) Array.from(srBaseSeg.children).forEach(b => b.classList.toggle('active', b.getAttribute('data-val') === state.side_right_base));

  if (data.carcass_main) state.carcass_main = Object.assign(state.carcass_main, deepClone(data.carcass_main));
  if (data.carcass_ent) state.carcass_ent = Object.assign(state.carcass_ent, deepClone(data.carcass_ent));
  if (data.back_main) state.back_main = Object.assign(state.back_main, deepClone(data.back_main));
  if (data.back_ent) state.back_ent = Object.assign(state.back_ent, deepClone(data.back_ent));

  state.div_main = Math.max(0, parseInt(data.div_main, 10) || 0);
  state.div_entresol = Math.max(0, parseInt(data.div_entresol, 10) || 0);
  ['div_main', 'div_entresol'].forEach(key => {
    const cnt = state[key];
    const valEl = document.getElementById(`${key}_val`);
    if (valEl) valEl.textContent = cnt;
    const decEl = document.getElementById(`${key}_dec`);
    if (decEl) decEl.disabled = (cnt <= 0);
    const lblEl = document.getElementById(`${key}_sec_lbl`);
    if (lblEl) lblEl.textContent = `(${cnt + 1} секц.)`;
  });
  if (Array.isArray(data.div_main_widths)) state.div_main_widths = deepClone(data.div_main_widths);
  if (Array.isArray(data.div_ent_widths)) state.div_ent_widths = deepClone(data.div_ent_widths);
  if (Array.isArray(data.div_main_offsets)) state.div_main_offsets = deepClone(data.div_main_offsets);
  if (Array.isArray(data.div_ent_offsets)) state.div_ent_offsets = deepClone(data.div_ent_offsets);
  if (Array.isArray(data.div_main_seams)) state.div_main_seams = deepClone(data.div_main_seams);
  if (Array.isArray(data.div_ent_seams)) state.div_ent_seams = deepClone(data.div_ent_seams);
  setValById('div_recess', data.div_recess !== undefined ? data.div_recess : 1);

  if (data.drawer_mod) state.drawer_mod = Object.assign(state.drawer_mod, deepClone(data.drawer_mod));
  if (data.shelves_main) state.shelves_main = Object.assign(state.shelves_main, deepClone(data.shelves_main));
  if (data.shelves_ent) state.shelves_ent = Object.assign(state.shelves_ent, deepClone(data.shelves_ent));
  if (data.facades_main) state.facades_main = Object.assign(state.facades_main, deepClone(data.facades_main));
  if (data.facades_ent) state.facades_ent = Object.assign(state.facades_ent, deepClone(data.facades_ent));

  // Показати плашку режиму редагування та змінити кнопку на «Оновити»
  const banner = document.getElementById('edit_mode_banner');
  const nameEl = document.getElementById('edit_mode_name');
  const submitBtn = document.getElementById('btn_submit_cab');
  if (banner) banner.classList.remove('hidden');
  if (nameEl) nameEl.textContent = displayName || (String(data.name || '').replace(/\/$/, '') || 'Шафа');
  if (submitBtn) submitBtn.textContent = 'Оновити';

  updateVisibility();
  renderCarcassZone();
  renderDividerSections();
  renderDrawerModule();
  renderShelfZone();
  renderFacadeZone();
  flushSync();
}

renderCarcassZone();
renderDividerSections();
renderDrawerModule();
renderShelfZone();
renderFacadeZone();
if (window.sketchup && typeof window.sketchup.dialog_ready === 'function') {
  window.sketchup.dialog_ready();
} else if (typeof sketchup !== 'undefined' && typeof sketchup.dialog_ready === 'function') {
  sketchup.dialog_ready();
} else {
  flushSync();
}