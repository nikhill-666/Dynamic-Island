.pragma library

// Deterministic technical readouts for the two MU/TH/UR terminal windows.
// Left side: atmospheric telemetry that drifts slowly with the line number.
// Right side: the MU/TH/UR boot sequence, timestamped per line and looped.

function pad(value, width) {
  var s = String(Math.round(value))
  while (s.length < width) s = " " + s
  return s
}

function fixed(value, width, decimals) {
  var s = Number(value).toFixed(decimals)
  while (s.length < width) s = " " + s
  return s
}

function signed(value, width, decimals) {
  var s = Number(value).toFixed(decimals)
  if (Number(value) >= 0) s = "+" + s
  while (s.length < width) s = " " + s
  return s
}

function atmosLine(i) {
  var t = i * 0.173 + 0.4
  var baro = 1013.24 + 2.4 * Math.sin(t * 0.37) + 0.55 * Math.sin(t * 1.7)
  var trend = -0.31 + 0.22 * Math.sin(t * 0.53 + 1.1)
  var temp = 6.2 + 1.15 * Math.sin(t * 0.41 + 0.3)
  var dew = temp - 2.1 + 0.35 * Math.sin(t * 0.77)
  var rh = 84.3 + 3.6 * Math.sin(t * 0.29 + 2.0)
  var vapour = 0.82 + 0.05 * Math.sin(t * 0.44)
  var windDir = 214.6 + 12.0 * Math.sin(t * 0.19)
  var windSpd = 12.4 + 2.3 * Math.sin(t * 0.63)
  var gust = windSpd + 6.8 + 1.5 * Math.sin(t * 0.91)
  var o2 = 20.94 + 0.01 * Math.sin(t * 0.21)
  var n2 = 78.08 + 0.02 * Math.sin(t * 0.17 + 0.8)
  var ar = 0.93
  var co2 = 421.6 + 5.2 * Math.sin(t * 0.13 + 0.4)
  var ch4 = 1.92 + 0.06 * Math.sin(t * 0.23 + 1.7)
  var pm25 = 4.2 + 1.1 * Math.sin(t * 0.31 + 0.9)
  var pm10 = 7.8 + 1.4 * Math.sin(t * 0.27 + 1.4)
  var uv = 0.3 + 0.18 * Math.sin(t * 0.18 + 2.3)
  var solar = 18.4 + 4.8 * Math.sin(t * 0.22 + 0.6)
  var vis = 16.2 + 1.8 * Math.sin(t * 0.15)
  var cloud = 640 + 55 * Math.sin(t * 0.25 + 0.2)
  var refl = 12 + 3 * Math.sin(t * 0.33 + 1.1)
  var precip = Math.max(0, 0.3 + 0.8 * Math.sin(t * 0.47 + 2.6))
  var ion = 612 + 38 * Math.sin(t * 0.39)
  var cond = 18 + 4 * Math.sin(t * 0.28 + 0.5)
  var ozone = 28.4 + 2.7 * Math.sin(t * 0.16 + 1.3)
  var no2 = 11.2 + 1.5 * Math.sin(t * 0.24 + 2.2)
  var theta = 289.4 + 1.2 * Math.sin(t * 0.2 + 0.7)
  var lcl = 420 + 35 * Math.sin(t * 0.26 + 1.9)
  var shear = 6 + 1.2 * Math.sin(t * 0.35)
  var cape = 18 + 6 * Math.sin(t * 0.3 + 0.5)

  switch (i % 16) {
    case 0: return "ATMOS // SECTOR 07 // LIVE"
    case 1: return "BARO " + fixed(baro, 7, 2) + " hPa  d" + fixed(trend, 5, 2) + "/h"
    case 2: return "TEMP " + fixed(temp, 4, 1) + "C  DEW " + fixed(dew, 4, 1) + "C d" + fixed(temp - dew, 4, 1)
    case 3: return "RH " + fixed(rh, 5, 1) + "%  VAPOUR " + fixed(vapour, 4, 2) + " kPa"
    case 4: return "WIND " + fixed(windDir, 5, 1) + "/" + fixed(windSpd, 4, 1) + " km/h G" + fixed(gust, 4, 1)
    case 5: return "O2 " + fixed(o2, 5, 2) + "  N2 " + fixed(n2, 5, 2) + "  AR " + fixed(ar, 4, 2)
    case 6: return "CO2 " + fixed(co2, 5, 1) + "ppm  CH4 " + fixed(ch4, 4, 2) + "ppm"
    case 7: return "PM2.5 " + fixed(pm25, 4, 1) + "  PM10 " + fixed(pm10, 4, 1) + " ug/m3"
    case 8: return "UV " + fixed(uv, 4, 2) + "  SOLAR " + fixed(solar, 5, 1) + " W/m2"
    case 9: return "VIS " + fixed(vis, 4, 1) + "km  CLOUD BASE " + pad(cloud, 4) + "m"
    case 10: return "REFL " + pad(refl, 3) + "dBZ  PRECIP " + fixed(precip, 4, 1) + "mm/h"
    case 11: return "ION " + pad(ion, 4) + "/cm3  COND " + pad(cond, 3) + " pS/m"
    case 12: return "OZONE " + fixed(ozone, 4, 1) + "ppb  NO2 " + fixed(no2, 4, 1) + "ppb"
    case 13: return "THETA-E " + fixed(theta, 5, 1) + "K  LCL " + pad(lcl, 3) + "m"
    case 14: return "SHEAR " + pad(shear, 2) + "kt  CAPE " + pad(cape, 2) + " J/kg"
    default: return "STATUS NOMINAL // LINK LOCK"
  }
}

var BOOT = [
  "BOOT SEQ // INTERFACE 801",
  "POST ................. OK",
  "CORE MEMORY 64K ...... OK",
  "MOUNT /etc/muthur ..... OK",
  "interface.conf ....... OK",
  "directive.801 ........ OK",
  "SCIENCE OVERRIDE ..... OK",
  "NAV SUBSYS .......... HOLD",
  "LIFE SUPPORT ........ LINK",
  "HYPERSLEEP 7/7 ....... OK",
  "AIRLOCK ............. LOCK",
  "CAMERA BUS 12/12 ...... ON",
  "SENSOR SWEEP ....... ACTIVE",
  "CREW 07+01 .......... OK",
  "DIRECTOR OVERRIDE ... WAIT",
  "INTERFACE 801 ....... READY",
  "AWAITING CREW INPUT"
]

function bootLine(i) {
  var t = (i * 0.073 + 0.042) % 9999.99
  var whole = Math.floor(t)
  var frac = Math.floor((t - whole) * 100)
  var stamp = "[" + pad(whole, 4).replace(/ /g, "0") + "." + ("0" + frac).slice(-2) + "] "
  return stamp + BOOT[((i % BOOT.length) + BOOT.length) % BOOT.length]
}
