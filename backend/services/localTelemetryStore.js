// services/localTelemetryStore.js
// In-memory + JSON-persisted live telemetry & fuel/carbon analytics store for ESP32 hardware feeds.
// Computes: Fuel Level (%, L), Fuel Consumed (L, ₹), Fuel Loss (Idle, Speeding, Theft),
// Avg Mileage (km/L), CO2 Emitted & Avoided, Carbon (C) Reduced, and Suspect Fuel Logs.

'use strict';

const fs = require('fs');
const path = require('path');
const { readFleetSettings } = require('./fleetSettingsStore');
const fuelPriceService = require('./fuelPrice');

const DATA_DIR = path.join(__dirname, '..', 'data');
const TELEMETRY_FILE = path.join(DATA_DIR, 'telemetry_live.json');
const FUEL_LOGS_FILE = path.join(DATA_DIR, 'fuel_logs.json');
const ALERTS_FILE = path.join(DATA_DIR, 'alerts.json');

const MAX_HISTORY = 30;
const ONLINE_WINDOW_MS = 60000;
const DEFAULT_TANK_CAPACITY_L = Number(process.env.DEFAULT_TANK_CAPACITY_L) || 100.0;
const DEFAULT_FUEL_PRICE_RS = Number(process.env.DEFAULT_FUEL_PRICE_RS) || fuelPriceService.getCachedPrice().diesel;
const DEFAULT_BASELINE_MILEAGE_KML = 4.0;
const CO2_KG_PER_LITER = 2.68;
const CARBON_FRACTION = 12.0 / 44.0;
const FUEL_NOISE_THRESHOLD_L = 0.25;
const FUEL_REFILL_THRESHOLD_L = 5.0;
const IDLE_GRACE_SECONDS = 180; // 3 minutes grace before idle loss accumulates

const devices = new Map();
let fuelLogs = [];

function ensureDataDir() {
  if (!fs.existsSync(DATA_DIR)) fs.mkdirSync(DATA_DIR, { recursive: true });
}

function haversineDistanceKm(lat1, lon1, lat2, lon2) {
  if (lat1 == null || lon1 == null || lat2 == null || lon2 == null) return 0;
  const R = 6371;
  const dLat = (lat2 - lat1) * Math.PI / 180;
  const dLon = (lon2 - lon1) * Math.PI / 180;
  const a = Math.sin(dLat / 2) * Math.sin(dLat / 2) +
            Math.cos(lat1 * Math.PI / 180) * Math.cos(lat2 * Math.PI / 180) *
            Math.sin(dLon / 2) * Math.sin(dLon / 2);
  const c = 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
  const dist = R * c;
  return Number.isFinite(dist) ? dist : 0;
}

function getEffectiveSettings() {
  const s = readFleetSettings() || {};
  const livePrice = fuelPriceService.getCachedPrice();
  const useCustom = s.useCustomFuelPrice === true && Number(s.fuelPricePerLiter) > 0;
  const dieselPrice = useCustom
    ? Number(s.fuelPricePerLiter)
    : Number(livePrice.diesel || (Number(s.fuelPricePerLiter) > 0 ? Number(s.fuelPricePerLiter) : DEFAULT_FUEL_PRICE_RS));
  const petrolPrice = Number(livePrice.petrol || 111.68);
  return {
    fuelPrice: dieselPrice,
    dieselPrice,
    petrolPrice,
    fuelPriceSource: useCustom ? 'settings' : (livePrice.source || 'fallback'),
    fuelPriceUpdated: livePrice.updated || null,
    speedLimitKmh: Number(s.speedThreshold) > 0 ? Number(s.speedThreshold) : 70,
    fuelDropThresholdL: Number(s.fuelDropThreshold) > 0 ? Number(s.fuelDropThreshold) : 2.0,
    baselineMileage: Number(s.mileageThreshold) > 0 ? Number(s.mileageThreshold) : DEFAULT_BASELINE_MILEAGE_KML,
    tankCapacityL: Number(s.tankCapacityL) > 0 ? Number(s.tankCapacityL) : DEFAULT_TANK_CAPACITY_L,
  };
}

function degradedMileageForSpeed(speed, baselineMileage) {
  if (speed >= 40 && speed < 60) return 4.38;
  if (speed < 70) return baselineMileage;
  if (speed < 80) return 3.15;
  if (speed < 90) return 2.98;
  if (speed < 100) return 2.80;
  if (speed < 110) return 2.63;
  if (speed < 120) return 2.45;
  return 2.28;
}

function loadFromDisk() {
  try {
    if (fs.existsSync(TELEMETRY_FILE)) {
      const raw = JSON.parse(fs.readFileSync(TELEMETRY_FILE, 'utf8') || '{}');
      for (const [id, state] of Object.entries(raw)) {
        if (state && typeof state === 'object') {
          devices.set(id, state);
        }
      }
    }
  } catch (e) {
    console.warn('[localTelemetryStore] Failed to load telemetry:', e.message);
  }

  try {
    if (fs.existsSync(FUEL_LOGS_FILE)) {
      const parsed = JSON.parse(fs.readFileSync(FUEL_LOGS_FILE, 'utf8') || '[]');
      if (Array.isArray(parsed)) fuelLogs = parsed;
    }
  } catch (e) {
    console.warn('[localTelemetryStore] Failed to load fuel logs:', e.message);
  }
}

function persistTelemetry() {
  try {
    ensureDataDir();
    const obj = {};
    for (const [id, state] of devices.entries()) {
      obj[id] = state;
    }
    fs.writeFileSync(TELEMETRY_FILE, JSON.stringify(obj, null, 2));
  } catch (e) {
    console.warn('[localTelemetryStore] Failed to persist telemetry:', e.message);
  }
}

function persistFuelLogs() {
  try {
    ensureDataDir();
    fs.writeFileSync(FUEL_LOGS_FILE, JSON.stringify(fuelLogs.slice(0, 200), null, 2));
  } catch (e) {
    console.warn('[localTelemetryStore] Failed to persist fuel logs:', e.message);
  }
}

function appendLocalAlert(alert) {
  try {
    ensureDataDir();
    let existing = [];
    if (fs.existsSync(ALERTS_FILE)) {
      const parsed = JSON.parse(fs.readFileSync(ALERTS_FILE, 'utf8') || '[]');
      if (Array.isArray(parsed)) existing = parsed;
    }
    existing.unshift({
      id: alert.id || `ALRT-${Date.now()}`,
      status: 'pending',
      detectedAt: new Date().toISOString(),
      ...alert,
    });
    fs.writeFileSync(ALERTS_FILE, JSON.stringify(existing.slice(0, 200), null, 2));
  } catch (e) {
    console.warn('[localTelemetryStore] Failed to append alert:', e.message);
  }
}

function readLocalAlerts() {
  try {
    if (!fs.existsSync(ALERTS_FILE)) return [];
    const parsed = JSON.parse(fs.readFileSync(ALERTS_FILE, 'utf8') || '[]');
    return Array.isArray(parsed) ? parsed : [];
  } catch (_) {
    return [];
  }
}

loadFromDisk();

function createInitialAnalytics(tankCapacityL, initialFuelPercent, initialFuelLiters) {
  return {
    tankCapacityL,
    baselineFuelLiters: initialFuelLiters,
    prevFuelLiters: initialFuelLiters,
    lastFuelPercent: initialFuelPercent,
    fuelLevelLiters: initialFuelLiters ?? 0,
    fuelConsumedL: 0,
    fuelCostRupees: 0,
    refillLiters: 0,
    refillCount: 0,
    idleSeconds: 0,
    movingSeconds: 0,
    idleLossLiters: 0,
    idleLossRupees: 0,
    speedingLossLiters: 0,
    speedingLossRupees: 0,
    speedingEvents: 0,
    theftLossLiters: 0,
    theftLossRupees: 0,
    theftEvents: 0,
    totalLossLiters: 0,
    totalLossRupees: 0,
    fuelSavedLiters: 0,
    verifiedSavingsRupees: 0,
    co2EmittedKg: 0,
    co2AvoidedKg: 0,
    carbonReducedKg: 0,
    avgMileageKmL: 0,
    currentMileageKmL: 0,
    suspectLogCount: 0,
  };
}

function recordFuelEvent({ deviceId, plate, station, liters, rate, isSuspect, suspectReason, odoKm }) {
  const safeLiters = Number(Number(liters || 0).toFixed(2));
  const fallbackRate = fuelPriceService.getCachedPrice().diesel || DEFAULT_FUEL_PRICE_RS;
  const safeRate = Number(Number(rate || fallbackRate).toFixed(2));
  const entry = {
    id: `FL-${Date.now()}-${Math.floor(Math.random() * 1000)}`,
    deviceId,
    vehicle: plate,
    driver: 'ESP32 Operator',
    station,
    liters: safeLiters,
    rate: safeRate,
    cost: Number((safeLiters * safeRate).toFixed(2)),
    odometer: Math.round(odoKm || 0),
    date: new Date().toISOString().slice(0, 10),
    timestamp: new Date().toISOString(),
    isSuspect: Boolean(isSuspect),
    is_suspect: Boolean(isSuspect),
    suspectReason: suspectReason || null,
    suspect_reason: suspectReason || null,
  };
  fuelLogs.unshift(entry);
  persistFuelLogs();
  return entry;
}

function recordPacket(packet) {
  const deviceId = String(packet.deviceId || '').trim();
  if (!deviceId) return null;

  const settings = getEffectiveSettings();
  const nowMs = Date.now();
  const nowIso = new Date(nowMs).toISOString();
  const plate = deviceId === 'DRAV-001' ? 'ESP32 BLE NODE' : 'KA 33 ESP 001';

  const incomingFuelPercent = packet.fuelSensor?.percent ?? packet.fuel ?? null;
  const fuelOnline = packet.fuelSensor ? Boolean(packet.fuelSensor.online) : (incomingFuelPercent != null);
  const incomingFuelLiters = incomingFuelPercent != null
    ? Number(((Math.max(0, Math.min(100, Number(incomingFuelPercent))) / 100.0) * settings.tankCapacityL).toFixed(2))
    : null;

  const prev = devices.get(deviceId) || {
    deviceId,
    lastPacketAt: null,
    uptimeMs: 0,
    gpsFix: false,
    gpsSats: null,
    vibrationMoving: false,
    fuelSensor: null,
    vehicle: {
      plate,
      status: 'idle',
      lat: null,
      lng: null,
      speed: 0,
      vibration: 0,
      fuel: incomingFuelPercent,
      accelX: null,
      accelY: null,
      accelZ: null,
      totalAccel: null,
      gForce: null,
      pitch: null,
      roll: null,
      distanceKm: 0,
      updatedAt: nowIso,
    },
    stats: {
      totalPackets: 0,
      maxSpeed: 0,
      speedSum: 0,
      maxVibration: 0,
      vibrationSum: 0,
      maxAccel: 0,
      totalDistanceKm: 0,
    },
    analytics: createInitialAnalytics(settings.tankCapacityL, incomingFuelPercent, incomingFuelLiters),
    history: [],
  };

  const a = {
    ...createInitialAnalytics(settings.tankCapacityL, incomingFuelPercent, incomingFuelLiters),
    ...(prev.analytics || {}),
  };

  // Time delta between packets (capped at 60s so pauses/restarts don't create huge idle spikes)
  const prevMs = prev.lastPacketAt ? Date.parse(prev.lastPacketAt) : nowMs;
  const timeDeltaSec = prev.lastPacketAt ? Math.max(0, Math.min((nowMs - prevMs) / 1000.0, 60)) : 0;

  // GPS distance delta
  let distDeltaKm = 0;
  if (prev.vehicle.lat != null && prev.vehicle.lng != null && packet.lat != null && packet.lng != null) {
    const rawDist = haversineDistanceKm(prev.vehicle.lat, prev.vehicle.lng, packet.lat, packet.lng);
    if (rawDist > 0.0005 && rawDist < 0.5) {
      distDeltaKm = rawDist;
    }
  }

  const speed = Number.isFinite(packet.speed) ? Number(packet.speed) : 0;
  const vibration = Number.isFinite(packet.vibration) ? Number(packet.vibration) : 0;
  const totalAccel = Number.isFinite(packet.totalAccel) ? Number(packet.totalAccel) : null;
  const totalPackets = prev.stats.totalPackets + 1;
  const speedSum = prev.stats.speedSum + speed;
  const vibrationSum = prev.stats.vibrationSum + vibration;
  const totalDistanceKm = prev.stats.totalDistanceKm + distDeltaKm;

  // ── 1. Fuel Level, Consumption, Refill & Theft / Suspect Log Calculations ──
  if (incomingFuelLiters != null && fuelOnline) {
    a.fuelLevelLiters = incomingFuelLiters;
    a.lastFuelPercent = Number(incomingFuelPercent);

    if (a.prevFuelLiters == null) {
      a.prevFuelLiters = incomingFuelLiters;
      a.baselineFuelLiters = incomingFuelLiters;
    } else {
      const deltaL = a.prevFuelLiters - incomingFuelLiters; // positive = drop, negative = refill

      if (deltaL <= -FUEL_REFILL_THRESHOLD_L) {
        const refillAmt = Math.abs(deltaL);
        a.refillLiters = Number((a.refillLiters + refillAmt).toFixed(2));
        a.refillCount += 1;
        a.prevFuelLiters = incomingFuelLiters;
        recordFuelEvent({
          deviceId,
          plate,
          station: `BLE Auto-Refill (${deviceId})`,
          liters: refillAmt,
          rate: settings.fuelPrice,
          isSuspect: false,
          suspectReason: null,
          odoKm: totalDistanceKm,
        });
      } else if (deltaL >= settings.fuelDropThresholdL) {
        // Sudden drop above threshold -> fuel theft / leak / anomaly suspect log
        const dropL = Number(deltaL.toFixed(2));
        a.theftLossLiters = Number((a.theftLossLiters + dropL).toFixed(2));
        a.theftLossRupees = Number((a.theftLossLiters * settings.fuelPrice).toFixed(2));
        a.theftEvents += 1;
        a.prevFuelLiters = incomingFuelLiters;

        const tiltNote = packet.fuelSensor?.tilt != null ? ` (tilt ${packet.fuelSensor.tilt}°)` : '';
        const reason = `Sudden BLE fuel drop of ${dropL.toFixed(2)} L${tiltNote} while ${speed < 1 ? 'stationary' : `moving at ${speed.toFixed(1)} km/h`}`;
        recordFuelEvent({
          deviceId,
          plate,
          station: `Anomaly Sensor (${deviceId})`,
          liters: dropL,
          rate: settings.fuelPrice,
          isSuspect: true,
          suspectReason: reason,
          odoKm: totalDistanceKm,
        });
        appendLocalAlert({
          uid: 'UiHUEdRdvlbUpHaffi0RHiJKdXG2',
          deviceId,
          vehiclePlate: plate,
          driver: 'ESP32 Operator',
          type: 'fuel_theft',
          category: 'fuel',
          severity: 'critical',
          message: reason,
          delta: dropL,
        });
      } else if (deltaL >= FUEL_NOISE_THRESHOLD_L) {
        // Normal fuel consumption step
        a.fuelConsumedL = Number((a.fuelConsumedL + deltaL).toFixed(2));
        a.prevFuelLiters = incomingFuelLiters;
      } else if (packet.fuelSensor?.tilt != null && packet.fuelSensor.tilt >= 35 && deltaL >= 0.5) {
        // High tilt anomaly even for smaller drop
        const dropL = Number(deltaL.toFixed(2));
        a.theftLossLiters = Number((a.theftLossLiters + dropL).toFixed(2));
        a.theftLossRupees = Number((a.theftLossLiters * settings.fuelPrice).toFixed(2));
        a.theftEvents += 1;
        a.prevFuelLiters = incomingFuelLiters;
        const reason = `Extreme tank tilt (${packet.fuelSensor.tilt}°) with ${dropL.toFixed(2)} L fuel drop`;
        recordFuelEvent({
          deviceId,
          plate,
          station: `Tilt Anomaly (${deviceId})`,
          liters: dropL,
          rate: settings.fuelPrice,
          isSuspect: true,
          suspectReason: reason,
          odoKm: totalDistanceKm,
        });
        appendLocalAlert({
          uid: 'UiHUEdRdvlbUpHaffi0RHiJKdXG2',
          deviceId,
          vehiclePlate: plate,
          driver: 'ESP32 Operator',
          type: 'fuel_theft',
          category: 'fuel',
          severity: 'critical',
          message: reason,
          delta: dropL,
        });
      }
    }
  } else if (incomingFuelLiters != null) {
    // Sensor cached last reading (stale) — update display level without triggering delta
    a.fuelLevelLiters = incomingFuelLiters;
    a.lastFuelPercent = Number(incomingFuelPercent);
  }

  // ── 2. Idle & Speeding Calculations ────────────────────────────────────────
  const currentMileage = speed > 0.5 ? degradedMileageForSpeed(speed, settings.baselineMileage) : 0;
  a.currentMileageKmL = Number(currentMileage.toFixed(2));

  if (timeDeltaSec > 0) {
    if (speed > 0.5) {
      a.movingSeconds = Math.round(a.movingSeconds + timeDeltaSec);
    } else if (packet.vibrationMoving || fuelOnline) {
      const prevIdle = a.idleSeconds;
      a.idleSeconds = Math.round(a.idleSeconds + timeDeltaSec);
      const excessIdleDelta = Math.max(0, a.idleSeconds - Math.max(prevIdle, IDLE_GRACE_SECONDS));
      if (excessIdleDelta > 0) {
        // 0.08 INR/sec at 100 INR/L => 0.0008 L/sec
        const idleFuelDeltaL = excessIdleDelta * 0.0008;
        a.idleLossLiters = Number((a.idleLossLiters + idleFuelDeltaL).toFixed(3));
        a.idleLossRupees = Number((a.idleLossLiters * settings.fuelPrice).toFixed(2));
      }
    }
  }

  if (distDeltaKm > 0 && currentMileage > 0) {
    // If BLE sensor hasn't stepped yet due to small resolution, also credit kinematic fuel if no BLE step occurred
    if (!fuelOnline || a.fuelConsumedL === 0) {
      const estFuelDelta = distDeltaKm / currentMileage;
      a.fuelConsumedL = Number((a.fuelConsumedL + estFuelDelta).toFixed(3));
    }

    if (speed > settings.speedLimitKmh) {
      const actualAtSpeed = distDeltaKm / currentMileage;
      const expectedAtBaseline = distDeltaKm / settings.baselineMileage;
      const extraWasteL = Math.max(0, actualAtSpeed - expectedAtBaseline);
      if (extraWasteL > 0) {
        a.speedingLossLiters = Number((a.speedingLossLiters + extraWasteL).toFixed(3));
        a.speedingLossRupees = Number((a.speedingLossLiters * settings.fuelPrice).toFixed(2));
        a.speedingEvents += 1;
      }
    }
  }

  // ── 3. Totals, Spend, Mileage & CO2 / Carbon Reduction ─────────────────────
  a.fuelCostRupees = Number((a.fuelConsumedL * settings.fuelPrice).toFixed(2));
  a.totalLossLiters = Number((a.idleLossLiters + a.speedingLossLiters + a.theftLossLiters).toFixed(2));
  a.totalLossRupees = Number((a.idleLossRupees + a.speedingLossRupees + a.theftLossRupees).toFixed(2));

  a.avgMileageKmL = a.fuelConsumedL > 0
    ? Number((totalDistanceKm / a.fuelConsumedL).toFixed(2))
    : (speed > 0.5 ? a.currentMileageKmL : 0);

  const expectedBaselineFuel = totalDistanceKm > 0 ? (totalDistanceKm / settings.baselineMileage) : 0;
  a.fuelSavedLiters = (totalDistanceKm > 0 && a.fuelConsumedL > 0 && expectedBaselineFuel > a.fuelConsumedL)
    ? Number((expectedBaselineFuel - a.fuelConsumedL).toFixed(2))
    : 0;
  a.verifiedSavingsRupees = Number((a.fuelSavedLiters * settings.fuelPrice).toFixed(2));

  a.co2EmittedKg = Number((a.fuelConsumedL * CO2_KG_PER_LITER).toFixed(2));
  a.co2AvoidedKg = Number((a.fuelSavedLiters * CO2_KG_PER_LITER).toFixed(2));
  a.carbonReducedKg = Number((a.co2AvoidedKg * CARBON_FRACTION).toFixed(2));
  a.suspectLogCount = fuelLogs.filter(l => l.isSuspect && (!l.deviceId || l.deviceId === deviceId)).length;

  const nextVehicle = {
    plate,
    status: speed > 0.5 || packet.vibrationMoving ? 'running' : 'idle',
    lat: packet.lat != null ? packet.lat : prev.vehicle.lat,
    lng: packet.lng != null ? packet.lng : prev.vehicle.lng,
    speed,
    vibration,
    fuel: incomingFuelPercent != null ? Number(incomingFuelPercent) : prev.vehicle.fuel,
    fuelLiters: a.fuelLevelLiters,
    accelX: packet.accelX ?? prev.vehicle.accelX,
    accelY: packet.accelY ?? prev.vehicle.accelY,
    accelZ: packet.accelZ ?? prev.vehicle.accelZ,
    totalAccel: totalAccel ?? prev.vehicle.totalAccel,
    gForce: packet.gForce ?? prev.vehicle.gForce,
    pitch: packet.pitch ?? prev.vehicle.pitch,
    roll: packet.roll ?? prev.vehicle.roll,
    distanceKm: parseFloat(totalDistanceKm.toFixed(3)),
    updatedAt: nowIso,
  };

  const historyEntry = {
    lat: packet.lat ?? null,
    lng: packet.lng ?? null,
    speed,
    vibration,
    fuelPercent: incomingFuelPercent,
    fuelLiters: a.fuelLevelLiters,
    accelX: packet.accelX ?? null,
    accelY: packet.accelY ?? null,
    accelZ: packet.accelZ ?? null,
    totalAccel,
    gForce: packet.gForce ?? null,
    pitch: packet.pitch ?? null,
    roll: packet.roll ?? null,
    distanceDeltaKm: distDeltaKm,
    uptimeMs: packet.uptimeMs ?? null,
    receivedAt: nowIso,
  };

  const nextState = {
    deviceId,
    lastPacketAt: nowIso,
    uptimeMs: packet.uptimeMs ?? prev.uptimeMs ?? 0,
    gpsFix: packet.gpsFix !== undefined ? Boolean(packet.gpsFix) : (packet.lat != null && packet.lng != null),
    gpsSats: packet.gpsSats !== undefined ? packet.gpsSats : prev.gpsSats,
    vibrationMoving: packet.vibrationMoving !== undefined ? Boolean(packet.vibrationMoving) : (vibration > 0.5),
    fuelSensor: packet.fuelSensor !== undefined && packet.fuelSensor !== null ? packet.fuelSensor : prev.fuelSensor,
    vehicle: nextVehicle,
    stats: {
      totalPackets,
      maxSpeed: Math.max(prev.stats.maxSpeed, speed),
      speedSum,
      maxVibration: Math.max(prev.stats.maxVibration, vibration),
      vibrationSum,
      maxAccel: Math.max(prev.stats.maxAccel, totalAccel || 0),
      totalDistanceKm,
    },
    analytics: a,
    history: [historyEntry, ...prev.history].slice(0, MAX_HISTORY),
  };

  devices.set(deviceId, nextState);
  persistTelemetry();
  return nextState;
}

function getLatestMeta(deviceId) {
  return devices.get(String(deviceId || '').trim()) || null;
}

function getAllDeviceStates() {
  return Array.from(devices.values());
}

function computeAggregateFromDevicesAndLogs() {
  const settings = getEffectiveSettings();
  const states = getAllDeviceStates();
  const manualLogs = fuelLogs;

  let distanceKm = 0;
  let fuelConsumedL = 0;
  let fuelCostRupees = 0;
  let fuelSavedLiters = 0;
  let verifiedSavingsRupees = 0;
  let idleLossLiters = 0;
  let idleLossRupees = 0;
  let speedingLossLiters = 0;
  let speedingLossRupees = 0;
  let speedingEvents = 0;
  let theftLossLiters = 0;
  let theftLossRupees = 0;
  let theftEvents = 0;
  let idleTimeSeconds = 0;
  let vehiclesRunning = 0;
  let vehiclesIdle = 0;
  let vehiclesOffline = 0;
  let devicesOnline = 0;
  let devicesOffline = 0;

  for (const st of states) {
    const a = st.analytics || {};
    const lastMs = st.lastPacketAt ? Date.parse(st.lastPacketAt) : 0;
    const isOnline = lastMs > 0 && (Date.now() - lastMs) < ONLINE_WINDOW_MS;
    if (isOnline) {
      devicesOnline += 1;
      if ((st.vehicle?.speed || 0) > 0.5 || st.vibrationMoving) vehiclesRunning += 1;
      else vehiclesIdle += 1;
    } else {
      devicesOffline += 1;
      vehiclesOffline += 1;
    }

    distanceKm += Number(st.stats?.totalDistanceKm || 0);
    const devConsumedL = Number(a.fuelConsumedL || 0);
    const devSavedL = Number(a.fuelSavedLiters || 0);
    const devIdleL = Number(a.idleLossLiters || 0);
    const devSpeedL = Number(a.speedingLossLiters || 0);
    const devTheftL = Number(a.theftLossLiters || 0);

    fuelConsumedL += devConsumedL;
    fuelCostRupees += devConsumedL * settings.fuelPrice;
    fuelSavedLiters += devSavedL;
    verifiedSavingsRupees += devSavedL * settings.fuelPrice;
    idleLossLiters += devIdleL;
    idleLossRupees += devIdleL * settings.fuelPrice;
    speedingLossLiters += devSpeedL;
    speedingLossRupees += devSpeedL * settings.fuelPrice;
    speedingEvents += Number(a.speedingEvents || 0);
    theftLossLiters += devTheftL;
    theftLossRupees += devTheftL * settings.fuelPrice;
    theftEvents += Number(a.theftEvents || 0);
    idleTimeSeconds += Number(a.idleSeconds || 0);
  }

  // Include manual fill-up fuel logs (non-auto) in spend/consumed if no live consumption yet
  const manualNonSuspectLogs = manualLogs.filter(l => !l.isSuspect && !String(l.station || '').startsWith('BLE Auto-Refill'));
  const manualLiters = manualNonSuspectLogs.reduce((s, l) => s + Number(l.liters || 0), 0);
  const manualCost = manualNonSuspectLogs.reduce((s, l) => s + Number(l.cost || 0), 0);
  if (manualLiters > 0 && fuelConsumedL === 0) {
    fuelConsumedL += manualLiters;
    fuelCostRupees += manualCost > 0 ? manualCost : manualLiters * settings.fuelPrice;
  }

  const totalLossLiters = Number((idleLossLiters + speedingLossLiters + theftLossLiters).toFixed(2));
  const totalLossRupees = Number((idleLossRupees + speedingLossRupees + theftLossRupees).toFixed(2));
  const co2AvoidedKg = Number((fuelSavedLiters * CO2_KG_PER_LITER).toFixed(2));
  const carbonReducedKg = Number((co2AvoidedKg * CARBON_FRACTION).toFixed(2));
  const co2EmittedKg = Number((fuelConsumedL * CO2_KG_PER_LITER).toFixed(2));
  const avgMileageKmL = fuelConsumedL > 0 ? Number((distanceKm / fuelConsumedL).toFixed(2)) : 0;
  const suspectLogCount = manualLogs.filter(l => l.isSuspect).length;

  return {
    settings,
    distanceKm: Number(distanceKm.toFixed(2)),
    fuelConsumedL: Number(fuelConsumedL.toFixed(2)),
    fuelCostRupees: Number(fuelCostRupees.toFixed(2)),
    fuelSavedLiters: Number(fuelSavedLiters.toFixed(2)),
    verifiedSavingsRupees: Number(verifiedSavingsRupees.toFixed(2)),
    co2AvoidedKg,
    carbonReducedKg,
    co2EmittedKg,
    idleLossLiters: Number(idleLossLiters.toFixed(2)),
    idleLossRupees: Number(idleLossRupees.toFixed(2)),
    speedingLossLiters: Number(speedingLossLiters.toFixed(2)),
    speedingLossRupees: Number(speedingLossRupees.toFixed(2)),
    speedingEvents,
    theftLossLiters: Number(theftLossLiters.toFixed(2)),
    theftLossRupees: Number(theftLossRupees.toFixed(2)),
    theftEvents,
    totalLossLiters,
    totalLossRupees,
    idleTimeSeconds,
    avgMileageKmL,
    suspectLogCount,
    vehiclesRunning,
    vehiclesIdle,
    vehiclesOffline,
    devicesOnline,
    devicesOffline,
  };
}

function getLiveData(deviceId) {
  const id = String(deviceId || 'DRAV-001').trim();
  const state = devices.get(id);
  const settings = getEffectiveSettings();

  if (!state) {
    return {
      deviceId: id,
      connected: false,
      lastPacketAt: null,
      gpsFix: 'no_fix',
      gpsFixBool: false,
      gpsSats: null,
      vibrationMoving: false,
      fuelSensor: null,
      uptimeMs: 0,
      uptimeFormatted: '--',
      analytics: createInitialAnalytics(settings.tankCapacityL, null, 0),
      stats: {
        totalPackets: 0,
        maxSpeed: 0,
        avgSpeed: 0,
        maxVibration: 0,
        avgVibration: 0,
        maxAccel: 0,
        totalDistanceKm: 0,
      },
      vehicle: null,
      history: [],
    };
  }

  const lastMs = state.lastPacketAt ? Date.parse(state.lastPacketAt) : 0;
  const connected = lastMs > 0 && (Date.now() - lastMs) < ONLINE_WINDOW_MS;

  const uptimeMs = state.uptimeMs || 0;
  const uptimeSec = Math.floor(uptimeMs / 1000);
  const uptimeHours = Math.floor(uptimeSec / 3600);
  const uptimeMins = Math.floor((uptimeSec % 3600) / 60);
  const uptimeRemainingSec = uptimeSec % 60;
  const uptimeFormatted = `${uptimeHours > 0 ? uptimeHours + 'h ' : ''}${uptimeMins}m ${uptimeRemainingSec}s`;

  const vib = Number(state.vehicle?.vibration || 0);
  let roadQuality = 'Smooth';
  if (vib > 2.0) roadQuality = 'Heavy Shock / Rough';
  else if (vib > 1.0) roadQuality = 'Moderate Vibrations';
  else if (vib > 0.4) roadQuality = 'Minor Road Bumps';

  const spd = Number(state.vehicle?.speed || 0);
  let motionStatus = state.vibrationMoving ? 'Moving' : 'Stationary';
  if (spd > 40) motionStatus = 'Cruising';
  else if (spd > 5) motionStatus = 'Moving';
  else if (spd > 0.2) motionStatus = 'Crawling';

  const n = Math.max(state.stats.totalPackets, 1);
  const fuelPct = state.fuelSensor?.percent ?? state.vehicle?.fuel ?? null;
  const fallbackFuelLiters = fuelPct != null
    ? Number(((Math.max(0, Math.min(100, Number(fuelPct))) / 100.0) * settings.tankCapacityL).toFixed(2))
    : 0;
  const baseAnalytics = createInitialAnalytics(settings.tankCapacityL, fuelPct, fallbackFuelLiters);
  const a = state.analytics ? { ...baseAnalytics, ...state.analytics } : baseAnalytics;
  if ((!a.fuelLevelLiters || a.fuelLevelLiters === 0) && fallbackFuelLiters > 0) {
    a.fuelLevelLiters = fallbackFuelLiters;
  }

  return {
    deviceId: id,
    connected,
    lastPacketAt: state.lastPacketAt,
    gpsFix: state.gpsFix ? 'fixed' : 'no_fix',
    gpsFixBool: Boolean(state.gpsFix),
    gpsSats: state.gpsSats,
    vibrationMoving: Boolean(state.vibrationMoving),
    fuelSensor: state.fuelSensor || null,
    uptimeMs,
    uptimeFormatted,
    analytics: {
      ...a,
      fuelCostRupees: Number(((a.fuelConsumedL || 0) * settings.fuelPrice).toFixed(2)),
      idleLossRupees: Number(((a.idleLossLiters || 0) * settings.fuelPrice).toFixed(2)),
      speedingLossRupees: Number(((a.speedingLossLiters || 0) * settings.fuelPrice).toFixed(2)),
      theftLossRupees: Number(((a.theftLossLiters || 0) * settings.fuelPrice).toFixed(2)),
      totalLossRupees: Number(((a.totalLossLiters || 0) * settings.fuelPrice).toFixed(2)),
      verifiedSavingsRupees: Number(((a.fuelSavedLiters || 0) * settings.fuelPrice).toFixed(2)),
      fuelPricePerLiter: settings.fuelPrice,
      dieselPricePerLiter: settings.dieselPrice,
      petrolPricePerLiter: settings.petrolPrice,
      fuelPriceSource: settings.fuelPriceSource,
      fuelPriceUpdated: settings.fuelPriceUpdated,
      suspectLogCount: fuelLogs.filter(l => l.isSuspect && (!l.deviceId || l.deviceId === id)).length,
    },
    stats: {
      totalPackets: state.stats.totalPackets,
      maxSpeed: parseFloat(state.stats.maxSpeed.toFixed(2)),
      avgSpeed: parseFloat((state.stats.speedSum / n).toFixed(2)),
      maxVibration: parseFloat(state.stats.maxVibration.toFixed(3)),
      avgVibration: parseFloat((state.stats.vibrationSum / n).toFixed(3)),
      maxAccel: parseFloat(state.stats.maxAccel.toFixed(3)),
      totalDistanceKm: parseFloat(state.stats.totalDistanceKm.toFixed(3)),
    },
    vehicle: {
      ...state.vehicle,
      roadQuality,
      motionStatus,
    },
    history: state.history,
  };
}

function getFleetStats(period = 'today') {
  const agg = computeAggregateFromDevicesAndLogs();
  const monthNames = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  const currentMonth = monthNames[new Date().getMonth()];
  const stateCount = getAllDeviceStates().length;

  return {
    period: period || 'today',
    fuelPricePerLiter: agg.settings.fuelPrice,
    fuelPriceSource: agg.settings.fuelPriceSource,
    fuelPriceUpdated: agg.settings.fuelPriceUpdated,
    distanceKm: agg.distanceKm,
    fuelConsumedL: agg.fuelConsumedL,
    fuelCostRupees: agg.fuelCostRupees,
    fuelSavedLiters: agg.fuelSavedLiters,
    verifiedSavingsRupees: agg.verifiedSavingsRupees,
    co2AvoidedKg: agg.co2AvoidedKg,
    carbonReducedKg: agg.carbonReducedKg,
    idleLossRupees: agg.idleLossRupees,
    idleLossLiters: agg.idleLossLiters,
    speedingLossRupees: agg.speedingLossRupees,
    speedingLossLiters: agg.speedingLossLiters,
    theftLossRupees: agg.theftLossRupees,
    theftLossLiters: agg.theftLossLiters,
    totalLossRupees: agg.totalLossRupees,
    totalLossLiters: agg.totalLossLiters,
    tripCount: stateCount,
    completedTrips: 0,
    alertCount: agg.suspectLogCount + agg.speedingEvents,
    idleTimeSeconds: agg.idleTimeSeconds,
    co2EmittedKg: agg.co2EmittedKg,
    avgMileageKmL: agg.avgMileageKmL,
    suspectLogCount: agg.suspectLogCount,
    vehiclesRunning: agg.vehiclesRunning,
    vehiclesIdle: agg.vehiclesIdle,
    vehiclesOffline: agg.vehiclesOffline,
    devicesOnline: agg.devicesOnline,
    devicesOffline: agg.devicesOffline,
    devicesWeakSignal: 0,
    activeTripCount: stateCount,
    monthlyStats: [
      {
        month: currentMonth,
        totalFuel: agg.fuelConsumedL,
        totalLoss: agg.totalLossRupees,
        idleWasted: agg.idleLossRupees,
      },
    ],
  };
}

function getTripSummary(period = 'today') {
  const agg = computeAggregateFromDevicesAndLogs();
  const idleMinutes = Math.round(agg.idleTimeSeconds / 60);
  return {
    totalFuelLiters: Math.round(agg.fuelConsumedL),
    totalFuelRupees: Math.round(agg.fuelCostRupees),
    totalFuelWastedLiters: Math.round(agg.totalLossLiters),
    totalFuelSavedLiters: Math.round(agg.fuelSavedLiters),
    totalMoneyWasted: agg.totalLossRupees,
    totalMoneySaved: Math.round(agg.verifiedSavingsRupees),
    totalIdleSeconds: agg.idleTimeSeconds,
    totalIdleMinutes: idleMinutes,
    totalIdleHours: Number((idleMinutes / 60.0).toFixed(2)),
    totalIdleRupees: agg.idleLossRupees,
    fuelPricePerLiter: agg.settings.fuelPrice,
    fuelPriceSource: agg.settings.fuelPriceSource,
    fuelPriceUpdated: agg.settings.fuelPriceUpdated,
    period: period || 'today',
    mode: 'local',
  };
}

function getSavingsWallet(period = 'month') {
  const agg = computeAggregateFromDevicesAndLogs();
  const states = getAllDeviceStates();
  const labels = {
    today: 'Today',
    week: 'This Week',
    month: 'This Month',
    last_month: 'Last Month',
    custom: 'Custom Period',
  };

  const vehicleBreakdown = states.map((st) => {
    const a = st.analytics || {};
    const dist = Number((st.stats?.totalDistanceKm || 0).toFixed(2));
    const fuel = Number((a.fuelConsumedL || 0).toFixed(2));
    const eff = fuel > 0 ? Number((dist / fuel).toFixed(2)) : 0;
    const savedL = Number((a.fuelSavedLiters || 0).toFixed(2));
    const idleL = Number((a.idleLossLiters || 0).toFixed(2));
    const speedL = Number((a.speedingLossLiters || 0).toFixed(2));
    const theftL = Number((a.theftLossLiters || 0).toFixed(2));
    const rate = agg.settings.fuelPrice;
    return {
      vehicleId: st.vehicle?.plate || st.deviceId,
      registrationNumber: st.vehicle?.plate || st.deviceId,
      baselineStatus: dist >= 1 ? 'completed' : 'collecting',
      baselineEfficiency: agg.settings.baselineMileage,
      currentEfficiency: eff,
      distance: dist,
      fuelConsumed: fuel,
      fuelSavedLiters: savedL,
      verifiedSavingsRupees: Number((savedL * rate).toFixed(2)),
      idleWasteLiters: idleL,
      idleWasteRupees: Number((idleL * rate).toFixed(2)),
      speedingWasteLiters: speedL,
      speedingWasteRupees: Number((speedL * rate).toFixed(2)),
      theftWasteLiters: theftL,
      theftWasteRupees: Number((theftL * rate).toFixed(2)),
      co2AvoidedKg: Number((a.co2AvoidedKg || 0).toFixed(2)),
      carbonReducedKg: Number((a.carbonReducedKg || 0).toFixed(2)),
    };
  });

  return {
    period: { key: period, label: labels[period] || 'Selected Period' },
    verifiedSavings: {
      fuelLiters: agg.fuelSavedLiters,
      rupees: agg.verifiedSavingsRupees,
    },
    fuelLossPrevented: {
      liters: 0,
      rupees: 0,
      events: 0,
    },
    identifiedWaste: {
      totalLiters: agg.totalLossLiters,
      totalRupees: agg.totalLossRupees,
      idling: { liters: agg.idleLossLiters, rupees: agg.idleLossRupees },
      overspeeding: { liters: agg.speedingLossLiters, rupees: agg.speedingLossRupees, events: agg.speedingEvents },
      fuelTheft: { liters: agg.theftLossLiters, rupees: agg.theftLossRupees, events: agg.theftEvents },
    },
    vehicleBreakdown,
  };
}

function getLocalVehicles() {
  const settings = getEffectiveSettings();
  return getAllDeviceStates().map((st) => {
    const a = st.analytics || {};
    const lastMs = st.lastPacketAt ? Date.parse(st.lastPacketAt) : 0;
    const isOnline = lastMs > 0 && (Date.now() - lastMs) < ONLINE_WINDOW_MS;
    const speed = Math.round(st.vehicle?.speed || 0);
    return {
      plate: st.vehicle?.plate || st.deviceId,
      device_id: st.deviceId,
      make: 'DravYantra',
      model: 'ESP32 BLE Node',
      year: 2026,
      type: 'Heavy Truck',
      fuel_type: 'Diesel',
      fuel_capacity: settings.tankCapacityL,
      status: isOnline ? (speed > 0 ? 'running' : 'idle') : 'offline',
      driver: 'ESP32 Operator',
      loc: st.vehicle?.lat != null ? `${st.vehicle.lat.toFixed(4)}, ${st.vehicle.lng.toFixed(4)}` : 'Hardware Bench',
      speed,
      fuel: Number(st.vehicle?.fuel ?? 0),
      mil: a.avgMileageKmL > 0 ? a.avgMileageKmL : settings.baselineMileage,
      idle: Number(((a.idleSeconds || 0) / 60.0).toFixed(1)),
      fastag: 1500,
      health: 96,
      odo: Math.round(st.stats?.totalDistanceKm || 0),
      next_service: '2027-03-01',
      insurance: '2027-06-01',
      permit: '2027-06-01',
      puc: '2027-06-01',
      last_fill: new Date().toISOString().slice(0, 10),
      lat: st.vehicle?.lat ?? 13.2870,
      lng: st.vehicle?.lng ?? 77.5942,
      route: st.history
        .filter(h => h.lat != null && h.lng != null)
        .map(h => [h.lat, h.lng])
        .reverse(),
      alerts: [],
      service_history: [],
      is_active: true,
      is_blacklisted: false,
      vibration: Number(st.vehicle?.vibration ?? 0),
    };
  });
}

function getLocalTrips() {
  const settings = getEffectiveSettings();
  return getAllDeviceStates().map((st) => {
    const a = st.analytics || {};
    const idleSec = Number(a.idleSeconds || 0);
    const h = Math.floor(idleSec / 3600);
    const m = Math.floor((idleSec % 3600) / 60);
    const s = idleSec % 60;
    const liveIdleTime = `${String(h).padStart(2, '0')}:${String(m).padStart(2, '0')}:${String(s).padStart(2, '0')}`;
    const isRunning = (st.vehicle?.speed || 0) > 0.5;

    return {
      id: `TRP-${st.deviceId}`,
      uid: 'UiHUEdRdvlbUpHaffi0RHiJKdXG2',
      vehicle: st.vehicle?.plate || st.deviceId,
      driver: 'ESP32 Operator',
      from_location: 'Live Telemetry Start',
      to_location: 'Active Hardware Feed',
      load: 'IoT Telemetry Monitoring',
      client: 'DravYantra Live',
      status: isRunning ? 'running' : 'idle',
      eway_bill: `EWB-${st.deviceId}`,
      date: (st.lastPacketAt || new Date().toISOString()).slice(0, 10),
      progress: isRunning ? 0.5 : 0.1,
      distance: Number((st.stats?.totalDistanceKm || 0).toFixed(3)),
      fuel_used: Number((a.fuelConsumedL || 0).toFixed(2)),
      score: Math.max(0, 100 - (a.speedingEvents || 0) * 2 - (a.theftEvents || 0) * 10),
      delay_minutes: 0,
      waypoints: [],
      toll_count: 0,
      live_speed: Number(st.vehicle?.speed || 0),
      power: true,
      idle_duration: idleSec,
      live_idle_time: liveIdleTime,
      live_fuel_count: Math.round(a.fuelLevelLiters || 0),
      trip_completed: false,
      default_mileage: settings.baselineMileage,
      current_mileage: a.currentMileageKmL || a.avgMileageKmL || 0,
      fuel_saved: Number((a.fuelSavedLiters || 0).toFixed(2)),
      fuel_wasted: Number((a.totalLossLiters || 0).toFixed(2)),
      money_saved: Number(((a.fuelSavedLiters || 0) * settings.fuelPrice).toFixed(2)),
      money_wasted: Number(((a.totalLossLiters || 0) * settings.fuelPrice).toFixed(2)),
      fuel_price: settings.fuelPrice,
      idle_money_wasted: Number(((a.idleLossLiters || 0) * settings.fuelPrice).toFixed(2)),
      speeding_fuel_wasted: Number((a.speedingLossLiters || 0).toFixed(2)),
      theft_fuel_loss: Number((a.theftLossLiters || 0).toFixed(2)),
      theft_money_loss: Number(((a.theftLossLiters || 0) * settings.fuelPrice).toFixed(2)),
    };
  });
}

function getFuelLogs() {
  return fuelLogs;
}

function addFuelLog(data = {}) {
  const settings = getEffectiveSettings();
  const liters = Number(data.liters || 0);
  const fuelType = String(data.fuelType || data.fuel_type || 'diesel').toLowerCase();
  const baselineRate = fuelType === 'petrol' ? settings.petrolPrice : settings.fuelPrice;
  const rate = Number(data.rate || baselineRate);
  const cost = Number(data.cost || (liters * rate));
  const odometer = Number(data.odometer || 0);

  let isSuspect = Boolean(data.isSuspect ?? data.is_suspect);
  let suspectReason = data.suspectReason || data.suspect_reason || null;

  // Automatic anomaly checks for manually entered fuel logs
  const reasons = [];
  if (liters > settings.tankCapacityL) {
    reasons.push(`Filled ${liters}L exceeds tank capacity (${settings.tankCapacityL}L)`);
  }
  if (rate > 0 && Math.abs(rate - baselineRate) / baselineRate > 0.2) {
    reasons.push(`Fuel rate ₹${rate}/L deviates >20% from live ${fuelType} rate ₹${baselineRate}/L`);
  }
  const prevVehicleLog = fuelLogs.find(l => l.vehicle === data.vehicle && l.odometer > 0);
  if (prevVehicleLog && odometer > 0 && odometer < prevVehicleLog.odometer) {
    reasons.push(`Odometer (${odometer}) lower than previous (${prevVehicleLog.odometer})`);
  }
  if (reasons.length > 0) {
    isSuspect = true;
    suspectReason = suspectReason ? `${suspectReason}; ${reasons.join('; ')}` : reasons.join('; ');
  }

  const entry = {
    id: data.id || `FL-${Date.now()}`,
    deviceId: data.deviceId || null,
    vehicle: data.vehicle || 'ESP32 BLE NODE',
    driver: data.driver || 'ESP32 Operator',
    station: data.station || 'Fuel Station',
    liters: Number(liters.toFixed(2)),
    rate: Number(rate.toFixed(2)),
    cost: Number(cost.toFixed(2)),
    odometer: Math.round(odometer),
    date: data.date || new Date().toISOString().slice(0, 10),
    timestamp: new Date().toISOString(),
    isSuspect,
    is_suspect: isSuspect,
    suspectReason,
    suspect_reason: suspectReason,
  };
  fuelLogs.unshift(entry);
  persistFuelLogs();
  return entry;
}

function getLocalAlerts() {
  const connectedPlates = new Set();
  const connectedDeviceIds = new Set();
  for (const st of getAllDeviceStates()) {
    const lastMs = st.lastPacketAt ? Date.parse(st.lastPacketAt) : 0;
    const isOnline = lastMs > 0 && (Date.now() - lastMs) < ONLINE_WINDOW_MS;
    if (isOnline) {
      if (st.deviceId) connectedDeviceIds.add(String(st.deviceId).trim().toLowerCase());
      if (st.vehicle?.plate) connectedPlates.add(String(st.vehicle.plate).trim().toLowerCase());
    }
  }
  if (connectedPlates.size === 0 && connectedDeviceIds.size === 0) {
    return [];
  }
  return readLocalAlerts().filter((a) => {
    const plate = String(a.vehiclePlate || '').trim().toLowerCase();
    const devId = String(a.deviceId || '').trim().toLowerCase();
    return (plate && connectedPlates.has(plate)) || (devId && connectedDeviceIds.has(devId));
  });
}

function clearLocalAlerts() {
  try {
    ensureDataDir();
    fs.writeFileSync(ALERTS_FILE, '[]');
  } catch (e) {
    console.warn('[localTelemetryStore] Failed to clear local alerts:', e.message);
  }
}

function getLocalDevices() {
  return getAllDeviceStates().map((st) => {
    const lastMs = st.lastPacketAt ? Date.parse(st.lastPacketAt) : 0;
    const isOnline = lastMs > 0 && (Date.now() - lastMs) < ONLINE_WINDOW_MS;
    const agoSec = lastMs > 0 ? Math.max(0, Math.round((Date.now() - lastMs) / 1000)) : null;
    const battV = st.fuelSensor?.batteryV ?? 0;
    return {
      device_id: st.deviceId,
      status: isOnline ? 'ONLINE' : 'OFFLINE',
      assigned_vehicle: st.vehicle?.plate || st.deviceId,
      connection_status: isOnline ? 'ONLINE' : 'OFFLINE',
      signal_quality: st.fuelSensor?.online ? 'GOOD' : 'FAIR',
      gps_fix_status: st.gpsFix ? 'FIX' : 'NO_FIX',
      battery_voltage: battV,
      battery_level: battV ? Math.min(100, Math.round((battV / 4.2) * 100)) : 0,
      last_heartbeat: st.lastPacketAt,
      last_packet_at: st.lastPacketAt,
      heartbeat_delay_seconds: agoSec ?? 0,
      firmware_version: 'ESP32-BLE-1.0',
      device_type: 'ESP32+BLE+GPS+ADXL345',
    };
  });
}

module.exports = {
  recordPacket,
  getLatestMeta,
  getLiveData,
  getFleetStats,
  getTripSummary,
  getSavingsWallet,
  getLocalVehicles,
  getLocalDevices,
  getLocalTrips,
  getFuelLogs,
  addFuelLog,
  getLocalAlerts,
  clearLocalAlerts,
  recordFuelEvent,
};
