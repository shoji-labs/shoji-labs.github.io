// A copy button on every .code block and README code block. Text in .c (comments) is not copied.
document.querySelectorAll('.code, .markdown-body .highlight, .markdown-body > pre').forEach(block => {
  const pre = block.matches('pre') ? block : block.querySelector('pre');
  if (!pre) return;
  if (!block.classList.contains('code')) block.style.position = 'relative';
  const button = document.createElement('button');
  button.className = 'copy'; button.textContent = 'Copy';
  button.addEventListener('click', async () => {
    const clone = pre.cloneNode(true);
    clone.querySelectorAll('.c').forEach(c => c.remove());
    const text = clone.textContent.split('\n').map(l => l.replace(/\s+$/, '')).join('\n').trim();
    await navigator.clipboard.writeText(text);
    button.textContent = 'Copied'; button.classList.add('done');
    setTimeout(() => { button.textContent = 'Copy'; button.classList.remove('done'); }, 1600);
  });
  block.appendChild(button);
});
