/* Shows visitors how a shortcut recording becomes a sentence in Mail. No microphone access. */
const demo = document.querySelector('#demo')
const button = demo.querySelector('button')
const caption = demo.querySelector('.caption')
const spectrum = demo.querySelector('.spectrum')

// Mirror the 28 bands on each side of the Mac recording indicator.
const levels = [4, 5, 3, 5, 8, 6, 11, 16, 10, 7, 5, 9, 15, 23, 18, 12, 8, 6, 10, 21, 17, 26, 34, 23, 16, 28, 38, 21]
levels.concat([...levels].reverse()).forEach((level, index) => {
  const bar = document.createElement('i')
  bar.style.setProperty('--level', level)
  const band = Math.min(index, levels.length * 2 - 1 - index)
  bar.style.animationDelay = '-' + (band * 137 % 700) + 'ms'
  spectrum.append(bar)
})

// A silent, captioned example. The whole sentence is pasted in one step.
const steps = [
  ['start', 'Press your shortcut to start.', 1800],
  ['speak', '“' + demo.querySelector('.dictation').textContent + '”', 4300],
  ['finish', 'Press the shortcut again to finish.', 1700],
  ['transcribe', 'Transcribing on your Mac…', 850],
  ['paste', 'Your words appear at the cursor.', 2700]
]
let timer

function showStep(index) {
  const [phase, text, duration] = steps[index]
  demo.dataset.phase = phase
  caption.textContent = text
  timer = setTimeout(() => {
    if (index + 1 < steps.length) showStep(index + 1)
    else stopDemo()
  }, duration)
}

function stopDemo() {
  clearTimeout(timer)
  delete demo.dataset.phase
  caption.textContent = ''
  button.querySelector('span').textContent = 'Replay demo'
}

button.addEventListener('click', () => {
  if (demo.dataset.phase) return stopDemo()
  button.querySelector('span').textContent = 'Stop demo'
  demo.scrollIntoView({ block: 'nearest' })
  showStep(0)
})

demo.querySelector('.hud').hidden = false
demo.querySelector('figcaption').hidden = false
