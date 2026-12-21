(() => {
  const svg = document.querySelector('#flight');
  const steps = document.querySelector('#start ol');
  const path = svg.querySelector('#route');
  const plane = svg.querySelector('#plane');
  const reduced = matchMedia('(prefers-reduced-motion: reduce)');
  let length, scale, frame, position, lastTime;
  let wheelTarget, wheelPosition, wheelVelocity, wheelTime, lastScroll;

  function wheel(event) {
    const lines = event.deltaMode === 1;
    const dy = event.deltaY;
    if (reduced.matches || !dy || event.deltaMode > 1 || Math.abs(event.deltaX) >= Math.abs(dy) ||
        event.ctrlKey || event.metaKey || event.shiftKey || event.altKey ||
        !event.cancelable || event.defaultPrevented) {
      stopWheel();
      return;
    }
    const max = document.documentElement.scrollHeight - innerHeight;
    const continuing = wheelTarget != null && scrollY === lastScroll &&
      Math.sign(wheelTarget - wheelPosition) === Math.sign(dy);
    const target = Math.max(0, Math.min(max, (continuing ? wheelTarget : scrollY) + dy * (lines ? 32 : 1)));
    if (target === scrollY) return stopWheel();
    event.preventDefault();
    if (!continuing) {
      lastScroll = wheelPosition = scrollY;
      wheelVelocity = 0;
      // Use a shorter glide for fine trackpad input, which already carries inertia.
      wheelTime = lines || Math.abs(dy) >= 80 ? 66 : 30;
    }
    wheelTarget = target;
    schedule();
  }

  function stopWheel() {
    wheelTarget = null;
  }

  function advanceWheel(dt) {
    if (wheelTarget == null) return;
    if (scrollY !== lastScroll) return stopWheel();
    // Critically damped motion. Keep subpixel precision even if the browser rounds scrollY.
    const offset = wheelPosition - wheelTarget;
    const slope = wheelVelocity + offset / wheelTime;
    const decay = Math.exp(-dt / wheelTime);
    wheelPosition = wheelTarget + (offset + slope * dt) * decay;
    wheelVelocity = (wheelVelocity - slope * dt / wheelTime) * decay;
    if (Math.abs(wheelPosition - wheelTarget) < .25) {
      wheelPosition = wheelTarget;
      stopWheel();
    }
    scrollTo({top: wheelPosition, behavior: 'instant'});
    lastScroll = scrollY;
  }

  function layout() {
    const w = document.documentElement.clientWidth;
    const k = Math.min(.78, w / 580 + .08);
    const bounds = steps.getBoundingClientRect();
    scale = .8 * k;
    // Keep even the nose inside the step columns when fading in and out.
    const inset = 45 * scale;
    const outerLeft = bounds.left + inset;
    const outerRight = bounds.right - inset;
    const span = outerRight - outerLeft;
    // Trim only the desktop approaches, keeping the loop on its original axis.
    const x = outerLeft + span * .56;
    const trim = w >= 1024 ? span * .13875 : 0;
    const start = outerLeft + trim;
    const end = outerRight - trim;
    const left = x - 16 * Math.PI * k;
    const right = x + 16 * Math.PI * k;
    // Fit the exit arc to the columns. Match the first wave to the deeper entry.
    const handle = Math.min((end - right) * .48, 68 * k * Math.sqrt(2 * 56 / (3 * 36)));
    // Flatten the wave on short approaches, leaving the loop entry fixed.
    const blend = Math.max(0, Math.min(1, (w - 420) / 480));
    const lift = 22 + 19 * blend * blend * (3 - 2 * blend);
    const peak = (20 - lift) * k;
    const drop = lift + 20;
    const crest = start + (left - start) * (.43 - .015 * blend);
    const rise = (crest - start) * .44;
    // Equal curvature on both sides of the crest despite unequal heights.
    const fall = rise * Math.sqrt(drop / lift);
    const entry = Math.min((left - crest) * (.41 + .1 * blend), 74 * k * Math.sqrt(2 * drop / (3 * 43)));
    const d = [
      `M ${start} ${20*k}`,
      `C ${start+rise} ${20*k} ${crest-rise} ${peak} ${crest} ${peak}`,
      `C ${crest+fall} ${peak} ${left-entry} ${40*k} ${left} ${40*k}`
    ];
    const step = Math.PI / 6;
    function point(t, offset = 0) {
      // Widen the loop and blend from y=40 to the old y=32 exit.
      // The cubic sine correction has zero slope at both ends and the apex.
      const s = Math.sin(t / 2);
      const px = 16*t - 58*Math.sin(t) + offset*(16 - 58*Math.cos(t));
      const py = -4 - 40*Math.cos(t) - 4*s**3
        + offset*(40*Math.sin(t) - 6*s*s*Math.cos(t / 2));
      return `${x + k*px} ${k*py}`;
    }
    for (let i = -6; i < 6; i++) {
      const a = i * step, b = (i + 1) * step;
      d.push(`C ${point(a, step/3)} ${point(b, -step/3)} ${point(b)}`);
    }
    d.push(`C ${right+handle} ${32*k} ${right+(end-right)*.62} ${-24*k} ${end} ${-24*k}`);
    svg.setAttribute('width', w);
    path.setAttribute('d', d.join(' '));
    length = path.getTotalLength();
    reset();
  }

  function reset() {
    if (frame != null) cancelAnimationFrame(frame);
    frame = null;
    stopWheel();
    position = null;
    lastTime = null;
    paint();
  }

  // Clip each dash by distance, so a crossing cannot expose the other branch.
  function drawTrail(start, end) {
    const pattern = [];
    let first;
    for (let mark = Math.floor(start / 9) * 9; mark < end; mark += 9) {
      const from = Math.max(start, mark);
      const to = Math.min(end, mark + 3);
      if (to <= from) continue;
      if (first === undefined) first = from;
      else pattern.push(6);
      pattern.push(to - from);
    }
    path.setAttribute('visibility', pattern.length ? 'visible' : 'hidden');
    if (!pattern.length) return;
    // One long gap wraps around the path; fixed 9px marks stay put on reverse.
    pattern.push(length + 64);
    path.setAttribute('stroke-dasharray', pattern.join(' '));
    path.setAttribute('stroke-dashoffset', -first);
  }

  function paint(time) {
    frame = null;
    const dt = lastTime == null ? 16 : Math.min(50, time - lastTime);
    lastTime = time;
    advanceWheel(dt);
    const rect = svg.getBoundingClientRect();
    const y = rect.top + rect.height / 2;
    const progress = Math.max(0, Math.min(1, (innerHeight * .96 - y) / (innerHeight * .92)));
    const target = length * (reduced.matches ? .78 : progress);
    // Interpolate arc length, keeping the plane and trail on the same curve.
    if (position == null || Math.abs(target - position) < .25 || reduced.matches) {
      position = target;
    } else {
      position += (target - position) * (1 - Math.exp(-dt / 90));
    }
    if (position !== target || wheelTarget != null) schedule();
    else lastTime = null;
    const pos = position;
    const p = path.getPointAtLength(pos);
    const a = path.getPointAtLength(Math.max(0, pos - 2));
    const b = path.getPointAtLength(Math.min(length, pos + 2));
    const angle = Math.atan2(b.y - a.y, b.x - a.x) * 180 / Math.PI + 34;
    plane.setAttribute('transform', `translate(${p.x} ${p.y}) rotate(${angle}) scale(${scale})`);
    const tail = Math.max(0, pos - 28 * scale);
    drawTrail(Math.max(0, tail - 300 * scale), tail);
    const fade = Math.max(0, Math.min(1, Math.min(pos, length - pos) / (92 * scale)));
    svg.style.opacity = fade * fade * (3 - 2 * fade);
  }

  function schedule() {
    if (frame == null && !reduced.matches) frame = requestAnimationFrame(paint);
  }
  addEventListener('scroll', schedule, { passive: true });
  addEventListener('resize', layout);
  addEventListener('load', schedule);
  addEventListener('wheel', wheel, { passive: false });
  for (const type of ['pointerdown', 'touchstart', 'keydown', 'blur']) {
    addEventListener(type, stopWheel, { passive: true });
  }
  reduced.addEventListener('change', reset);
  layout();
})();
