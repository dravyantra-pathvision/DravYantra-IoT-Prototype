// routes/telemetryRoutes.js
const express = require('express');
const router = express.Router();
const telemetryController = require('../controllers/telemetryController');

// POST /api/telemetry
// This endpoint does not require authentication because it is accessed by raw hardware endpoints.
// In a real production setup, we would use an API key or HMAC signature here.
router.post('/', telemetryController.ingestTelemetry);

// GET /api/telemetry/live?deviceId=DRV_ESP32_001
// Returns the latest telemetry snapshot + recent history for a specific device.
// No auth required so the dashboard can poll even before Firebase token is ready.
router.get('/live', telemetryController.getLiveDeviceData);

module.exports = router;
