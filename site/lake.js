// The lake behind the first screen, moving: the water ripples and glints, the sailboat crosses it and birds fly
// past. The pointer takes part: it leaves rings on the water where it goes, the boat sails towards it, and the
// birds keep away from it.
// The picture is still the wallpaper's own. The boat and the birds painted on it are covered with the sky and
// water beside them, and drawn again as things that can move.
// Without WebGL, or for someone who asked for less motion, none of this starts and the still picture stays.
(() => {
  const desktop = document.querySelector('.desktop');
  if (!desktop) return;
  const calm = matchMedia('(prefers-reduced-motion: reduce)');
  const narrow = matchMedia('(max-width: 740px)');
  const dark = matchMedia('(prefers-color-scheme: dark)');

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
      // The boat that sails: its height, the line it floats on, the two ends of its course, and how far to
      // either side there is water for it.
      sail: {height: 0.0353, water: 0.6559, from: 0.6393, to: 0.455, reach: [0.385, 0.652]},
      flights: [
        // Through the place of the painted birds, which is where the first flight is when the page opens.
        {from: [-0.03, 0.40], to: [0.26, 0.2587], start: 0.714},
        {from: [1.03, 0.36], to: [0.76, 0.235]},
      ],
    },
    narrow: {
      day: 'lake-narrow.webp',
      night: 'lake-narrow-night.webp',
      horizon: 0.7165,
      sun: 0.5,
      painted: [[0.6152, 0.7111, 0.6591, 0.7586]],
      sail: {height: 0.0252, water: 0.7389, from: 0.637, to: 0.37, reach: [0.28, 0.655]},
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

  const BOAT = `
    <svg viewBox="0 0 40 48"><path fill="#fffaf0" d="M20.6 2.5v37H36C33.5 26.5 28 12.5 20.6 2.5zM19.4 10v29.5H6.5C9.5 28 14 18 19.4 10z"/>
      <path fill="none" stroke="#3a4b5c" d="M20 1v40"/>
      <path fill="#1f4763" d="M3.5 41.5h33l-3 5.2H7z"/></svg>`;
  // A gull seen from far off, wings up.
  const BIRD = '<svg viewBox="0 0 24 10"><path d="M.4 2.2C5.5 2.4 9.3 4.3 12.2 7.6 14.6 4.3 18.6 1.4 23.6.8 19.3 2.6 15.8 5.7 12.6 9.8 9.6 6 5.6 3.5.4 2.2z"/></svg>';
  // The flock, as on the picture: one large bird and two small ones, by how far they are from the large one
  // when they are nearest the viewer.
  const FLOCK = [[0, 0, 1], [0.0324, -0.0194, 0.5], [-0.0333, 0.0464, 0.5]];
  const FLIGHT = 46;
  const REST = 14;
  const CROSSING = 110;
  // The boat's hull is this much of its height long. It makes no more than so many of its lengths a second, which
  // for one of 8 metres is 7 knots, comes about at so much of a circle a second, and heels over by this much.
  const HULL = 33 / 48;
  const TOP_SPEED = 0.45;
  const TURN = Math.PI / 3;
  const HEEL = 0.3;

  let scene = null;
  let layer = null;
  // The picture there should be now.
  let due = '';
  let frame = 0;
  let seen = true;
  let clock = 0;
  let last = 0;
  // Where the pointer is over the first screen, in pixels from its top left, and when it last moved.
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

    const boat = document.createElement('div');
    boat.className = 'lake-boat';
    boat.innerHTML = BOAT + BOAT;
    layer.append(boat);
    const birds = about.flights.length ? FLOCK.map(() => {
      const bird = document.createElement('div');
      bird.className = 'lake-bird';
      bird.innerHTML = BIRD;
      layer.append(bird);
      // How far the pointer has pushed it off its way.
      bird.pushed = [0, 0];
      return bird;
    }) : [];

    canvas.addEventListener('webglcontextlost', event => {
      event.preventDefault();
      remove();
    });
    scene = {
      picture: about[hour], about, canvas, gl, boat, birds,
      time: uniform('time'), strength: uniform('strength'), shape: uniform('shape'), rings: uniform('rings[0]'),
      touches: new Float32Array(RINGS * 4), next: 0, touched: null,
      // Where the boat is, how fast it is going, where its bow points (0 is right, half a circle left), the side
      // it is to go to, and since when it is on its own course.
      boatAt: about.sail.from, way: 0, bow: Math.PI, side: -1, course: null,
    };
    return true;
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

    // The boat sails towards the pointer while it is over the water and has moved lately. Left alone it
    // goes to the far end of its course and back.
    const sail = about.sail;
    const size = sail.height * height;
    // Everything about its speed goes by its own length: as fractions of the picture's width, like its place.
    const long = size * HULL / width;
    const steered = pointer && pointer.y / height > about.horizon && now - pointer.moved < 6000;
    let towards;
    if (steered) {
      towards = Math.min(sail.reach[1], Math.max(sail.reach[0], pointer.x / width));
      scene.course = null;
    } else {
      // Its own course takes up from where it is, the way it is heading.
      if (scene.course === null) {
        const along = Math.min(1, Math.max(0, (scene.boatAt - sail.from) / (sail.to - sail.from)));
        const out = Math.sign(Math.cos(scene.bow)) === Math.sign(sail.to - sail.from) ? 1 : -1;
        scene.course = clock - out * Math.acos(1 - 2 * along) / Math.PI * CROSSING;
      }
      const along = 0.5 - 0.5 * Math.cos((clock - scene.course) / CROSSING * Math.PI);
      towards = sail.from + (sail.to - sail.from) * along;
    }
    // It only ever goes where its bow points. To go back it has to come about first, for which it needs
    // some way on, and which it does not do for less than its own length.
    const off = towards - scene.boatAt;
    const top = TOP_SPEED * long;
    const ahead = off * Math.cos(scene.bow) > 0;
    if (!ahead && Math.abs(off) > long) scene.side = Math.sign(off);
    const wantedBow = scene.side > 0 ? 0 : Math.PI;
    const turning = scene.bow !== wantedBow;
    scene.bow += Math.max(-step * TURN, Math.min(step * TURN, wantedBow - scene.bow));
    // It gathers way and loses it slowly, and lets itself run out before it is there.
    const wantedWay = turning ? top * 0.35 : ahead ? Math.min(top, Math.abs(off) * (steered ? 0.12 : 0.5)) : 0;
    scene.way += (wantedWay - scene.way) * Math.min(1, step * (steered ? 0.5 : 1));
    scene.boatAt += scene.way * Math.cos(scene.bow) * step;

    // Drawn heading left. Coming about it is seen from its end, where it is narrow.
    const across = -Math.cos(scene.bow);
    const wide = (across < 0 ? -1 : 1) * Math.max(0.12, Math.abs(across));
    // The wind is from the side, so it heels away from the viewer: from here that only makes it a little lower.
    const tall = Math.cos(HEEL * Math.min(1, scene.way / top) * Math.abs(across));
    const pose = `translateY(${Math.sin(clock * 1.3) * size * 0.012}px) scale(${wide}, ${tall}) rotate(${Math.sin(clock * 0.9) * 0.6}deg)`;
    boat.style.height = size + 'px';
    boat.style.transform = `translate(${scene.boatAt * width}px, ${sail.water * height}px) translate(-50%, -100%)`;
    boat.firstElementChild.style.transform = pose;
    // The water shows the same upside down, so what leans or rises there does so the other way up.
    boat.lastElementChild.style.transform = 'scaleY(-1) ' + pose;

    if (birds.length) {
      const round = FLIGHT + REST;
      const elapsed = clock + about.flights[0].start * FLIGHT;
      const flight = about.flights[Math.floor(elapsed / round) % about.flights.length];
      const gone = (elapsed % round) / FLIGHT;
      // Flying away from the viewer: smaller and fainter towards the end, and out of sight between flights.
      const shown = gone > 1 ? 0 : Math.min(1, gone / 0.06) * Math.min(1, (1 - gone) / 0.22);
      const far = 1 - 0.45 * Math.min(1, gone);
      const middle = [0, 1].map(axis => flight.from[axis] + (flight.to[axis] - flight.from[axis]) * Math.min(1, gone));
      const shy = Math.max(70, width * 0.07);
      birds.forEach((bird, index) => {
        const [dx, dy, large] = FLOCK[index];
        const bx = (middle[0] + dx * far) * width;
        const by = (middle[1] + dy * far + Math.sin(clock * 0.5 + index * 2) * 0.004) * height;
        // A bird the pointer comes near swerves away from it, then drifts back to its way.
        let push = [0, 0];
        if (pointer && shown) {
          const away = [bx + bird.pushed[0] - pointer.x, by + bird.pushed[1] - pointer.y];
          const apart = Math.hypot(away[0], away[1]);
          if (apart < shy) push = away.map(part => part / (apart + 1) * (shy - apart) * 0.9);
        }
        const quick = push[0] || push[1] ? 7 : 1.2;
        bird.pushed = bird.pushed.map((part, axis) => part + (push[axis] - part) * Math.min(1, step * quick));
        bird.style.opacity = shown;
        bird.style.width = Math.max(18, width * 0.0264) * large * far + 'px';
        bird.style.transform = `translate(${bx + bird.pushed[0]}px, ${by + bird.pushed[1]}px) translate(-50%, -50%)`;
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
    const hour = dark.matches ? 'night' : 'day';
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
    pointer = {x, y, moved: performance.now()};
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
  dark.addEventListener('change', start);
  start();
})();
