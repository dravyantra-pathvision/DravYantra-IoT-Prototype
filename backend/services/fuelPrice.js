// fuelPrice.js - free fuel price for DravYantra (OpenFuel data on GitHub, no API key)
// Needs Node 18+ (built-in fetch). Refreshes at most once every 24 hours.
'use strict';

const FUEL_URL = 'https://raw.githubusercontent.com/SHN2004/OpenFuel/main/prices.json';
const CITY_NAMES = ['bangalore', 'bengaluru'];   // exact city name(s), lowercase. EDIT for another city
                                                 // (for the district use ['bangalore rural'])
const REFRESH_MS = 24 * 60 * 60 * 1000;          // refresh every 24 hours
const RETRY_MS = 10 * 60 * 1000;                 // after a failure, try again after 10 min

// Used until the first successful fetch (Goodreturns listing for 2 Dec 2026, not live)
let price = { petrol: 110.82, diesel: 98.77, updated: null, source: 'fallback' };
let lastFetch = 0;      // last successful refresh
let lastAttempt = 0;    // last try, successful or not
let inFlight = null;

async function refreshPrice() {
  try {
    const res = await fetch(FUEL_URL, { signal: AbortSignal.timeout(10000) });
    if (!res.ok) throw new Error('HTTP ' + res.status);
    const d = await res.json();

    const find = (list) => {
      const hit = (list || []).find((x) =>
        CITY_NAMES.includes(String(x.city).toLowerCase().trim()));
      return hit ? Number(hit.price) : null;
    };
    const petrol = find(d.petrol);
    const diesel = find(d.diesel);

    if (petrol > 0 && diesel > 0) {
      price = { petrol, diesel, updated: d.last_updated_ist || null, source: 'OpenFuel' };
      lastFetch = Date.now();
      return true;
    }
    console.warn('fuelPrice: city not found in prices.json, keeping the old price');
  } catch (e) {
    console.warn('fuelPrice: refresh failed (' + e.message + '), keeping the old price');
  }
  return false;
}

// Returns { petrol, diesel, updated, source }. Safe to call on every request.
async function getPrice() {
  const now = Date.now();
  const stale = now - lastFetch > REFRESH_MS;
  if (stale && now - lastAttempt > RETRY_MS && !inFlight) {
    lastAttempt = now;
    inFlight = refreshPrice().finally(() => { inFlight = null; });
  }
  if (inFlight && lastFetch === 0) await inFlight;   // first call waits for the first fetch
  return price;
}

// Non-blocking cached getter for synchronous calculation paths; kicks off background refresh if stale.
function getCachedPrice() {
  const now = Date.now();
  const stale = now - lastFetch > REFRESH_MS;
  if (stale && now - lastAttempt > RETRY_MS && !inFlight) {
    lastAttempt = now;
    inFlight = refreshPrice().finally(() => { inFlight = null; });
  }
  return price;
}

// priceFor('diesel') or priceFor('petrol') -> rupees per litre
async function priceFor(fuelType) {
  const p = await getPrice();
  return fuelType === 'petrol' ? p.petrol : p.diesel;
}

module.exports = { getPrice, priceFor, refreshPrice, getCachedPrice };
