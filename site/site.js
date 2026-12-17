const demo = document.querySelector('dialog')
const openButton = document.querySelector('[data-demo]')
const pages = Array.from(demo.querySelectorAll('.pages button'))
const slides = demo.querySelectorAll('figure')
const next = demo.querySelector('.next')
let current = 0

function showSlide(index) {
  current = index
  pages.forEach((page, i) => {
    page.setAttribute('aria-current', String(i === index))
    slides[i].hidden = i !== index
  })
  next.textContent = index === pages.length - 1 ? 'Done' : 'Next'
}

openButton.hidden = false
openButton.addEventListener('click', () => {
  showSlide(0)
  demo.showModal()
  next.focus()
})
pages.forEach((page, i) => page.addEventListener('click', () => showSlide(i)))
next.addEventListener('click', () => {
  if (current === pages.length - 1) demo.close()
  else showSlide(current + 1)
})
demo.querySelector('.close').addEventListener('click', () => demo.close())
demo.addEventListener('click', (event) => {
  if (event.target === demo) demo.close()
})
demo.addEventListener('keydown', (event) => {
  if (event.key === 'ArrowLeft' && current > 0) showSlide(current - 1)
  if (event.key === 'ArrowRight' && current < pages.length - 1) showSlide(current + 1)
})

function openCertificateHelp() {
  if (location.hash === '#certificate') document.getElementById('certificate').open = true
}
window.addEventListener('hashchange', openCertificateHelp)
openCertificateHelp()
