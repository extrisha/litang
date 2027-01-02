(function () {
  'use strict';

  function esc(str) {
    return String(str)
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;');
  }

  var ICON_USER = typeof window.LitangIcon === 'function' ? window.LitangIcon('user') : '';
  var ICON_PIN = typeof window.LitangIcon === 'function' ? window.LitangIcon('map-pin') : '';
  var ICON_CHEVRON_RIGHT = typeof window.LitangIcon === 'function' ? window.LitangIcon('caret-right', 'pc-notice-chevron') : '';

  /* ========================================================================
   * 0. Vertical Scroll-Slider Animation Rail (Continuous Progress + Gliding Pill)
   * ======================================================================== */

  function initScrollRail() {
    var rail = document.getElementById('scroll-rail');
    var track = document.getElementById('scroll-rail-track');
    var fill = document.getElementById('scroll-rail-fill');
    var thumb = document.getElementById('scroll-rail-thumb');
    if (!rail || !track || !fill || !thumb) return;

    var items = Array.prototype.slice.call(rail.querySelectorAll('.scroll-rail-item'));
    var sections = items.map(function (a) {
      return document.getElementById(a.getAttribute('data-section'));
    });

    var activeIdx = -1;
    var rafId = 0;
    var scrubbing = false;

    function sectionStops() {
      var scrollTop = window.scrollY || window.pageYOffset || 0;
      var maxScroll = Math.max(1, document.documentElement.scrollHeight - window.innerHeight);
      var n = sections.length;
      var stops = new Array(n);
      stops[0] = 0;
      stops[n - 1] = maxScroll;

      for (var i = 1; i < n - 1; i++) {
        var el = sections[i];
        if (!el) {
          stops[i] = Math.round((i / (n - 1)) * maxScroll);
          continue;
        }
        var elTop = el.getBoundingClientRect().top + scrollTop;
        var ideal = elTop - 24;
        var minTailReserve = (n - 1 - i) * 180;
        if (ideal > maxScroll - minTailReserve) {
          ideal = Math.min(elTop - window.innerHeight * 0.42, maxScroll - minTailReserve);
        }
        stops[i] = Math.max(stops[i - 1] + 60, Math.min(maxScroll - (n - 1 - i) * 60, ideal));
      }
      return stops;
    }

    function applyVisuals(progress, nearestIdx) {
      var clamped = Math.max(0, Math.min(1, progress));
      var trackH = track.clientHeight || 152;
      var thumbY = clamped * trackH;

      thumb.style.transform = 'translate3d(-50%,' + thumbY.toFixed(1) + 'px,0)';
      fill.style.height = thumbY.toFixed(1) + 'px';
      track.setAttribute('aria-valuenow', String(Math.round(clamped * 100)));

      if (nearestIdx !== activeIdx) {
        activeIdx = nearestIdx;
        items.forEach(function (a, i) {
          a.classList.toggle('is-active', i === activeIdx);
        });
      }
    }

    function syncFromScroll() {
      rafId = 0;
      var stops = sectionStops();
      var n = stops.length;
      if (n < 2) return;

      var scrollTop = window.scrollY || window.pageYOffset || 0;
      var maxScroll = stops[n - 1];

      if (scrollTop <= 4) {
        applyVisuals(0, 0);
        return;
      }

      if (scrollTop >= maxScroll - 4) {
        applyVisuals(1, n - 1);
        return;
      }

      var seg = 0;
      for (var i = 0; i < n - 1; i++) {
        if (scrollTop >= stops[i]) seg = i;
      }
      var startY = stops[seg];
      var endY = stops[seg + 1];
      var span = Math.max(1, endY - startY);
      var localFrac = Math.max(0, Math.min(1, (scrollTop - startY) / span));
      var continuousIdx = seg + localFrac;
      var progress = continuousIdx / (n - 1);
      var nearestIdx = Math.max(0, Math.min(n - 1, Math.round(continuousIdx)));

      applyVisuals(progress, nearestIdx);
    }

    function requestSync() {
      if (!rafId) rafId = window.requestAnimationFrame(syncFromScroll);
    }

    function scrollToSection(idx) {
      var stops = sectionStops();
      var clampedIdx = Math.max(0, Math.min(stops.length - 1, idx));
      var targetY = stops[clampedIdx] || 0;
      window.scrollTo({ top: targetY, behavior: 'smooth' });
    }

    items.forEach(function (a, i) {
      a.addEventListener('click', function (e) {
        e.preventDefault();
        scrollToSection(i);
      });
    });

    function scrubToClientY(clientY) {
      var rect = track.getBoundingClientRect();
      if (rect.height <= 0) return;
      var ratio = Math.max(0, Math.min(1, (clientY - rect.top) / rect.height));
      var stops = sectionStops();
      var n = stops.length;
      var continuousIdx = ratio * (n - 1);
      var seg = Math.min(n - 2, Math.floor(continuousIdx));
      var localFrac = continuousIdx - seg;
      var targetY = stops[seg] + localFrac * (stops[seg + 1] - stops[seg]);
      window.scrollTo({ top: targetY, behavior: 'instant' });
      applyVisuals(ratio, Math.max(0, Math.min(n - 1, Math.round(continuousIdx))));
    }

    track.addEventListener('pointerdown', function (e) {
      scrubbing = true;
      track.classList.add('is-scrubbing');
      track.setPointerCapture(e.pointerId);
      scrubToClientY(e.clientY);
    });

    track.addEventListener('pointermove', function (e) {
      if (!scrubbing) return;
      scrubToClientY(e.clientY);
    });

    function endScrub() {
      if (!scrubbing) return;
      scrubbing = false;
      track.classList.remove('is-scrubbing');
    }

    track.addEventListener('pointerup', endScrub);
    track.addEventListener('pointercancel', endScrub);

    track.addEventListener('keydown', function (e) {
      if (e.key === 'ArrowDown' || e.key === 'PageDown') {
        e.preventDefault();
        scrollToSection(activeIdx + 1);
      } else if (e.key === 'ArrowUp' || e.key === 'PageUp') {
        e.preventDefault();
        scrollToSection(activeIdx - 1);
      } else if (e.key === 'Home') {
        e.preventDefault();
        scrollToSection(0);
      } else if (e.key === 'End') {
        e.preventDefault();
        scrollToSection(items.length - 1);
      }
    });

    window.addEventListener('scroll', requestSync, { passive: true });
    window.addEventListener('resize', requestSync, { passive: true });
    window.addEventListener('load', requestSync);
    syncFromScroll();
  }

  /* ========================================================================
   * 1. Pixel-Faithful Android LiTang Timetable (13 periods, flush 11-row viewport)
   * ======================================================================== */

  var PERIODS = [
    { num: 1, s: '08:00', e: '08:40' },
    { num: 2, s: '08:45', e: '09:25' },
    { num: 3, s: '09:45', e: '10:25' },
    { num: 4, s: '10:30', e: '11:10' },
    { num: 5, s: '11:15', e: '11:55' },
    { num: 6, s: '13:00', e: '13:40', sectionTop: true, active: true },
    { num: 7, s: '13:45', e: '14:25' },
    { num: 8, s: '14:45', e: '15:25' },
    { num: 9, s: '15:30', e: '16:10' },
    { num: 10, s: '16:15', e: '16:55' },
    { num: 11, s: '18:00', e: '18:40', sectionTop: true },
    { num: 12, s: '18:45', e: '19:25' },
    { num: 13, s: '19:30', e: '20:10' },
  ];

  var PALETTES = {
    red: {
      bg: '#FFF4F2', bg2: '#FFEBE8', border: '#FBC7C0', text: '#8C1D18', sub: '#B83830', accent: '#C41E2E', glow: 'rgba(196,30,46,0.14)',
      dBg: '#321B20', dBorder: '#5C2B34', dText: '#FFB3B9', dSub: '#E88B94',
    },
    blue: {
      bg: '#EDF6FF', bg2: '#E1F0FF', border: '#B6D9FF', text: '#003EB3', sub: '#1664D1', accent: '#1677FF', glow: 'rgba(22,119,255,0.14)',
      dBg: '#19273B', dBorder: '#2C4669', dText: '#9CC8FF', dSub: '#7BAEEB',
    },
    yellow: {
      bg: '#FFFAE6', bg2: '#FFF4CC', border: '#F2DE91', text: '#7A5400', sub: '#A37406', accent: '#D49B06', glow: 'rgba(212,155,6,0.14)',
      dBg: '#302A14', dBorder: '#594D22', dText: '#F8DF8C', dSub: '#D9BE68',
    },
    peach: {
      bg: '#FFF4EB', bg2: '#FFEBD9', border: '#F7D0B0', text: '#803500', sub: '#B55512', accent: '#E8731E', glow: 'rgba(232,115,30,0.14)',
      dBg: '#322216', dBorder: '#5C3E26', dText: '#F8C496', dSub: '#DF9F6B',
    },
    pink: {
      bg: '#FFF1F6', bg2: '#FFE4EE', border: '#F5C2D6', text: '#87164C', sub: '#B3326D', accent: '#E03D85', glow: 'rgba(224,61,133,0.14)',
      dBg: '#331A27', dBorder: '#5C2C45', dText: '#FFAFD2', dSub: '#E685B0',
    },
    green: {
      bg: '#F3FCEB', bg2: '#E8F7DB', border: '#C7E8AD', text: '#1C570A', sub: '#3B7D20', accent: '#52A826', glow: 'rgba(82,168,38,0.14)',
      dBg: '#192E1C', dBorder: '#2E5434', dText: '#A8E89E', dSub: '#82C977',
    },
    purple: {
      bg: '#F5EEFF', bg2: '#ECE1FF', border: '#D7C2FA', text: '#42188A', sub: '#6638B5', accent: '#7E42E0', glow: 'rgba(126,66,224,0.14)',
      dBg: '#261D38', dBorder: '#463566', dText: '#D2B8FF', dSub: '#B394EB',
    },
  };

  /* 100% generic sanitized demo courses — matches real app proportions & USST landmarks */
  var WEEKS = {
    9: {
      label: '第9周 (本周)',
      dates: ['11/2', '11/3', '11/4', '11/5', '11/6'],
      todayIdx: 2,
      activePeriod: 6,
      courses: [
        { id: 'c1', day: 1, start: 1, span: 2, name: '高等数学A(2)', teacher: '陈明', room: '一教204', period: '第 1-2 节 · 08:00-09:25', landmark: '一教', palette: 'red' },
        { id: 'c2', day: 2, start: 1, span: 2, name: '数据结构与算法', teacher: '林涛', room: '三教317', period: '第 1-2 节 · 08:00-09:25', landmark: '三教', palette: 'blue' },
        { id: 'c3', day: 3, start: 1, span: 2, name: '数字逻辑实验', teacher: '周扬', room: '光电楼209', period: '第 1-2 节 · 08:00-09:25', landmark: '光电楼', palette: 'yellow' },
        { id: 'c4', day: 4, start: 1, span: 2, name: '大学物理A(2)', teacher: '赵峰', room: '三教106', period: '第 1-2 节 · 08:00-09:25', landmark: '三教', palette: 'peach' },
        { id: 'c5', day: 1, start: 3, span: 2, name: '体育(羽毛球)', teacher: '许强', room: '北区运动场', period: '第 3-4 节 · 09:45-11:10', landmark: '北操', palette: 'pink' },
        { id: 'c6', day: 2, start: 3, span: 2, name: '大学物理实验', teacher: '孙洁等', room: '机械楼108', period: '第 3-4 节 · 09:45-11:10', landmark: '机械楼', palette: 'green' },
        { id: 'c7', day: 3, start: 3, span: 3, name: '计算机组成原理', teacher: '吴静', room: '一教146', period: '第 3-5 节 · 09:45-11:55', landmark: '一教', palette: 'purple' },
        { id: 'c8', day: 4, start: 3, span: 3, name: '概率论与数理统计', teacher: '郑磊', room: '综合楼201', period: '第 3-5 节 · 09:45-11:55', landmark: '综合楼', palette: 'yellow' },
        { id: 'c9', day: 5, start: 3, span: 3, name: '工程力学C', teacher: '钱宇', room: '卓越楼406', period: '第 3-5 节 · 09:45-11:55', landmark: '卓越楼', palette: 'purple' },
        { id: 'c10', day: 2, start: 6, span: 2, name: '大学物理A(2)', teacher: '赵峰', room: '三教106', period: '第 6-7 节 · 13:00-14:25', landmark: '三教', palette: 'peach' },
        { id: 'c11', day: 3, start: 6, span: 2, name: '高等数学A(2)', teacher: '陈明', room: '一教204', period: '第 6-7 节 · 13:00-14:25', landmark: '一教', palette: 'red' },
        { id: 'c12', day: 4, start: 6, span: 2, name: '数据结构与算法', teacher: '林涛', room: '光电楼402', period: '第 6-7 节 · 13:00-14:25', landmark: '光电楼', palette: 'blue' },
        { id: 'c13', day: 3, start: 8, span: 2, name: '马克思主义基本原理', teacher: '李宁', room: '大礼堂', period: '第 8-9 节 · 14:45-16:10', landmark: '大礼堂', palette: 'yellow' },
        { id: 'c14', day: 2, start: 11, span: 2, name: '合唱艺术赏析', teacher: '沈悦', room: '音乐堂', period: '第 11-12 节 · 18:00-19:25', landmark: '音乐堂', palette: 'blue' },
      ],
    },
    10: {
      label: '第10周',
      dates: ['11/9', '11/10', '11/11', '11/12', '11/13'],
      todayIdx: -1,
      activePeriod: -1,
      courses: [
        { id: 'c2_1', day: 1, start: 1, span: 2, name: '高等数学A(2)', teacher: '陈明', room: '一教204', period: '第 1-2 节 · 08:00-09:25', landmark: '一教', palette: 'red' },
        { id: 'c2_2', day: 2, start: 1, span: 2, name: '操作系统实验', teacher: '林涛', room: '图文502', period: '第 1-2 节 · 08:00-09:25', landmark: '图文', palette: 'blue' },
        { id: 'c2_3', day: 4, start: 3, span: 3, name: '概率论与数理统计', teacher: '郑磊', room: '综合楼201', period: '第 3-5 节 · 09:45-11:55', landmark: '综合楼', palette: 'yellow' },
        { id: 'c2_4', day: 5, start: 3, span: 2, name: '大学英语(4)', teacher: '韩雪', room: '卓越楼305', period: '第 3-4 节 · 09:45-11:10', landmark: '卓越楼', palette: 'purple' },
        { id: 'c2_5', day: 3, start: 6, span: 2, name: '机械设计基础', teacher: '孙洁', room: '机械楼210', period: '第 6-7 节 · 13:00-14:25', landmark: '机械楼', palette: 'green' },
        { id: 'c2_6', day: 5, start: 8, span: 2, name: '合唱艺术赏析', teacher: '沈悦', room: '音乐堂', period: '第 8-9 节 · 14:45-16:10', landmark: '音乐堂', palette: 'pink' },
      ],
    },
  };

  var activeWeek = 9;
  var selectedCourseId = 'c12';
  var onCourseLocate = null;

  function initPhoneTimetable() {
    var weekBtn = document.getElementById('lt-week-btn');
    var weekLabel = document.getElementById('lt-week-label');
    var dayBar = document.getElementById('lt-day-bar');
    var gridScroll = document.getElementById('lt-grid-scroll');
    var gridEl = document.getElementById('lt-grid');
    if (!gridEl || !gridScroll) return;

    /* Match Flutter ScheduleGrid: rowHeight = max(viewportHeight / 11, 40px)
     * so periods 1-11 fill 100% of the visible phone height flush to the tabbar
     * (zero bottom whitespace), with periods 12-13 scrollable smoothly below.
     */
    function syncRowHeight() {
      var h = gridScroll.clientHeight;
      if (h > 0) {
        var rowH = Math.max(40, h / 11);
        gridEl.style.setProperty('--lt-row-h', rowH.toFixed(2) + 'px');
      }
    }

    if (typeof ResizeObserver !== 'undefined') {
      var ro = new ResizeObserver(syncRowHeight);
      ro.observe(gridScroll);
    }
    window.addEventListener('resize', syncRowHeight, { passive: true });
    syncRowHeight();

    function selectCourse(course, shouldZoom) {
      selectedCourseId = course.id;
      gridEl.querySelectorAll('.lt-course').forEach(function (el) {
        el.classList.toggle('is-selected', el.getAttribute('data-cid') === course.id);
      });
      if (typeof onCourseLocate === 'function') {
        onCourseLocate({
          landmark: course.landmark,
          courseName: course.name,
          teacher: course.teacher,
          room: course.room,
          period: course.period,
          zoomIn: Boolean(shouldZoom),
        });
      }
    }

    function renderWeek(weekNum) {
      activeWeek = weekNum;
      var w = WEEKS[weekNum] || WEEKS[9];
      if (weekLabel) weekLabel.textContent = w.label;

      var dayNames = ['周一', '周二', '周三', '周四', '周五'];
      if (dayBar) {
        dayBar.innerHTML =
          '<div class="lt-day-col lt-day-col--label">节次</div>' +
          dayNames
            .map(function (d, i) {
              var cls = i === w.todayIdx ? 'lt-day-col is-today' : 'lt-day-col';
              return '<div class="' + cls + '"><span class="lt-day-name">' + d + '</span><span class="lt-day-date">' + w.dates[i] + '</span></div>';
            })
            .join('');
      }

      var html = '';
      PERIODS.forEach(function (p) {
        var isAct = p.num === w.activePeriod;
        var extra = (isAct ? ' is-active-row' : '') + (p.sectionTop ? ' is-section-top' : '');
        html +=
          '<div class="lt-period' + extra + '" style="grid-column:1;grid-row:' + p.num + ';">' +
          '<span class="lt-period-num">' + p.num + '</span>' +
          '<span class="lt-period-time">' + p.s + '</span>' +
          '<span class="lt-period-time">' + p.e + '</span>' +
          '</div>';

        for (var col = 2; col <= 6; col++) {
          var isTodayCol = w.todayIdx >= 0 && (col - 2) === w.todayIdx;
          var lastCls = col === 6 ? ' is-last-col' : '';
          var todayCls = isTodayCol && !isAct ? ' is-today-col' : '';
          html += '<div class="lt-bg-cell' + extra + todayCls + lastCls + '" style="grid-column:' + col + ';grid-row:' + p.num + ';"></div>';
        }
      });

      w.courses.forEach(function (c) {
        var pal = PALETTES[c.palette] || PALETTES.red;
        var style =
          'grid-column:' + (c.day + 1) + ';' +
          'grid-row:' + c.start + ' / span ' + c.span + ';' +
          '--c-bg:' + pal.bg + ';--c-bg2:' + pal.bg2 + ';--c-border:' + pal.border + ';--c-text:' + pal.text + ';--c-sub:' + pal.sub + ';--c-accent:' + pal.accent + ';--c-glow:' + pal.glow + ';' +
          '--c-dark-bg:' + pal.dBg + ';--c-dark-border:' + pal.dBorder + ';--c-dark-text:' + pal.dText + ';--c-dark-sub:' + pal.dSub + ';';

        html +=
          '<button type="button" class="lt-course" data-cid="' + esc(c.id) + '" style="' + style + '">' +
          '<span class="lt-course-name">' + esc(c.name) + '</span>' +
          '<span class="lt-course-meta">' +
          '<span class="lt-course-line">' + ICON_USER + '<span>' + esc(c.teacher) + '</span></span>' +
          '<span class="lt-course-line lt-course-line--room">' + ICON_PIN + '<span>' + esc(c.room) + '</span></span>' +
          '</span>' +
          '</button>';
      });

      gridEl.innerHTML = html;
      syncRowHeight();

      gridEl.querySelectorAll('.lt-course').forEach(function (btn) {
        btn.addEventListener('click', function () {
          var found = w.courses.find(function (c) { return c.id === btn.getAttribute('data-cid'); });
          if (found) selectCourse(found, true);
        });
      });

      var initial = w.courses.find(function (c) { return c.id === selectedCourseId; }) || w.courses[0];
      if (initial) selectCourse(initial, false);
    }

    if (weekBtn) {
      weekBtn.addEventListener('click', function () {
        renderWeek(activeWeek === 9 ? 10 : 9);
      });
    }

    renderWeek(activeWeek);
  }

  /* ========================================================================
   * 2. Wide Zoomable Hand-Drawn USST Campus Map + Real Dijkstra + MapDetailCard
   * ======================================================================== */

  function initZoomMap() {
    var data = window.LitangCampusMap;
    if (!data) return;

    var viewportEl = document.getElementById('map-viewport');
    var stageEl = document.getElementById('map-stage-transform');
    var svgEl = document.getElementById('map-overlay-svg');
    var searchInput = document.getElementById('map-search-input');
    var searchDrop = document.getElementById('map-search-drop');
    var zoomInBtn = document.getElementById('map-zoom-in');
    var zoomOutBtn = document.getElementById('map-zoom-out');
    var resetBtn = document.getElementById('map-zoom-reset');

    var mdcTitle = document.getElementById('mdc-title');
    var mdcSub = document.getElementById('mdc-sub');
    var mdcRoute = document.getElementById('mdc-route');
    var mdcSetOriginBtn = document.getElementById('mdc-set-origin');
    var mdcOverviewBtn = document.getElementById('mdc-overview');

    if (!viewportEl || !stageEl || !svgEl) return;

    var landmarks = data.landmarks;
    var nodes = data.nodes;
    var vbW = data.viewBox[0];
    var vbH = data.viewBox[1];
    svgEl.setAttribute('viewBox', '0 0 ' + vbW + ' ' + vbH);

    var adj = Array.from({ length: nodes.length }, function () { return []; });
    data.edges.forEach(function (e) {
      adj[e[0]].push([e[1], e[2]]);
      adj[e[1]].push([e[0], e[2]]);
    });

    function dijkstra(src, dst) {
      var n = nodes.length;
      var dist = new Float64Array(n);
      var prev = new Int32Array(n);
      var vis = new Uint8Array(n);
      dist.fill(Infinity);
      prev.fill(-1);
      dist[src] = 0;

      for (var iter = 0; iter < n; iter++) {
        var u = -1;
        var best = Infinity;
        for (var i = 0; i < n; i++) {
          if (!vis[i] && dist[i] < best) {
            best = dist[i];
            u = i;
          }
        }
        if (u === -1 || u === dst) break;
        vis[u] = 1;
        var edges = adj[u];
        for (var k = 0; k < edges.length; k++) {
          var v = edges[k][0];
          var w = edges[k][1];
          if (!vis[v] && dist[u] + w < dist[v]) {
            dist[v] = dist[u] + w;
            prev[v] = u;
          }
        }
      }

      if (!isFinite(dist[dst])) return null;
      var path = [];
      for (var cur = dst; cur !== -1; cur = prev[cur]) path.push(cur);
      path.reverse();
      return { path: path, meters: Math.round(dist[dst]) };
    }

    var originId = '图文';
    var targetId = '光电楼';
    var activeCourseContext = null;

    var baseSize = 760;
    var scale = 1;
    var tx = 0;
    var ty = 0;

    function measureBase() {
      var rect = viewportEl.getBoundingClientRect();
      var vw = rect.width || 760;
      var vh = rect.height || 760;
      baseSize = Math.min(vw, vh);
      stageEl.style.width = baseSize + 'px';
      stageEl.style.height = (baseSize * (vbH / vbW)) + 'px';
    }

    function applyTransform() {
      var rect = viewportEl.getBoundingClientRect();
      var vw = rect.width || 760;
      var vh = rect.height || 760;
      var sw = baseSize * scale;
      var sh = baseSize * (vbH / vbW) * scale;

      if (sw <= vw) {
        tx = (vw - sw) / 2;
      } else {
        tx = Math.min(24, Math.max(vw - sw - 24, tx));
      }
      if (sh <= vh) {
        ty = (vh - sh) / 2;
      } else {
        ty = Math.min(24, Math.max(vh - sh - 24, ty));
      }
      stageEl.style.transform = 'translate3d(' + tx.toFixed(1) + 'px,' + ty.toFixed(1) + 'px,0) scale(' + scale.toFixed(3) + ')';
    }

    function fitOverview() {
      measureBase();
      scale = 1;
      tx = 0;
      ty = 0;
      applyTransform();
    }

    function zoomToLandmark(lm, zoomScale) {
      measureBase();
      var rect = viewportEl.getBoundingClientRect();
      var vw = rect.width || 760;
      var vh = rect.height || 760;
      scale = zoomScale || 2.35;
      var px = (lm.x / vbW) * baseSize;
      var py = (lm.y / vbH) * (baseSize * (vbH / vbW));
      tx = vw * 0.5 - px * scale;
      ty = vh * 0.42 - py * scale;
      applyTransform();
    }

    function byId(id) {
      return landmarks.find(function (l) { return l.id === id; }) || landmarks[0];
    }

    function labelChip(lm, isEnd) {
      var text = lm.short;
      var boxW = text.length * 18 + 22;
      var boxH = 28;
      var x = Math.max(10, Math.min(vbW - boxW - 10, lm.x - boxW / 2));
      var y = lm.y - boxH - 12;
      if (y < 10) y = lm.y + 14;
      var cls = isEnd ? 'map-pin-label-bg map-pin-label-bg--end' : 'map-pin-label-bg';
      return (
        '<g pointer-events="none">' +
        '<rect x="' + x.toFixed(1) + '" y="' + y.toFixed(1) + '" width="' + boxW + '" height="' + boxH + '" rx="5" class="' + cls + '"></rect>' +
        '<text x="' + (x + boxW / 2).toFixed(1) + '" y="' + (y + 19).toFixed(1) + '" text-anchor="middle" class="map-pin-label-text">' + esc(text) + '</text>' +
        '</g>'
      );
    }

    function renderMap() {
      var src = byId(originId);
      var dst = byId(targetId);
      var route = src.id === dst.id ? { path: [src.node], meters: 0 } : dijkstra(src.node, dst.node);

      var pts = [];
      if (route && route.path.length > 1) {
        pts.push(src.x + ',' + src.y);
        route.path.forEach(function (ni) {
          pts.push(nodes[ni][0] + ',' + nodes[ni][1]);
        });
        pts.push(dst.x + ',' + dst.y);
      } else {
        pts.push(src.x + ',' + src.y, dst.x + ',' + dst.y);
      }

      var pinsHtml = landmarks
        .map(function (l) {
          var isStart = l.id === src.id;
          var isEnd = l.id === dst.id;
          var r = isStart || isEnd ? 9.5 : 6;
          var cls = 'map-pin-dot' + (isStart ? ' map-pin-dot--start' : isEnd ? ' map-pin-dot--end' : '');
          return (
            '<g class="map-pin-hit" data-pin-id="' + esc(l.id) + '" role="button" tabindex="0" aria-label="' + esc(l.name) + '">' +
            (isEnd ? '<circle cx="' + l.x + '" cy="' + l.y + '" r="19" class="map-pin-ring"></circle>' : '') +
            '<circle cx="' + l.x + '" cy="' + l.y + '" r="18" fill="transparent"></circle>' +
            '<circle cx="' + l.x + '" cy="' + l.y + '" r="' + r + '" class="' + cls + '"></circle>' +
            '</g>'
          );
        })
        .join('');

      svgEl.innerHTML =
        (src.id !== dst.id
          ? '<polyline class="map-route-casing" points="' + pts.join(' ') + '"></polyline>' +
            '<polyline class="map-route-line" points="' + pts.join(' ') + '"></polyline>'
          : '') +
        pinsHtml +
        labelChip(src, false) +
        (src.id !== dst.id ? labelChip(dst, true) : '');

      svgEl.querySelectorAll('[data-pin-id]').forEach(function (g) {
        g.addEventListener('click', function (e) {
          e.stopPropagation();
          var id = g.getAttribute('data-pin-id');
          activeCourseContext = null;
          targetId = id;
          renderMap();
          zoomToLandmark(byId(id), 2.35);
        });
      });

      if (mdcTitle) {
        mdcTitle.textContent = activeCourseContext && activeCourseContext.room !== dst.name
          ? dst.name + ' · ' + activeCourseContext.room
          : dst.name;
      }
      if (mdcSub) {
        mdcSub.textContent = activeCourseContext
          ? activeCourseContext.courseName + ' · ' + activeCourseContext.teacher + ' · ' + activeCourseContext.period
          : '起点：' + src.name;
      }
      if (mdcRoute) {
        if (src.id === dst.id) {
          mdcRoute.textContent = '已设为当前起点';
        } else if (route) {
          var mins = Math.max(1, Math.round(route.meters / 78));
          mdcRoute.textContent = '从' + src.short + '步行约 ' + route.meters + ' 米 · ' + mins + ' 分钟';
        } else {
          mdcRoute.textContent = '';
        }
      }
      if (mdcSetOriginBtn) {
        mdcSetOriginBtn.textContent = src.id === dst.id ? '当前起点' : '从这里出发';
      }
    }

    onCourseLocate = function (info) {
      var found = landmarks.find(function (l) { return l.id === info.landmark; });
      if (!found) return;
      targetId = found.id;
      activeCourseContext = info;
      renderMap();
      if (info.zoomIn) {
        zoomToLandmark(found, 2.35);
      } else {
        fitOverview();
      }
    };

    var dragging = false;
    var dragStartX = 0;
    var dragStartY = 0;
    var dragOrigTx = 0;
    var dragOrigTy = 0;

    viewportEl.addEventListener('pointerdown', function (e) {
      if (e.target.closest('.map-pin-hit') || e.target.closest('.map-hud-top') || e.target.closest('.map-detail-card')) return;
      dragging = true;
      dragStartX = e.clientX;
      dragStartY = e.clientY;
      dragOrigTx = tx;
      dragOrigTy = ty;
      stageEl.classList.add('is-dragging');
      viewportEl.setPointerCapture(e.pointerId);
    });

    viewportEl.addEventListener('pointermove', function (e) {
      if (!dragging) return;
      tx = dragOrigTx + (e.clientX - dragStartX);
      ty = dragOrigTy + (e.clientY - dragStartY);
      applyTransform();
    });

    function endDrag() {
      if (!dragging) return;
      dragging = false;
      stageEl.classList.remove('is-dragging');
    }
    viewportEl.addEventListener('pointerup', endDrag);
    viewportEl.addEventListener('pointercancel', endDrag);

    function bumpZoom(factor) {
      var rect = viewportEl.getBoundingClientRect();
      var cx = rect.width / 2;
      var cy = rect.height / 2;
      var nextScale = Math.max(1, Math.min(3.6, scale * factor));
      var ratio = nextScale / scale;
      tx = cx - (cx - tx) * ratio;
      ty = cy - (cy - ty) * ratio;
      scale = nextScale;
      applyTransform();
    }

    if (zoomInBtn) zoomInBtn.addEventListener('click', function () { bumpZoom(1.35); });
    if (zoomOutBtn) zoomOutBtn.addEventListener('click', function () { bumpZoom(1 / 1.35); });
    if (resetBtn) resetBtn.addEventListener('click', fitOverview);
    if (mdcOverviewBtn) mdcOverviewBtn.addEventListener('click', fitOverview);

    if (mdcSetOriginBtn) {
      mdcSetOriginBtn.addEventListener('click', function () {
        originId = targetId;
        activeCourseContext = null;
        renderMap();
      });
    }

    if (searchInput && searchDrop) {
      function renderSearch(q) {
        var trimmed = String(q || '').trim().toLowerCase();
        if (!trimmed) {
          searchDrop.hidden = true;
          return;
        }
        var hits = landmarks.filter(function (l) {
          return (
            l.name.toLowerCase().indexOf(trimmed) !== -1 ||
            l.short.toLowerCase().indexOf(trimmed) !== -1 ||
            l.aliases.some(function (a) { return a.toLowerCase().indexOf(trimmed) !== -1; })
          );
        });
        if (!hits.length) {
          searchDrop.hidden = true;
          return;
        }
        searchDrop.innerHTML = hits
          .slice(0, 6)
          .map(function (l) {
            return '<button type="button" data-pick-lm="' + esc(l.id) + '"><span>' + esc(l.name) + '</span><span>' + esc(l.short) + '</span></button>';
          })
          .join('');
        searchDrop.hidden = false;
        searchDrop.querySelectorAll('[data-pick-lm]').forEach(function (btn) {
          btn.addEventListener('click', function () {
            var id = btn.getAttribute('data-pick-lm');
            activeCourseContext = null;
            targetId = id;
            searchInput.value = byId(id).short;
            searchDrop.hidden = true;
            renderMap();
            zoomToLandmark(byId(id), 2.35);
          });
        });
      }

      searchInput.addEventListener('input', function () { renderSearch(searchInput.value); });
      searchInput.addEventListener('keydown', function (e) {
        if (e.key === 'Enter') {
          var first = searchDrop.querySelector('[data-pick-lm]');
          if (first) {
            e.preventDefault();
            first.click();
          }
        } else if (e.key === 'Escape') {
          searchDrop.hidden = true;
        }
      });
      document.addEventListener('click', function (e) {
        if (!e.target.closest('.map-search-box')) searchDrop.hidden = true;
      });
    }

    window.addEventListener('resize', function () {
      measureBase();
      applyTransform();
    });

    fitOverview();
    renderMap();
  }

  /* ========================================================================
   * 3. PC Desktop Campus Notices (HomePage + NoticeRow + 3:1 Filter Panels)
   * ======================================================================== */

  var KIND_COLORS_LIGHT = {
    '竞赛': { fg: '#C41E2E', bg: 'rgba(196, 30, 46, 0.12)' },
    '教学': { fg: '#1D56C6', bg: 'rgba(29, 86, 198, 0.12)' },
    '通知': { fg: '#9E4800', bg: 'rgba(158, 72, 0, 0.12)' },
    '讲座': { fg: '#6D28D9', bg: 'rgba(109, 40, 217, 0.12)' },
    '学工': { fg: '#0A6C63', bg: 'rgba(10, 108, 99, 0.12)' },
    '就业': { fg: '#126E3E', bg: 'rgba(18, 110, 62, 0.12)' },
    '科研': { fg: '#3B4CD6', bg: 'rgba(59, 76, 214, 0.12)' },
    '招生': { fg: '#006A80', bg: 'rgba(0, 106, 128, 0.12)' },
  };

  var KIND_COLORS_DARK = {
    '竞赛': { fg: '#FF7885', bg: 'rgba(255, 120, 133, 0.16)' },
    '教学': { fg: '#6FA6FF', bg: 'rgba(111, 166, 255, 0.16)' },
    '通知': { fg: '#FFB257', bg: 'rgba(255, 178, 87, 0.16)' },
    '讲座': { fg: '#C096FF', bg: 'rgba(192, 150, 255, 0.16)' },
    '学工': { fg: '#47DFCE', bg: 'rgba(71, 223, 206, 0.16)' },
    '就业': { fg: '#5FE0A4', bg: 'rgba(95, 224, 164, 0.16)' },
    '科研': { fg: '#8EA2FF', bg: 'rgba(142, 162, 255, 0.16)' },
    '招生': { fg: '#4DD8EE', bg: 'rgba(77, 216, 238, 0.16)' },
  };

  var DETECTED_COLLEGE = '光电信息与计算机工程学院';

  var DEMO_NOTICES = [
    { id: 'n1', kind: '教学', dept: '本科生院', date: '今日', title: '关于 2026-2027 学年第一学期期末考试安排查询与缓考申请的通知' },
    { id: 'n2', kind: '竞赛', dept: '创新创业学院', date: '今日', title: '2026 年全国大学生电子设计竞赛暨上海赛区校内选拔赛报名启动' },
    { id: 'n3', kind: '讲座', dept: '光电信息与计算机工程学院', date: '昨日', title: '沪江前沿学术讲坛第 142 期：端侧大模型推理与异构计算优化实践' },
    { id: 'n4', kind: '学工', dept: '学生工作部', date: '昨日', title: '关于开展 2026-2027 学年本科生学业奖学金评定及院级公示的通知' },
    { id: 'n5', kind: '通知', dept: '图书馆', date: '2 天前', title: '图文信息中心期末复习周延长开放时间及研讨间预约规则调整' },
    { id: 'n6', kind: '教学', dept: '光电信息与计算机工程学院', date: '2 天前', title: '关于本学期计算机类专业开放实验预约与机房上机排期的补充说明' },
    { id: 'n7', kind: '科研', dept: '机械工程学院', date: '3 天前', title: '2027 年度大学生创新创业训练计划（国家级/市级）中期检查安排' },
    { id: 'n8', kind: '就业', dept: '招生就业处', date: '3 天前', title: '上海理工大学秋季综合类大型校园双选会（军工路校区体育馆）参会指南' },
    { id: 'n9', kind: '教学', dept: '本科生院', date: '4 天前', title: '下学期通识选修课选课时间表、退改选窗口及培养方案核对提示' },
    { id: 'n10', kind: '讲座', dept: '能源与动力工程学院', date: '4 天前', title: '“双碳”能源前沿系列报告：新型储能系统热管理与多物理场仿真' },
    { id: 'n11', kind: '竞赛', dept: '理学院', date: '5 天前', title: '第十八届全国大学生数学竞赛（非数学类/数学类）赛前培训安排' },
    { id: 'n12', kind: '学工', dept: '校团委', date: '6 天前', title: '关于招募上海理工大学寒假社会实践重点团队与志愿服务项目的通知' },
    { id: 'n13', kind: '通知', dept: '管理学院', date: '10-28', title: '关于 2026 级本科生专业分流宣讲会及选课指导手册发布的通知' },
    { id: 'n14', kind: '招生', dept: '研究生院', date: '10-25', title: '关于开展 2027 年优秀应届本科毕业生推免攻读硕士学位预报名咨询的通知' },
    { id: 'n15', kind: '通知', dept: '后勤管理处', date: '10-22', title: '军工路校区学生宿舍区冬季供电安全检查及空调滤网清洗安排' },
  ];

  function initPcNotices() {
    var listEl = document.getElementById('notice-list');
    var searchEl = document.getElementById('notice-search');
    var countEl = document.getElementById('notice-count');
    var collegeBtn = document.getElementById('notice-college-btn');
    var collegeLabel = document.getElementById('notice-college-label');
    var collegePanel = document.getElementById('notice-college-panel');
    var collegeSearch = document.getElementById('notice-college-search');
    var collegeList = document.getElementById('notice-college-list');
    var kindBtn = document.getElementById('notice-kind-btn');
    var kindLabel = document.getElementById('notice-kind-label');
    var kindPanel = document.getElementById('notice-kind-panel');
    var kindList = document.getElementById('notice-kind-list');
    var previewBar = document.getElementById('notice-preview-bar');
    var previewTag = document.getElementById('notice-preview-tag');
    var previewTitle = document.getElementById('notice-preview-title');
    var previewClose = document.getElementById('notice-preview-close');

    if (!listEl) return;

    var selectedCollege = '';
    var selectedKind = '全部';
    var query = '';
    var collegeQuery = '';
    var selectedNoticeId = '';

    var allColleges = [];
    DEMO_NOTICES.forEach(function (n) {
      if (allColleges.indexOf(n.dept) === -1) allColleges.push(n.dept);
    });
    allColleges.sort(function (a, b) {
      if (a === DETECTED_COLLEGE) return -1;
      if (b === DETECTED_COLLEGE) return 1;
      return a.localeCompare(b, 'zh-CN');
    });

    var allKinds = ['全部', '教学', '竞赛', '讲座', '学工', '通知', '科研', '就业', '招生'];

    function kindStyle(kind) {
      var isDark = document.documentElement.getAttribute('data-theme') === 'dark';
      var map = isDark ? KIND_COLORS_DARK : KIND_COLORS_LIGHT;
      return map[kind] || (isDark ? { fg: '#A8B4C8', bg: 'rgba(168,180,200,0.16)' } : { fg: '#475569', bg: 'rgba(71,85,105,0.12)' });
    }

    function closePanels() {
      if (collegePanel) collegePanel.hidden = true;
      if (kindPanel) kindPanel.hidden = true;
      if (collegeBtn) {
        collegeBtn.classList.remove('is-open');
        collegeBtn.setAttribute('aria-expanded', 'false');
      }
      if (kindBtn) {
        kindBtn.classList.remove('is-open');
        kindBtn.setAttribute('aria-expanded', 'false');
      }
    }

    function renderCollegePanel() {
      if (!collegeList) return;
      var q = collegeQuery.trim().toLowerCase();
      var opts = allColleges.filter(function (c) { return !q || c.toLowerCase().indexOf(q) !== -1; });
      var html = '';
      if (!q || '全部学院'.indexOf(q) !== -1) {
        html +=
          '<button type="button" class="pc-filter-opt' + (!selectedCollege ? ' is-selected' : '') + '" data-college-opt="">' +
          '<span>全部学院</span>' +
          (!selectedCollege ? '<span>✓</span>' : '') +
          '</button>';
      }
      opts.forEach(function (c) {
        var sel = selectedCollege === c;
        var star = c === DETECTED_COLLEGE ? '<span class="pc-filter-star" title="本院置顶">★</span>' : '';
        html +=
          '<button type="button" class="pc-filter-opt' + (sel ? ' is-selected' : '') + '" data-college-opt="' + esc(c) + '">' +
          '<span>' + esc(c) + star + '</span>' +
          (sel ? '<span>✓</span>' : '') +
          '</button>';
      });
      if (!html) {
        html = '<div style="padding:14px;text-align:center;font-size:0.8125rem;color:var(--pc-muted);">没有匹配的学院</div>';
      }
      collegeList.innerHTML = html;
      collegeList.querySelectorAll('[data-college-opt]').forEach(function (btn) {
        btn.addEventListener('click', function () {
          selectedCollege = btn.getAttribute('data-college-opt') || '';
          closePanels();
          renderNotices();
        });
      });
    }

    function renderKindPanel() {
      if (!kindList) return;
      kindList.innerHTML = allKinds
        .map(function (k) {
          var sel = selectedKind === k;
          return (
            '<button type="button" class="pc-filter-opt' + (sel ? ' is-selected' : '') + '" data-kind-opt="' + esc(k) + '">' +
            '<span>' + esc(k) + '</span>' +
            (sel ? '<span>✓</span>' : '') +
            '</button>'
          );
        })
        .join('');
      kindList.querySelectorAll('[data-kind-opt]').forEach(function (btn) {
        btn.addEventListener('click', function () {
          selectedKind = btn.getAttribute('data-kind-opt') || '全部';
          closePanels();
          renderNotices();
        });
      });
    }

    function showPreview(notice) {
      if (!previewBar || !previewTag || !previewTitle) return;
      var st = kindStyle(notice.kind);
      previewTag.textContent = notice.kind;
      previewTag.style.setProperty('--kind-color', st.fg);
      previewTag.style.setProperty('--kind-bg', st.bg);
      previewTitle.textContent = notice.dept + ' · ' + notice.title + '（客户端内直达原文页）';
      previewBar.hidden = false;
      listEl.classList.add('has-preview');
    }

    function hidePreview() {
      if (previewBar) previewBar.hidden = true;
      listEl.classList.remove('has-preview');
    }

    function renderNotices() {
      if (previewBar && !previewBar.hidden && selectedNoticeId) {
        var activeNotice = DEMO_NOTICES.find(function (x) { return x.id === selectedNoticeId; });
        if (activeNotice) {
          var activeSt = kindStyle(activeNotice.kind);
          previewTag.style.setProperty('--kind-color', activeSt.fg);
          previewTag.style.setProperty('--kind-bg', activeSt.bg);
        }
      }
      if (collegeLabel) collegeLabel.textContent = selectedCollege || '学院';
      if (collegeBtn) collegeBtn.classList.toggle('is-active', Boolean(selectedCollege));
      if (kindLabel) kindLabel.textContent = selectedKind;
      if (kindBtn) kindBtn.classList.toggle('is-active', selectedKind !== '全部');

      var q = query.trim().toLowerCase();
      var items = DEMO_NOTICES.filter(function (n) {
        if (selectedCollege && n.dept !== selectedCollege) return false;
        if (selectedKind !== '全部' && n.kind !== selectedKind) return false;
        if (q) {
          return (
            n.title.toLowerCase().indexOf(q) !== -1 ||
            n.dept.toLowerCase().indexOf(q) !== -1 ||
            n.kind.toLowerCase().indexOf(q) !== -1
          );
        }
        return true;
      });

      if (countEl) countEl.textContent = items.length + ' 条';

      if (!items.length) {
        listEl.innerHTML =
          '<div class="pc-notice-empty">' +
          '<div>没有找到符合条件的通知</div>' +
          '<button type="button" id="pc-notice-reset-btn" class="pc-notice-reset">清除搜索与筛选</button>' +
          '</div>';
        var resetBtn = document.getElementById('pc-notice-reset-btn');
        if (resetBtn) {
          resetBtn.addEventListener('click', function () {
            selectedCollege = '';
            selectedKind = '全部';
            query = '';
            if (searchEl) searchEl.value = '';
            renderNotices();
          });
        }
        return;
      }

      listEl.innerHTML = items
        .map(function (n) {
          var st = kindStyle(n.kind);
          var selCls = n.id === selectedNoticeId ? ' is-selected' : '';
          return (
            '<button type="button" class="pc-notice-row' + selCls + '" data-nid="' + esc(n.id) + '" style="--kind-color:' + st.fg + ';--kind-bg:' + st.bg + ';">' +
            '<div class="pc-notice-row-inner">' +
            '<div class="pc-notice-body">' +
            '<div class="pc-notice-meta">' +
            '<span class="pc-notice-tag">' + esc(n.kind) + '</span>' +
            '<span class="pc-notice-dept">' + esc(n.dept) + '</span>' +
            '</div>' +
            '<p class="pc-notice-title">' + esc(n.title) + '</p>' +
            '</div>' +
            '<div class="pc-notice-right">' +
            '<span class="pc-notice-date">' + esc(n.date) + '</span>' +
            ICON_CHEVRON_RIGHT +
            '</div>' +
            '</div>' +
            '</button>'
          );
        })
        .join('');

      listEl.querySelectorAll('.pc-notice-row').forEach(function (row) {
        row.addEventListener('click', function () {
          var nid = row.getAttribute('data-nid');
          selectedNoticeId = nid;
          listEl.querySelectorAll('.pc-notice-row').forEach(function (el) {
            el.classList.toggle('is-selected', el.getAttribute('data-nid') === nid);
          });
          var found = DEMO_NOTICES.find(function (x) { return x.id === nid; });
          if (found) showPreview(found);
        });
      });
    }

    if (collegeBtn && collegePanel) {
      collegeBtn.addEventListener('click', function (e) {
        e.stopPropagation();
        var willOpen = collegePanel.hidden;
        closePanels();
        if (willOpen) {
          collegeQuery = '';
          if (collegeSearch) collegeSearch.value = '';
          renderCollegePanel();
          collegePanel.hidden = false;
          collegeBtn.classList.add('is-open');
          collegeBtn.setAttribute('aria-expanded', 'true');
          if (collegeSearch) collegeSearch.focus();
        }
      });
    }

    if (kindBtn && kindPanel) {
      kindBtn.addEventListener('click', function (e) {
        e.stopPropagation();
        var willOpen = kindPanel.hidden;
        closePanels();
        if (willOpen) {
          renderKindPanel();
          kindPanel.hidden = false;
          kindBtn.classList.add('is-open');
          kindBtn.setAttribute('aria-expanded', 'true');
        }
      });
    }

    if (collegeSearch) {
      collegeSearch.addEventListener('input', function () {
        collegeQuery = collegeSearch.value;
        renderCollegePanel();
      });
    }

    if (searchEl) {
      searchEl.addEventListener('input', function () {
        query = searchEl.value;
        renderNotices();
      });
    }

    if (previewClose && previewBar) {
      previewClose.addEventListener('click', hidePreview);
    }

    document.addEventListener('click', function (e) {
      if (!e.target.closest('.pc-filter-slot')) closePanels();
    });

    document.addEventListener('keydown', function (e) {
      if (e.key === 'Escape') {
        closePanels();
        hidePreview();
      }
    });

    var observer = new MutationObserver(renderNotices);
    observer.observe(document.documentElement, { attributes: true, attributeFilter: ['data-theme'] });
    renderNotices();
  }

  /* ========================================================================
   * 4. PC Desktop Campus Services (LifePage 11:9 2-Column Dashboard)
   * ======================================================================== */

  function initPcServices() {
    var rollcallEl = document.getElementById('life-rollcall-list');
    var examEl = document.getElementById('life-exam-list');
    var todoEl = document.getElementById('life-todo-list');
    var todoToggle = document.getElementById('life-todo-toggle');
    var todoCountEl = document.getElementById('life-todo-count');
    var courseEl = document.getElementById('life-course-list');
    var courseCountEl = document.getElementById('life-course-count');
    var courseSourceBtn = document.getElementById('life-course-source');
    var courseSourceLabel = document.getElementById('life-course-source-label');
    var courseToggle = document.getElementById('life-course-toggle');
    var toastEl = document.getElementById('life-toast');

    if (!rollcallEl || !examEl || !todoEl || !courseEl) return;

    var toastTimer = null;
    function showToast(msg) {
      if (!toastEl) return;
      toastEl.textContent = msg;
      toastEl.hidden = false;
      clearTimeout(toastTimer);
      toastTimer = setTimeout(function () {
        toastEl.hidden = true;
      }, 3200);
    }

    var rollcalls = [
      { id: 's1', source: '学习通', isCx: true, course: '数据结构与算法', detail: '手势签到 · 剩余 4 分钟', signed: false },
      { id: 's2', source: '一网畅学', isCx: false, course: '大学物理A(2)', detail: '数字签到 · 13:05 发起', signed: false },
    ];

    var exams = [
      { id: 'e1', course: '高等数学A(2)', time: '12-28 08:30-10:30', countdown: '3天后', tagCls: 'life-tag--warn', detail: '期末考试 · 一教204（28号）· 陈明', landmark: '一教' },
      { id: 'e2', course: '数据结构与算法', time: '12-30 13:30-15:30', countdown: '5天后', tagCls: 'life-tag--exam', detail: '期末考试 · 光电楼402（14号）· 林涛', landmark: '光电楼' },
      { id: 'e3', course: '大学物理A(2)', time: '01-04 08:30-10:30', countdown: '10天后', tagCls: 'life-tag--exam', detail: '期末考试 · 三教106（09号）· 赵峰', landmark: '三教' },
    ];

    var todos = [
      { id: 't1', title: '实验四：二叉树遍历与线索化', source: '一网畅学', isCx: false, isExam: false, course: '数据结构与算法', due: '剩 14 小时', dueCls: 'life-deadline--danger' },
      { id: 't2', title: '第七章课后习题提交', source: '学习通', isCx: true, isExam: false, course: '高等数学A(2)', due: '剩 2 天', dueCls: 'life-deadline--warn' },
      { id: 't3', title: '线上阶段测验（光学部分）', source: '学习通', isCx: true, isExam: true, course: '大学物理A(2)', due: '剩 4 天', dueCls: 'life-deadline--normal' },
      { id: 't4', title: 'CPU 单周期数据通路仿真报告', source: '一网畅学', isCx: false, isExam: false, course: '计算机组成原理', due: '剩 6 天', dueCls: 'life-deadline--normal' },
      { id: 't5', title: '期中专题综述论文初稿', source: '一网畅学', isCx: false, isExam: false, course: '马克思主义基本原理', due: '剩 9 天', dueCls: 'life-deadline--normal' },
    ];

    var coursesBySource = {
      tron: [
        { id: 'tc1', name: '数据结构与算法', teacher: '林涛' },
        { id: 'tc2', name: '计算机组成原理', teacher: '吴静' },
        { id: 'tc3', name: '概率论与数理统计', teacher: '郑磊' },
        { id: 'tc4', name: '工程力学C', teacher: '钱宇' },
        { id: 'tc5', name: '马克思主义基本原理', teacher: '李宁' },
      ],
      cx: [
        { id: 'cx1', name: '高等数学A(2)', teacher: '陈明' },
        { id: 'cx2', name: '大学物理A(2)', teacher: '赵峰' },
        { id: 'cx3', name: '大学物理实验', teacher: '孙洁等' },
        { id: 'cx4', name: '合唱艺术赏析', teacher: '沈悦' },
      ],
    };

    var todosExpanded = false;
    var showChaoxingCourses = false;
    var coursesExpanded = false;

    function renderRollcalls() {
      rollcallEl.innerHTML = rollcalls
        .map(function (r) {
          var tagCls = r.isCx ? 'life-tag life-tag--cx' : 'life-tag life-tag--tron';
          return (
            '<div class="life-tile">' +
            '<span class="' + tagCls + '">' + esc(r.source) + '</span>' +
            '<div class="life-tile-main">' +
            '<p class="life-tile-title">' + esc(r.course) + '</p>' +
            '<p class="life-tile-sub"><span class="life-tile-sub-text">' + esc(r.detail) + '</span></p>' +
            '</div>' +
            '<button type="button" class="life-sign-btn" data-sign-id="' + esc(r.id) + '"' + (r.signed ? ' disabled' : '') + '>' +
            (r.signed ? '已签到' : '去签到') +
            '</button>' +
            '</div>'
          );
        })
        .join('');

      rollcallEl.querySelectorAll('[data-sign-id]').forEach(function (btn) {
        btn.addEventListener('click', function () {
          var id = btn.getAttribute('data-sign-id');
          var target = rollcalls.find(function (x) { return x.id === id; });
          if (!target || target.signed) return;
          target.signed = true;
          renderRollcalls();
          showToast('演示签到已完成：' + target.course + '（' + target.source + '）');
        });
      });
    }

    function renderExams() {
      examEl.innerHTML = exams
        .map(function (ex) {
          return (
            '<button type="button" class="life-exam-tile" data-exam-id="' + esc(ex.id) + '">' +
            '<div class="life-exam-top">' +
            '<span class="life-tile-title">' + esc(ex.course) + '</span>' +
            '<span class="life-exam-time">' + esc(ex.time) + '</span>' +
            '</div>' +
            '<div class="life-tile-sub">' +
            '<span class="life-tag ' + ex.tagCls + '">' + esc(ex.countdown) + '</span>' +
            '<span class="life-tile-sub-text">' + esc(ex.detail) + '</span>' +
            '</div>' +
            '</button>'
          );
        })
        .join('');

      examEl.querySelectorAll('[data-exam-id]').forEach(function (btn) {
        btn.addEventListener('click', function () {
          var found = exams.find(function (x) { return x.id === btn.getAttribute('data-exam-id'); });
          if (!found) return;
          showToast(found.course + ' · ' + found.detail);
        });
      });
    }

    function renderTodos() {
      var visible = todosExpanded ? todos : todos.slice(0, 3);
      if (todoCountEl) todoCountEl.textContent = todos.length + ' 项';
      if (todoToggle) {
        todoToggle.setAttribute('aria-expanded', String(todosExpanded));
        todoToggle.setAttribute('aria-label', todosExpanded ? '收起待办' : '展开全部 ' + todos.length + ' 项待办');
      }

      todoEl.innerHTML = visible
        .map(function (t) {
          var tagCls = t.isCx ? 'life-tag life-tag--cx' : 'life-tag life-tag--tron';
          return (
            '<button type="button" class="life-tile life-tile--clickable" data-todo-id="' + esc(t.id) + '">' +
            '<div class="life-tile-main">' +
            '<p class="life-tile-title">' + esc(t.title) + '</p>' +
            '<div class="life-tile-sub">' +
            '<span class="' + tagCls + '">' + esc(t.source) + '</span>' +
            (t.isExam ? '<span class="life-tag life-tag--warn">考试</span>' : '') +
            '<span class="life-tile-sub-text">' + esc(t.course) + '</span>' +
            '</div>' +
            '</div>' +
            '<span class="life-deadline ' + t.dueCls + '">' + esc(t.due) + '</span>' +
            '</button>'
          );
        })
        .join('');

      todoEl.querySelectorAll('[data-todo-id]').forEach(function (btn) {
        btn.addEventListener('click', function () {
          var found = todos.find(function (x) { return x.id === btn.getAttribute('data-todo-id'); });
          if (!found) return;
          showToast('[' + found.source + '] ' + found.title + ' · ' + found.due);
        });
      });
    }

    function renderCourses() {
      var list = showChaoxingCourses ? coursesBySource.cx : coursesBySource.tron;
      var visible = coursesExpanded ? list : list.slice(0, 3);

      if (courseCountEl) courseCountEl.textContent = list.length + ' 门';
      if (courseSourceLabel) courseSourceLabel.textContent = showChaoxingCourses ? '学习通' : '一网畅学';
      if (courseSourceBtn) {
        courseSourceBtn.classList.toggle('is-cx', showChaoxingCourses);
        courseSourceBtn.classList.toggle('is-tron', !showChaoxingCourses);
      }
      if (courseToggle) {
        courseToggle.setAttribute('aria-expanded', String(coursesExpanded));
        courseToggle.setAttribute('aria-label', coursesExpanded ? '收起课程' : '展开全部 ' + list.length + ' 门课程');
      }

      courseEl.innerHTML = visible
        .map(function (c) {
          return (
            '<button type="button" class="life-tile life-tile--clickable" data-course-id="' + esc(c.id) + '">' +
            '<div class="life-tile-main">' +
            '<p class="life-tile-title">' + esc(c.name) + '</p>' +
            '<p class="life-tile-sub"><span class="life-tile-sub-text">' + esc(c.teacher) + '</span></p>' +
            '</div>' +
            ICON_CHEVRON_RIGHT +
            '</button>'
          );
        })
        .join('');

      courseEl.querySelectorAll('[data-course-id]').forEach(function (btn) {
        btn.addEventListener('click', function () {
          var found = list.find(function (x) { return x.id === btn.getAttribute('data-course-id'); });
          if (!found) return;
          showToast((showChaoxingCourses ? '学习通' : '一网畅学') + '课程：' + found.name + '（' + found.teacher + '）');
        });
      });
    }

    if (todoToggle) {
      todoToggle.addEventListener('click', function () {
        todosExpanded = !todosExpanded;
        renderTodos();
      });
    }

    if (courseSourceBtn) {
      courseSourceBtn.addEventListener('click', function () {
        showChaoxingCourses = !showChaoxingCourses;
        coursesExpanded = false;
        renderCourses();
      });
    }

    if (courseToggle) {
      courseToggle.addEventListener('click', function () {
        coursesExpanded = !coursesExpanded;
        renderCourses();
      });
    }

    document.querySelectorAll('[data-quick-tool]').forEach(function (btn) {
      btn.addEventListener('click', function () {
        var tool = btn.getAttribute('data-quick-tool');
        if (tool === 'space') {
          showToast('空间预约：支持图文信息中心研讨间、自习空间在线选时段与签到码管理');
        } else {
          showToast('教室与排课：支持按楼栋与节次查询空教室及全校课程排课表');
        }
      });
    });

    renderRollcalls();
    renderExams();
    renderTodos();
    renderCourses();
  }

  /* ========================================================================
   * 5. Declarative Theme Preview
   * ======================================================================== */

  var THEME_PRESETS = {
    litang: {
      bg: '#E8EEF6', card: '#F8FAFD', border: '#D5E0EE', ink: '#131B29',
      muted: '#4A5870', accent: '#C41E2E', accentText: '#B01828', track: '#DCE5F2',
    },
    latte: {
      bg: '#EFF1F5', card: '#FFFFFF', border: '#CCD0DA', ink: '#4C4F69',
      muted: '#6C6F85', accent: '#8839EF', accentText: '#722ED1', track: '#DCE0E8',
    },
    mocha: {
      bg: '#1E1E2E', card: '#262637', border: '#36384E', ink: '#CDD6F4',
      muted: '#A6ADC8', accent: '#CBA6F7', accentText: '#DDBCF9', track: '#313244',
    },
  };

  function initThemePreview() {
    var canvas = document.getElementById('theme-preview-canvas');
    var btns = Array.prototype.slice.call(document.querySelectorAll('[data-theme-preset]'));
    if (!canvas) return;

    function applyPreset(key) {
      var p = THEME_PRESETS[key] || THEME_PRESETS.litang;
      btns.forEach(function (b) {
        var sel = b.getAttribute('data-theme-preset') === key;
        b.setAttribute('aria-selected', String(sel));
        b.classList.toggle('is-active', sel);
      });
      canvas.style.setProperty('--tp-bg', p.bg);
      canvas.style.setProperty('--tp-card', p.card);
      canvas.style.setProperty('--tp-border', p.border);
      canvas.style.setProperty('--tp-ink', p.ink);
      canvas.style.setProperty('--tp-muted', p.muted);
      canvas.style.setProperty('--tp-accent', p.accent);
      canvas.style.setProperty('--tp-accent-text', p.accentText);
      canvas.style.setProperty('--tp-track', p.track);
    }

    btns.forEach(function (b) {
      b.addEventListener('click', function () {
        applyPreset(b.getAttribute('data-theme-preset'));
      });
    });

    applyPreset('litang');
  }

  /* ========================================================================
   * 6. Clean Direct Downloads (zero SHA-256 clutter)
   * ======================================================================== */

  function initDownload() {
    var rel = window.LitangRelease;
    var cardsEl = document.getElementById('download-cards');
    if (!rel || !cardsEl) return;

    var isAndroid = /android/i.test(navigator.userAgent || '');
    var winPkgs = rel.platforms.windows.packages;
    var andPkgs = rel.platforms.android.packages;

    var winBtnCls = isAndroid ? 'download-btn download-btn--secondary' : 'download-btn download-btn--primary';
    var andBtnCls = isAndroid ? 'download-btn download-btn--primary' : 'download-btn download-btn--secondary';

    cardsEl.innerHTML =
      '<div class="download-card">' +
      '<div class="download-card-head">' +
      '<h3>Windows</h3>' +
      '<span class="download-card-meta">Windows 10 / 11 (x64)</span>' +
      '</div>' +
      '<a class="' + winBtnCls + '" href="' + esc(winPkgs[0].primaryUrl) + '" rel="noopener">下载安装器 (.exe)</a>' +
      '<div class="download-card-links">' +
      '<a href="' + esc(winPkgs[1].primaryUrl) + '" rel="noopener">下载便携包 (.zip)</a>' +
      '<a href="' + esc(rel.releasesUrl) + '" target="_blank" rel="noopener">GitHub Releases</a>' +
      '</div>' +
      '</div>' +
      '<div class="download-card">' +
      '<div class="download-card-head">' +
      '<h3>Android</h3>' +
      '<span class="download-card-meta">Android 8.0+ · APK 安装包</span>' +
      '</div>' +
      '<a class="' + andBtnCls + '" href="' + esc(andPkgs[0].primaryUrl) + '" rel="noopener">下载安装包 (.apk)</a>' +
      '<div class="download-card-links">' +
      '<a href="' + esc(andPkgs[0].mirrorUrl) + '" target="_blank" rel="noopener">GitHub Releases</a>' +
      '</div>' +
      '</div>';
  }

  function init() {
    initScrollRail();
    initZoomMap();
    initPhoneTimetable();
    initPcNotices();
    initPcServices();
    initThemePreview();
    initDownload();
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', init);
  } else {
    init();
  }
})();
