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

const walkthrough = document.querySelector('#walkthrough')
const watch = document.querySelector('.watch')
walkthrough.controls = false
watch.hidden = false
watch.onclick = () => {
  watch.hidden = true
  walkthrough.controls = true
  walkthrough.focus({ preventScroll: true })
  walkthrough.play().catch(() => { /* Native controls remain available. */ })
}
walkthrough.onclick = () => {
  if (!watch.hidden) watch.click()
}
walkthrough.onended = () => {
  if (document.fullscreenElement || walkthrough.webkitDisplayingFullscreen) return
  const focused = document.activeElement === walkthrough
  walkthrough.controls = false
  walkthrough.load()
  watch.hidden = false
  if (focused) watch.focus({ preventScroll: true })
}

// Keep the short, silent recordings still until they scroll into view.
const reducedMotion = matchMedia('(prefers-reduced-motion: reduce)')
for (const clip of document.querySelectorAll('.step video')) {
  const button = clip.closest('.step').querySelector('.switch')
  let visible = false
  let preference = null

  function reflectPlayback() {
    const action = clip.paused ? 'Play' : 'Pause'
    button.setAttribute('aria-label', action + ' ' + clip.dataset.demo + ' demo')
    button.querySelector('use').setAttribute('href', clip.paused ? '#play' : '#pause')
  }
  function updatePlayback() {
    const enabled = preference ?? (!reducedMotion.matches && !navigator.connection?.saveData)
    if (enabled && visible && !document.hidden && walkthrough.paused && !tour.open) {
      clip.play().catch(reflectPlayback)
    } else {
      clip.pause()
    }
  }

  clip.controls = false
  clip.onplay = clip.onpause = reflectPlayback
  button.hidden = false
  button.onclick = () => {
    preference = clip.paused
    if (preference) {
      walkthrough.pause()
      clip.play().catch(reflectPlayback)
    } else {
      clip.pause()
    }
  }
  const observer = new IntersectionObserver(([entry]) => {
    visible = entry.intersectionRatio >= .4
    updatePlayback()
  }, { threshold: .4 })
  observer.observe(clip)
  reducedMotion.addEventListener('change', updatePlayback)
  document.addEventListener('visibilitychange', updatePlayback)
  walkthrough.addEventListener('play', updatePlayback)
  walkthrough.addEventListener('pause', updatePlayback)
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
