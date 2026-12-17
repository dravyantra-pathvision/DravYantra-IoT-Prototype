// controllers/fuelController.js
const fuelService = require('../services/fuelService');
const localTelemetryStore = require('../services/localTelemetryStore');
const fuelPriceService = require('../services/fuelPrice');
const { handleError } = require('../utils/responseHandler');

const getFuelLogs = async (req, res) => {
  await fuelPriceService.getPrice().catch(() => {});
  try {
    const list = await fuelService.getAllFuelLogs(req.user.uid);
    res.json(list);
  } catch (err) {
    console.warn('[fuelController] DB unavailable, using local fuel logs:', err.message);
    res.json(localTelemetryStore.getFuelLogs());
  }
};

const createFuelLog = async (req, res) => {
  await fuelPriceService.getPrice().catch(() => {});
  try {
    const row = await fuelService.createFuelLog(req.user.uid, req.body);
    res.json(row);
  } catch (err) {
    console.warn('[fuelController] DB unavailable, saving fuel log locally:', err.message);
    const saved = localTelemetryStore.addFuelLog(req.body);
    res.json(saved);
  }
};

const getLiveFuelPrice = async (req, res) => {
  try {
    const live = await fuelPriceService.getPrice();
    res.json(live);
  } catch (err) {
    handleError(res, 'Error fetching live fuel price', err);
  }
};

const OPENFUEL_URL = 'https://raw.githubusercontent.com/SHN2004/OpenFuel/main/prices.json';

const getFuelRates = async (req, res) => {
  try {
    const { city } = req.query;
    const defaultLive = await fuelPriceService.getPrice();
    let openFuelData = null;

    try {
      const r = await fetch(OPENFUEL_URL, { signal: AbortSignal.timeout(8000) });
      if (r.ok) openFuelData = await r.json();
    } catch (_) {}

    if (city) {
      const query = String(city).toLowerCase().trim();
      const aliases = (query === 'bangalore' || query === 'bengaluru') ? ['bangalore', 'bengaluru'] : [query];
      const dieselHit = (openFuelData?.diesel || []).find((x) =>
        aliases.includes(String(x.city || '').toLowerCase().trim())
      );
      const rateVal = dieselHit ? Number(dieselHit.price) : defaultLive.diesel;
      return res.json([{
        city: city.charAt(0).toUpperCase() + city.slice(1),
        rate: `₹${Number(rateVal).toFixed(2)}`,
        diesel: Number(rateVal),
        source: dieselHit ? 'OpenFuel' : defaultLive.source,
        updated: openFuelData?.last_updated_ist || defaultLive.updated,
      }]);
    }

    const targets = [
      { label: 'Bengaluru', names: ['bangalore', 'bengaluru'] },
      { label: 'Mumbai', names: ['mumbai'] },
      { label: 'Delhi', names: ['delhi'] },
      { label: 'Chennai', names: ['chennai'] },
      { label: 'Kolkata', names: ['kolkata'] },
    ];
    const rates = [];
    for (const t of targets) {
      const hit = (openFuelData?.diesel || []).find((x) => t.names.includes(String(x.city || '').toLowerCase().trim()));
      if (hit) {
        rates.push({
          city: t.label,
          rate: `₹${Number(hit.price).toFixed(2)}`,
          diesel: Number(hit.price),
        });
      }
    }

    if (rates.length > 0) {
      return res.json(rates);
    }

    return res.json([
      { city: 'Bengaluru', rate: `₹${Number(defaultLive.diesel).toFixed(2)}`, diesel: defaultLive.diesel },
    ]);
  } catch (err) {
    handleError(res, 'Error fetching fuel rates', err);
  }
};

module.exports = {
  getFuelLogs,
  createFuelLog,
  getFuelRates,
  getLiveFuelPrice,
};
