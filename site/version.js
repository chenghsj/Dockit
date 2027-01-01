// The version of the latest release, which the page asks GitHub for. Written into the page, it would be right only
// until the next release. Without an answer the line stays as it is, and the download works all the same.
(async () => {
  const line = document.querySelector('.intro small');
  try {
    const answer = await fetch('https://api.github.com/repos/chenghsj/Dockit/releases/latest');
    const version = answer.ok && /^v?(\d+(?:\.\d+)+)$/.exec((await answer.json()).tag_name)?.[1];
    if (version) line.textContent = `Version ${version} for macOS 14 or later`;
  } catch (error) {}
})();
