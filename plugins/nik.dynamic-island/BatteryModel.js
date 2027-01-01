function clampIndex(index, length) {
  if (length <= 0) return 0
  return Math.max(0, Math.min(length - 1, index))
}

function selectProfileIndex(index, delta, profiles) {
  var values = Array.isArray(profiles) ? profiles : []
  if (values.length === 0) return 0
  return clampIndex(index + delta, values.length)
}

function parseKeyValue(raw) {
  var next = {}
  var lines = String(raw || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    var idx = lines[i].indexOf("\t")
    if (idx <= 0) continue
    next[lines[i].substring(0, idx)] = lines[i].substring(idx + 1).trim()
  }
  return next
}

function parseProfiles(raw, previousIndex) {
  var lines = String(raw || "").split("\n")
  var list = []
  var active = ""
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i].trim()
    if (!line) continue
    var parts = line.split("\t")
    list.push(parts[0])
    if (parts[1] === "1") active = parts[0]
  }
  return {
    profiles: list,
    activeProfile: active,
    profileIndex: clampIndex(previousIndex || 0, list.length)
  }
}

function profileIcon(name) {
  if (name === "power-saver") return "󰌪"
  if (name === "balanced") return "󰊚"
  if (name === "performance") return "󰓅"
  return "󰂄"
}

function batteryFraction(device) {
  return device && device.isPresent ? Math.max(0, Math.min(1, device.percentage)) : 0
}

function chargeThresholdActive(device, onBattery, states) {
  var d = device || {}
  var s = states || {}
  if (!(d && d.isPresent && !onBattery)) return false

  var fraction = batteryFraction(d)
  if (d.state === s.Discharging) return false
  if (d.state === s.PendingCharge) return true
  if (d.state === s.FullyCharged && fraction < 0.99) return true
  if (d.state !== s.Charging || fraction >= 0.99) return false

  return Number(d.changeRate || 0) <= 0.2 || Number(d.timeToFull || 0) >= 8 * 60 * 60
}

function batteryIcon(device, onBattery, states) {
  var d = device || {}
  if (!d.isPresent) return ""

  var chargingIcons = ["󰢜", "󰂆", "󰂇", "󰂈", "󰢝", "󰂉", "󰢞", "󰂊", "󰂋", "󰂅"]
  var defaultIcons = ["󰁺", "󰁻", "󰁼", "󰁽", "󰁾", "󰁿", "󰂀", "󰂁", "󰂂", "󰁹"]
  var index = Math.max(0, Math.min(9, Math.floor(d.percentage * 10)))
  var threshold = chargeThresholdActive(d, onBattery, states)

  if (threshold) return defaultIcons[index]
  if (d.state === states.FullyCharged) return "󰂅"
  if (!onBattery) return chargingIcons[index]
  return defaultIcons[index]
}

function modeLabel(device, onBattery, states) {
  var d = device || {}
  if (!d.isPresent) return ""

  var percentage = d.isPresent ? d.percentage : 0
  if (chargeThresholdActive(d, onBattery, states)) return "Threshold"
  if (onBattery) return "On battery"
  if (!onBattery && percentage >= 1) return "Fully charged"
  return "Charging"
}

// Parse the kernel power_supply uevent for a battery (KEY=value lines) into
// the electrical figures the panel graphs: watts, volts, amps and watt-hours.
// Missing fields come back as -1 so the view can show "—" instead of zero.
function parsePowerSupplySys(raw) {
  var map = {}
  var lines = String(raw || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i].trim()
    if (!line) continue
    var idx = line.indexOf("=")
    if (idx <= 0) continue
    map[line.substring(0, idx)] = line.substring(idx + 1).trim()
  }
  function num(key) {
    var v = parseFloat(map[key])
    return isFinite(v) ? v : -1
  }
  function text(key) {
    return map[key] === undefined ? "" : String(map[key]).slice(0, 64)
  }

  var voltageMicro = num("POWER_SUPPLY_VOLTAGE_NOW")
  var powerMicro = num("POWER_SUPPLY_POWER_NOW")
  var currentMicro = num("POWER_SUPPLY_CURRENT_NOW")
  var energyNowMicro = num("POWER_SUPPLY_ENERGY_NOW")
  var energyFullMicro = num("POWER_SUPPLY_ENERGY_FULL")
  var energyDesignMicro = num("POWER_SUPPLY_ENERGY_FULL_DESIGN")

  var powerW = -1
  if (powerMicro >= 0) {
    powerW = Math.abs(powerMicro) / 1000000
  } else if (currentMicro >= 0 && voltageMicro > 0) {
    powerW = Math.abs(currentMicro * voltageMicro) / 1000000000000
  }

  var currentA = -1
  if (currentMicro >= 0) {
    currentA = Math.abs(currentMicro) / 1000000
  } else if (powerW >= 0 && voltageMicro > 0) {
    currentA = powerW / (voltageMicro / 1000000)
  }

  return {
    powerW: powerW,
    voltageV: voltageMicro > 0 ? voltageMicro / 1000000 : -1,
    currentA: currentA,
    energyNowWh: energyNowMicro >= 0 ? energyNowMicro / 1000000 : -1,
    energyFullWh: energyFullMicro >= 0 ? energyFullMicro / 1000000 : -1,
    energyDesignWh: energyDesignMicro >= 0 ? energyDesignMicro / 1000000 : -1,
    technology: text("POWER_SUPPLY_TECHNOLOGY"),
    model: text("POWER_SUPPLY_MODEL_NAME"),
    manufacturer: text("POWER_SUPPLY_MANUFACTURER")
  }
}

if (typeof module !== "undefined") {
  module.exports = {
    clampIndex: clampIndex,
    selectProfileIndex: selectProfileIndex,
    parseKeyValue: parseKeyValue,
    parseProfiles: parseProfiles,
    profileIcon: profileIcon,
    batteryFraction: batteryFraction,
    chargeThresholdActive: chargeThresholdActive,
    batteryIcon: batteryIcon,
    modeLabel: modeLabel,
    parsePowerSupplySys: parsePowerSupplySys
  }
}
