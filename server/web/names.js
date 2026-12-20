// The movie or episode a path names: the rules of FolderName.swift and FolderName.kt.
// No lookbehind and no newer syntax: iPadOS 15's Safari reads this.
(function (root) {
  'use strict'
  var IMDB = /\b(tt\d{7,})\b/
  var SEASON = /^(?:season|series|s)[ ._\-]*(\d{1,2})$|^specials$/i
  var EPISODES = [/(?:^|[ ._\-\[(])S(\d{1,2})[ ._\-]?E(\d{1,3})(?!\d)/i, /(?:^|[ ._\-\[(])(\d{1,2})x(\d{2,3})(?!\d)/i]
  var IN_SEASON = /^(?:episode|ep|e)?[ ._\-]*(\d{1,3})(?:[ ._\-]|$)/i
  var IMDB_TAG = /[\[{(]?(?:imdb(?:id)?[-=:])?tt\d{7,}[\]})]?/gi
  var TAGS = /[ ._\-\[(](?:2160p|1080[pi]|720p|576p|480p|4k|uhd|hdr(?:10)?|blu-?ray|b[dr]rip|web-?dl|web-?rip|hdtv|dvd-?rip|dvd|remux|x26[45]|h[ .]?26[45]|hevc|extended|unrated|remastered)(?=[ ._\-\])]|$)/i

  function clean (text) {
    var spaced = /\s/.test(text.trim()) ? text : text.replace(/\./g, ' ')
    return spaced.replace(/_/g, ' ').replace(/^\s*\[[^\]]*\]/, '').replace(/\s+/g, ' ').replace(/^[ \-–(\[{]+|[ \-–(\[{]+$/g, '')
  }

  function titled (text) {
    var name = text.replace(IMDB_TAG, ' ')
    // A year in brackets is always the year; else the last one that has a name before it.
    var m = /[(\[]((?:19|20)\d{2})[)\]]/.exec(name)
    if (m && clean(name.slice(0, m.index))) return { title: clean(name.slice(0, m.index)), year: +m[1] }
    var plain = /[ ._\-]((?:19|20)\d{2})(?=[ ._\-]|$)/g
    var last = null
    while ((m = plain.exec(name))) last = m
    if (last && clean(name.slice(0, last.index))) return { title: clean(name.slice(0, last.index)), year: +last[1] }
    var tag = TAGS.exec(name)
    return { title: clean(tag ? name.slice(0, tag.index) : name), year: null }
  }

  function parse (path) {
    var folders = path.split('/').filter(Boolean)
    var file = folders.pop() || path
    var stem = file.replace(/(.)\.[^.]*$/, '$1')
    var imdb = [stem].concat(folders.slice().reverse()).map(function (t) { return (IMDB.exec(t) || [])[1] }).filter(Boolean)[0] || null
    var named = folders.filter(function (f) { return !SEASON.test(f) }).pop()
    function made (t, season, episode) {
      return { kind: episode === undefined ? 'movie' : 'series', title: t.title || clean(stem), year: t.year, season: season, episode: episode, imdb: imdb }
    }
    for (var i = 0; i < EPISODES.length; i++) {
      var m = EPISODES[i].exec(stem)
      if (!m) continue
      var show = titled(stem.slice(0, m.index))
      if (!show.title && named) show = titled(named)
      return made(show, +m[1], +m[2])
    }
    var parent = folders[folders.length - 1]
    var season = parent && SEASON.exec(parent)
    var episode = IN_SEASON.exec(stem)
    if (season && named && episode) return made(titled(named), +(season[1] || 0), +episode[1])
    var own = titled(stem)
    // A folder with a year says more than a file without one.
    if (own.year === null && parent) {
      var folder = titled(parent)
      if (folder.year !== null && folder.title) return made(folder)
    }
    return made(own)
  }

  /** Case, accents, punctuation and "&" or "and" don't count. */
  function key (name) {
    return name.replace(/&/g, ' and ').normalize('NFKD').replace(/[\u0300-\u036f'’`]/g, '').toLowerCase().split(/[^\p{L}\p{N}]+/u).filter(Boolean).join(' ')
  }

  /** The one title these names can be, or null: never a guess. */
  function pick (name, found) {
    var wanted = key(name.title)
    if (!wanted) return null
    var same = found.filter(function (t) { return key(t.name || '') === wanted })
    function only (list) { return list.length === 1 ? list[0] : null }
    if (name.year === null) return only(same)
    function off (t) { return Math.abs((parseInt(t.releaseInfo, 10) || 0) - name.year) }
    var exact = same.filter(function (t) { return off(t) === 0 })
    return exact.length ? only(exact) : only(same.filter(function (t) { return off(t) <= 1 }))
  }

  var api = { parse: parse, key: key, pick: pick }
  if (typeof module !== 'undefined') module.exports = api
  else root.Names = api
})(this)
