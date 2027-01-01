import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import qs.Commons
import "MediaModel.js" as MediaModel

// Live MPRIS state for the island: selects the active player the same way the
// stock omarchy.media service does, exposes transport controls, and runs a
// small cava process while music is playing for the clock-side visualizer.
Item {
  id: root

  property bool active: true
  property bool cavaEnabled: true
  property int cavaBarCount: 5
  property int cavaBandCount: 32
  property var cavaBars: []
  property var cavaMiniBars: []
  property string preferredPlayerKey: ""
  property var playerStartedAt: ({})
  property int playSerial: 0
  readonly property string wallpaperSourceLink: (Quickshell.env("HOME") || "")
    + "/.cache/current_wallpaper_source"
  property string wallpaperTitle: ""

  readonly property var players: Mpris.players ? Mpris.players.values : []
  readonly property var nodes: Pipewire.nodes ? Pipewire.nodes.values : []
  readonly property var links: Pipewire.links ? Pipewire.links.values : []
  readonly property var playbackStreams: {
    var list = []
    for (var i = 0; i < nodes.length; i++) {
      var n = nodes[i]
      if (n && n.isStream && isPlaybackStream(n) && n.audio
          && !MediaModel.streamIsIgnored(n, root.wallpaperTitle)) list.push(n)
    }
    return list
  }
  // These signatures make the stream bindings depend on link states and node
  // properties. JavaScript library reads do not register QML dependencies, so
  // without them a paused mpv stream never notices its links turning Active
  // and a new file's title never refreshes.
  readonly property string linkSignature: {
    var parts = []
    for (var i = 0; i < links.length; i++) {
      var link = links[i]
      if (link) parts.push(String(link.id) + ":" + String(link.state))
    }
    return parts.join("|")
  }
  readonly property string streamSignature: {
    var parts = []
    for (var i = 0; i < playbackStreams.length; i++) {
      var node = playbackStreams[i]
      if (!node) continue
      var props = node.properties || ({})
      parts.push(String(node.id) + ":" + String(props["media.name"] || "") + ":" + String(props["application.name"] || ""))
    }
    return parts.join("|")
  }
  // A PipeWire playback stream with no MPRIS player behind it, such as
  // CINEMA's embedded mpv, so its cava and media chip work like any player.
  readonly property var activeStream: {
    if (linkSignature === null || streamSignature === null) return null
    return MediaModel.selectPlaybackStream(playbackStreams, players, links, Number(PwLinkState.Active))
  }
  readonly property bool streamPlaying: {
    if (linkSignature === null) return false
    return MediaModel.streamHasActiveLink(activeStream, links, Number(PwLinkState.Active))
  }
  readonly property bool mprisPlaying: !!activePlayer && activePlayer.isPlaying === true
  readonly property bool streamMode: activeStream !== null && !mprisPlaying
  readonly property var sourcePlayers: orderedSourcePlayers()
  readonly property var activePlayer: selectActivePlayer()

  readonly property bool hasMedia: streamMode
    ? (title !== "" || identity !== "")
    : (activePlayer !== null && !!(activePlayer.trackTitle || activePlayer.trackArtist))

  // Whether the current media is music (for the right-bar music panel/vinyl)
  // rather than a movie/TV/video stream. Stream-only playback (CINEMA, mpv,
  // NFL/States embedded players) and known video MPRIS players are excluded.
  function isVideoApp(player) {
    if (!player) return false
    var entry = String(player.desktopEntry || "").toLowerCase()
    var ident = String(player.identity || "").toLowerCase()
    var videoApps = [
      "mpv", "vlc", "celluloid", "totem", "kodi", "plex", "jellyfin",
      "cinema", "nfl", "states", "haruna", "smplayer", "qmplay2"
    ]
    for (var i = 0; i < videoApps.length; i++) {
      var app = videoApps[i]
      if (entry === app || entry.indexOf(app) !== -1
          || ident === app || ident.indexOf(app) !== -1) return true
    }
    return false
  }
  readonly property bool isMusic: {
    if (!hasMedia) return false
    if (streamMode || activePlayer === null) return false
    var _entry = activePlayer.desktopEntry
    var _ident = activePlayer.identity
    return !isVideoApp(activePlayer)
  }
  // CINEMA embeds libmpv, which publishes no MPRIS player: only a PipeWire
  // stream named mpv. It writes its playback status to a small JSON file and
  // takes transport/seek over the nik.cinema IPC, so the island can show and
  // control a running film instead of leaving the pause button disabled.
  readonly property string cinemaStatusPath: (Quickshell.env("XDG_STATE_HOME")
    || (Quickshell.env("HOME") + "/.local/state")) + "/cinema-app/now-playing.json"
  readonly property string cinemaAppPath: (Quickshell.env("HOME") || "")
    + "/Work/cinema-app/cinema-app.qml"
  property var cinemaStatus: null

  readonly property bool cinemaAvailable: {
    var _links = linkSignature
    var _streams = streamSignature
    if (!root.streamMode || !root.activeStream) return false
    if (!MediaModel.streamIsMpv(root.activeStream)) return false
    var st = root.cinemaStatus
    if (!st || st.active !== true) return false
    // CINEMA refreshes this stamp every second; a stale file is a dead app.
    // Older builds wrote no stamp, so only reject one that has gone stale.
    var stamp = Number(st.at)
    if (st.at !== undefined && isFinite(stamp) && Date.now() / 1000 - stamp > 5)
      return false
    return true
  }
  readonly property real cinemaPosition: {
    var st = root.cinemaStatus
    var p = Number(st && st.position)
    return isFinite(p) && p > 0 ? p : 0
  }
  readonly property real cinemaLength: {
    var st = root.cinemaStatus
    var n = Number(st && st.duration)
    return isFinite(n) && n > 0 ? n : 0
  }
  readonly property bool cinemaPlaying: root.cinemaAvailable
    && !!(root.cinemaStatus && root.cinemaStatus.playing === true)

  FileView {
    id: cinemaStatusFile
    path: root.cinemaStatusPath
    printErrors: false
    onLoaded: {
      var o = null
      try { o = JSON.parse(String(text() || "")) } catch (e) { o = null }
      root.cinemaStatus = o && typeof o === "object" ? o : null
    }
    onLoadFailed: root.cinemaStatus = null
  }

  // The shell runs with QS_DISABLE_FILE_WATCHER=1, so FileView's watchChanges
  // never fires here. Poll the tiny status file instead while an mpv stream is
  // present so pause/seek/progress follow CINEMA live.
  Timer {
    id: cinemaStatusPoll
    interval: 500
    repeat: true
    running: root.streamMode && root.activeStream !== null
    onRunningChanged: if (running) cinemaStatusFile.reload()
    onTriggered: cinemaStatusFile.reload()
  }

  function cinemaCall(method, arg) {
    var cmd = ["qs", "ipc", "-n", "-p", root.cinemaAppPath, "call", "nik.cinema", String(method)]
    if (arg !== undefined && arg !== null && String(arg) !== "") cmd.push(String(arg))
    Quickshell.execDetached(cmd)
    return true
  }

  readonly property bool isPlaying: streamMode
    ? (cinemaAvailable ? cinemaPlaying : streamPlaying)
    : (!!activePlayer && activePlayer.isPlaying === true)
  readonly property string title: {
    if (streamSignature === null) return ""
    if (streamMode) {
      if (cinemaAvailable && cinemaStatus && cinemaStatus.title)
        return String(cinemaStatus.title)
      return MediaModel.streamTitle(activeStream)
    }
    return activePlayer ? (activePlayer.trackTitle || "") : ""
  }
  readonly property string artist: streamMode
    ? ""
    : (activePlayer ? (activePlayer.trackArtist || "") : "")
  readonly property string album: streamMode
    ? ""
    : (activePlayer && activePlayer.trackAlbum ? activePlayer.trackAlbum : "")
  readonly property string artUrl: streamMode
    ? ""
    : (activePlayer && activePlayer.trackArtUrl ? activePlayer.trackArtUrl : "")
  readonly property string identity: {
    if (streamSignature === null) return ""
    if (streamMode) {
      if (cinemaAvailable) return "CINEMA"
      return MediaModel.streamAppName(activeStream) || "MEDIA"
    }
    return activePlayer ? (activePlayer.identity || activePlayer.desktopEntry || "") : ""
  }

  readonly property bool canGoNext: !streamMode && !!activePlayer && activePlayer.canGoNext === true
  readonly property bool canGoPrevious: !streamMode && !!activePlayer && activePlayer.canGoPrevious === true
  readonly property bool canTogglePlaying: streamMode
    ? cinemaAvailable
    : (!!activePlayer && (activePlayer.canTogglePlaying === true
      || activePlayer.canPlay === true || activePlayer.canPause === true))
  readonly property bool canSeek: streamMode
    ? (cinemaAvailable && cinemaLength > 0)
    : (!streamMode && !!activePlayer && activePlayer.canSeek === true)
  readonly property bool positionSupported: streamMode
    ? cinemaAvailable
    : (!streamMode && !!activePlayer && activePlayer.positionSupported === true)
  readonly property real position: {
    if (streamMode) return cinemaAvailable ? cinemaPosition : 0
    if (!activePlayer || !positionSupported) return 0
    var p = Number(activePlayer.position)
    return isFinite(p) && p > 0 ? p : 0
  }
  readonly property real length: {
    if (streamMode) return cinemaAvailable ? cinemaLength : 0
    if (!activePlayer || !activePlayer.lengthSupported) return 0
    var n = Number(activePlayer.length)
    return isFinite(n) && n > 0 ? n : 0
  }
  readonly property bool cavaActive: root.active && root.cavaEnabled && root.isPlaying

  readonly property string cavaConfigPath: decodeURIComponent(
    Qt.resolvedUrl("cava.conf").toString().replace(/^file:\/\//, ""))

  function isProxyPlayer(player) { return MediaModel.isProxyPlayer(player) }
  function hasMetadata(player) { return MediaModel.hasMetadata(player) }
  function hasTrackMetadata(player) { return MediaModel.hasTrackMetadata(player) }
  function playerCanControl(player) { return MediaModel.playerCanControl(player) }
  function canHandleAction(player, action) { return MediaModel.canHandleAction(player, action) }
  function nodeProps(node) { return MediaModel.nodeProps(node) }
  function isPlaybackStream(node) { return MediaModel.isPlaybackStream(node) }
  function rawStreamLabel(node) { return MediaModel.rawStreamLabel(node) }
  function playerAppLabel(player) { return MediaModel.playerAppLabel(player) }
  function playerKey(player) { return MediaModel.playerKey(player) }
  function labelFor(player) { return MediaModel.labelFor(player) }
  function hasShownTrack(player) { return MediaModel.hasShownTrack(player) }
  function playerHasPlaybackStream(player) {
    return MediaModel.playerHasPlaybackStream(player, playbackStreams)
  }

  function playerForKey(key) {
    if (!key) return null
    for (var i = 0; i < players.length; i++) {
      var p = players[i]
      if (playerKey(p) === key) return p
    }
    return null
  }

  function playerOrder(player, fallback) {
    var key = playerKey(player)
    var value = key ? playerStartedAt[key] : undefined
    return value === undefined ? fallback : value
  }

  function syncPlayingOrder() {
    var next = {}
    var alive = {}
    var serial = playSerial
    for (var i = 0; i < players.length; i++) {
      var p = players[i]
      var key = playerKey(p)
      if (!key) continue
      alive[key] = true
      if (!p.isPlaying) continue
      if (playerStartedAt[key] === undefined) {
        serial += 1
        next[key] = serial
      } else {
        next[key] = playerStartedAt[key]
      }
    }
    if (preferredPlayerKey && !alive[preferredPlayerKey]) preferredPlayerKey = ""
    playSerial = serial
    playerStartedAt = next
  }

  function orderedSourcePlayers() {
    var list = []
    for (var i = 0; i < players.length; i++) {
      var p = players[i]
      if (hasMetadata(p)) list.push(p)
    }
    list.sort(function(a, b) {
      if (!!a.isPlaying !== !!b.isPlaying) return a.isPlaying ? -1 : 1
      if (isProxyPlayer(a) !== isProxyPlayer(b)) return isProxyPlayer(a) ? 1 : -1
      if (a.isPlaying && b.isPlaying) {
        var delta = playerOrder(a, 1000) - playerOrder(b, 1000)
        if (delta !== 0) return delta
      }
      return labelFor(a).localeCompare(labelFor(b))
    })
    return list
  }

  function oldestPlayingPlayer(requirePlaybackStream) {
    var oldest = null
    var oldestOrder = 0
    var playingProxy = null
    var proxyOrder = 0
    for (var i = 0; i < players.length; i++) {
      var p = players[i]
      if (!p) continue
      var proxyPlayer = isProxyPlayer(p)
      if (p.isPlaying) {
        if (requirePlaybackStream && !playerHasPlaybackStream(p)) continue
        var order = playerOrder(p, i + 1000)
        if (!proxyPlayer && (!oldest || order < oldestOrder)) {
          oldest = p
          oldestOrder = order
        } else if (proxyPlayer && (!playingProxy || order < proxyOrder)) {
          playingProxy = p
          proxyOrder = order
        }
      }
    }
    return oldest || playingProxy || null
  }

  function selectActivePlayer() {
    var preferred = null
    for (var i = 0; i < players.length; i++) {
      var p = players[i]
      if (p && preferredPlayerKey && playerKey(p) === preferredPlayerKey && hasMetadata(p))
        preferred = p
    }
    if (preferred && preferred.isPlaying) return preferred
    return oldestPlayingPlayer(true) || oldestPlayingPlayer(false)
      || MediaModel.idlePlayer(players, preferred, playerHasPlaybackStream)
  }

  function playerForAction(action) {
    if (root.streamMode) return null
    if (action === "pause" || action === "playPause") {
      var oldest = oldestPlayingPlayer(true) || oldestPlayingPlayer(false)
      if (oldest) return oldest
    }
    if (canHandleAction(activePlayer, action)) return activePlayer
    var list = sourcePlayers
    for (var i = 0; i < list.length; i++) {
      if (canHandleAction(list[i], action)) return list[i]
    }
    return activePlayer
  }

  function runAction(action) {
    if (root.streamMode) {
      if (!root.cinemaAvailable) return false
      if (action === "playPause") return root.cinemaCall("playPause")
      if (action === "play") return root.cinemaCall("play")
      if (action === "pause") return root.cinemaCall("pause")
      return false
    }
    var player = playerForAction(action)
    if (!player) return false
    var handled = false
    if (action === "next") {
      if (player.canGoNext) { player.next(); handled = true }
    } else if (action === "previous") {
      if (player.canGoPrevious) { player.previous(); handled = true }
    } else if (action === "play") {
      if (player.canPlay) { player.play(); handled = true }
      else if (player.canTogglePlaying && !player.isPlaying) { player.togglePlaying(); handled = true }
    } else if (action === "pause") {
      if (player.canPause) { player.pause(); handled = true }
      else if (player.canTogglePlaying && player.isPlaying) { player.togglePlaying(); handled = true }
    } else if (action === "playPause") {
      if (player.isPlaying && player.canPause) { player.pause(); handled = true }
      else if (!player.isPlaying && player.canPlay) { player.play(); handled = true }
      else if (player.canTogglePlaying) { player.togglePlaying(); handled = true }
    }
    if (handled) preferredPlayerKey = playerKey(player)
    return handled
  }

  function next() { return runAction("next") }
  function previous() { return runAction("previous") }
  function playPause() { return runAction("playPause") }

  function selectPlayer(key) {
    var player = playerForKey(key)
    if (!player || !hasMetadata(player)) return false
    preferredPlayerKey = playerKey(player)
    return true
  }

  function seekTo(seconds) {
    var target = Number(seconds)
    if (!isFinite(target)) return false
    if (root.streamMode) {
      if (!root.cinemaAvailable) return false
      var streamMax = cinemaLength > 0 ? cinemaLength : target
      target = Math.max(0, Math.min(streamMax, target))
      return root.cinemaCall("seek", Math.round(target))
    }
    var p = activePlayer
    if (!p || !p.canSeek || !p.positionSupported) return false
    var max = length > 0 ? length : target
    target = Math.max(0, Math.min(max, target))
    p.position = target
    return true
  }

  // ---- cava visualizer ---------------------------------------------------
  function miniBarsFrom(bands) {
    var out = []
    var total = bands.length
    var count = root.cavaBarCount
    for (var b = 0; b < count; b++) {
      var start = Math.floor(b * total / count)
      var end = Math.max(start + 1, Math.floor((b + 1) * total / count))
      var peak = 0
      for (var i = start; i < end && i < total; i++) {
        if (bands[i] > peak) peak = bands[i]
      }
      out.push(peak)
    }
    return out
  }

  onCavaActiveChanged: {
    if (root.cavaActive) {
      cavaRestartTimer.restart()
    } else {
      cavaProcess.running = false
      root.cavaBars = []
      root.cavaMiniBars = []
    }
  }

  Timer {
    id: cavaRestartTimer
    interval: 180
    repeat: false
    onTriggered: if (root.cavaActive && !cavaProcess.running) cavaProcess.running = true
  }

  // Track the active wallpaper source so its mpv video-wallpaper stream can be
  // kept out of playbackStreams and never compete with real media.
  Process {
    id: wallpaperTitleProc
    command: ["sh", "-c",
      'while :; do readlink -f "$1" 2>/dev/null || true; sleep 1; done',
      "sh", root.wallpaperSourceLink]
    running: root.active
    stdout: SplitParser {
      onRead: data => {
        var path = String(data || "").trim()
        if (path === "") return
        var base = path.split("/").pop().replace(/\.[^.]+$/, "")
        root.wallpaperTitle = base.toLowerCase()
      }
    }
  }

  Process {
    id: cavaProcess
    running: false
    command: ["bash", "-c", 'exec cava -p "$1" 2>/dev/null', "cava", root.cavaConfigPath]
    stdout: SplitParser {
      onRead: function(line) {
        var t = String(line || "").trim()
        if (t === "") return
        if (t.endsWith(";")) t = t.slice(0, -1)
        var parts = t.split(";")
        if (parts.length !== root.cavaBandCount) return
        var values = []
        for (var i = 0; i < parts.length; i++)
          values.push(parseInt(parts[i], 10) || 0)
        root.cavaBars = values
        root.cavaMiniBars = root.miniBarsFrom(values)
      }
    }
    onExited: function() {
      if (root.cavaActive) cavaRestartTimer.restart()
    }
  }

  // Tracking binds the stream nodes' properties (application.name, media.name)
  // and link states; without it those read as empty and links as state -1.
  PwObjectTracker { objects: root.playbackStreams.concat(root.links) }

  Component.onCompleted: {
    root.syncPlayingOrder()
    // The stream may already be playing when the plugin loads (shell reload,
    // or CINEMA left running across a restart), so start cava here too.
    if (root.cavaActive) cavaRestartTimer.restart()
  }
  onPlayersChanged: root.syncPlayingOrder()

  Instantiator {
    model: root.players
    delegate: Connections {
      required property var modelData
      target: modelData
      function onIsPlayingChanged() { root.syncPlayingOrder() }
    }
  }
}
