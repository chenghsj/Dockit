// Light or dark: the system's choice, until the button in the bar is used for the other one.
// All that differs by theme says so in its `media`: the dark stylesheet, the pictures and the colour of the
// browser's own bars. A choice other than the system's puts an answer in the place of that question.
// Runs before the page is shown, so that it never flashes in the other theme.
(() => {
  const KEY = 'dockit-theme';
  const QUESTION = /\(prefers-color-scheme: (light|dark)\)/;
  const root = document.documentElement;
  const system = matchMedia('(prefers-color-scheme: dark)');
  const systems = () => (system.matches ? 'dark' : 'light');
  // Null while it is the system's. A browser may keep nothing for the page.
  let chosen = null;
  try {
    chosen = localStorage.getItem(KEY);
  } catch (error) {}
  if (chosen !== 'light' && chosen !== 'dark') chosen = null;

  const answer = () => {
    for (const element of document.querySelectorAll('[media*="prefers-color-scheme"], [data-media]')) {
      element.dataset.media ??= element.getAttribute('media');
      // Yes and no, as a question about the width that is always answered so.
      const media = element.dataset.media.replace(QUESTION, (question, theme) => {
        if (!chosen) return question;
        return theme === chosen ? '(min-width: 0)' : '(max-width: 0)';
      });
      if (element.getAttribute('media') !== media) element.setAttribute('media', media);
    }
  };

  const show = () => {
    const theme = chosen || systems();
    answer();
    if (root.dataset.theme === theme) return;
    root.dataset.theme = theme;
    document.querySelector('.theme')?.setAttribute('aria-pressed', theme === 'dark');
    document.dispatchEvent(new Event('themechange'));
  };

  show();
  system.addEventListener('change', show);
  document.addEventListener('DOMContentLoaded', () => {
    answer();
    const button = document.querySelector('.theme');
    button.setAttribute('aria-pressed', root.dataset.theme === 'dark');
    button.hidden = false;
    button.addEventListener('click', () => {
      const other = root.dataset.theme === 'dark' ? 'light' : 'dark';
      // Back at what the system has, the page goes with the system again.
      chosen = other === systems() ? null : other;
      try {
        if (chosen) localStorage.setItem(KEY, chosen);
        else localStorage.removeItem(KEY);
      } catch (error) {}
      show();
    });
  });
})();
