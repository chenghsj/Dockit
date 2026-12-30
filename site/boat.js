// The boat on the lake: a small solid model, drawn as it is seen from the shore, with its reflection.
// lake.js says where it is and how it lies on the water.
// The model has x towards the bow, y up from the waterline and z to starboard. It is 48 high.
const lakeBoat = (() => {
  // How far the viewer looks down on it. More than from so far away, or its deck would never be seen.
  const DOWN = 0.15;
  // The canvas, in the model's measure: this wide, and as much above the waterline as under it.
  const WIDE = 72;
  const HIGH = 58;

  // The colours of its parts, and the light on them: from all around, and from the low sun or its afterglow.
  const PAINT = {
    hull: [38, 82, 116], stripe: [246, 240, 226], stern: [31, 68, 98], deck: [214, 172, 122], cabin: [250, 246, 236],
    window: [52, 78, 100], sail: [255, 250, 238], jib: [250, 240, 222], wood: [112, 84, 62],
  };
  const LIGHT = {
    day: {around: [0.66, 0.70, 0.76], sun: [0.50, 0.42, 0.30]},
    night: {around: [0.40, 0.43, 0.52], sun: [0.44, 0.31, 0.26]},
  };

  const mix = (a, b, part) => a + (b - a) * part;
  const faces = [];
  const face = (paint, points, soft = false) => faces.push({paint, points, soft});

  // The hull, from the stern to the bow: how wide it is, and where its upper edge and its waterline are.
  const STATIONS = 15;
  const station = index => {
    const along = index / (STATIONS - 1);
    const full = along < 0.4 ? 0.74 + 0.26 * Math.sin(along / 0.4 * Math.PI / 2) : 1 - ((along - 0.4) / 0.6) ** 2.1;
    return {
      top: [mix(-16, 18, along), 4.8 + 2.6 * along * along + 0.5 * (1 - along) ** 2, 6 * full],
      low: [mix(-14.5, 13.5, along), -2, 4.2 * full * (1 - 0.35 * along * along)],
    };
  };
  const between = (a, b, part) => a.map((value, axis) => mix(value, b[axis], part));
  const other = ([x, y, z]) => [x, y, -z];
  const ribs = Array.from({length: STATIONS}, (_, index) => station(index));
  for (const side of [point => point, other]) {
    for (let index = 0; index < STATIONS - 1; index++) {
      const [a, b] = [ribs[index], ribs[index + 1]];
      const edge = [between(a.low, a.top, 0.8), between(b.low, b.top, 0.8)];
      face('hull', [a.low, b.low, edge[1], edge[0]].map(side));
      face('stripe', [edge[0], edge[1], b.top, a.top].map(side));
    }
  }
  face('stern', [ribs[0].low, ribs[0].top, other(ribs[0].top), other(ribs[0].low)]);
  for (let index = 0; index < STATIONS - 1; index++) {
    const [a, b] = [ribs[index].top, ribs[index + 1].top];
    face('deck', [a, b, other(b), other(a)]);
  }
  // The cabin, narrower at its roof and in front.
  const box = (paint, back, front, low, high, wide) => {
    const floor = [[back, low, -wide], [front, low, -wide * 0.8], [front, low, wide * 0.8], [back, low, wide]];
    const roof = floor.map(([x, , z]) => [mix(x, (back + front) / 2, 0.16), high, z * 0.82]);
    face(paint, roof);
    floor.forEach((point, index) => {
      const next = (index + 1) % 4;
      face(paint, [point, floor[next], roof[next], roof[index]]);
    });
  };
  box('cabin', -5, 7, 5, 9, 3.4);
  for (const side of [-1, 1]) {
    const pane = [[-3, 6.4, 3.35], [4.4, 6.4, 3], [3.9, 7.9, 2.9], [-2.6, 7.9, 3.1]];
    face('window', pane.map(([x, y, z]) => [x, y, z * side]));
  }

  // The sails are made anew for each picture, as they swing over and fill from the other side.
  const MAST = 3;
  const ROWS = 8;
  const COLUMNS = 6;
  const sail = (paint, corner, out) => {
    const parts = [];
    for (let row = 0; row < ROWS; row++) {
      for (let column = 0; column < COLUMNS; column++) {
        const corners = [[row, column], [row, column + 1], [row + 1, column + 1], [row + 1, column]];
        parts.push({paint, soft: true, points: corners.map(([up, back]) => corner(up / ROWS, back / COLUMNS, out))});
      }
    }
    return parts;
  };
  const main = (up, back, out) => {
    // Its rear edge is a little round.
    const long = 17.5 * (1 - up) * back * (1 + 0.32 * up);
    const swing = out * (0.42 + 0.14 * up);
    const full = Math.sin(back * Math.PI * 0.85) * Math.sin(Math.PI * (0.18 + 0.72 * (1 - up)));
    const belly = out * 3.4 * full * (1 - up * 0.6);
    return [MAST - long * Math.cos(swing), mix(11.2, 47, up), long * Math.sin(swing) + belly];
  };
  const jib = (up, back, out) => {
    const front = [mix(17.4, MAST + 0.4, up), mix(7.8, 41, up)];
    const long = 12.5 * (1 - up) * back;
    const belly = out * 2.6 * Math.sin(back * Math.PI * 0.8) * (1 - up);
    return [front[0] - long * 0.96, front[1] + 1.2 * back * (1 - up), out * long * 0.34 + belly];
  };
  const pole = (from, to, thick) => ({paint: 'wood', points: [from, to], thick});

  // `heading` is where the bow points, seen from above: 0 is right, a quarter of a circle is towards the viewer.
  // `out` is how far to starboard the wind has the sails, from -1 to 1. `sun` is on which side the light is.
  const draw = (canvas, scale, {heading, roll, pitch, lift, out, sun, hour, ruffle, time}) => {
    const width = Math.round(WIDE * scale);
    const height = Math.round(HIGH * 2 * scale);
    if (canvas.width !== width || canvas.height !== height) Object.assign(canvas, {width, height});
    const context = canvas.getContext('2d');
    context.setTransform(1, 0, 0, 1, 0, 0);
    context.clearRect(0, 0, width, height);

    const [cr, sr, cp, sp] = [Math.cos(roll), Math.sin(roll), Math.cos(pitch), Math.sin(pitch)];
    const [ch, sh, cd, sd] = [Math.cos(heading), Math.sin(heading), Math.cos(DOWN), Math.sin(DOWN)];
    // Right, up and towards the viewer. It rolls to starboard, and pitches with its bow up.
    const place = ([x, y, z]) => {
      const [y1, z1] = [y * cr - z * sr, z * cr + y * sr];
      const [x2, y2] = [x * cp - y1 * sp, x * sp + y1 * cp];
      return [x2 * ch - z1 * sh, y2 + lift, x2 * sh + z1 * ch];
    };
    const light = LIGHT[hour];
    const boom = main(0, 1.03, out);
    const ray = [sun * 0.75, 0.5, 0.42];
    const long = Math.hypot(...ray);
    const parts = [
      ...faces, ...sail('sail', main, out), ...sail('jib', jib, out),
      pole([MAST, 5, 0], [MAST, 48, 0], 0.95), pole([MAST, 10.6, 0], [boom[0], 10.6, boom[2]], 0.9),
    ].map(part => {
      const points = part.points.map(place);
      let shade = 0.5;
      if (points.length > 2) {
        const [a, b] = [[1, 0], [points.length - 1, 0]].map(([p, q]) => points[p].map((v, axis) => v - points[q][axis]));
        // From the other corner where two of them are one, as at the top of a sail.
        const c = points[2].map((v, axis) => v - points[0][axis]);
        const cross = (p, q) => [p[1] * q[2] - p[2] * q[1], p[2] * q[0] - p[0] * q[2], p[0] * q[1] - p[1] * q[0]];
        let normal = cross(a, c);
        const second = cross(c, b);
        normal = normal.map((v, axis) => v + second[axis]);
        const size = Math.hypot(...normal) || 1;
        // The side that is seen.
        const seen = normal[2] * cd + normal[1] * sd < 0 ? -1 : 1;
        const lit = normal.reduce((sum, v, axis) => sum + v * ray[axis], 0) * seen / size / long;
        // The sun shines through a sail from behind.
        shade = part.soft ? Math.max(lit, -lit * 0.55) : Math.max(0, lit);
        shade += normal[1] * seen / size * 0.12;
      }
      const colour = PAINT[part.paint].map((v, c) => Math.round(Math.min(255, v * (light.around[c] + light.sun[c] * shade))));
      return {...part, points, colour: `rgb(${colour})`};
    });

    const paint = up => {
      const seen = parts.map(part => {
        const points = part.points.map(([x, y, near]) => [x, y * up * cd - near * sd]);
        const depth = part.points.reduce((sum, [, y, near]) => sum + near * cd + y * up * sd, 0) / part.points.length;
        return {part, points, depth};
      }).sort((a, b) => a.depth - b.depth);
      context.lineJoin = context.lineCap = 'round';
      for (const {part, points} of seen) {
        context.beginPath();
        points.forEach(([x, y], index) => context[index ? 'lineTo' : 'moveTo'](x, -y));
        context.strokeStyle = part.colour;
        // A thin edge of the same colour closes the seams.
        context.lineWidth = part.thick || 0.28;
        if (!part.thick) {
          context.closePath();
          context.fillStyle = part.colour;
          context.fill();
        }
        context.stroke();
      }
    };
    const middle = () => context.setTransform(scale, 0, 0, scale, width / 2, height / 2);

    // The reflection first, which is then cut into rows that the water shifts, more of them away from the boat.
    middle();
    paint(-1);
    const rows = Math.ceil(HIGH * scale / 2);
    const copy = draw.copy ??= document.createElement('canvas');
    if (copy.width !== width || copy.height !== height) Object.assign(copy, {width, height});
    const still = copy.getContext('2d');
    still.clearRect(0, 0, width, height);
    still.drawImage(canvas, 0, 0);
    context.setTransform(1, 0, 0, 1, 0, 0);
    context.clearRect(0, 0, width, height);
    for (let row = 0; row < rows; row++) {
      const y = height / 2 + row * 2 - Math.round(3 * scale);
      const deep = row / rows;
      const shift = (Math.sin(row * 2 / scale * 0.9 - time * 2.1) + 0.5 * Math.sin(row * 2 / scale * 2.1 + time * 3.2))
        * (0.25 + deep * 1.3 + ruffle * 2.2) * scale;
      context.globalAlpha = 0.6 * (1 - deep) ** 1.2;
      context.drawImage(copy, 0, y, width, 2, shift, y, width, 2);
    }
    context.globalAlpha = 1;

    // What is under the water is not seen: its surface goes round the hull, nearer the viewer a little lower.
    context.save();
    context.beginPath();
    context.rect(0, 0, width, height / 2);
    context.ellipse(width / 2, height / 2, WIDE / 2 * scale, 2.6 * scale, 0, 0, Math.PI);
    context.clip();
    middle();
    paint(1);
    context.restore();
  };

  return {draw, WIDE, HIGH, TALL: 48};
})();
