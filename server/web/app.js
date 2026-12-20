/* The Den in a browser: the folder on this computer, for devices the apps don't run on,
   such as an iPad Air 2. The sign-in is a cookie this script can't read. Posters come from
   Cinemeta, which gets the names; nothing else leaves the home network. */
(function () {
  'use strict'
  var CATALOG = 'https://v3-cinemeta.strem.io'
  var page = document.getElementById('page')
  var bar = document.getElementById('bar')
  var search = document.getElementById('search')
  var titles = []
  var loaded = false

  // ---- What is kept in this browser: places, and the catalog's answers.
  function load (key) { try { return JSON.parse(localStorage.getItem(key)) || {} } catch (e) { return {} } }
  function store (key, value) { try { localStorage.setItem(key, JSON.stringify(value)) } catch (e) {} }
  var places = load('places')
  var known = load('known')

  function el (tag, props, children) {
    var node = document.createElement(tag)
    Object.keys(props || {}).forEach(function (k) {
      if (k === 'text') node.textContent = props[k]
      else if (k === 'class') node.className = props[k]
      else if (k.slice(0, 2) === 'on') node.addEventListener(k.slice(2), props[k])
      else node.setAttribute(k, props[k])
    })
    ;(children || []).forEach(function (c) { if (c) node.appendChild(c) })
    return node
  }
  function show (children) {
    page.textContent = ''
    children.forEach(function (c) { if (c) page.appendChild(c) })
  }
  function https (url) { return typeof url === 'string' && url.slice(0, 8) === 'https://' ? url : null }

  // ---- The folder
  function refresh () {
    return fetch('/api/library').then(function (r) {
      if (r.status === 401) { bar.hidden = true; loaded = false; pairing(); return }
      if (!r.ok) throw new Error('The folder server sent an error.')
      return r.json().then(function (body) {
        titles = group(body.items)
        loaded = true
        bar.hidden = false
        draw()
        artwork()
      })
    }).catch(function () {
      show([el('section', { class: 'pair' }, [
        el('h1', { text: "Can't reach the computer" }),
        el('p', { class: 'muted', text: 'Check that The Den Server is running there and that this device is on the same network.' }),
        el('button', { text: 'Try again', onclick: refresh })
      ])])
    })
  }

  function group (items) {
    var by = {}
    items.forEach(function (file) {
      var name = Names.parse(file.path)
      if (file.match) { // Chosen on the admin page.
        name.imdb = file.match
        if (file.matchName) { name.title = file.matchName; name.year = file.matchYear || null }
      }
      var id = name.imdb || [name.kind, Names.key(name.title), name.year || ''].join('|')
      var t = by[id] || (by[id] = { id: id, name: name, files: [], added: 0 })
      t.files.push({ file: file, season: name.season, episode: name.episode })
      t.added = Math.max(t.added, file.modified)
    })
    return Object.keys(by).map(function (id) {
      var t = by[id]
      t.files.sort(function (a, b) { return (a.season - b.season) || (a.episode - b.episode) || (b.file.size - a.file.size) || 0 })
      return t
    }).sort(function (a, b) { return b.added - a.added || a.name.title.localeCompare(b.name.title) })
  }

  /** Asks the catalog for posters, a few at a time; each name once. */
  function artwork () {
    var waiting = titles.filter(function (t) { return known[t.id] === undefined })
    var changed = false
    function next () {
      var t = waiting.shift()
      if (!t) return Promise.resolve()
      return ask(t).then(function (found) { known[t.id] = found; changed = true }, function () { /* offline: asked again next time */ }).then(next)
    }
    Promise.all([next(), next(), next(), next()]).then(function () {
      if (!changed) return
      store('known', known)
      if (!document.querySelector('.player')) draw()
    })
  }
  function json (url) { return fetch(url, { referrerPolicy: 'no-referrer' }).then(function (r) { if (!r.ok) throw new Error(); return r.json() }) }
  function ask (t) {
    var about = function (id) {
      return json(CATALOG + '/meta/' + t.name.kind + '/' + id + '.json').then(function (b) {
        var m = b.meta
        if (!m) return null
        var episodes = {}
        ;(m.videos || []).forEach(function (v) { episodes[v.season + 'x' + (v.episode || v.number)] = v.name || v.title })
        return { name: m.name, year: m.releaseInfo, poster: https(m.poster), background: https(m.background), about: m.description, runtime: m.runtime, episodes: episodes }
      })
    }
    if (t.name.imdb) return about(t.name.imdb)
    return json(CATALOG + '/catalog/' + t.name.kind + '/top/search=' + encodeURIComponent(t.name.title) + '.json').then(function (b) {
      var hit = Names.pick(t.name, b.metas || [])
      return hit ? about(hit.id) : null
    })
  }

  // ---- Titles and places
  function info (t) { return known[t.id] || {} }
  function nameOf (t) { return info(t).name || t.name.title }
  function label (f) { return f.episode === undefined ? '' : 'S' + f.season + ' E' + f.episode }
  function place (f) { var p = places[f.file.id]; return p && !p.done && p.at > 5 ? p : null }
  /** The file Play starts: the one left partway, else the one after the last finished, else the first. */
  function current (t) {
    var last = t.files.filter(function (f) { return places[f.file.id] }).sort(function (a, b) { return places[b.file.id].when - places[a.file.id].when })[0]
    if (!last) return t.files.filter(function (f) { return f.season !== 0 })[0] || t.files[0]
    if (places[last.file.id].done) return after(t, last) || t.files[0]
    return last
  }
  function after (t, f) {
    if (f.episode === undefined) return null
    return t.files.slice(t.files.indexOf(f) + 1).filter(function (n) { return n.season !== f.season || n.episode !== f.episode })[0] || null
  }

  function card (t, resume) {
    var i = info(t)
    var f = current(t)
    var p = place(f)
    var art = el('div', { class: 'art' }, [el('b', { text: nameOf(t) })])
    if (i.poster) art.appendChild(el('img', { src: i.poster, alt: '', loading: 'lazy', onerror: function () { this.remove() } }))
    if (p && p.of) {
      var fill = el('i')
      fill.style.width = Math.min(100, 100 * p.at / p.of) + '%'
      art.appendChild(el('div', { class: 'progress' }, [fill]))
    }
    return el('a', { class: 'card', href: '#/title/' + encodeURIComponent(t.id) }, [
      art, el('p', { text: nameOf(t) }), el('small', { text: (resume && label(f)) || i.year || t.name.year || '' })
    ])
  }
  function section (title, list, resume) {
    return list.length ? el('section', {}, [el('h2', { text: title }), el('div', { class: 'row' }, list.map(function (t) { return card(t, resume) }))]) : null
  }
  function empty (title, text) {
    return el('section', { class: 'pair' }, [el('h1', { text: title }), el('p', { class: 'muted', text: text }), el('button', { text: 'Look again', onclick: refresh })])
  }
  function of (kind) { return titles.filter(function (t) { return t.name.kind === kind }) }

  // ---- Pages
  function draw () {
    if (!loaded) return
    var route = location.hash.slice(2)
    document.querySelectorAll('nav a').forEach(function (a) {
      var on = a.getAttribute('href') === '#/' + route
      a.className = on ? 'on' : ''
      if (on) a.setAttribute('aria-current', 'page'); else a.removeAttribute('aria-current')
    })
    var query = Names.key(search.value)
    if (query) {
      var hits = titles.filter(function (t) { return Names.key(nameOf(t)).indexOf(query) >= 0 })
      return show([hits.length ? el('div', { class: 'grid' }, hits.map(function (t) { return card(t) })) : el('p', { class: 'muted', text: 'Nothing in your folder matches "' + search.value.trim() + '".' })])
    }
    if (route.slice(0, 6) === 'title/') return titlePage(decodeURIComponent(route.slice(6)))
    if (!titles.length) return show([empty('Nothing in your folder yet', 'Add videos to the folder on your computer, then look again.')])
    if (route === 'movies' || route === 'shows') {
      var list = of(route === 'movies' ? 'movie' : 'series')
      return show([el('h1', { text: route === 'movies' ? 'Movies' : 'Shows' }), el('p', { text: '\u00a0' }), list.length ? el('div', { class: 'grid' }, list.map(function (t) { return card(t) })) : el('p', { class: 'muted', text: 'None in your folder.' })])
    }
    var partway = titles.filter(function (t) { return t.files.some(place) }).sort(function (a, b) { return places[current(b).file.id].when - places[current(a).file.id].when })
    show([hero(partway[0] || titles.filter(function (t) { return info(t).background })[0] || titles[0], true), section('Continue watching', partway, true), section('Movies', of('movie')), section('Shows', of('series'))])
  }

  function hero (t, link) {
    var i = info(t)
    var f = current(t)
    var p = place(f)
    var top = el('div', { class: i.background ? 'hero' : 'hero plain' }, [
      el('h1', { text: nameOf(t) }),
      el('p', { class: 'muted', text: [i.year || t.name.year, t.name.kind === 'movie' ? i.runtime : label(f)].filter(Boolean).join('  ·  ') }),
      i.about && !link ? el('p', { text: i.about }) : null,
      el('div', { class: 'actions' }, [
        el('button', { text: (p ? 'Resume' : 'Play') + (label(f) ? ' ' + label(f) : ''), onclick: function () { play(t, f) } }),
        p ? el('button', { class: 'quiet', text: 'Start over', onclick: function () { play(t, f, true) } }) : null,
        link ? el('button', { class: 'quiet', text: 'About', onclick: function () { location.hash = '#/title/' + encodeURIComponent(t.id) } }) : null
      ])
    ])
    if (i.background) top.style.backgroundImage = 'url("' + i.background.replace(/["\\\n]/g, '') + '")'
    return top
  }

  function titlePage (id) {
    var t = titles.filter(function (x) { return x.id === id })[0]
    if (!t) return show([empty("It isn't in your folder any more", 'Put it back in the folder on your computer, then look again.')])
    var parts = [hero(t)]
    var season = null
    if (t.name.kind === 'series') {
      t.files.forEach(function (f, n) {
        var before = t.files[n - 1]
        if (before && before.season === f.season && before.episode === f.episode) return
        if (f.season !== season) { season = f.season; parts.push(el('h2', { text: season ? 'Season ' + season : 'Specials' })) }
        var p = places[f.file.id]
        parts.push(el('button', { class: 'episode', onclick: function () { play(t, f) } }, [
          el('b', { text: String(f.episode) }),
          el('span', { text: (info(t).episodes || {})[f.season + 'x' + f.episode] || 'Episode ' + f.episode }),
          p ? el('small', { class: 'muted', text: p.done ? 'Watched' : Math.max(1, Math.round((p.of - p.at) / 60)) + ' min left' }) : null
        ]))
      })
    }
    show(parts)
  }

  // ---- Player
  function vtt (text) {
    return 'WEBVTT\n\n' + text.replace(/^\uFEFF/, '').replace(/\r\n?/g, '\n').replace(/(\d\d:\d\d:\d\d),(\d{3})/g, '$1.$2')
  }
  function play (t, f, fromStart) {
    var ext = f.file.path.split('.').pop().toLowerCase()
    var links = []
    var closed = false
    var video = el('video', { controls: '', playsinline: '', autoplay: '', preload: 'metadata' })
    var problem = el('p', { class: 'error', role: 'alert' })
    var next = after(t, f)
    var saved = 0
    function keep (done) {
      if (!video.currentTime || !isFinite(video.duration)) return
      var over = done || video.currentTime > video.duration * 0.92
      places[f.file.id] = { at: Math.floor(video.currentTime), of: Math.floor(video.duration), done: over, when: Date.now() }
      store('places', places)
    }
    function close () {
      if (closed) return
      closed = true
      keep()
      video.removeAttribute('src')
      video.load()
      links.forEach(function (l) { URL.revokeObjectURL(l) })
      removeEventListener('pagehide', leave)
      removeEventListener('keydown', keys)
      box.remove()
      document.body.style.overflow = ''
      draw()
    }
    function leave () { keep() }
    function keys (e) { if (e.key === 'Escape') close() }
    var box = el('div', { class: 'player', role: 'dialog', 'aria-label': nameOf(t) }, [
      el('div', {}, [
        el('button', { class: 'quiet', text: 'Close', onclick: close }),
        el('p', { text: [nameOf(t), label(f)].filter(Boolean).join('  ·  ') }),
        next ? el('button', { class: 'quiet', text: 'Next episode', onclick: function () { close(); play(t, next, false) } }) : null
      ]), problem, video
    ])
    var start = fromStart ? null : place(f)
    video.addEventListener('loadedmetadata', function () { if (start) video.currentTime = start.at })
    video.addEventListener('timeupdate', function () { if (Math.abs(video.currentTime - saved) > 10) { saved = video.currentTime; keep() } })
    video.addEventListener('pause', function () { keep() })
    video.addEventListener('ended', function () { keep(true); if (next) { close(); play(t, next, false) } else close() })
    video.addEventListener('error', function () {
      if (closed) return
      fetch('/api/info').then(function () {
        problem.textContent = 'This browser can\'t play this ' + ext.toUpperCase() + ' file. MP4 files with H.264 video play here; The Den\'s own apps play the rest.'
      }, function () { problem.textContent = "The computer isn't answering. Check that The Den Server is running there." })
    })
    f.file.subtitles.forEach(function (s) {
      var kind = s.name.split('.').pop().toLowerCase()
      if (kind !== 'srt' && kind !== 'vtt') return
      fetch('/file/' + s.id + '/subtitles.' + kind).then(function (r) { if (!r.ok) throw new Error(); return r.text() }).then(function (text) {
        if (closed) return
        var link = URL.createObjectURL(new Blob([kind === 'vtt' ? text : vtt(text)], { type: 'text/vtt' }))
        links.push(link)
        video.appendChild(el('track', { kind: 'subtitles', src: link, srclang: s.tag.split('.')[0] || 'und', label: s.tag || 'Subtitles' }))
      }).catch(function () {})
    })
    video.src = '/file/' + f.file.id + '/video.' + encodeURIComponent(ext)
    addEventListener('pagehide', leave)
    addEventListener('keydown', keys)
    document.body.style.overflow = 'hidden'
    document.body.appendChild(box)
    var started = video.play()
    // Refused until tapped, as Safari may: the video's own play button is there.
    if (started) started.catch(function () {})
  }

  // ---- Pairing
  /** What the admin page calls this browser. An iPad says it is a Mac, but has a touch screen. */
  function device () {
    var ua = navigator.userAgent
    if (/iPad/.test(ua) || (/Macintosh/.test(ua) && navigator.maxTouchPoints > 1)) return 'iPad'
    var m = /iPhone|Android|Macintosh|Windows|CrOS|Linux/.exec(ua)
    return m ? { Macintosh: 'Mac', CrOS: 'Chromebook', Android: 'Android device', Windows: 'Windows computer', Linux: 'Linux computer' }[m[0]] || m[0] : 'Browser'
  }
  function pairing () {
    var problem = el('p', { class: 'error', role: 'alert' })
    var code = el('input', { inputmode: 'numeric', autocomplete: 'one-time-code', maxlength: '7', 'aria-label': 'Six-digit code', placeholder: '000000' })
    var button = el('button', { text: 'Connect' })
    show([el('form', { class: 'pair', onsubmit: function (e) {
      e.preventDefault()
      button.disabled = true
      problem.textContent = ''
      fetch('/api/pair', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ code: code.value, browser: true, name: device() }) }).then(function (r) {
        if (r.ok) return refresh()
        return r.json().then(function (b) { problem.textContent = b.error })
      }).catch(function () { problem.textContent = "The computer isn't answering." }).then(function () { button.disabled = false })
    } }, [
      el('img', { src: '/web/icon.png', alt: '' }),
      el('h1', { text: 'The Den' }),
      el('p', { class: 'muted', text: 'Type the six-digit code shown by The Den Server on your computer.' }),
      code, button, problem
    ])])
    code.focus()
  }

  addEventListener('hashchange', function () { search.value = ''; draw(); scrollTo(0, 0) })
  search.addEventListener('input', draw)
  document.addEventListener('visibilitychange', function () { if (!document.hidden && loaded && !document.querySelector('.player')) refresh() })
  refresh()
})()
