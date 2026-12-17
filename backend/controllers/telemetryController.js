// controllers/telemetryController.js
// Main Telemetry Ingestion Orchestrator
// Pipeline: Validate → GPS → Fuel → Idle → Safety → Device Health → Trip Calc → Alerts

'use strict';
const { pool }                  = require('../config/dbconfig');
const telemetryValidator        = require('../services/telemetry/telemetryValidator');
const gpsEngine                 = require('../services/telemetry/gpsEngine');
const fuelEngine                = require('../services/telemetry/fuelEngine');
const idleEngine                = require('../services/telemetry/idleEngine');
const safetyEngine              = require('../services/telemetry/safetyEngine');
const deviceHealthEngine        = require('../services/telemetry/deviceHealthEngine');
const tripCalculationEngine     = require('../services/tripCalculationEngine');
const alertLifecycleService     = require('../services/alertLifecycleService');
const localTelemetryStore       = require('../services/localTelemetryStore');
const fuelPriceService          = require('../services/fuelPrice');

function toFiniteNumber(value) {
  if (value === null || value === undefined || value === '') return null;
  const n = Number(value);
  return Number.isFinite(n) ? n : null;
}

function normalizeTelemetryPacket(raw = {}) {
  // Extract raw tri-axial accelerometer data from ESP32 MPU6050 (legacy format)
  let ax = 0, ay = 0, az = 0;
  let totalAccel = 0;
  let gForce = 0;
  let mpuVibration = 0;
  let pitch = 0;
  let roll = 0;

  if (raw.mpu6050 && (raw.mpu6050.available || raw.mpu6050.accel_x_ms2 !== undefined)) {
    ax = Number(raw.mpu6050.accel_x_ms2) || 0;
    ay = Number(raw.mpu6050.accel_y_ms2) || 0;
    az = Number(raw.mpu6050.accel_z_ms2) || 0;
    totalAccel = Math.sqrt(ax * ax + ay * ay + az * az);
    gForce = parseFloat((totalAccel / 9.80665).toFixed(3));
    mpuVibration = Math.max(0, parseFloat(Math.abs(totalAccel - 9.80665).toFixed(3)));

    const radToDeg = 180 / Math.PI;
    pitch = parseFloat((Math.atan2(ax, Math.sqrt(ay * ay + az * az)) * radToDeg).toFixed(2));
    roll = parseFloat((Math.atan2(ay, Math.sqrt(ax * ax + az * az)) * radToDeg).toFixed(2));
  }

  const lat = toFiniteNumber(raw.lat ?? raw.gps?.lat ?? raw.gps?.latitude);
  const lng = toFiniteNumber(raw.lng ?? raw.gps?.lng ?? raw.gps?.longitude);
  const speed = toFiniteNumber(raw.speed ?? raw.gps?.speed_kmh ?? raw.gps?.speed_kmph) ?? 0.0;
  const gpsFix = raw.gps?.fix !== undefined ? Boolean(raw.gps.fix) : (lat !== null && lng !== null);
  const gpsSats = toFiniteNumber(raw.gps?.sats);

  // Vibration: supports object { value, moving } (ADXL345 sketch) or numeric / MPU6050
  const vibObj = raw.vibration && typeof raw.vibration === 'object' ? raw.vibration : null;
  const vibration = vibObj
    ? (toFiniteNumber(vibObj.value) ?? 0.0)
    : (toFiniteNumber(raw.vibration) ?? mpuVibration ?? 0.0);
  const vibrationMoving = vibObj && vibObj.moving !== undefined
    ? Boolean(vibObj.moving)
    : (vibration > 0.5);

  // Fuel: supports object { online, age_s, raw, smoothed, percent, battery_v, temp_c, tilt } or numeric
  const fuelObj = raw.fuel && typeof raw.fuel === 'object' ? raw.fuel : null;
  const fuel = fuelObj
    ? (toFiniteNumber(fuelObj.percent) ?? toFiniteNumber(fuelObj.smoothed))
    : toFiniteNumber(raw.fuel ?? raw.fuel_level_liters);

  const fuelSensor = fuelObj ? {
    online: Boolean(fuelObj.online),
    ageS: toFiniteNumber(fuelObj.age_s),
    raw: toFiniteNumber(fuelObj.raw),
    smoothed: toFiniteNumber(fuelObj.smoothed),
    percent: toFiniteNumber(fuelObj.percent),
    batteryV: toFiniteNumber(fuelObj.battery_v),
    tempC: toFiniteNumber(fuelObj.temp_c),
    tilt: toFiniteNumber(fuelObj.tilt),
  } : null;

  const uptimeMs = toFiniteNumber(raw.uptime_ms ?? raw.uptimeMs)
    ?? (toFiniteNumber(raw.uptime_s) !== null ? Math.round(toFiniteNumber(raw.uptime_s) * 1000) : null);

  return {
    ...raw,
    deviceId: raw.deviceId || raw.device_id,
    lat,
    lng,
    speed,
    gpsFix,
    gpsSats,
    power: raw.power ?? (raw.engine_power !== null && raw.engine_power !== undefined ? raw.engine_power : true),
    fuel,
    fuelSensor,
    vibration,
    vibrationMoving,
    accelX: ax,
    accelY: ay,
    accelZ: az,
    totalAccel: parseFloat(totalAccel.toFixed(3)),
    gForce,
    pitch,
    roll,
    uptimeMs,
  };
}

function haversineDistanceKm(lat1, lon1, lat2, lon2) {
  if (!lat1 || !lon1 || !lat2 || !lon2) return 0;
  const R = 6371; // km
  const dLat = (lat2 - lat1) * Math.PI / 180;
  const dLon = (lon2 - lon1) * Math.PI / 180;
  const a = Math.sin(dLat / 2) * Math.sin(dLat / 2) +
            Math.cos(lat1 * Math.PI / 180) * Math.cos(lat2 * Math.PI / 180) *
            Math.sin(dLon / 2) * Math.sin(dLon / 2);
  const c = 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
  const dist = R * c;
  return Number.isFinite(dist) ? dist : 0;
}

// ═══════════════════════════════════════════════════════════════════════════════
// Main handler
// ═══════════════════════════════════════════════════════════════════════════════
const ingestTelemetry = async (req, res) => {
  await fuelPriceService.getPrice().catch(() => {});
  const packet = normalizeTelemetryPacket(req.body || {});
  const { deviceId, lat, lng, speed, power, fuel, vibration } = packet;

  if (!deviceId || typeof deviceId !== 'string' || !deviceId.trim()) {
    return res.status(400).json({ success: false, rejected: true, reason: 'Missing or invalid deviceId' });
  }

  // Always record valid-schema hardware packets into the local live store so the
  // dashboard live panel updates immediately even when DB is offline or device is unregistered.
  localTelemetryStore.recordPacket(packet);
  console.log(`[Telemetry] Packet received | device=${deviceId} | gps=${packet.gpsFix ? `${lat},${lng}` : 'no-fix'} | speed=${speed} | vib=${vibration} | fuel=${packet.fuelSensor ? `${packet.fuelSensor.percent ?? '--'}% (${packet.fuelSensor.online ? 'online' : 'offline'})` : (fuel ?? '--')}`);

  // ── STEP 1: Validate packet & load context against DB ─────────────────────
  let validation;
  try {
    validation = await telemetryValidator.validate(packet);
  } catch (dbErr) {
    console.warn(`[Telemetry] DB unavailable (${dbErr.message}) — served via local live store`);
    return res.json({ success: true, mode: 'local', message: 'Telemetry stored in local live store' });
  }

  // ── STEP 2: Archive packet to telemetry_history (always) ─────────────────
  _storeTelemetryHistory(packet, validation).catch(e =>
    console.error('[Telemetry] history store error:', e.message)
  );

  if (!validation.isValid) {
    console.warn(`[Telemetry] DB pipeline skipped | device=${deviceId} | reason=${validation.reason}`);
    return res.json({ success: true, mode: 'local', note: validation.reason });
  }

  const { device, vehicle, trip, settings, uid } = validation.context;

  // ── STEP 3: Update device health ──────────────────────────────────────────
  deviceHealthEngine.update(device, packet, settings).catch(e =>
    console.error('[Telemetry] device health error:', e.message)
  );

  // ── STEP 4: Update vehicle live data & perform distance/motion calculations ─
  _updateVehicleLive(vehicle, packet).catch(e =>
    console.error('[Telemetry] vehicle live error:', e.message)
  );

  // ── STEP 5: If no active trip — return success response ───────────────────
  if (!trip) {
    return res.json({ success: true, message: 'Telemetry stored — no active trip' });
  }

  // ── STEP 6: GPS Engine ────────────────────────────────────────────────────
  const gpsResult = gpsEngine.calculate(vehicle, packet, settings);

  // ── STEP 7: Fuel Engine ───────────────────────────────────────────────────
  const fuelResult = await fuelEngine.process(vehicle, trip, packet, settings);

  // ── STEP 8: Time delta since last trip update ─────────────────────────────
  const lastUpdate    = trip.updated_at ? new Date(trip.updated_at) : new Date();
  const timeDeltaSec  = Math.min((Date.now() - lastUpdate.getTime()) / 1000, 60);

  // ── STEP 9: Idle Engine ───────────────────────────────────────────────────
  const idleResult = idleEngine.process(trip, packet, settings, timeDeltaSec);

  // ── STEP 10: Safety Engine ────────────────────────────────────────────────
  const safetyResult = safetyEngine.process(vehicle, trip, packet, settings);

  // ── STEP 11: Update trip statistics atomically ────────────────────────────
  try {
    await tripCalculationEngine.update(trip, packet, gpsResult, fuelResult, idleResult, safetyResult, settings);
  } catch (e) {
    console.error('[Telemetry] Trip calc engine error:', e.message);
  }

  // ── STEP 12: Generate alerts ──────────────────────────────────────────────
  _generateAlerts({ uid, vehicle, trip, fuelResult, idleResult, safetyResult, settings, packet })
    .catch(e => console.error('[Telemetry] alert gen error:', e.message));

  // ── STEP 13: Vibration / tampering check ─────────────────────────────────
  if (power === false && vibration !== undefined && Number(vibration) > 2.5) {
    alertLifecycleService.createAlert({
      uid,
      vehiclePlate: vehicle.plate,
      tripId:       trip.id,
      driver:       trip.driver,
      type:         'tampering',
      message:      `Vehicle disturbance detected while engine was OFF. Dynamic vibration: ${vibration} m/s².`,
      severity:     'critical',
      category:     'security',
      lat,
      lng,
    }).catch(e => console.error('[Telemetry] tampering alert error:', e.message));
  }

  res.json({ success: true });
};

// ═══════════════════════════════════════════════════════════════════════════════
// Helpers (internal, non-blocking)
// ═══════════════════════════════════════════════════════════════════════════════

async function _updateVehicleLive(vehicle, packet) {
  const { lat, lng, speed, power, fuel, vibration, accelX, accelY, accelZ, totalAccel, gForce, pitch, roll, uptimeMs } = packet;
  
  let distDeltaKm = 0;
  if (vehicle && vehicle.lat && vehicle.lng && lat && lng) {
    const rawDist = haversineDistanceKm(vehicle.lat, vehicle.lng, lat, lng);
    if (rawDist > 0.0005 && rawDist < 0.5) {
      distDeltaKm = rawDist;
    }
  }

  const status = (speed && speed > 0.5) ? 'running' : 'idle';

  await pool.query(
    `UPDATE vehicles
       SET lat          = COALESCE($1, lat),
           lng          = COALESCE($2, lng),
           speed        = COALESCE($3, speed),
           fuel         = COALESCE($4, fuel),
           is_active    = $5,
           vibration    = COALESCE($6, vibration),
           accel_x      = COALESCE($7, accel_x),
           accel_y      = COALESCE($8, accel_y),
           accel_z      = COALESCE($9, accel_z),
           total_accel  = COALESCE($10, total_accel),
           g_force      = COALESCE($11, g_force),
           pitch        = COALESCE($12, pitch),
           roll         = COALESCE($13, roll),
           uptime_ms    = COALESCE($14, uptime_ms),
           distance_km  = COALESCE(distance_km, 0) + $15,
           status       = $16,
           route        = CASE WHEN $1 IS NOT NULL AND $2 IS NOT NULL
                               THEN route || $17::jsonb
                               ELSE route
                          END,
           updated_at   = NOW()
     WHERE device_id    = $18`,
    [
      lat, lng, speed, fuel,
      power === true,
      vibration || 0.0,
      accelX || 0.0,
      accelY || 0.0,
      accelZ || 0.0,
      totalAccel || 0.0,
      gForce || 0.0,
      pitch || 0.0,
      roll || 0.0,
      uptimeMs || null,
      distDeltaKm,
      status,
      JSON.stringify([[lat, lng]]),
      vehicle.device_id,
    ]
  );
}

async function _storeTelemetryHistory(packet, validation) {
  const { deviceId, lat, lng, speed, fuel, power, vibration, heading, rpm, timestamp,
          accelX, accelY, accelZ, totalAccel, gForce, pitch, roll, uptimeMs } = packet;
  const ctx = validation.context;

  let distDeltaKm = 0;
  if (ctx?.vehicle?.lat && ctx?.vehicle?.lng && lat && lng) {
    const rawDist = haversineDistanceKm(ctx.vehicle.lat, ctx.vehicle.lng, lat, lng);
    if (rawDist > 0.0005 && rawDist < 0.5) distDeltaKm = rawDist;
  }

  await pool.query(
    `INSERT INTO telemetry_history
       (device_id, vehicle_plate, trip_id, uid,
        lat, lng, speed, fuel_level, engine_on, vibration, heading, rpm,
        heartbeat, raw_timestamp, received_at, is_valid, validation_notes,
        accel_x, accel_y, accel_z, total_accel, g_force, pitch, roll, uptime_ms, distance_delta_km)
     VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,NOW(),$15,$16,$17,$18,$19,$20,$21,$22,$23,$24,$25)`,
    [
      deviceId,
      ctx?.vehicle?.plate || null,
      ctx?.trip?.id       || null,
      ctx?.uid            || null,
      lat   || null, lng  || null,
      speed || null, fuel || null,
      power !== undefined ? power : null,
      vibration || null,
      heading   || null,
      rpm       || null,
      packet.heartbeat || null,
      timestamp ? new Date(timestamp) : null,
      validation.isValid,
      validation.reason || null,
      accelX || null,
      accelY || null,
      accelZ || null,
      totalAccel || null,
      gForce || null,
      pitch || null,
      roll || null,
      uptimeMs || null,
      distDeltaKm,
    ]
  );
}

async function _generateAlerts({ uid, vehicle, trip, fuelResult, idleResult, safetyResult, settings, packet }) {
  const base = { uid, vehiclePlate: vehicle.plate, tripId: trip.id, driver: trip.driver, lat: packet.lat, lng: packet.lng };

  if (fuelResult.theftDetected) {
    await alertLifecycleService.createAlert({
      ...base,
      type:     'fuel_theft',
      message:  `Fuel theft detected — ${Number(fuelResult.theftAmount).toFixed(2)}L lost while engine was OFF.`,
      severity: 'critical',
      category: 'fuel',
    });
  }

  if (fuelResult.refillDetected) {
    await alertLifecycleService.createAlert({
      ...base,
      type:     'fuel_refill',
      message:  `Fuel refill detected — ${Number(fuelResult.refillAmount).toFixed(2)}L added.`,
      severity: 'info',
      category: 'fuel',
    });
  }

  if (idleResult.warningTriggered) {
    await alertLifecycleService.createAlert({
      ...base,
      type:     'idle_warning',
      message:  'Vehicle has been idling for over 5 minutes.',
      severity: 'warning',
      category: 'idle',
    });
  }

  if (idleResult.criticalTriggered) {
    await alertLifecycleService.createAlert({
      ...base,
      type:     'idle_critical',
      message:  'Vehicle has been idling for over 15 minutes. Immediate action required.',
      severity: 'critical',
      category: 'idle',
    });
  }

  if (safetyResult.overspeedEvent) {
    await alertLifecycleService.createAlert({
      ...base,
      type:     'overspeed',
      message:  `Overspeed: ${packet.speed} km/h (limit: ${settings.overspeedThresholdKmh} km/h).`,
      severity: 'warning',
      category: 'safety',
    });
  }

  if (safetyResult.harshBrakingEvent) {
    await alertLifecycleService.createAlert({
      ...base,
      type:     'harsh_braking',
      message:  'Harsh braking detected.',
      severity: 'warning',
      category: 'safety',
    });
  }

  if (safetyResult.rapidAccelEvent) {
    await alertLifecycleService.createAlert({
      ...base,
      type:     'rapid_acceleration',
      message:  'Rapid acceleration detected.',
      severity: 'warning',
      category: 'safety',
    });
  }
}

// ═══════════════════════════════════════════════════════════════════════════════
// GET /api/telemetry/live?deviceId=DRV_ESP32_001
// Returns the current vehicle snapshot + last 20 telemetry packets for one device.
// No auth required — public endpoint for dashboard widgets.
// ═══════════════════════════════════════════════════════════════════════════════
const getLiveDeviceData = async (req, res) => {
  await fuelPriceService.getPrice().catch(() => {});
  const deviceId = req.query.deviceId || 'DRAV-001';
  const localMeta = localTelemetryStore.getLatestMeta(deviceId);

  try {
    const vehicleRes = await pool.query(
      `SELECT plate, status, lat, lng, speed, vibration, fuel,
              accel_x, accel_y, accel_z, total_accel, g_force, pitch, roll,
              uptime_ms, distance_km, updated_at
         FROM vehicles WHERE device_id = $1`,
      [deviceId]
    );

    const deviceRes = await pool.query(
      `SELECT device_id, connection_status, last_packet_at, gps_fix_status
         FROM devices WHERE device_id = $1`,
      [deviceId]
    );

    const statsRes = await pool.query(
      `SELECT COUNT(*)::int as total_packets,
              COALESCE(MAX(speed), 0) as max_speed,
              COALESCE(AVG(speed), 0) as avg_speed,
              COALESCE(MAX(vibration), 0) as max_vibration,
              COALESCE(AVG(vibration), 0) as avg_vibration,
              COALESCE(MAX(total_accel), 0) as max_accel,
              COALESCE(SUM(distance_delta_km), 0) as calculated_distance_km
         FROM telemetry_history
        WHERE device_id = $1`,
      [deviceId]
    );

    const historyRes = await pool.query(
      `SELECT lat, lng, speed, vibration,
              accel_x, accel_y, accel_z, total_accel, g_force, pitch, roll,
              distance_delta_km, uptime_ms, received_at
         FROM telemetry_history
        WHERE device_id = $1
        ORDER BY received_at DESC
        LIMIT 30`,
      [deviceId]
    );

    const vehicle  = vehicleRes.rows[0]  || null;
    const device   = deviceRes.rows[0]   || null;
    const stats    = statsRes.rows[0]    || {};
    const history  = historyRes.rows;

    // If DB has no rows for this device (e.g. DRAV-001), serve local live store if present
    if (!vehicle && !device && localMeta) {
      return res.json(localTelemetryStore.getLiveData(deviceId));
    }

    const uptimeMs = vehicle?.uptime_ms || history[0]?.uptime_ms || 0;
    const uptimeSec = Math.floor(uptimeMs / 1000);
    const uptimeHours = Math.floor(uptimeSec / 3600);
    const uptimeMins = Math.floor((uptimeSec % 3600) / 60);
    const uptimeRemainingSec = uptimeSec % 60;
    const uptimeFormatted = `${uptimeHours > 0 ? uptimeHours + 'h ' : ''}${uptimeMins}m ${uptimeRemainingSec}s`;

    const vib = Number(vehicle?.vibration || 0);
    let roadQuality = 'Smooth';
    if (vib > 2.0) roadQuality = 'Heavy Shock / Rough';
    else if (vib > 1.0) roadQuality = 'Moderate Vibrations';
    else if (vib > 0.4) roadQuality = 'Minor Road Bumps';

    const spd = Number(vehicle?.speed || 0);
    let motionStatus = 'Stationary';
    if (spd > 40) motionStatus = 'Cruising';
    else if (spd > 5) motionStatus = 'Moving';
    else if (spd > 0.2) motionStatus = 'Crawling';

    return res.json({
      deviceId,
      connected: device?.connection_status === 'online',
      lastPacketAt: device?.last_packet_at || localMeta?.lastPacketAt || null,
      gpsFix: device?.gps_fix_status || (localMeta?.gpsFix ? 'fixed' : 'no_fix'),
      gpsFixBool: localMeta?.gpsFix ?? (vehicle?.lat != null && vehicle?.lng != null),
      gpsSats: localMeta?.gpsSats ?? null,
      vibrationMoving: localMeta?.vibrationMoving ?? (vib > 0.5),
      fuelSensor: localMeta?.fuelSensor ?? null,
      uptimeMs,
      uptimeFormatted,
      stats: {
        totalPackets: stats.total_packets || 0,
        maxSpeed: parseFloat(Number(stats.max_speed || 0).toFixed(2)),
        avgSpeed: parseFloat(Number(stats.avg_speed || 0).toFixed(2)),
        maxVibration: parseFloat(Number(stats.max_vibration || 0).toFixed(3)),
        avgVibration: parseFloat(Number(stats.avg_vibration || 0).toFixed(3)),
        maxAccel: parseFloat(Number(stats.max_accel || 0).toFixed(3)),
        totalDistanceKm: parseFloat(Number(vehicle?.distance_km || stats.calculated_distance_km || 0).toFixed(3)),
      },
      vehicle: vehicle ? {
        plate:        vehicle.plate,
        status:       vehicle.status,
        lat:          vehicle.lat,
        lng:          vehicle.lng,
        speed:        vehicle.speed,
        vibration:    vehicle.vibration,
        fuel:         vehicle.fuel,
        accelX:       vehicle.accel_x,
        accelY:       vehicle.accel_y,
        accelZ:       vehicle.accel_z,
        totalAccel:   vehicle.total_accel,
        gForce:       vehicle.g_force,
        pitch:        vehicle.pitch,
        roll:         vehicle.roll,
        distanceKm:   parseFloat(Number(vehicle.distance_km || 0).toFixed(3)),
        roadQuality,
        motionStatus,
        updatedAt:    vehicle.updated_at,
      } : null,
      history: history.map(h => ({
        lat:               h.lat,
        lng:               h.lng,
        speed:             h.speed,
        vibration:         h.vibration,
        accelX:            h.accel_x,
        accelY:            h.accel_y,
        accelZ:            h.accel_z,
        totalAccel:        h.total_accel,
        gForce:            h.g_force,
        pitch:             h.pitch,
        roll:              h.roll,
        distanceDeltaKm:   h.distance_delta_km,
        uptimeMs:          h.uptime_ms,
        receivedAt:        h.received_at,
      })),
    });
  } catch (err) {
    console.warn('[getLiveDeviceData] DB unavailable, using local live store:', err.message);
    return res.json(localTelemetryStore.getLiveData(deviceId));
  }
};

module.exports = { ingestTelemetry, getLiveDeviceData };
