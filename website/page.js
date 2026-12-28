// The sea of the first page: it draws the waves, and lets the name and the window float on them. Nothing else, and nothing
// leaves this page. Without it, or with reduced motion, the page is complete and stands still.
(() => {
  const root = document.documentElement
  const calm = matchMedia('(prefers-reduced-motion: reduce)'), dark = matchMedia('(prefers-color-scheme: dark)')
  if (!calm.matches) root.classList.add('moves')

  addEventListener('DOMContentLoaded', () => {
    const hero = document.querySelector('.hero'), end = document.querySelector('.end')
    if (!hero || !end) return
    const scene = hero.querySelector('.scene'), ship = hero.querySelector('.ship'), get = hero.querySelector('.get')
    const letters = [...hero.querySelectorAll('.word span')], button = hero.querySelector('.still')
    // How high the water of a layer stands and how high its waves are, both as a part of the height, and its color.
    const planes = [
      { on: hero, canvas: hero.querySelector('.far'), layers: [[0.47, 0.02, 1], [0.53, 0.026, 2]] },
      { on: hero, canvas: hero.querySelector('.middle'), layers: [[0.6, 0.034, 3]] },
      { on: hero, canvas: hero.querySelector('.near'), layers: [[0.8, 0.036, 4], [0.87, 0.03, 5]], falls: 0.42 },
      { on: end, canvas: end.querySelector('canvas'), layers: [[0.73, 0.026, 2], [0.8, 0.036, 3], [0.88, 0.04, 4]] },
    ]
    const seen = new Set()
    let colors = [], crest = '', time = 0, last = 0, frame = 0, stands = calm.matches
    let tide = 0, scroll = scrollY, wild = 0, pointer = 0.5, push = 0, begin = 0

    const wave = (x, layer) =>
      0.62 * Math.sin(x * 0.0062 + time * 0.55 + layer * 1.9) + 0.3 * Math.sin(x * 0.0131 - time * 0.8 + layer * 2.7) +
      0.08 * Math.sin(x * 0.034 + time * 1.7 + layer)

    const paint = () => {
      const style = getComputedStyle(root)
      colors = [0, 1, 2, 3, 4, 5].map((n) => style.getPropertyValue(`--sea-${n}`).trim())
      crest = style.getPropertyValue('--crest').trim()
    }
    const measure = () => {
      for (const plane of planes) {
        const sharp = Math.min(devicePixelRatio || 1, 1.5)
        const { clientWidth: width, clientHeight: height } = plane.canvas
        Object.assign(plane, { width, height, pen: plane.canvas.getContext('2d') })
        plane.canvas.width = Math.round(width * sharp)
        plane.canvas.height = Math.round(height * sharp)
        plane.pen.setTransform(sharp, 0, 0, sharp, 0, 0)
      }
    }

    // Where the surface of a layer is, in pixels from the top.
    const surface = (plane, [level, size, color], x) => {
      const near = (x / plane.width - pointer) * 6
      const swell = size * Math.min(plane.height, 900) * (1 + wild)
      return plane.height * (level + tide * (plane.falls || 0)) + swell * wave(x, color) - swell * push * Math.exp(-near * near)
    }
    const draw = (plane) => {
      const { pen, width, height } = plane
      pen.clearRect(0, 0, width, height)
      for (const layer of plane.layers) {
        const top = height * (layer[0] + tide * (plane.falls || 0))
        if (top > height * 1.1) continue
        pen.beginPath()
        for (let x = 0; x <= width + 10; x += 10) pen.lineTo(x, surface(plane, layer, x))
        // The line of light on the crest first, the water below it over that.
        pen.strokeStyle = crest
        pen.lineWidth = 2.5
        pen.stroke()
        pen.lineTo(width + 10, height)
        pen.lineTo(0, height)
        const water = pen.createLinearGradient(0, top - 40, 0, top + height * 0.34)
        water.addColorStop(0, colors[layer[2] - 1] || colors[1])
        water.addColorStop(0.5, colors[layer[2]])
        water.addColorStop(1, colors[Math.min(layer[2] + 1, 5)])
        pen.fillStyle = water
        pen.fill()
      }
    }

    const float = () => {
      if (stands && !begin) return
      const water = planes[1], layer = water.layers[0]
      const age = (performance.now() - begin) / 1000
      letters.forEach((letter, index) => {
        const x = water.width * (0.12 + 0.76 * (index + 0.5) / letters.length)
        const lift = surface(water, layer, x) - water.height * layer[0]
        const slope = (surface(water, layer, x + 30) - surface(water, layer, x - 30)) / 60
        // At first each comes out of the water.
        const up = Math.min(1, Math.max(0, (age - index * 0.07) / 1.1)), below = (1 - up) ** 4
        letter.style.transform = `translateY(${(lift + below * water.height * 0.4).toFixed(2)}px) rotate(${(slope * 26).toFixed(2)}deg)`
      })
      const x = water.width / 2, still = 1 - Math.min(1, tide * 1.6)
      const slope = (surface(water, layer, x + 200) - surface(water, layer, x - 200)) / 400
      const below = (1 - Math.min(1, age / 1.3)) ** 4
      ship.style.setProperty('--ride', `${((surface(water, layer, x) - water.height * layer[0]) * 0.7 * still + below * water.height * 0.3).toFixed(2)}px`)
      ship.style.setProperty('--lean', `${(slope * 20 * still).toFixed(3)}deg`)
    }

    const follow = () => {
      const room = hero.offsetHeight - scene.offsetHeight
      tide = root.classList.contains('moves') && room > 100 ? Math.min(1, Math.max(0, (scrollY - hero.offsetTop) / (room * 0.8))) : 0
      hero.style.setProperty('--tide', tide.toFixed(4))
      hero.style.setProperty('--rise', (tide * tide * (3 - 2 * tide)).toFixed(4))
      get.inert = tide > 0.5
    }
    const show = () => {
      follow()
      float()
      for (const plane of planes) if (seen.has(plane.on)) draw(plane)
    }
    const step = (now) => {
      frame = 0
      const passed = Math.min(0.05, (now - last) / 1000 || 0)
      last = now
      time += passed
      // Fast scrolling and a moving pointer make the water higher for a moment.
      wild += (Math.min(1, Math.abs(scrollY - scroll) / 60) - wild) * Math.min(1, passed * 3)
      scroll = scrollY
      push *= 1 - Math.min(1, passed * 1.6)
      show()
      run()
    }
    const run = () => { if (!frame && !stands && seen.size && !document.hidden) frame = requestAnimationFrame(step) }

    new IntersectionObserver((entries) => {
      for (const { target, isIntersecting } of entries) seen[isIntersecting ? 'add' : 'delete'](target)
      if (stands) show()
      run()
    }).observe(hero)
    new IntersectionObserver((entries) => {
      for (const { target, isIntersecting } of entries) seen[isIntersecting ? 'add' : 'delete'](target)
      if (stands) show()
      run()
    }).observe(end)

    addEventListener('resize', () => { measure(); show() })
    addEventListener('scroll', () => { if (stands) show() }, { passive: true })
    document.addEventListener('visibilitychange', () => { last = 0; run() })
    hero.addEventListener('pointermove', (event) => {
      if (event.pointerType === 'touch') return
      pointer += (event.clientX / innerWidth - pointer) * 0.25
      push = Math.min(1.6, push + Math.abs(event.movementX) / 160)
    })
    button.addEventListener('click', () => {
      stands = !stands
      button.textContent = stands ? 'Let the waves move' : 'Stop the waves'
      last = 0
      run()
    })
    calm.addEventListener('change', () => location.reload())
    dark.addEventListener('change', () => { paint(); show() })

    paint()
    measure()
    begin = calm.matches ? 0 : performance.now()
    show()
  })
})()
