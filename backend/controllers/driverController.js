// controllers/driverController.js
const driverService = require('../services/driverService');
const { handleError } = require('../utils/responseHandler');
const { logAuditEvent } = require('../utils/auditLogger');

const getDrivers = async (req, res) => {
  try {
    const available = req.query.available === 'true';
    const list = available ? await driverService.getAvailableDrivers(req.user.uid) : await driverService.getAllDrivers(req.user.uid);
    res.json(list);
  } catch (err) {
    console.warn('[driverController] DB unavailable, using local ESP32 driver:', err.message);
    res.json([
      {
        id: 'DRV-ESP32-OP',
        name: 'ESP32 Operator',
        phone: '9876543210',
        age: 30,
        exp: 5,
        lic: 'DL-DRAV-001',
        lic_exp: '2029-12-31',
        blood: 'O+',
        vehicle: 'ESP32 BLE NODE',
        status: 'on_duty',
        score: 96,
        mil: 4.0,
        idle: 0,
        trips: 1,
        harsh: 0,
        over_speed: 0,
        deviation: 0,
        fuel_eff: 95,
        rating: 4.9,
        home: 'Bengaluru',
        on_leave: false,
        is_active: true,
        trip_history: [],
      },
    ]);
  }
};

const getAssignedDrivers = async (req, res) => {
  try {
    const list = await driverService.getAssignedDrivers(req.user.uid);
    res.json(list);
  } catch (err) {
    console.warn('[driverController] DB unavailable for assigned drivers, returning local fallback:', err.message);
    res.json([
      {
        id: 'DRV-ESP32-OP',
        name: 'ESP32 Operator',
        vehicle: 'ESP32 BLE NODE',
        status: 'on_duty',
      },
    ]);
  }
};

const createDriver = async (req, res) => {
  const { id } = req.body;
  if (!id) {
    return res.status(400).json({ error: 'Driver ID is required' });
  }

  try {
    const row = await driverService.createDriver(req.user.uid, req.body);
    await logAuditEvent({
      userUid: req.user.uid,
      orgUid: req.user.uid,
      module: 'Driver',
      action: 'Created',
      newValue: { id, ...req.body }
    }, req);
    res.json(row);
  } catch (err) {
    handleError(res, 'Error saving driver', err);
  }
};

const updateDriver = async (req, res) => {
  const { id } = req.params;
  try {
    const row = await driverService.updateDriver(req.user.uid, id, req.body);
    if (!row) {
      return res.status(404).json({ error: 'Driver not found or unauthorized' });
    }
    await logAuditEvent({
      userUid: req.user.uid,
      orgUid: req.user.uid,
      module: 'Driver',
      action: 'Updated',
      newValue: { id, ...req.body }
    }, req);
    res.json(row);
  } catch (err) {
    handleError(res, 'Error updating driver', err);
  }
};

const deleteDriver = async (req, res) => {
  const { id } = req.params;
  try {
    const row = await driverService.deleteDriver(req.user.uid, id);
    if (!row) {
      return res.status(404).json({ error: 'Driver not found or unauthorized' });
    }
    await logAuditEvent({
      userUid: req.user.uid,
      orgUid: req.user.uid,
      module: 'Driver',
      action: 'Deleted',
      oldValue: { id }
    }, req);
    res.json({ message: 'Driver deleted successfully' });
  } catch (err) {
    handleError(res, 'Error deleting driver', err);
  }
};

module.exports = {
  getDrivers,
  getAssignedDrivers,
  createDriver,
  updateDriver
  , deleteDriver,
};
