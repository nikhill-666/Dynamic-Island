// Run with: node --test test/
// PowerModel.js is the built-in omarchy.power model, kept under a second name
// so the Battery Insights Model.js could own the `Model.js` path the charts
// import. Evaluated in a vm context like model.test.mjs does.
process.env.TZ = "UTC"

import { test } from "node:test"
import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import vm from "node:vm"

const source = readFileSync(new URL("../PowerModel.js", import.meta.url), "utf8")
const PowerModel = vm.createContext({})
vm.runInContext(source, PowerModel)

test("selectProfileIndex clamps at both ends", () => {
  const profiles = ["power-saver", "balanced", "performance"]
  assert.equal(PowerModel.selectProfileIndex(1, 1, profiles), 2)
  assert.equal(PowerModel.selectProfileIndex(2, 1, profiles), 2)
  assert.equal(PowerModel.selectProfileIndex(0, -1, profiles), 0)
  assert.equal(PowerModel.selectProfileIndex(0, 5, []), 0)
})

test("parseKeyValue reads tab-separated rows", () => {
  const parsed = PowerModel.parseKeyValue("percentage\t87\nsize\t52.1 Wh\n\n")
  // Field-by-field: objects made in the vm realm are not reference-equal to
  // literals in this realm, so deepStrictEqual would reject them.
  assert.equal(Object.keys(parsed).sort().join(","), "percentage,size")
  assert.equal(parsed.percentage, "87")
  assert.equal(parsed.size, "52.1 Wh")
})

test("parseProfiles marks the active profile", () => {
  const parsed = PowerModel.parseProfiles("power-saver\t0\nbalanced\t1\nperformance\t0\n", 1)
  assert.equal(parsed.profiles.join(","), "power-saver,balanced,performance")
  assert.equal(parsed.activeProfile, "balanced")
  assert.equal(parsed.profileIndex, 1)
})

test("profileIcon maps the known profiles", () => {
  assert.equal(PowerModel.profileIcon("power-saver"), "󰌪")
  assert.equal(PowerModel.profileIcon("balanced"), "󰊚")
  assert.equal(PowerModel.profileIcon("performance"), "󰓅")
})

test("batteryFraction clamps to 0..1 and tolerates an absent device", () => {
  assert.equal(PowerModel.batteryFraction({ isPresent: true, percentage: 0.5 }), 0.5)
  assert.equal(PowerModel.batteryFraction({ isPresent: true, percentage: 2 }), 1)
  assert.equal(PowerModel.batteryFraction({ isPresent: false, percentage: 0.5 }), 0)
  assert.equal(PowerModel.batteryFraction(null), 0)
})

test("batteryIcon and modeLabel track state", () => {
  const states = { Charging: 1, Discharging: 2, FullyCharged: 3, PendingCharge: 4 }
  const device = { isPresent: true, percentage: 0.5, state: 2, changeRate: 10, timeToFull: 0 }
  assert.equal(PowerModel.modeLabel(device, true, states), "On battery")
  assert.equal(PowerModel.batteryIcon(device, true, states), "󰁿")
  assert.equal(PowerModel.modeLabel(device, false, states), "Charging")
})

test("chargeThresholdActive detects a held charge limit", () => {
  const states = { Charging: 1, Discharging: 2, FullyCharged: 3, PendingCharge: 4 }
  const holding = { isPresent: true, percentage: 0.8, state: 4 }
  assert.equal(PowerModel.chargeThresholdActive(holding, false, states), true)
})
