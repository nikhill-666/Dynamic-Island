function isProxyPlayer(player) {
  var dbusName = String(player && player.dbusName || "").toLowerCase()
  var desktopEntry = String(player && player.desktopEntry || "").toLowerCase()
  return dbusName.indexOf("playerctld") !== -1 || desktopEntry === "playerctld"
}

function hasMetadata(player) {
  return !!(player && (player.trackTitle || player.trackArtist || player.identity || player.desktopEntry))
}

function hasTrackMetadata(player) {
  return !!(player && (player.trackTitle || player.trackArtist || player.trackAlbum || player.trackArtUrl))
}

// What the bar widget needs before it shows a player at all.
function hasShownTrack(player) {
  return !!(player && (player.trackTitle || player.trackArtist))
}

// A selection slot keeps its first player unless that one would hide the bar and this one would not.
function prefersShown(current, candidate) {
  return !current || (!hasShownTrack(current) && hasShownTrack(candidate))
}

// The player to show when nothing is playing. One the bar would hide, like an idle browser holding
// art-only metadata, loses to one it would show, unless it is the player the user last chose.
function idlePlayer(players, preferred, hasPlaybackStream) {
  var slots = {}
  for (var i = 0; i < players.length; i++) {
    var p = players[i]
    if (!p) continue

    var bucket = hasPlaybackStream(p) ? "stream"
      : hasTrackMetadata(p) ? "track"
      : playerCanControl(p) ? "controllable"
      : hasMetadata(p) ? "identity"
      : ""
    if (!bucket) continue

    var slot = bucket + (isProxyPlayer(p) ? "Proxy" : "Player")
    if (prefersShown(slots[slot], p)) slots[slot] = p
  }

  var streamPreferred = preferred && hasPlaybackStream(preferred) ? preferred : null
  var candidates = [streamPreferred, slots.streamPlayer, slots.streamProxy, preferred, slots.trackPlayer, slots.trackProxy, slots.controllablePlayer, slots.controllableProxy, slots.identityPlayer, slots.identityProxy]
  var fallback = null
  for (var j = 0; j < candidates.length; j++) {
    var candidate = candidates[j]
    if (!candidate) continue
    if (candidate === preferred || hasShownTrack(candidate)) return candidate
    if (!fallback) fallback = candidate
  }
  return fallback
}

function playerCanControl(player) {
  return !!(player && (player.canTogglePlaying || player.canPlay || player.canPause || player.canGoNext || player.canGoPrevious))
}

function canHandleAction(player, action) {
  if (!player) return false
  if (action === "next") return !!player.canGoNext
  if (action === "previous") return !!player.canGoPrevious
  if (action === "play") return !!(player.canPlay || player.canTogglePlaying)
  if (action === "pause") return !!(player.canPause || player.canTogglePlaying)
  if (action === "playPause") return !!(player.canTogglePlaying || player.canPlay || player.canPause)
  return false
}

function canCycleSource(player) {
  return !!(player && hasMetadata(player) && (player.isPlaying || player.canPlay))
}

function nodeProps(node) {
  return node && node.ready && node.properties ? node.properties : {}
}

function isPlaybackStream(node) {
  if (!node || !node.isStream) return false
  if (node.isSink === true) return true

  var mediaClass = String(node.type || "")
  return mediaClass.indexOf("Stream/Output/Audio") !== -1
    || mediaClass.indexOf("AudioOutStream") !== -1
    || mediaClass.indexOf("Output") !== -1
}

function streamLabelKey(label) {
  var key = String(label || "").toLowerCase()
  key = key.replace(/^pipewire alsa \[/, "")
  key = key.replace(/\]$/, "")
  key = key.replace(/^alsa playback \[/, "")
  key = key.replace(/[^a-z0-9]+/g, "")
  return key
}

function rawStreamLabel(node) {
  if (!node) return ""
  var p = nodeProps(node)
  return p["application.name"]
    || node.description
    || p["media.name"]
    || p["node.name"]
    || node.name
}

// An embedded-mpv playback stream (CINEMA and the video-player widget): its
// node is named mpv and it publishes no MPRIS player, so the island drives
// CINEMA through the app's own IPC rather than an MPRIS player method.
function streamIsMpv(node) {
  if (!node) return false
  var p = nodeProps(node)
  var label = String([
    p["application.name"] || "",
    p["media.name"] || "",
    node.name || "",
    node.description || ""
  ].join(" ")).toLowerCase()
  return label.indexOf("mpv") !== -1 || label.indexOf("cinema") !== -1
}

function playerAppLabel(player) {
  if (!player) return ""
  var dbus = String(player.dbusName || "")
  dbus = dbus.replace(/^org\.mpris\.MediaPlayer2\./, "")
  dbus = dbus.replace(/\.instance[0-9]+$/, "")
  return player.desktopEntry || player.identity || dbus
}

function playerHasPlaybackStream(player, playbackStreams) {
  var playerKey = streamLabelKey(playerAppLabel(player))
  if (!playerKey) return false

  var streams = Array.isArray(playbackStreams) ? playbackStreams : []
  for (var i = 0; i < streams.length; i++) {
    var streamKey = streamLabelKey(rawStreamLabel(streams[i]))
    if (!streamKey) continue
    if (streamKey === playerKey
        || streamKey.indexOf(playerKey) !== -1
        || playerKey.indexOf(streamKey) !== -1)
      return true
  }

  return false
}

function playerKey(player) {
  if (!player) return ""
  return String(player.dbusName || player.desktopEntry || player.identity || "")
}

function labelFor(player) {
  if (!player) return ""
  return player.trackTitle || player.identity || player.desktopEntry || ""
}

function osdMessage(player, fallback) {
  if (!player) return fallback
  var label = labelFor(player)
  if (label && player.trackArtist) return label + " - " + player.trackArtist
  return label || fallback
}

// Whether a skip has landed its player on a track other than the one in skip.message.
// Browsers clear a track's metadata for a moment mid-skip, so a blank title is not it yet.
// A browser also has one player for all its tabs, and reports another tab's paused media
// while the skipping tab stops, so a player that was playing must be playing again.
function skipLanded(skip, player) {
  if (!player || !player.trackTitle) return false
  if (skip.wasPlaying && !player.isPlaying) return false
  return osdMessage(player, "") !== skip.message
}

// What a volume key does to the output, by omarchy-audio-output-volume's rules:
// raise and lower step 5 and clamp to 0..100 (so a boosted sink drops to 100
// on raise), unmuting as they go; mute-toggle flips mute and keeps the volume.
function volumeKeyStep(action, percent, muted) {
  if (action === "raise") return { percent: Math.min(percent + 5, 100), muted: false }
  if (action === "lower") return { percent: Math.max(percent - 5, 0), muted: false }
  if (action === "mute-toggle") return { percent: percent, muted: !muted }
  return null
}

function volumeOsdIcon(percent, muted) {
  return muted || percent === 0 ? "volume-muted" : "volume-high"
}

// A playback stream that has no MPRIS player behind it (CINEMA and the
// video-player widget embed libmpv, which publishes only a PipeWire stream).
// Its node is playing while at least one of its links is Active; pausing an
// mpv stream leaves the node in place with its links Paused.
function streamAppName(node) {
  if (!node) return ""
  var p = nodeProps(node)
  return String(p["application.name"] || node.description || p["media.name"] || node.name || "").trim()
}

function streamTitle(node) {
  if (!node) return ""
  var p = nodeProps(node)
  var raw = String(p["media.name"] || node.description || node.name || "").trim()
  raw = raw.replace(/\s+-\s+mpv\s*$/i, "").trim()
  var cut = Math.max(raw.lastIndexOf("/"), raw.lastIndexOf("\\"))
  if (cut >= 0) raw = raw.slice(cut + 1)
  raw = raw.replace(/\.(mkv|mp4|m4v|webm|mov|avi|ts|m2ts|flac|mp3|ogg|opus|wav)$/i, "")
  return raw
}

function streamHasActiveLink(node, links, activeState) {
  if (!node) return false
  var values = links && typeof links.length === "number" ? links : []
  for (var i = 0; i < values.length; i++) {
    var link = values[i]
    if (!link) continue
    var src = link.source ? link.source.id : 0
    var dst = link.target ? link.target.id : 0
    if ((src === node.id || dst === node.id) && Number(link.state) === Number(activeState))
      return true
  }
  return false
}

function streamMatchesPlayer(node, player) {
  if (!node || !player) return false
  var label = streamLabelKey(rawStreamLabel(node))
  var playerLabel = streamLabelKey(playerAppLabel(player))
  if (!label || !playerLabel) return false
  return label === playerLabel
    || label.indexOf(playerLabel) !== -1
    || playerLabel.indexOf(label) !== -1
}

function streamIsMprisBacked(node, players) {
  var values = players && typeof players.length === "number" ? players : []
  for (var i = 0; i < values.length; i++)
    if (streamMatchesPlayer(node, values[i])) return true
  return false
}

// Background video wallpapers (mpv via owe), event sound players such as
// pw-play (MU/TH/UR cues) and the ticker's own audio are not user media.
function streamIsIgnored(node, wallpaperTitle) {
  if (!node) return true
  var p = nodeProps(node)
  var app = String(p["application.name"] || "").trim().toLowerCase()
  var role = String(p["media.role"] || "").trim().toLowerCase()
  if (role === "event" || app === "pw-play" || app.indexOf("pw-play") !== -1) return true
  var title = streamTitle(node).trim().toLowerCase()
  if (title.indexOf("avp-teletype") !== -1) return true
  var wall = String(wallpaperTitle || "").trim().toLowerCase()
  if (wall !== "" && title === wall && (app === "mpv" || app === "" || app === "media")) return true
  return false
}

function selectPlaybackStream(streams, players, links, activeState) {
  var values = streams && typeof streams.length === "number" ? streams : []
  var best = null
  var bestScore = -1
  for (var i = 0; i < values.length; i++) {
    var node = values[i]
    if (!node) continue
    var label = (String(node.name || "") + " " + String(node.description || "") + " " + streamAppName(node)).toLowerCase()
    if (label.indexOf("cava") !== -1) continue
    if (streamIsMprisBacked(node, players)) continue
    var active = streamHasActiveLink(node, links, activeState)
    var mpv = label.indexOf("mpv") !== -1
    var score = (active ? 2 : 0) + (mpv ? 1 : 0)
    if (score > bestScore) {
      best = node
      bestScore = score
    }
  }
  return best
}

if (typeof module !== "undefined") {
  module.exports = {
    isProxyPlayer: isProxyPlayer,
    hasMetadata: hasMetadata,
    hasTrackMetadata: hasTrackMetadata,
    hasShownTrack: hasShownTrack,
    idlePlayer: idlePlayer,
    playerCanControl: playerCanControl,
    canHandleAction: canHandleAction,
    canCycleSource: canCycleSource,
    nodeProps: nodeProps,
    isPlaybackStream: isPlaybackStream,
    streamLabelKey: streamLabelKey,
    rawStreamLabel: rawStreamLabel,
    streamIsMpv: streamIsMpv,
    playerAppLabel: playerAppLabel,
    playerHasPlaybackStream: playerHasPlaybackStream,
    streamAppName: streamAppName,
    streamTitle: streamTitle,
    streamHasActiveLink: streamHasActiveLink,
    streamMatchesPlayer: streamMatchesPlayer,
    streamIsMprisBacked: streamIsMprisBacked,
    streamIsIgnored: streamIsIgnored,
    selectPlaybackStream: selectPlaybackStream,
    playerKey: playerKey,
    labelFor: labelFor,
    osdMessage: osdMessage,
    skipLanded: skipLanded,
    volumeKeyStep: volumeKeyStep,
    volumeOsdIcon: volumeOsdIcon
  }
}
