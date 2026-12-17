const tour = document.querySelector('dialog')
const slides = tour.querySelectorAll('figure')
const next = tour.querySelector('.next')
const back = tour.querySelector('.back')
const certificate = document.querySelector('#certificate')
let current = 0

function show(index) {
  current = index
  slides.forEach((slide, i) => { slide.hidden = i !== index })
  document.querySelector('#count').textContent = (index + 1) + ' of ' + slides.length
  next.textContent = index === slides.length - 1 ? 'Done' : 'Next'
  back.hidden = index === 0
  tour.scrollTop = 0
  if (back.hidden) next.focus({ preventScroll: true })
}

function openTour(checkCertificate = false) {
  certificate.open = checkCertificate
  tour.showModal()
  show(0)
  if (checkCertificate) {
    certificate.querySelector('summary').focus({ preventScroll: true })
    certificate.scrollIntoView({ block: 'center' })
  }
}

for (const trigger of document.querySelectorAll('.tour, .verify')) {
  trigger.setAttribute('aria-haspopup', 'dialog')
  trigger.onclick = event => {
    if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return
    event.preventDefault()
    openTour(trigger.classList.contains('verify'))
  }
}
next.onclick = () => current === slides.length - 1 ? tour.close() : show(current + 1)
back.onclick = () => show(current - 1)
tour.querySelector('.close').onclick = () => tour.close()
tour.onclick = event => {
  if (event.target !== tour) return
  const box = tour.getBoundingClientRect()
  if (event.clientX < box.left || event.clientX > box.right ||
      event.clientY < box.top || event.clientY > box.bottom) tour.close()
}
tour.onkeydown = event => {
  if (event.key === 'ArrowLeft' && current > 0) show(current - 1)
  if (event.key === 'ArrowRight' && current < slides.length - 1) show(current + 1)
}

function followLink() {
  if (['#setup', '#install', '#certificate'].includes(location.hash)) {
    openTour(location.hash === '#certificate')
  }
}
window.addEventListener('hashchange', followLink)
followLink()

// Each demo loops independently while visible. Remember a visitor’s manual pause.
const reducedMotion = matchMedia('(prefers-reduced-motion: reduce)')
const art = document.querySelector('.art')
const cursor = art.querySelector('.cursor-toggle')
function showCursor(show) {
  art.classList.toggle('show-cursor', show)
  cursor.setAttribute('aria-checked', String(show))
}
showCursor(!reducedMotion.matches)
cursor.hidden = false
cursor.onclick = () => showCursor(!art.classList.contains('show-cursor'))
reducedMotion.addEventListener('change', () => showCursor(!reducedMotion.matches))

for (const clip of document.querySelectorAll('.chapter video')) {
  const button = clip.closest('.step')?.querySelector('.switch')
  let visible = false
  let preference = null

  function inView() {
    return visible && !document.hidden && !tour.open
  }
  function enabled() {
    return preference ?? (!reducedMotion.matches && !navigator.connection?.saveData)
  }
  function reflectPlayback() {
    if (!button) return
    const action = clip.paused ? 'Play' : 'Pause'
    button.setAttribute('aria-label', action + ' ' + clip.dataset.demo + ' demo')
    button.querySelector('use').setAttribute('href', clip.paused ? '#play' : '#pause')
  }
  function updatePlayback() {
    clip.autoplay = enabled()
    if (clip.autoplay && inView()) {
      clip.play().catch(reflectPlayback)
    } else {
      clip.pause()
    }
  }

  if (button) {
    clip.controls = false
    clip.onplay = clip.onpause = reflectPlayback
    button.hidden = false
    button.onclick = () => {
      preference = clip.paused
      updatePlayback()
    }
  } else {
    // Keep the walkthrough’s native seek, pause and fullscreen controls.
    clip.onpause = () => { if (inView() && enabled()) preference = false }
    clip.onplay = () => { if (inView() && !enabled()) preference = true }
  }

  updatePlayback()
  const observer = new IntersectionObserver(([entry]) => {
    visible = entry.isIntersecting
    updatePlayback()
  })
  observer.observe(clip)
  reducedMotion.addEventListener('change', updatePlayback)
  document.addEventListener('visibilitychange', updatePlayback)
  tour.addEventListener('close', updatePlayback)
  tour.addEventListener('toggle', updatePlayback)
}

const choices = document.querySelector('.choices')
const copy = document.querySelector('.copy')
const copyText = copy.querySelector('span')
let timer
function selectExample(button) {
  for (const choice of choices.querySelectorAll('button')) {
    const selected = button === choice
    choice.setAttribute('aria-pressed', String(selected))
    document.getElementById(choice.getAttribute('aria-controls')).hidden = !selected
  }
  clearTimeout(timer)
  copyText.textContent = 'Copy prompt'
}
for (const choice of choices.querySelectorAll('button')) {
  choice.onclick = () => selectExample(choice)
}
selectExample(choices.querySelector('button'))
choices.hidden = copy.hidden = false
copy.onclick = async () => {
  const prompt = document.querySelector('.example:not([hidden]) p')
  clearTimeout(timer)
  try {
    await navigator.clipboard.writeText(prompt.textContent)
    copyText.textContent = 'Copied'
  } catch {
    const range = document.createRange()
    range.selectNodeContents(prompt)
    const selection = window.getSelection()
    selection.removeAllRanges()
    selection.addRange(range)
    copyText.textContent = 'Text selected. Copy to use.'
  }
  timer = setTimeout(() => { copyText.textContent = 'Copy prompt' }, 2400)
}
