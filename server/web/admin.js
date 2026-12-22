/* The admin pages: folders, keys, devices and the server's settings. Everything is asked of
   this computer, except titles and posters for "Choose a title", which come from Cinemeta. */
(function () {
  'use strict'
  var CATALOG = 'https://v3-cinemeta.strem.io'
  var root = document.getElementById('root')
  var said = document.getElementById('said')
  var state = null
  var known = load('adminKnown')
  var ICONS = {
    overview: 'M4 11l8-7 8 7v9H4z', library: 'M4 6h6l2 2h8v11H4z', devices: 'M3 5h13v10H3zM7 19h5M18 9h3v10h-3z',
    source: 'M4 5h16v14H4zM10 9l5 3-5 3z', requests: 'M6 4h12v16l-6-4-6 4z', logs: 'M4 6h16M4 10h10M4 14h16M4 18h10', keys: 'M14 10a4 4 0 1 0-3.5 4L13 16.5h2.5V19H18v2h3v-3l-7-7z', server: 'M4 5h16v6H4zM4 13h16v6H4zM8 8h.01M8 16h.01', out: 'M10 5H5v14h5M14 8l4 4-4 4M18 12H9'
  }
  var PAGES = [['overview', 'Overview'], ['library', 'Library'], ['requests', 'Requests'], ['keys', 'API keys'], ['devices', 'Devices'], ['logs', 'Logs'], ['server', 'Server']]
  var ACCOUNTS = [
    ['torbox', 'TorBox', 'From torbox.app/settings. Your TorBox plan has to include API access.'],
    ['real_debrid', 'Real-Debrid', 'From real-debrid.com/apitoken.'],
    ['all_debrid', 'AllDebrid', 'From alldebrid.com/apikeys.']
  ]

  function load (key) { try { return JSON.parse(localStorage.getItem(key)) || {} } catch (e) { return {} } }
  function store (key, value) { try { localStorage.setItem(key, JSON.stringify(value)) } catch (e) {} }

  function el (tag, props, children) {
    var node = document.createElement(tag)
    Object.keys(props || {}).forEach(function (k) {
      if (k === 'text') node.textContent = props[k]
      else if (k === 'class') node.className = props[k]
      else if (k === 'checked' || k === 'disabled' || k === 'value') node[k] = props[k]
      else if (k.slice(0, 2) === 'on') node.addEventListener(k.slice(2), props[k])
      else node.setAttribute(k, props[k])
    })
    ;(children || []).forEach(function (c) { if (c) node.appendChild(typeof c === 'string' ? document.createTextNode(c) : c) })
    return node
  }
  function icon (name) {
    var ns = 'http://www.w3.org/2000/svg'
    var svg = document.createElementNS(ns, 'svg')
    var path = document.createElementNS(ns, 'path')
    svg.setAttribute('viewBox', '0 0 24 24'); svg.setAttribute('class', 'icon'); svg.setAttribute('aria-hidden', 'true')
    path.setAttribute('d', ICONS[name]); svg.appendChild(path)
    return svg
  }
  function mark (under) {
    return el('div', { class: 'mark' }, [document.getElementById('mark').content.firstElementChild.cloneNode(true), under ? el('p', { text: under }) : null])
  }
  function button (text, click, kind) { return el('button', { type: click ? 'button' : 'submit', class: kind || '', text: text, onclick: click || function () {} }) }
  function field (label, props) { return el('label', { class: 'grow' }, [label, el('input', props)]) }
  function head (title, text) { return el('div', { class: 'head' }, [el('h1', { text: title }), el('p', { text: text })]) }
  function two (a, b) { return el('div', { class: 'grow' }, [a, el('small', { text: b })]) }
  function plural (n, one, many) { return n + ' ' + (n === 1 ? one : many || one + 's') }

  var quiet
  function say (text) {
    said.textContent = text
    clearTimeout(quiet)
    quiet = setTimeout(function () { said.textContent = '' }, 4000)
  }

  // ---- Talking to the server
  function read (r) {
    return r.json().catch(function () { return {} }).then(function (body) {
      if (r.ok) return body
      var e = new Error(body.error || 'The server answered with error ' + r.status + '.')
      e.status = r.status
      throw e
    })
  }
  function away () { throw new Error("The computer isn't answering. Check that Den Server is running there.") }
  function get (name) { return fetch('/admin/api/' + name, { cache: 'no-store' }).catch(away).then(read) }
  function post (name, data) {
    return fetch('/admin/api/' + name, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(data || {}) }).catch(away).then(read)
  }
  /** A button or form that changes something: waits, says what happened, and draws again. */
  function act (where, name, data, done) {
    var buttons = where.tagName === 'BUTTON' ? [where] : Array.prototype.slice.call(where.querySelectorAll('button'))
    var problem = where.tagName === 'FORM' ? where.querySelector('.error') : null
    buttons.forEach(function (b) { b.disabled = true })
    if (problem) problem.textContent = ''
    return post(name, data).then(function () { if (done) say(done); return refresh() }).catch(function (e) {
      if (e.status === 401) return signIn()
      if (problem) problem.textContent = e.message; else say(e.message)
    }).then(function () { buttons.forEach(function (b) { b.disabled = false }) })
  }
  function refresh () {
    return get('state').then(function (s) {
      if (s.mustChange) return choosePassword()
      state = s
      state.until = Date.now() + s.codeSeconds * 1000
      arrived()
      draw()
      look()
    })
  }
  function start () {
    refresh().catch(function (e) {
      if (e.status === 401) return signIn()
      root.textContent = ''
      root.appendChild(el('div', { class: 'door' }, [mark(), head("Can't reach the computer", e.message), button('Try again', start, 'main')]))
    })
  }

  // ---- Sign-in
  function door (children, submit) {
    state = null
    var form = el('form', { class: 'door', onsubmit: function (e) { e.preventDefault(); submit(form) } }, [mark()].concat(children))
    root.textContent = ''
    root.appendChild(form)
    var empty = form.querySelector('input:not([value])')
    if (empty) empty.focus()
  }
  function enter (form, name, data) {
    var problem = form.querySelector('.error')
    var b = form.querySelector('button')
    b.disabled = true
    problem.textContent = ''
    post(name, data).then(refresh).catch(function (e) { if (e.status === 401) signIn(); else { problem.textContent = e.message; b.disabled = false } })
  }
  function signIn () {
    door([
      head('Admin', 'Keys, folders and devices for Den.'),
      field('User name', { name: 'user', value: 'admin', autocomplete: 'username', autocapitalize: 'none' }),
      field('Password', { name: 'pass', type: 'password', autocomplete: 'current-password' }),
      el('p', { class: 'error', role: 'alert' }), button('Sign in', null, 'main'),
      el('p', { class: 'muted' }, ['First time here? The user name and password are both ', el('b', { text: 'admin' }), '.'])
    ], function (f) { enter(f, 'login', { user: f.user.value, password: f.pass.value }) })
    root.querySelector('[name=pass]').focus()
  }
  function choosePassword () {
    door([
      head('Choose a new password', 'Anyone on your home network can open this page, and everyone knows admin. You can add keys once it is changed.'),
      el('input', { name: 'user', value: 'admin', autocomplete: 'username', hidden: '' }),
      field('New password', { name: 'fresh', type: 'password', autocomplete: 'new-password' }),
      field('Type it again', { name: 'again', type: 'password', autocomplete: 'new-password' }),
      el('p', { class: 'error', role: 'alert' }), button('Save and continue', null, 'main'),
      el('p', { class: 'muted', text: 'At least 8 characters. If you forget it, start the server with --reset-password on the computer.' })
    ], function (f) {
      if (f.fresh.value !== f.again.value) { f.querySelector('.error').textContent = "The two passwords aren't the same."; return }
      enter(f, 'password', { new: f.fresh.value })
    })
    root.querySelector('[name=fresh]').focus()
  }

  // ---- What is in the folders
  function groups () {
    var by = {}
    state.items.forEach(function (file) {
      var name = Names.parse(file.path)
      var id = file.match || name.imdb || [name.kind, Names.key(name.title), name.year || ''].join('|')
      var t = by[id] || (by[id] = { id: id, name: name, files: [], chosen: !!file.match })
      t.files.push(file)
    })
    return Object.keys(by).map(function (id) { return by[id] }).sort(function (a, b) { return a.name.title.localeCompare(b.name.title) })
  }
  /** Requests whose title is in a folder by now leave the list. */
  function arrived () {
    var have = groups()
    var ids = state.requests.filter(function (r) {
      return have.some(function (t) {
        return t.id === r.id || (t.name.kind === r.kind && Names.key(t.name.title) === Names.key(r.name) && (!t.name.year || !r.year || t.name.year === r.year))
      })
    }).map(function (r) { return r.id })
    if (!ids.length) return
    state.requests = state.requests.filter(function (r) { return ids.indexOf(r.id) < 0 })
    post('request-remove', { ids: ids }).catch(function () { /* still hidden; tried again next time */ })
  }
  function unmatched () { return groups().filter(function (t) { return known[t.id] === false }) }
  function json (url) { return fetch(url, { referrerPolicy: 'no-referrer' }).then(function (r) { if (!r.ok) throw new Error(); return r.json() }) }
  function find (kind, words) {
    return json(CATALOG + '/catalog/' + kind + '/top/search=' + encodeURIComponent(words) + '.json').then(function (b) { return (b.metas || []).filter(function (m) { return /^tt\d{7,10}$/.test(m.id) }) })
  }
  /** Asks the catalog once for each name, as the apps do, to see which have no match. */
  var looking = false
  function look () {
    var waiting = groups().filter(function (t) { return known[t.id] === undefined })
    if (looking || !waiting.length) return
    looking = true
    function next () {
      var t = waiting.shift()
      if (!t) return Promise.resolve()
      var asked = t.chosen || t.name.imdb
        ? json(CATALOG + '/meta/' + t.name.kind + '/' + t.id + '.json').then(function (b) { return (b.meta && b.meta.name) || true })
        : find(t.name.kind, t.name.title).then(function (found) { return !!Names.pick(t.name, found) })
      return asked.then(function (is) { known[t.id] = is }, function () { /* offline: asked again next time */ }).then(next)
    }
    Promise.all([next(), next(), next(), next()]).then(function () {
      looking = false
      store('adminKnown', known)
      if (state && !busy()) draw()
    })
  }

  // ---- Pages
  function busy () {
    if (document.querySelector('.sheet')) return true
    return Array.prototype.some.call(root.querySelectorAll('main input:not([type=checkbox])'), function (i) { return i === document.activeElement || i.value !== i.defaultValue }) ||
      Array.prototype.some.call(root.querySelectorAll('main option'), function (o) { return o.selected !== o.defaultSelected })
  }
  function route () {
    var r = location.hash.slice(2)
    return PAGES.some(function (p) { return p[0] === r }) ? r : 'overview'
  }
  function draw () {
    if (!state) return
    var page = route()
    var focus = document.activeElement && document.activeElement.getAttribute('data-keep')
    document.title = PAGES.filter(function (p) { return p[0] === page })[0][1] + ' - Den admin'
    root.textContent = ''
    root.appendChild(el('div', { class: 'shell' }, [
      el('div', { class: 'side' }, [
        mark('Admin for ' + state.name),
        el('nav', { 'aria-label': 'Admin' }, PAGES.map(function (p) {
          var a = el('a', { href: '#/' + p[0], 'data-keep': p[0] }, [icon(p[0]), p[1]])
          if (p[0] === page) a.setAttribute('aria-current', 'page')
          return a
        })),
        el('button', { type: 'button', class: 'out', onclick: function () { post('logout').catch(function () {}).then(signIn) } }, [icon('out'), 'Sign out'])
      ]),
      el('main', { tabindex: '-1' }, pages[page]())
    ]))
    if (focus) root.querySelector('[data-keep="' + focus + '"]').focus()
    tick()
  }
  function codeBox () {
    return el('div', { class: 'box row' }, [
      el('div', { class: 'grow' }, [el('h2', { text: 'Add a device' }), el('p', { class: 'muted', text: 'In Den on the device, pick ' + state.name + ' and type this code. Without the app, open http://' + state.address + ':' + state.port + ' in its browser.' })]),
      el('div', { class: 'code' }, [el('b', { text: state.code.slice(0, 3) + ' ' + state.code.slice(3) }), el('small', { class: 'left' })])
    ])
  }
  function tick () {
    var left = root.querySelector('.left')
    if (!left || !state) return
    var seconds = Math.max(0, Math.round((state.until - Date.now()) / 1000))
    left.textContent = 'New code in ' + (seconds > 90 ? Math.round(seconds / 60) + ' minutes' : plural(seconds, 'second'))
    if (!seconds && !busy()) { state.until = Date.now() + 5000; refresh().catch(function () {}) }
  }
  function table (label, columns, rows) {
    return el('table', { 'aria-label': label }, [
      el('thead', {}, [el('tr', {}, columns.map(function (c) { return el('th', { scope: 'col', text: c }) }))]),
      el('tbody', {}, rows.map(function (cells) {
        return el('tr', {}, cells.map(function (c, i) { return el(i ? 'td' : 'th', i ? {} : { scope: 'row' }, [c]) }))
      }))
    ])
  }
  function ago (seconds) {
    if (!seconds) return 'Not yet'
    var day = new Date(seconds * 1000)
    var now = new Date(state.now * 1000)
    var days = Math.round((new Date(now.getFullYear(), now.getMonth(), now.getDate()) - new Date(day.getFullYear(), day.getMonth(), day.getDate())) / 864e5)
    if (days < 1) return 'Today, ' + day.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' })
    return days === 1 ? 'Yesterday' : day.toLocaleDateString([], { day: 'numeric', month: 'long' })
  }

  var pages = {
    overview: function () {
      var all = groups()
      var movies = all.filter(function (t) { return t.name.kind === 'movie' })
      var shows = all.filter(function (t) { return t.name.kind === 'series' })
      var episodes = shows.reduce(function (n, t) { return n + t.files.length }, 0)
      var fresh = state.items.filter(function (f) { return state.now - f.modified < 86400 }).length
      var watching = state.devices.filter(function (d) { return d.watching }).length
      var lost = unmatched()
      var needs = []
      function need (title, text, label, to) { needs.push(el('div', { class: 'row item' }, [two(title, text), button(label, function () { unfolded = unfolded || to === 'library'; location.hash = '#/' + to })])) }
      state.folders.forEach(function (f) { if (!f.found) need("A folder can't be found", f.path, 'See folders', 'library') })
      if (!state.folders.length) need('No folder is shared', 'Choose the folder your videos are in.', 'Add a folder', 'library')
      if (!state.keys.tmdb) need('TMDB has no key', 'Den works without one; a free key adds cast, Trending and more titles.', 'Add a key', 'keys')
      Object.keys(state.keys).forEach(function (k) { if (state.keys[k].refused) need(service(k) + ' refused its key', 'What it does in the apps stops until the key is replaced.', 'Replace the key', account(k) ? 'library' : 'keys') })
      var failed = state.requests.filter(function (r) { return r.state === 'failed' }).length
      if (state.worker && failed) need(plural(failed, 'request') + ' failed', "They couldn't be added to your folder.", 'See requests', 'requests')
      if (!state.worker && state.requests.length) need(plural(state.requests.length, 'title was', 'titles were') + ' requested', "Someone tried to play what isn't in your folder.", 'See requests', 'requests')
      if (lost.length) need(plural(lost.length, 'title has no match', 'titles have no match'), 'They play, but have no poster or description.', 'Match them', 'library')
      function stat (n, what, more) { return el('div', {}, [el('b', { text: String(n) }), what, el('small', { text: more })]) }
      return [
        head('Everything is running', 'The server is sharing ' + plural(state.folders.length, 'folder') + ' with ' + plural(state.devices.length, 'device') + '.'),
        el('div', { class: 'stats' }, [
          stat(movies.length, movies.length === 1 ? 'movie' : 'movies', plural(fresh, 'video') + ' added in the last day'),
          stat(shows.length, shows.length === 1 ? 'show' : 'shows', plural(episodes, 'episode')),
          stat(state.devices.length, state.devices.length === 1 ? 'device' : 'devices', watching ? watching + ' watching now' : 'None watching now')
        ]),
        codeBox(),
        needs.length ? el('div', { class: 'box' }, [el('h2', { text: 'Needs you' })].concat(needs)) : null
      ]
    },

    library: function () {
      var lost = unmatched()
      var chosen = groups().filter(function (t) { return t.chosen })
      var checked = state.checked === null ? 'Not yet' : state.checked < 60 ? 'Just now' : plural(Math.round(state.checked / 60), 'minute') + ' ago'
      var yours = [
        state.folders.length ? table('Shared folders', ['Folder', 'Videos', 'Last checked', ''], state.folders.map(function (f) {
          return [two(f.path.split(/[\\/]/).filter(Boolean).pop() || f.path, f.path), f.found ? plural(f.videos, 'video') : "Can't be found", checked, button('Stop sharing', function () {
            var b = this
            sure('Stop sharing this folder?', 'Its videos leave every device. Nothing in the folder changes.', 'Stop sharing', function () { act(b, 'folder-remove', { path: f.path }, 'The folder is no longer shared.') })
          }, 'line')]
        })) : el('p', { class: 'muted', text: 'No folder is shared.' }),
        el('div', { class: 'row' }, [button('Add a folder', browse, 'main'), button('Look for new videos', function () { known = {}; act(this, 'rescan', {}, 'The folders were read again.') })]),
        state.worker ? storeCard() : null,
        state.worker ? wantedCard() : null,
        lost.length ? el('div', { class: 'group' }, [el('h2', { text: 'No match yet' }), table('Videos with no match', ['File', 'Read as', ''], lost.map(function (t) {
          var file = t.files[0].path.split('/').pop()
          return [t.files.length > 1 ? two(file, 'and ' + plural(t.files.length - 1, 'more file')) : file, t.name.title + (t.name.year ? ', ' + t.name.year : '') + (t.name.kind === 'series' ? ' (show)' : ''), button('Choose a title', function () { choose(t) })]
        }))]) : null,
        chosen.length ? el('div', { class: 'group' }, [el('h2', { text: 'Titles you chose' }), table('Titles you chose', ['File', 'Title', ''], chosen.map(function (t) {
          return [t.files[0].path.split('/').pop(), t.files[0].matchName || t.id, button('Undo', function () { act(this, 'match', { ids: t.files.map(function (f) { return f.id }), imdb: null }, 'The file is matched by its name again.') }, 'line')]
        }))]) : null
      ]
      var folded = el('details', { class: 'folded', ontoggle: function () { unfolded = this.open } }, [
        el('summary', { class: 'box row' }, [
          el('div', { class: 'grow' }, [el('h2', { text: state.worker ? 'Your folder and movie store' : 'Your folder' }), el('p', { class: 'muted', text: 'Still used for your own videos, and by Den in a browser.' })])
        ])
      ].concat(yours))
      folded.open = unfolded
      return [
        head('Library', 'Where every device plays from, and the folders' + (state.worker ? ' and movie store' : '') + ' behind it.'),
        playFrom()
      ].concat(state.source === 'local' ? yours : [folded])
    },

    requests: function () {
      return [
        head('Requests', "Titles someone tried to play that aren't in your folder. " + (state.finds ? 'Den looks for each one on this computer and its drives, and copies it in.' : state.worker ? 'Your script runs for each one.' : 'Add the file yourself.') + ' Once the file is in your folder, the request clears and the app that asked says it is ready.'),
        state.requests.length ? table('Requested titles', state.worker ? ['Title', 'Asked by', 'When', 'State', ''] : ['Title', 'Asked by', 'When', ''], state.requests.map(function (r) {
          var how = { waiting: ['Waiting', ''], working: ['Working', ''], done: [state.finds ? 'Copied in' : 'Script finished', ' ok'], failed: ['Failed', ' warn'], missing: ['Not here yet', ''], choose: ['Waiting for a choice', ' warn'] }[r.state]
          var remove = button('Remove', function () { act(this, 'request-remove', { ids: [r.id] }, r.name + ' was removed from the list.') }, 'line')
          var again = (r.state === 'failed' || r.state === 'done' || r.state === 'missing' || r.state === 'choose') && button(r.state === 'missing' || r.state === 'choose' ? 'Look again' : 'Try again', function () { act(this, 'request-retry', { id: r.id }, r.name + ' is waiting to run again.') }, 'line')
          var row = [two(r.name, (r.year ? r.year + ', ' : '') + (r.kind === 'series' ? 'Show' : 'Movie')), r.by.join(', '), ago(r.at)]
          if (!state.worker) return row.concat(remove)
          return row.concat(el('div', {}, [el('span', { class: 'state' + how[1], text: how[0] + (r.progress === undefined ? '' : ' ' + r.progress + '%') }), r.note && el('small', { text: ' ' + r.note })]), el('div', { class: 'row' }, [again, remove]))
        })) : el('p', { class: 'muted', text: 'Nothing is requested.' })
      ]
    },

    keys: function () {
      return [
        head('API keys', 'Add each key once, here. The apps ask this computer, so no key is stored on a phone, tablet or TV.'),
        el('div', { class: 'keys' }, [
          keyCard('tmdb', 'TMDB', 'Cast, Trending, Top rated, more titles and better matches. Optional: posters and details work without it.', 'The API Key or the API Read Access Token from themoviedb.org/settings/api.'),
          keyCard('opensubtitles', 'OpenSubtitles', 'Subtitles for videos that have none beside them. Optional.', 'From opensubtitles.com/consumers. With your login too, you can download more each day.')
        ])
      ]
    },

    devices: function () {
      return [
        head('Devices', 'Everything that can watch from this computer.'),
        codeBox(),
        state.devices.length ? table('Paired devices', ['Device', 'App', 'Last used', ''], state.devices.map(function (d) {
          return [d.watching ? two(d.name, 'Watching now') : d.name, d.app || 'Not known', d.watching ? 'Now' : ago(d.last), button('Remove', function () {
            var b = this
            sure('Remove ' + d.name + '?', 'It stops playing from here, and has to be paired again with a new code.', 'Remove', function () { act(b, 'device-remove', { id: d.id }, d.name + ' was removed.') })
          }, 'line')]
        })) : el('p', { class: 'muted', text: 'No device is paired yet.' }),
        el('p', { class: 'muted', text: 'A removed device has to be paired again with a new code.' })
      ]
    },

    logs: function () {
      var box = el('div', { class: 'log', role: 'log', 'aria-label': 'Log', tabindex: '0' })
      showLog(box)
      return [
        head('Logs', 'What this computer is doing for each request, as it happens. It starts empty when you restart the server.'),
        box
      ]
    },

    server: function () {
      function toggle (key, title, text) {
        return el('label', { class: 'switch' }, [el('span', {}, [title, el('small', { text: text })]), el('input', { type: 'checkbox', checked: state[key], onchange: function () {
          var data = {}
          data[key] = this.checked
          post('settings', data).then(function () { state[key] = data[key]; say('Saved.') }).catch(function (e) { say(e.message); draw() })
        } })])
      }
      return [
        head('Server', 'How this computer appears, and who can manage it.'),
        el('form', { class: 'box', onsubmit: function (e) {
          e.preventDefault()
          var port = Number(this.port.value)
          act(this, 'settings', { name: this.called.value, port: port }, port === state.port ? 'Saved.' : 'Saved. The new port is used after you restart the server.')
        } }, [
          el('h2', { text: 'Name and address' }),
          el('div', { class: 'row ends' }, [field('Name shown in the apps', { name: 'called', value: state.name, maxlength: '60' }), el('label', {}, ['Port', el('input', { name: 'port', value: String(state.nextPort), inputmode: 'numeric' })]), button('Save', null, 'main')]),
          state.nextPort !== state.port ? el('p', { class: 'muted', text: 'Port ' + state.nextPort + ' is used after you restart the server. Until then it stays ' + state.port + '.' }) : null,
          el('p', { class: 'error', role: 'alert' })
        ]),
        state.canStayAwake ? el('div', { class: 'box' }, [
          el('h2', { text: 'This computer' }),
          toggle('awake', 'Keep this computer awake', 'It can sleep again when you stop the server.')
        ]) : null,
        el('form', { class: 'box', onsubmit: function (e) { e.preventDefault(); act(this, 'password', { current: this.current.value, new: this.fresh.value }, 'The password was changed. Other browsers were signed out.') } }, [
          el('h2', { text: 'Admin password' }),
          el('input', { name: 'user', value: 'admin', autocomplete: 'username', hidden: '' }),
          el('div', { class: 'row ends' }, [field('Current password', { name: 'current', type: 'password', autocomplete: 'current-password' }), field('New password', { name: 'fresh', type: 'password', autocomplete: 'new-password' }), button('Change password')]),
          el('p', { class: 'error', role: 'alert' })
        ])
      ]
    }
  }

  function service (id) { return { tmdb: 'TMDB', torbox: 'TorBox', real_debrid: 'Real-Debrid', all_debrid: 'AllDebrid', opensubtitles: 'OpenSubtitles' }[id] }
  function account (id) { return ACCOUNTS.some(function (a) { return a[0] === id }) }
  var replacing = {}
  var unfolded = false  // The folder's part of Library, while an online account is in use.
  function playFrom () {
    var local = state.source === 'local'
    return el('div', { class: 'group' }, [
      el('div', {}, [el('h2', { text: 'Play from' }), el('p', { class: 'muted', text: 'One choice for every device. You can switch back at any time; keys stay saved.' })]),
      el('div', { class: 'keys' }, [
        el('div', { class: 'box' }, [
          el('div', { class: 'row' }, [
            el('div', { class: 'grow' }, [el('h2', { text: 'My folder' }), el('p', { class: 'muted', text: "Only the videos on this computer. Playing a title you don't have adds it to Requests." })]),
            local ? el('span', { class: 'state ok', text: 'In use' }) : button('Use my folder', function () { act(this, 'source', { source: 'local' }, 'Every device now plays from your folder.') }, 'main')
          ])
        ])
      ].concat(ACCOUNTS.map(function (a) {
        return keyCard(a[0], a[1], 'Any title, through your ' + a[1] + ' account. Videos in your folder still play from this computer.', a[2])
      }))),
      el('p', { class: 'muted', text: 'Apps change the next time they check this computer. Den in a browser always plays from your folder.' })
    ])
  }

  function storeCard () {
    var list = state.providers.list
    if (!list.some(function (s) { return s.name === state.provider })) list = list.concat({ name: state.provider, image: null, missing: true })
    return el('div', { class: 'box' }, [
      el('h2', { text: 'Movie store' }),
      el('p', { class: 'muted', text: "Where Den gets a title that isn't on this computer. Choose one." }),
      el('div', { class: 'stores' }, list.map(function (s) {
        var used = s.name === state.provider
        var words = s.name.replace(/[_-]+/g, ' ').trim()
        var title = words.charAt(0).toUpperCase() + words.slice(1)
        return el('button', { type: 'button', class: 'store', 'aria-pressed': String(used), onclick: function () {
          if (!used) act(this, 'provider', { name: s.name }, 'Den gets titles from ' + title + ' now.')
        } }, [
          el('span', { class: 'art' }, [s.image === null ? icon('library') : el('img', { alt: '', src: '/admin/api/provider-image?name=' + encodeURIComponent(s.name) + '&v=' + s.image })]),
          el('span', { text: title }),
          s.missing ? el('span', { class: 'state warn', text: 'File is missing' }) : used ? el('span', { class: 'state ok', text: 'In use' }) : null
        ])
      })),
      el('p', { class: 'muted', text: 'Your own stores go in ' + state.providers.folder + ' on this computer. Default finds nothing: copy its folder there to write one, and add an image.png for its picture.' })
    ])
  }
  function wantedCard () {
    var want = state.want
    function size (label, name, empty) {
      return field(label, { name: name, value: want[name] === null ? '' : String(want[name]), inputmode: 'decimal', autocomplete: 'off', placeholder: empty })
    }
    return el('form', { class: 'box', onsubmit: function (e) {
      e.preventDefault()
      var f = this
      var sizes = ['from', 'to', 'most'].map(function (n) { var typed = f.querySelector('[name=' + n + ']').value.trim().replace(',', '.'); return typed ? Number(typed) : null })
      var given = sizes.filter(function (n) { return n !== null })
      if (given.some(function (n, i) { return !(n >= 0.01 && n <= 1000) || (i && n < given[i - 1]) })) {
        f.querySelector('.error').textContent = 'Use sizes from 0.01 to 1000 GB, each no smaller than the one before.'
        return
      }
      act(f, 'want', { format: f.querySelector('select').value || null, from: sizes[0], to: sizes[1], most: sizes[2], atOnce: Number(f.querySelector('[name=atOnce]').value) }, 'Saved.')
    } }, [
      el('h2', { text: 'Downloads' }),
      el('p', { class: 'muted', text: 'Format and size are for each movie or episode from your movie store. Leave a size empty for no limit.' }),
      el('div', { class: 'row ends' }, [
        el('label', { class: 'grow' }, ['Preferred format', el('select', {}, [''].concat(state.providers.formats).map(function (f) {
          var o = el('option', { value: f, text: f ? f.toUpperCase() : 'Any' })
          o.defaultSelected = f === (want.format || '')
          return o
        }))]),
        size('Preferred size from (GB)', 'from', 'Any'), size('Preferred size to (GB)', 'to', 'Any'), size('Maximum size (GB)', 'most', 'No maximum'),
        el('label', { class: 'grow' }, ['Requests at once', el('select', { name: 'atOnce' }, [1, 2, 3, 4, 5, 6, 7, 8, 9, 10].map(function (n) {
          var o = el('option', { value: String(n), text: String(n) })
          o.defaultSelected = n === state.atOnce
          return o
        }))]), button('Save', null, 'main')
      ]),
      el('p', { class: 'muted', text: "More at once shares your connection and disk between them. Den never saves a file over the maximum. If the store can't decide between several, Den asks whoever wanted the title." }),
      el('p', { class: 'error', role: 'alert' })
    ])
  }
  function keyCard (id, name, what, where) {
    var now = state.keys[id]
    var online = account(id)
    var used = online && state.source === id
    var editing = (now && now.refused) || replacing[id] || (!now && !online)
    var status = !now ? [online ? 'No key' : 'Not set', ''] : now.refused ? ['Key refused', ' warn'] : used ? ['In use', ' ok'] : online ? ['Ready', ''] : ['Saved', ' ok']
    var top = el('div', { class: 'row' }, [
      el('div', { class: 'grow' }, [el('h2', { text: name }), el('p', { class: 'muted', text: what })]),
      el('span', { class: 'state' + status[1], text: status[0] })
    ])
    var remove = now ? button('Remove', function () {
      var b = this
      sure('Remove the ' + service(id) + ' key?', used ? 'Every device goes back to playing from your folder.' : online ? 'You can add it again later.' : 'What it does stops on every device.', 'Remove', function () { replacing[id] = false; act(b, 'key-remove', { service: id }, 'The key was removed.') })
    }, 'line') : null
    if (!editing && !now) {
      top.appendChild(button('Add a key', function () { replacing[id] = true; draw(); root.querySelector('[name=key]').focus() }))
      return el('div', { class: 'box' }, [top])
    }
    if (!editing) {
      return el('div', { class: 'box' }, [top, el('div', { class: 'row ends' }, [
        el('p', { class: 'muted grow', text: 'Saved ' + ago(now.saved).replace('Today', 'today').replace('Yesterday', 'yesterday') + (now.login ? ', with your login' : '') + '. It is never shown again.' }),
        online && !used ? button('Use ' + name, function () { act(this, 'source', { source: id }, 'Every device now plays from ' + name + '.') }, 'main') : null,
        button('Replace', function () { replacing[id] = true; draw() }), remove
      ])])
    }
    var secret = { type: 'password', autocomplete: 'off', spellcheck: 'false' }
    return el('form', { class: 'box', onsubmit: function (e) {
      e.preventDefault()
      var f = this
      var data = { service: id, key: f.key.value.trim(), use: online && !now }
      if (f.login) { data.user = f.login.value.trim(); data.password = f.pass.value }
      act(f, 'key-save', data, name + ' took the key. ' + (data.use ? 'Every device now plays from it.' : 'Saved.')).then(function () {
        if (f.querySelector('.error').textContent === '') { replacing[id] = false; if (state) draw() }
      })
    } }, [
      top,
      el('div', { class: 'row ends' }, [
        field('API key', Object.assign({ name: 'key' }, secret)),
        id === 'opensubtitles' ? field('User name (optional)', { name: 'login', autocomplete: 'off', autocapitalize: 'none' }) : null,
        id === 'opensubtitles' ? field('Password (optional)', Object.assign({ name: 'pass' }, secret)) : null,
        button(online && !now ? 'Check and use' : 'Check and save', null, 'main'),
        replacing[id] ? button('Cancel', function () { replacing[id] = false; draw() }, 'line') : remove
      ]),
      where ? el('small', { text: where }) : null,
      el('p', { class: 'error', role: 'alert' })
    ])
  }

  // ---- Sheets
  function sheet (title, children) {
    var before = document.activeElement
    function close () { shade.remove(); document.removeEventListener('keydown', keys); if (before && before.isConnected) before.focus() }
    function keys (e) {
      if (e.key === 'Escape') return close()
      if (e.key !== 'Tab') return
      var all = box.querySelectorAll('button:not(:disabled), input')
      var edge = e.shiftKey ? all[0] : all[all.length - 1]
      if (document.activeElement === edge) { e.preventDefault(); all[e.shiftKey ? all.length - 1 : 0].focus() }
    }
    var box = el('div', { class: 'sheet', role: 'dialog', 'aria-modal': 'true', 'aria-label': title }, [el('h2', { text: title })].concat(children(close)))
    var shade = el('div', { class: 'shade', onclick: function (e) { if (e.target === shade) close() } }, [box])
    document.addEventListener('keydown', keys)
    document.body.appendChild(shade)
    ;(box.querySelector('input') || box.querySelector('button')).focus()
  }
  function sure (title, text, label, yes) {
    sheet(title, function (close) {
      return [el('p', { class: 'muted', text: text }), el('div', { class: 'row end' }, [button('Cancel', close, 'line'), button(label, function () { close(); yes() }, 'main')])]
    })
  }
  function browse () {
    var at = ''
    sheet('Add a folder', function (close) {
      var where = el('p', { class: 'muted' })
      var list = el('div', { class: 'list' })
      var problem = el('p', { class: 'error', role: 'alert' })
      var add = button('Share this folder', function () {
        add.disabled = true
        post('folder-add', { path: at }).then(function () { close(); say('The folder is shared.'); return refresh() }).catch(function (e) { problem.textContent = e.message; add.disabled = false })
      }, 'main')
      function open (path) {
        problem.textContent = ''
        get('browse?path=' + encodeURIComponent(path)).then(function (b) {
          at = b.path
          where.textContent = b.path
          problem.textContent = b.error || ''
          add.disabled = !!b.error
          list.textContent = ''
          list.scrollTop = 0
          if (b.parent) list.appendChild(el('button', { type: 'button', class: 'pick', text: 'Up one folder', onclick: function () { open(b.parent) } }))
          b.folders.forEach(function (name) {
            list.appendChild(el('button', { type: 'button', class: 'pick', onclick: function () { open(b.path.replace(/[\\/]$/, '') + (b.path.indexOf('\\') > 0 ? '\\' : '/') + name) } }, [icon('library'), name]))
          })
          if (!b.folders.length && !b.error) list.appendChild(el('p', { class: 'muted', text: 'No folders inside this one.' }))
        }).catch(function (e) { problem.textContent = e.message })
      }
      open('')
      return [where, list, problem, el('div', { class: 'row end' }, [button('Cancel', close, 'line'), add])]
    })
  }
  function choose (t) {
    sheet('Choose a title for ' + t.files[0].path.split('/').pop(), function (close) {
      var words = el('input', { type: 'search', value: t.name.title })
      var list = el('div', { class: 'list' })
      var turn = 0
      function search () {
        var mine = ++turn
        if (!words.value.trim()) return
        find(t.name.kind, words.value.trim()).then(function (found) {
          if (mine !== turn) return
          list.textContent = ''
          if (!found.length) list.appendChild(el('p', { class: 'muted', text: 'Nothing found. Try fewer words.' }))
          found.slice(0, 20).forEach(function (m) {
            var art = typeof m.poster === 'string' && m.poster.slice(0, 8) === 'https://' ? m.poster : null
            list.appendChild(el('button', { type: 'button', class: 'pick', onclick: function () {
              post('match', { ids: t.files.map(function (f) { return f.id }), imdb: m.id, name: m.name, year: parseInt(m.releaseInfo, 10) || null }).then(function () {
                known[m.id] = m.name
                store('adminKnown', known)
                close()
                say('Matched to ' + m.name + '.')
                return refresh()
              }).catch(function (e) { say(e.message) })
            } }, [art ? el('img', { src: art, alt: '', loading: 'lazy' }) : null, el('span', {}, [m.name, el('small', { text: m.releaseInfo || '' })])]))
          })
        }).catch(function () { if (mine === turn) list.textContent = "The catalog isn't answering. Check this device's internet connection." })
      }
      var wait
      words.addEventListener('input', function () { clearTimeout(wait); wait = setTimeout(search, 350) })
      search()
      return [el('label', {}, [t.name.kind === 'series' ? 'Search shows' : 'Search movies', words]), list, el('div', { class: 'row end' }, [button('Cancel', close, 'line')])]
    })
  }

  addEventListener('hashchange', function () {
    replacing = {}
    draw()
    scrollTo(0, 0)
    var main = root.querySelector('main')
    if (main) main.focus()
  })
  function showLog (box) {
    return get('log').then(function (r) {
      var follow = !box.firstChild || box.scrollHeight - box.scrollTop - box.clientHeight < 40
      box.textContent = ''
      r.lines.forEach(function (l) {
        box.appendChild(el('p', { class: l.kind }, [el('time', { text: new Date(l.at * 1000).toLocaleTimeString([], { hour12: false }) }), el('span', {}, [l.title ? el('b', { text: l.title }) : null, l.text])]))
      })
      if (!r.lines.length) box.appendChild(el('p', { text: 'Nothing has happened yet.' }))
      if (follow) box.scrollTop = box.scrollHeight
    }).catch(function (e) { if (e.status === 401) signIn(); else say(e.message) })
  }
  setInterval(function () {
    var box = state && !document.hidden && route() === 'logs' && root.querySelector('.log')
    if (box) showLog(box)
  }, 2000)
  setInterval(tick, 1000)
  setInterval(function () {
    if (!state || document.hidden || busy() || (route() !== 'overview' && route() !== 'devices')) return
    refresh().catch(function (e) { if (e.status === 401) signIn() })
  }, 10000)
  start()
})()
