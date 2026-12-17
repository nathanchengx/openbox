// A small playable version of the game in the first sample conversation.
(() => {
  const game = document.getElementById('game')
  const button = document.getElementById('box-hop')
  const label = button.querySelector('.game-cta')
  const canvas = button.querySelector('canvas')
  const ctx = canvas.getContext('2d')
  button.disabled = false
  label.textContent = 'Tap to play'
  const floor = 271, player = 105
  let mode = 'ready', score = 0, rock = 476, height = 0, vy = 0, jumps = 0
  let travel = 0, last = 0, animation, visible = false

  function rect(x, y, w, h, color) {
    ctx.fillStyle = color
    ctx.fillRect(Math.round(x), Math.round(y), w, h)
  }

  function sky(night) {
    const sky = ctx.createLinearGradient(0, 0, 0, floor)
    sky.addColorStop(0, night ? '#181544' : '#57c5fa')
    sky.addColorStop(1, night ? '#9366b4' : '#fff4c4')
    rect(0, 0, 640, floor, sky)
    if (night) {
      for (let i = 1; i < 58; i++) rect(i * 79 % 640, i * i * 13 % 175, i % 3 + 1, 3, '#ffebbf')
    }
    ctx.save()
    ctx.fillStyle = night ? '#fff5c1' : '#ffeb87'
    ctx.beginPath()
    ctx.arc(536, 78, 38, 0, Math.PI * 2)
    if (night) {
      ctx.clip()
      ctx.beginPath()
      ctx.rect(497, 39, 78, 78)
      ctx.arc(551, 66, 33, 0, Math.PI * 2, true)
    }
    ctx.fill()
    ctx.restore()
    for (const [x, y] of [[36, 57], [466, 101], [105, 118]]) {
      const cloud = night ? '#6e65a2' : '#ffffffcf'
      rect(x, y, 93, 11, cloud)
      rect(x + 16, y - 10, 61, 10, cloud)
      rect(x + 30, y - 19, 31, 9, cloud)
    }
    for (const [x, y] of [[55, 137], [202, 161], [486, 143], [612, 105]]) {
      for (let i = 0; y + i < floor; i += 6) {
        rect(x - i, y + i, i, 6, i < 24 ? '#f3f6ff' : night ? '#5e5488' : '#81b5cd')
        rect(x, y + i, i + 6, 6, i < 31 ? '#ccddec' : night ? '#483e72' : '#6198b5')
      }
    }
    rect(0, 231, 640, 40, night ? '#283762' : '#318f88')
    for (let i = 0; i < 22; i++) {
      const x = i * 33 - (travel / 4) % 33
      const y = 173 + 18 * Math.sin(i * 1.4) + 12 * Math.sin(i * .5)
      for (let j = 0; j < 6; j++) rect(x - j * 5, y + j * 13, 8 + j * 10, 17, night ? '#283762' : '#318f88')
      rect(x - 23, 239, 48, 35, night ? '#1f244c' : '#186860')
    }
    rect(0, 252, 640, 19, night ? '#1f244c' : '#186860')
    rect(0, floor, 640, 64, night ? '#312342' : '#7f4540')
    rect(0, floor, 640, 20, night ? '#325974' : '#479453')
    rect(0, floor, 640, 9, night ? '#81bfd0' : '#aeed71')
    for (let x = -(travel % 64); x < 640; x += 64) {
      rect(x, floor + 16, 18, 9, night ? '#325974' : '#479453')
      rect(x + 14, floor + 30, 16, 8, night ? '#493761' : '#ac634c')
      rect(x + 37, floor + 44, 11, 7, night ? '#241d31' : '#62363c')
    }
  }

  function buddy() {
    ctx.save()
    ctx.translate(player, floor - Math.round(height))
    const ink = '#2c1f34'
    rect(-22, -33, 44, 33, ink)
    rect(-18, -31, 36, 27, '#ff741a')
    rect(0, -28, 18, 24, '#db4921')
    rect(-17, -51, 34, 27, ink)
    rect(-13, -55, 26, 6, ink)
    for (const x of [-8, 6]) rect(x, -45, 5, 10, '#fff')
    rect(-31, -29, 62, 9, '#ffb22e')
    rect(-25, -20, 20, 4, '#ff9b19')
    rect(5, -20, 20, 4, '#ff9b19')
    ctx.restore()
    rect(rock - 23, floor - 23, 46, 23, ink)
    rect(rock - 16, floor - 34, 32, 25, ink)
    rect(rock - 11, floor - 29, 22, 22, '#807693')
    rect(rock - 17, floor - 18, 16, 12, '#a79cba')
    rect(rock - 10, floor - 28, 11, 7, '#d0c2d0')
  }

  function draw() {
    sky(game.classList.contains('applied'))
    buddy()
    const playing = mode === 'play'
    ctx.textAlign = 'center'
    ctx.font = playing ? 'bold 32px monospace' : '1000 68px Geist, sans-serif'
    const title = playing ? String(score) : mode === 'over' ? 'Score ' + score : 'BOX HOP'
    const y = playing ? 50 : 104
    ctx.lineJoin = 'round'
    ctx.lineWidth = playing ? 6 : 11
    ctx.strokeStyle = '#252043'
    ctx.strokeText(title, 320, y + 5)
    ctx.strokeText(title, 320, y)
    ctx.fillStyle = '#fff9df'
    ctx.fillText(title, 320, y)
  }

  function advance(dt) {
    const step = Math.min(365, 213 + score * 12) * dt
    travel += step
    rock -= step
    vy -= 1670 * dt
    height = Math.max(0, height + vy * dt)
    if (!height) vy = jumps = 0
    if (Math.abs(rock - player) < 39 && height < 31) {
      mode = 'over'
      label.textContent = 'Play again'
      label.hidden = false
      button.setAttribute('aria-label', 'Score ' + score + '. Play Box Hop again')
    } else if (rock < -25) {
      score++
      rock = 672
    }
  }

  function tick(now) {
    const elapsed = Math.min((now - last) / 1000, .1)
    last = now
    // Substep fast jumps so collisions are consistent on slower phones.
    const steps = Math.ceil(elapsed * 120)
    for (let i = 0; i < steps && mode === 'play'; i++) advance(elapsed / steps)
    draw()
    if (mode === 'play') animation = requestAnimationFrame(tick)
  }

  function sync() {
    cancelAnimationFrame(animation)
    draw()
    if (!visible || document.hidden || game.hidden || mode !== 'play') return
    last = performance.now()
    animation = requestAnimationFrame(tick)
  }

  button.onclick = () => {
    if (mode !== 'play') {
      if (mode === 'over') rock = 590
      score = height = vy = jumps = 0
      mode = 'play'
      label.hidden = true
      button.setAttribute('aria-label', 'Jump. Jump again in midair to go higher.')
      sync()
    } else if (jumps < 2) {
      vy = 595
      jumps++
    }
  }
  new IntersectionObserver(([entry]) => {
    visible = entry.isIntersecting
    sync()
  }).observe(button)
  new MutationObserver(sync).observe(game, { attributes: true, attributeFilter: ['class', 'hidden'] })
  document.addEventListener('visibilitychange', sync)
  document.fonts.ready.then(draw)
  draw()
})()
