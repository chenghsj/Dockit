// The lake behind the first screen, moving: the water ripples and glints, the sailboat crosses it and birds fly
// past. The pointer takes part: it leaves rings on the water where it goes, which push the boat away and rock it
// as they reach it, and the birds keep away from it. The boat itself is in boat.js, and a bird in bird.js.
// The picture is still the wallpaper's own. The boat and the birds painted on it are covered with the sky and
// water beside them, and drawn again as things that can move.
// Without WebGL, or for someone who asked for less motion, none of this starts and the still picture stays.
(() => {
  const desktop = document.querySelector('.desktop');
  if (!desktop) return;
  const calm = matchMedia('(prefers-reduced-motion: reduce)');
  const narrow = matchMedia('(max-width: 740px)');

  // What is where on each picture, by day and by night alike, as fractions of its width and height from the top left.
  const PICTURES = {
    wide: {
      day: 'lake.webp',
      night: 'lake-night.webp',
      horizon: 0.633,
      sun: 0.5,
      // What is painted on the picture and moves here instead: the boat with its reflection, and three birds.
      // Each is a box as left, top, right, bottom.
      painted: [
        [0.6292, 0.619, 0.6493, 0.68],
        [0.1681, 0.2923, 0.1861, 0.3071],
        [0.1941, 0.2808, 0.2042, 0.2917],
        [0.149, 0.3244, 0.1601, 0.3365],
      ],
      // The boat that sails: its height at the far end of its course, the two ends, across and down, and how
      // far to either side and up and down there is water for it.
      sail: {height: 0.044, from: [0.6393, 0.6559], to: [0.455, 0.6625], across: [0.385, 0.652], down: [0.651, 0.678]},
      // The ways the birds fly: places across and down the picture, and how far away, where 1 is as far as the
      // picture is high. In from the left, through the place of the painted birds, and off into the valley, and
      // then out of the valley, once round over the right shore, and past.
      flights: [
        [[-0.25, 0.41, 0.8], [0.177, 0.3, 1], [0.285, 0.365, 1.3], [0.36, 0.43, 1.7], [0.415, 0.49, 2.4]],
        [[0.585, 0.49, 2.4], [0.66, 0.42, 1.75], [0.75, 0.36, 1.35], [0.85, 0.27, 1.1], [0.89, 0.3, 1.3],
          [0.835, 0.333, 1.5], [0.775, 0.287, 1.3], [0.85, 0.214, 1.05], [1.4, 0.1, 0.72]],
      ],
    },
    narrow: {
      day: 'lake-narrow.webp',
      night: 'lake-narrow-night.webp',
      horizon: 0.7165,
      sun: 0.5,
      painted: [[0.6152, 0.7111, 0.6591, 0.7586]],
      sail: {height: 0.031, from: [0.637, 0.7389], to: [0.37, 0.7455], across: [0.28, 0.655], down: [0.734, 0.76]},
      // Its sky is full of words.
      flights: [],
    },
  };
  // The pictures are beside this script.
  const here = document.currentScript ? document.currentScript.src : location.href;
  for (const about of Object.values(PICTURES)) {
    for (const hour of ['day', 'night']) about[hour] = new URL(about[hour], here).href;
  }
  // The light the water throws back: the sun's, and what is left of it after sunset.
  const SHINE = {day: [1, .95, .82], night: [.5, .4, .42]};

  const RINGS = 12;
  const VERTEX = `
    attribute vec2 corner;
    varying vec2 at;
    void main() {
      at = vec2(corner.x * .5 + .5, .5 - corner.y * .5);
      gl_Position = vec4(corner, 0., 1.);
    }`;
  const FRAGMENT = `
    precision highp float;
    uniform sampler2D picture;
    uniform float time, horizon, sun, strength, shape;
    uniform vec3 shine;
    uniform vec4 painted[4];
    // Where the pointer touched the water: across, down, when, and how hard.
    uniform vec4 rings[${RINGS}];
    varying vec2 at;

    float chance(vec2 p) {
      return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
    }

    void main() {
      vec2 p = at;
      float below = at.y - horizon;
      float light = 0.;
      if (below > 0.) {
        // 0 at the far shore, 1 at the bottom. The waves crowd together towards the far shore, and are
        // larger near, and there are none where the water meets the land.
        float near = below / (1. - horizon);
        float rows = 1. / (near + .07);
        float swell = smoothstep(0., .2, near) * (.35 + near) * strength;
        p.x += (sin(rows * 7. + time * .8 + at.x * 4.) * .55 + sin(rows * 13. - time * 1.15 + at.x * 11.) * .3
          + sin(rows * 3. + time * .45 - at.x * 6.) * .4) * .0021 * swell;
        p.y += (cos(rows * 9. + time * .65 + at.x * 7.) * .6 + cos(rows * 19. - time * 1.4 - at.x * 15.) * .25)
          * .0016 * swell;

        // A ring spreads from each touch and dies away. The water is seen from low down, so a ring is much
        // wider than it is tall, and one far off is smaller than one near.
        for (int index = 0; index < ${RINGS}; index++) {
          vec4 ring = rings[index];
          float age = time - ring.z;
          if (ring.w > 0. && age > 0. && age < 4.5) {
            float size = .45 + 1.4 * (ring.y - horizon) / (1. - horizon);
            vec2 from = vec2((at.x - ring.x) * shape, (at.y - ring.y) * 3.2) / size;
            float off = length(from) - age * .16;
            float wave = sin(off * 150.) * exp(-off * off * 190.) * exp(-age * .9) * smoothstep(0., .1, age)
              * ring.w * smoothstep(0., .06, near);
            vec2 out_ = from / (length(from) + .0001);
            p += vec2(out_.x / shape, out_.y * .6) * wave * .012 * size;
            // Its near and far sides catch the light. Its left and right ends, seen along the crest, hardly do.
            light += wave * .2 * (.12 + .88 * out_.y * out_.y);
          }
        }

        // The low sun's path on the water sparkles: short flecks of light, each coming and going in its
        // own time, in rows that follow the waves.
        float path = exp(-pow((at.x - sun) / .1, 2.)) * exp(-near * 4.) * smoothstep(0., .025, near);
        vec2 grid = vec2(at.x * 150. + rows * 3.7, rows * 7.);
        vec2 cell = floor(grid);
        vec2 spot = fract(grid) - .5;
        float own = chance(cell);
        float fleck = smoothstep(.42, .05, length(spot * vec2(1., 2.4)));
        float lit = pow(max(0., sin(time * (1.1 + own * 1.7) + own * 31.)), 6.) * step(.45, chance(cell + 19.));
        light += fleck * lit * path * strength * .3;
      }
      vec3 colour = texture2D(picture, p).rgb;
      // What is painted on is covered: each row of its box runs from the colour at the box's left to the one
      // at its right.
      for (int index = 0; index < 4; index++) {
        vec4 box = painted[index];
        if (p.x > box.x && p.x < box.z && p.y > box.y && p.y < box.w) {
          colour = mix(texture2D(picture, vec2(box.x, p.y)).rgb, texture2D(picture, vec2(box.z, p.y)).rgb,
            (p.x - box.x) / (box.z - box.x));
        }
      }
      gl_FragColor = vec4(colour + shine * light, 1.);
    }`;

  // The flock: how far each is from the first to the right, up and away, in heights of the picture, and how large.
  const FLOCK = [[0, 0, 0, 1], [-0.06, 0.13, 0.25, 0.75], [-0.17, 0, 0.1, 0.62]];
  // From wing tip to wing tip, and how far they fly in a second, in the same measure.
  const SPAN = 0.068;
  const SPEED = 0.08;
  // Seconds between one flight and the next.
  const REST = 0.5;
  const CROSSING = 110;
  // How long the boat takes to come about at an end of its course.
  const COMING_ABOUT = 7;
  // How wide the view is: the distance at which a thing is as high as the picture, in its own heights.
  const VIEW = 1.2;
  // How the boat answers a push, in turns of a circle a second and how soon it is still again: it rolls and
  // pitches quickly, swings round slower, and is a good while getting back to its course.
  const ANSWERS = {roll: [3.9, 0.13], pitch: [4.6, 0.2], swing: [1.7, 0.4], across: [0.42, 0.9], away: [0.42, 0.9]};

  let scene = null;
  let layer = null;
  // The picture there should be now.
  let due = '';
  let frame = 0;
  let seen = true;
  let clock = 0;
  let last = 0;
  // Where the pointer is over the first screen, in pixels from its top left.
  let pointer = null;

  const stop = () => {
    cancelAnimationFrame(frame);
    frame = 0;
  };

  const remove = () => {
    stop();
    if (layer) layer.remove();
    layer = null;
    scene = null;
    desktop.classList.remove('lake-live');
  };

  const build = (which, hour, image) => {
    const about = PICTURES[which];
    layer = document.createElement('div');
    layer.className = 'lake';
    layer.setAttribute('aria-hidden', 'true');
    const canvas = document.createElement('canvas');
    layer.append(canvas);
    const gl = canvas.getContext('webgl', {antialias: false, alpha: false, powerPreference: 'low-power'});
    if (!gl) return false;

    const program = gl.createProgram();
    for (const [type, source] of [[gl.VERTEX_SHADER, VERTEX], [gl.FRAGMENT_SHADER, FRAGMENT]]) {
      const shader = gl.createShader(type);
      gl.shaderSource(shader, source);
      gl.compileShader(shader);
      if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) return false;
      gl.attachShader(program, shader);
    }
    gl.linkProgram(program);
    if (!gl.getProgramParameter(program, gl.LINK_STATUS)) return false;
    gl.useProgram(program);
    gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer());
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 1, -1, -1, 1, 1, 1]), gl.STATIC_DRAW);
    const corner = gl.getAttribLocation(program, 'corner');
    gl.enableVertexAttribArray(corner);
    gl.vertexAttribPointer(corner, 2, gl.FLOAT, false, 0, 0);
    gl.bindTexture(gl.TEXTURE_2D, gl.createTexture());
    try {
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGB, gl.RGB, gl.UNSIGNED_BYTE, image);
    } catch (error) {
      // A page opened from a file may not read its pictures into WebGL.
      return false;
    }
    for (const [name, value] of [[gl.TEXTURE_MIN_FILTER, gl.LINEAR], [gl.TEXTURE_MAG_FILTER, gl.LINEAR],
      [gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE]]) {
      gl.texParameteri(gl.TEXTURE_2D, name, value);
    }
    const uniform = name => gl.getUniformLocation(program, name);
    gl.uniform1f(uniform('horizon'), about.horizon);
    gl.uniform1f(uniform('sun'), about.sun);
    gl.uniform3fv(uniform('shine'), SHINE[hour]);
    const boxes = new Float32Array(16);
    about.painted.forEach((box, index) => boxes.set(box, index * 4));
    gl.uniform4fv(uniform('painted[0]'), boxes);

    const boat = document.createElement('canvas');
    boat.className = 'lake-boat';
    layer.append(boat);
    const birds = about.flights.length ? FLOCK.map(() => {
      const bird = document.createElement('canvas');
      bird.className = 'lake-bird';
      layer.append(bird);
      // How far the pointer has driven it off its way, in pixels, and how fast that changes. Then where it is
      // heading, how it leans, where in a beat its wings are, how hard they beat, and how frightened it is.
      return {canvas: bird, off: [0, 0], speed: [0, 0], heading: null, roll: 0, beat: 0, work: 1, fear: 0};
    }) : [];

    canvas.addEventListener('webglcontextlost', event => {
      event.preventDefault();
      remove();
    });
    scene = {
      picture: about[hour], hour, about, canvas, gl, boat, birds,
      time: uniform('time'), strength: uniform('strength'), shape: uniform('shape'), rings: uniform('rings[0]'),
      touches: new Float32Array(RINGS * 4), next: 0, touched: null,
      // What the rings have done to the boat: how far it is from how it would be, and how fast that changes.
      // Angles are in parts of a circle's radius, and places in heights of the boat.
      pushed: Object.fromEntries(Object.keys(ANSWERS).map(way => [way, {at: 0, speed: 0}])),
    };
    return true;
  };

  // A smooth way through places in the air, by how far along it one is.
  const fly = places => {
    const at = part => {
      const index = Math.min(places.length - 2, Math.floor(part));
      const t = part - index;
      const [b, c] = [places[index], places[index + 1]];
      const a = places[index - 1] || b.map((v, axis) => 2 * v - c[axis]);
      const d = places[index + 2] || c.map((v, axis) => 2 * v - b[axis]);
      return b.map((v, axis) => v + 0.5 * t * (c[axis] - a[axis] + t * (2 * a[axis] - 5 * v + 4 * c[axis] - d[axis]
        + t * (3 * (v - c[axis]) + d[axis] - a[axis]))));
    };
    const steps = (places.length - 1) * 24;
    const points = Array.from({length: steps + 1}, (_, index) => at(index / 24));
    const far = [0];
    for (let index = 1; index <= steps; index++) {
      far.push(far[index - 1] + Math.hypot(...points[index].map((v, axis) => v - points[index - 1][axis])));
    }
    return {
      long: far[steps],
      // To the second place, which is where the painted birds are.
      second: far[24],
      at: gone => {
        let index = 1;
        while (index < steps && far[index] < gone) index++;
        return at((index - 1 + (gone - far[index - 1]) / (far[index] - far[index - 1])) / 24);
      },
    };
  };

  // A touch of the water at a place on the screen. Nothing above the far shore.
  const touch = (x, y, hard) => {
    if (!scene) return;
    const across = x / desktop.clientWidth;
    const down = y / desktop.clientHeight;
    if (down < scene.about.horizon + 0.012) return;
    scene.touches.set([across, down, clock, hard], scene.next * 4);
    scene.next = (scene.next + 1) % RINGS;
    scene.touched = [x, y];
    scene.gl.uniform4fv(scene.rings, scene.touches);
  };

  const draw = now => {
    frame = 0;
    if (!scene) return;
    // The clock stands still while the lake is not being looked at.
    const step = Math.min(0.1, (now - last) / 1000);
    clock += step;
    last = now;
    const {about, canvas, gl, boat, birds} = scene;
    const width = desktop.clientWidth;
    const height = desktop.clientHeight;
    const scale = Math.min(window.devicePixelRatio || 1, 2, Math.sqrt(4.5e6 / (width * height)));
    const w = Math.round(width * scale);
    const h = Math.round(height * scale);
    if (canvas.width !== w || canvas.height !== h) {
      canvas.width = w;
      canvas.height = h;
      gl.viewport(0, 0, w, h);
    }
    gl.uniform1f(scene.time, clock);
    gl.uniform1f(scene.shape, width / height);
    // The water starts still, as on the picture, and the waves come up over the first seconds.
    gl.uniform1f(scene.strength, Math.min(1, clock / 2.5));
    gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);

    // The boat goes to the other end of its course and back, slowest at the ends, where it comes about. The
    // ends are not as far away from the viewer, so it is in the lake's own measure that its way is straight.
    const {sail, horizon} = about;
    const shape = width / height;
    const {pushed} = scene;
    const inLake = ([across, down]) => [(across - 0.5) * shape / (down - horizon), VIEW / (down - horizon)];
    const [from, to] = [inLake(sail.from), inLake(sail.to)];
    const along = 0.5 - 0.5 * Math.cos(clock / CROSSING * Math.PI);
    const [right, far] = from.map((start, axis) => start + (to[axis] - start) * along);
    // Pushed off its course it slows down towards the edge of the water there is for it.
    const within = (at, off, [least, most]) => {
      const room = off < 0 ? at - least : most - at;
      return room > 0 ? at + room * Math.tanh(off / room) : at;
    };
    const down = within(horizon + VIEW / far, -pushed.away.at * sail.height / 7, sail.down);
    const large = sail.height * (down - horizon) / (sail.from[1] - horizon);
    const across = within(0.5 + right * VIEW / far / shape, pushed.across.at * large / shape, sail.across);

    const end = Math.round(clock / CROSSING);
    const come = end ? Math.min(1, Math.max(0, (clock - end * CROSSING) / COMING_ABOUT + 0.5)) : 1;
    const course = Math.atan2(from[1] - to[1], to[0] - from[0]);
    const turned = end ? end - 1 + come * come * (3 - 2 * come) : 0;
    const heading = course - Math.PI * turned + pushed.swing.at;
    const [ahead, near] = [Math.cos(heading), Math.sin(heading)];

    // A ring pushes it as it passes, just when it is seen to reach the boat: these are the sums of the shader.
    let [pushRight, pushFar, ruffle] = [0, 0, 0];
    for (let index = 0; index < RINGS; index++) {
      const [ringAcross, ringDown, began, hard] = scene.touches.subarray(index * 4, index * 4 + 4);
      const age = clock - began;
      if (!hard || age <= 0 || age >= 4.5) continue;
      const spread = 0.45 + 1.4 * (ringDown - horizon) / (1 - horizon);
      const dx = (across - ringAcross) * shape / spread;
      const dy = (ringDown - down) * 3.2 / spread;
      const apart = Math.hypot(dx, dy);
      const off = apart - age * 0.16;
      const push = hard * Math.exp(-off * off * 190) * Math.exp(-age * 0.9);
      pushRight += push * dx / (apart + 0.0001);
      pushFar += push * dy / (apart + 0.0001);
      ruffle += push;
    }
    // Many at once, from a quick stroke, do not throw it over.
    const most = Math.hypot(pushRight, pushFar);
    const held = most ? Math.tanh(most * 2.5) / most : 0;
    pushRight *= held;
    pushFar *= held;
    // Along the boat, towards its bow, a push lifts its stern, and across it, to starboard, it rolls it over.
    const alongIt = pushRight * ahead - pushFar * near;
    const acrossIt = -pushRight * near - pushFar * ahead;
    const pushes = {
      roll: 1.9 * acrossIt, pitch: -1.1 * alongIt, swing: 0.9 * acrossIt * Math.sign(alongIt || 1),
      across: 3.4 * pushRight, away: 2.6 * pushFar,
    };
    for (const way in ANSWERS) {
      const [quick, calms] = ANSWERS[way];
      const one = pushed[way];
      one.speed += (pushes[way] - one.at * quick * quick - 2 * calms * quick * one.speed) * step;
      one.at += one.speed * step;
    }

    // The wind is across its course and from behind it, seen from the shore. It fills the sails to one side
    // on the way there and to the other on the way back, and has the boat lean over.
    const out = Math.sin(course) * -near - Math.cos(course) * ahead;
    const size = large * height;
    const unit = size / lakeBoat.TALL;
    boat.style.width = unit * lakeBoat.WIDE + 'px';
    boat.style.transform = `translate(${across * width}px, ${down * height}px) translate(-50%, -50%)`;
    lakeBoat.draw(boat, unit * Math.min(3, Math.max(2, window.devicePixelRatio || 1)), {
      heading, out, hour: scene.hour, time: clock, ruffle: Math.min(1, ruffle),
      roll: out * 0.09 + Math.sin(clock * 0.9) * 0.022 + pushed.roll.at,
      pitch: Math.sin(clock * 1.3 + 1) * 0.012 + pushed.pitch.at,
      lift: Math.sin(clock * 1.3) * 0.5 + Math.min(1, ruffle) * 1.2,
      // The light comes from the middle of the picture.
      sun: Math.max(-1, Math.min(1, (about.sun - across) * 12)),
    });

    if (birds.length) {
      // The ways in the air, right of the middle, above the far shore and away, for a picture of this shape.
      if (scene.shaped !== shape) {
        scene.shaped = shape;
        scene.flights = about.flights.map(places => fly(places.map(([x, y, away]) =>
          [(x - 0.5) * shape * away, (horizon - y) * away, away])));
      }
      const {flights} = scene;
      const lasts = flights.map(({long}) => long / SPEED + REST);
      let since = (clock + flights[0].second / SPEED) % lasts.reduce((sum, one) => sum + one, 0);
      let which = 0;
      while (since >= lasts[which]) since -= lasts[which++];
      const flight = flights[which];
      const gone = Math.min(flight.long, since * SPEED);
      const [middle, before, after] = [gone, Math.max(0, gone - 0.02), Math.min(flight.long, gone + 0.02)].map(flight.at);
      const way = after.map((v, axis) => (v - before[axis]) / 0.04 * SPEED);
      const shy = Math.max(70, width * 0.07);
      birds.forEach((bird, index) => {
        const [dx, dy, dz, large] = FLOCK[index];
        // Each keeps its place in the flock only roughly.
        const [x, y, away] = [middle[0] + dx + Math.sin(clock * 0.31 + index * 2.3) * 0.015,
          middle[1] + dy + Math.sin(clock * 0.5 + index * 2) * 0.008, middle[2] + dz];
        const [bx, by] = [width / 2 + x / away * height, (horizon - y / away) * height];
        // Far off they are lost in the haze.
        const shown = since * SPEED > flight.long ? 0 : Math.max(0, Math.min(1, (2.35 - away) / 0.4));
        bird.canvas.style.opacity = shown;
        if (!shown) {
          Object.assign(bird, {off: [0, 0], speed: [0, 0], heading: null, roll: 0, fear: 0});
          return;
        }
        // A bird the pointer comes near swerves away from it, then drifts back to its way.
        let push = [0, 0];
        if (pointer) {
          const apart = [bx + bird.off[0] - pointer.x, by + bird.off[1] - pointer.y];
          const long = Math.hypot(...apart);
          if (long < shy) push = apart.map(part => part / (long + 1) * (shy - long) * 1.4);
        }
        const scared = push[0] || push[1];
        bird.fear += ((scared ? 1 : 0) - bird.fear) * Math.min(1, step * (scared ? 6 : 0.8));
        const quick = scared ? 4 : 0.9;
        for (const axis of [0, 1]) {
          bird.speed[axis] += ((push[axis] - bird.off[axis]) * quick * quick - 2 * quick * bird.speed[axis]) * step;
          bird.off[axis] += bird.speed[axis] * step;
        }

        // It heads where it really goes, as seen along the line from the viewer to it, and leans into its turns.
        const going = [way[0] + bird.speed[0] / height * away, way[1] - bird.speed[1] / height * away, way[2]];
        const side = Math.atan2(x + bird.off[0] / height * away, away);
        const goes = Math.atan2(-(going[0] * Math.sin(side) + going[2] * Math.cos(side)),
          going[0] * Math.cos(side) - going[2] * Math.sin(side));
        if (bird.heading === null) bird.heading = goes;
        const turn = Math.atan2(Math.sin(goes - bird.heading), Math.cos(goes - bird.heading));
        const rate = Math.max(-2.2, Math.min(2.2, turn * 3));
        bird.heading += rate * step;
        bird.roll += (Math.atan(rate * 0.9) - bird.roll) * Math.min(1, step * 4);
        const climb = Math.atan2(going[1], Math.hypot(going[0], going[2]));

        // It beats its wings for a while and then glides for a while, and beats them harder in a fright.
        const beats = Math.sin(clock * 0.62 + index * 2.4 + 0.6) > -0.25 ? 0.8 : 0;
        bird.work += (Math.max(beats, bird.fear * 1.15) - bird.work) * Math.min(1, step * 2.5);
        bird.beat += step * (9.5 + index * 0.7 + bird.fear * 7);

        const unit = SPAN * large / away * height / lakeBird.SPAN;
        bird.canvas.style.width = unit * lakeBird.WIDE + 'px';
        bird.canvas.style.transform = `translate(${bx + bird.off[0]}px, ${by + bird.off[1]}px) translate(-50%, -50%)`;
        lakeBird.draw(bird.canvas, unit * Math.min(3, Math.max(2, window.devicePixelRatio || 1)), {
          heading: bird.heading, roll: bird.roll, pitch: 0.08 + Math.max(-0.5, Math.min(0.5, climb * 0.6)),
          // From further under than from so far away, or it would be a line.
          below: 0.22 + Math.atan2(y, away), beat: bird.beat, work: bird.work, hour: scene.hour,
          sun: Math.max(-1, Math.min(1, (about.sun - bx / width) * 4)),
        });
      });
    }

    if (!desktop.classList.contains('lake-live')) {
      desktop.prepend(layer);
      desktop.classList.add('lake-live');
    }
    if (seen && !document.hidden) frame = requestAnimationFrame(draw);
  };

  const run = () => {
    if (frame || !scene || !seen || document.hidden) return;
    last = performance.now();
    frame = requestAnimationFrame(draw);
  };

  const start = () => {
    const which = narrow.matches ? 'narrow' : 'wide';
    const hour = document.documentElement.dataset.theme === 'dark' ? 'night' : 'day';
    const picture = PICTURES[which][hour];
    due = picture;
    if (calm.matches) return remove();
    if (scene && scene.picture === picture) return run();
    remove();
    const image = new Image();
    image.onload = () => {
      // The answer may be out of date by the time the picture has loaded.
      if (scene || calm.matches || due !== picture) return;
      if (build(which, hour, image)) run();
      else remove();
    };
    image.src = picture;
  };

  const place = event => {
    const box = desktop.getBoundingClientRect();
    return [event.clientX - box.left, event.clientY - box.top];
  };
  desktop.addEventListener('pointermove', event => {
    const [x, y] = place(event);
    pointer = {x, y};
    // A ring for every stretch the pointer has gone over the water, so a quick stroke leaves a trail.
    const from = scene && scene.touched;
    if (!from || Math.hypot(x - from[0], y - from[1]) > 46) touch(x, y, 0.6);
  });
  desktop.addEventListener('pointerdown', event => touch(...place(event), 1.15));
  desktop.addEventListener('pointerleave', () => {
    pointer = null;
    if (scene) scene.touched = null;
  });

  new IntersectionObserver(entries => {
    seen = entries[entries.length - 1].isIntersecting;
    if (seen) run();
    else stop();
  }).observe(desktop);
  document.addEventListener('visibilitychange', () => (document.hidden ? stop() : run()));
  calm.addEventListener('change', start);
  narrow.addEventListener('change', start);
  // From theme.js.
  document.addEventListener('themechange', start);
  start();
})();
