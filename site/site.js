const tour = document.querySelector('dialog')
const trigger = document.querySelector('.tour')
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
}

trigger.setAttribute('aria-haspopup', 'dialog')
trigger.onclick = event => {
  if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return
  event.preventDefault()
  openTour()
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
  if (['#setup', '#install', '#certificate', '#faq'].includes(location.hash)) {
    openTour(location.hash === '#certificate')
  }
}
window.addEventListener('hashchange', followLink)
followLink()
