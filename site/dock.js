const preview = document.querySelector('.preview');
const dock = preview.querySelector('.dock');
const apps = Array.from(dock.querySelectorAll('span'));
const motion = matchMedia('(prefers-reduced-motion: no-preference)');
// What each layout shows: every choice carries its own description.
const descriptions = {};
preview.querySelectorAll('.modes input').forEach(input => { descriptions[input.value] = input.dataset.says; });

function showLayout(layout, animate) {
  const move = animate && motion.matches;
  const positions = move ? apps.map(app => app.getBoundingClientRect().left) : [];
  preview.dataset.layout = layout;
  dock.setAttribute('aria-label', descriptions[layout]);
  if (animate) preview.querySelector('[role="status"]').textContent = descriptions[layout];

  // Icon positions change when a single Dock splits into blocks or the order changes.
  apps.forEach((app, i) => {
    app.getAnimations().forEach(animation => animation.cancel());
    if (!move) return;
    const offset = positions[i] - app.getBoundingClientRect().left;
    if (offset) {
      app.animate([{transform: 'translateX(' + offset + 'px)'}, {transform: 'none'}],
        {duration: 420, easing: 'cubic-bezier(.2,.75,.2,1)'});
    }
  });
}

preview.querySelector('.modes').addEventListener('change', event => showLayout(event.target.value, true));
window.addEventListener('pageshow', () => showLayout(preview.querySelector(':checked').value, false));

const dialog = document.querySelector('dialog');
const viewer = dialog.querySelector('.viewer');
const image = viewer.querySelector('img');
const zoomButton = dialog.querySelector('.zoom');

function setZoom(zoomed, x = .5, y = .5) {
  viewer.classList.toggle('zoomed', zoomed);
  zoomButton.setAttribute('aria-label', zoomed ? zoomButton.dataset.fit : zoomButton.dataset.zoom);
  zoomButton.querySelector('use').setAttribute('href', zoomed ? '#zoom-out' : '#zoom');
  viewer.scrollLeft = image.clientWidth * x - viewer.clientWidth / 2;
  viewer.scrollTop = image.clientHeight * y - viewer.clientHeight / 2;
}

document.querySelectorAll('.shot').forEach(link => {
  link.addEventListener('click', event => {
    if (event.metaKey || event.ctrlKey || event.shiftKey || !dialog.showModal) return;
    event.preventDefault();
    const shown = link.querySelector('img');
    // The light or the dark one, whichever the page shows.
    image.src = shown.currentSrc || link.href;
    image.alt = shown.alt;
    dialog.showModal();
    // On a phone the fitted view would be about as small as the thumbnail.
    const narrow = matchMedia('(max-width: 740px)').matches;
    setZoom(narrow, 0, 0);
    if (narrow && link.href.endsWith('separators.png')) {
      // Keep the left edge of the settings column in view.
      viewer.scrollLeft = Math.min(image.clientWidth * .23, (image.clientWidth - viewer.clientWidth) / 2);
    }
  });
});

dialog.addEventListener('click', event => {
  if (event.target === dialog) dialog.close();
});
zoomButton.addEventListener('click', () => {
  setZoom(!viewer.classList.contains('zoomed'));
});
image.addEventListener('click', event => {
  setZoom(!viewer.classList.contains('zoomed'),
    event.offsetX / image.clientWidth, event.offsetY / image.clientHeight);
});
