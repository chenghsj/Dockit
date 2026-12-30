// A gull over the lake: a small solid model, drawn as it is seen from the shore. lake.js says where it is, which way
// it flies and what its wings do.
// The model has x towards the beak, y up and z to the right. From wing tip to wing tip it is 41 wide.
const lakeBird = (() => {
  // The canvas, square, in the model's measure.
  const WIDE = 48;
  // Its colours, and the light on them: from all around, from the low sun or its afterglow, and from the water below.
  const PAINT = {
    white: [250, 250, 250], back: [150, 170, 192], tip: [44, 56, 74], beak: [240, 170, 70],
  };
  const LIGHT = {
    day: {around: [0.40, 0.50, 0.63], sun: [0.62, 0.50, 0.36], water: [0.10, 0.10, 0.10]},
    night: {around: [0.42, 0.48, 0.62], sun: [0.40, 0.30, 0.28], water: [0.03, 0.04, 0.06]},
  };

  // The body, from the tail to the beak: how far along, how thick and how high its middle is.
  const RINGS = [[-8, 0.5, 0.3], [-5, 1.5, 0], [-1, 2.3, -0.2], [3, 2.2, -0.1], [6, 1.5, 0.4], [7.6, 1.55, 0.7],
    [9.2, 1.1, 0.7], [10, 0.4, 0.5]];
  const SIDES = 8;
  const ring = ([x, thick, middle]) => Array.from({length: SIDES}, (_, index) => {
    const turn = (index + 0.5) / SIDES * 2 * Math.PI;
    return [x, middle + Math.sin(turn) * thick, Math.cos(turn) * thick];
  });
  const body = [];
  for (let index = 0; index < RINGS.length - 1; index++) {
    const [a, b] = [ring(RINGS[index]), ring(RINGS[index + 1])];
    for (let side = 0; side < SIDES; side++) {
      const next = (side + 1) % SIDES;
      body.push({over: 'white', under: 'white', points: [a[side], b[side], b[next], a[next]]});
    }
  }
  for (const side of [-1, 1]) {
    body.push({over: 'white', under: 'white', points: [[-6, 0.4, 0], [-6, 0.3, 1.2 * side], [-12, 0.2, 3 * side], [-12.6, 0.4, 0]]});
    body.push({over: 'beak', under: 'beak', points: [[9.8, 0.9, 0], [9.8, 0.2, 0.4 * side], [12.4, 0.1, 0]]});
  }

  // A wing from the shoulder to its tip: how far out, and its front and rear edges. It bends at the third.
  const WING = [[1.2, 3.4, -3.6], [5, 4.5, -3.2], [9, 5.1, -1.9], [13, 3.8, -1.8], [17, 1.2, -2.6], [20.5, -2.4, -3.6]];
  const BEND = 2;
  // `beat` is where in a beat the wings are, in parts of a circle's radius, and `work` how hard they beat: 0 glides.
  const wings = (beat, work) => {
    // The hand follows the arm, and folds a little on the way up.
    const arm = 0.2 + work * 0.6 * Math.sin(beat);
    const hand = -0.12 + work * 0.8 * Math.sin(beat - 0.9);
    const fold = work * Math.max(0, Math.cos(beat - 0.5)) * 0.35;
    const parts = [];
    for (const side of [-1, 1]) {
      const rows = WING.map(([out, front, rear], index) => {
        const inner = Math.min(out, WING[BEND][0]);
        const outer = out - inner;
        const reach = inner * Math.cos(arm) + outer * Math.cos(hand) * Math.cos(fold);
        const rise = 0.9 + inner * Math.sin(arm) + outer * Math.sin(hand);
        const back = outer * Math.sin(fold);
        const hollow = 0.9 * (1 - index / WING.length);
        return [[front - back, rise], [front * 0.45 + rear * 0.55 - back, rise + hollow], [rear - back, rise]]
          .map(([x, y]) => [x, y, reach * side]);
      });
      for (let index = 0; index < rows.length - 1; index++) {
        const [a, b] = [rows[index], rows[index + 1]];
        const over = index > 2 ? 'tip' : 'back';
        const under = index > 3 ? 'tip' : 'white';
        for (const part of [0, 1]) {
          parts.push({over, under, points: [a[part], b[part], b[part + 1], a[part + 1]]});
        }
      }
    }
    return parts;
  };

  // `heading` is where it flies, seen from above: 0 is right, a quarter of a circle is towards the viewer. `below` is
  // how far from under it is seen. `sun` is on which side the light is, from -1 to 1.
  const draw = (canvas, scale, {heading, roll, pitch, below, beat, work, sun, hour}) => {
    const size = Math.round(WIDE * scale);
    if (canvas.width !== size) Object.assign(canvas, {width: size, height: size});
    const context = canvas.getContext('2d');
    context.setTransform(1, 0, 0, 1, 0, 0);
    context.clearRect(0, 0, size, size);
    context.setTransform(scale, 0, 0, scale, size / 2, size / 2);
    context.lineJoin = 'round';
    context.lineWidth = 0.3;

    const [cr, sr, cp, sp] = [Math.cos(roll), Math.sin(roll), Math.cos(pitch), Math.sin(pitch)];
    const [ch, sh, cb, sb] = [Math.cos(heading), Math.sin(heading), Math.cos(below), Math.sin(below)];
    // Right, up and towards the viewer. It rolls to its right, and pitches with its beak up. The body rises a little
    // as the wings come down.
    const heave = -work * 1.1 * Math.sin(beat);
    const place = ([x, y, z]) => {
      const [y1, z1] = [(y + heave) * cr - z * sr, z * cr + (y + heave) * sr];
      const [x2, y2] = [x * cp - y1 * sp, x * sp + y1 * cp];
      const [x3, z3] = [x2 * ch - z1 * sh, x2 * sh + z1 * ch];
      return [x3, y2 * cb + z3 * sb, z3 * cb - y2 * sb];
    };
    // Which way is up, as it is seen.
    const up = [0, cb, -sb];
    const ray = [sun * 0.7, 0.45, 0.35];
    const long = Math.hypot(...ray);
    const light = LIGHT[hour];
    const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];

    const [root, crest] = [place([0, 0, 0]), place([0, 1, 0])];
    const top = crest.map((v, axis) => v - root[axis]);
    [...body, ...wings(beat, work)].map(part => {
      const points = part.points.map(place);
      // Across its corners, or along two edges of one with three.
      const [a, b, c, d] = points;
      const less = (to, from) => to.map((v, axis) => v - from[axis]);
      const [e, f] = d ? [less(c, a), less(d, b)] : [less(b, a), less(c, a)];
      let normal = [e[1] * f[2] - e[2] * f[1], e[2] * f[0] - e[0] * f[2], e[0] * f[1] - e[1] * f[0]];
      const span = Math.hypot(...normal) || 1;
      // The side that is seen, and whether that is its upper one.
      normal = normal.map(v => v / span * (normal[2] < 0 ? -1 : 1));
      const paint = PAINT[dot(normal, top) > 0 ? part.over : part.under];
      const lit = Math.max(0, dot(normal, ray) / long);
      const wet = Math.max(0, -dot(normal, up));
      const colour = paint.map((v, axis) => Math.round(Math.min(255,
        v * (light.around[axis] + light.sun[axis] * lit + light.water[axis] * wet))));
      return {points, colour: `rgb(${colour})`, near: points.reduce((sum, point) => sum + point[2], 0) / points.length};
    }).sort((a, b) => a.near - b.near).forEach(({points, colour}) => {
      context.beginPath();
      points.forEach(([x, y], index) => context[index ? 'lineTo' : 'moveTo'](x, -y));
      context.closePath();
      context.fillStyle = context.strokeStyle = colour;
      context.fill();
      // A thin edge of the same colour closes the seams.
      context.stroke();
    });
  };

  return {draw, WIDE, SPAN: 41};
})();
