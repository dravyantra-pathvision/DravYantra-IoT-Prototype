// fuelPrice.js - free fuel price for DravYantra (OpenFuel data on GitHub, no API key)
// Needs Node 18+ (built-in fetch). Refreshes every 5 minutes (or immediately when forced).
'use strict';

const FUEL_URL = 'https://raw.githubusercontent.com/SHN2004/OpenFuel/main/prices.json';
const CITY_NAMES = ['bangalore', 'bengaluru'];   // exact city name(s), lowercase. EDIT for another city
                                                 // (for the district use ['bangalore rural'])
const REFRESH_MS = 5 * 60 * 1000;                // refresh every 5 minutes so GitHub updates propagate fast
const RETRY_MS = 60 * 1000;                      // after a failure, try again after 1 min

// Used until the first successful fetch
let price = { petrol: 111.68, diesel: 99.56, updated: null, source: 'fallback' };
let rawOpenFuelData = null;
let lastFetch = 0;      // last successful refresh
let lastAttempt = 0;    // last try, successful or not
let inFlight = null;

async function refreshPrice() {
  try {
    const bustUrl = `${FUEL_URL}?t=${Date.now()}`;
    const res = await fetch(bustUrl, { cache: 'no-store', signal: AbortSignal.timeout(10000) });
    if (!res.ok) throw new Error('HTTP ' + res.status);
    const d = await res.json();
    rawOpenFuelData = d;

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
async function getPrice(force = false) {
  const now = Date.now();
  const stale = force || (now - lastFetch > REFRESH_MS);
  if (stale && (force || now - lastAttempt > RETRY_MS)) {
    if (!inFlight) {
      lastAttempt = now;
      inFlight = refreshPrice().finally(() => { inFlight = null; });
    }
  }
  if (inFlight && (force || lastFetch === 0)) await inFlight;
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

// Aggregate and compare all Indian states & cities from OpenFuel
async function getAllStateComparison(force = false) {
  await getPrice(force);
  const d = rawOpenFuelData;
  if (!d) {
    return {
      current: price,
      updated: price.updated,
      source: price.source,
      nationalAverage: { diesel: price.diesel, petrol: price.petrol },
      cheapestDieselState: null,
      costliestDieselState: null,
      totalCities: 0,
      states: [],
    };
  }

  const stateMap = new Map();
  const ensureState = (name) => {
    const stateName = String(name || 'Unknown').trim();
    if (!stateMap.has(stateName)) {
      stateMap.set(stateName, { state: stateName, citiesMap: new Map() });
    }
    return stateMap.get(stateName);
  };

  for (const row of (d.diesel || [])) {
    const p = Number(row.price);
    if (!Number.isFinite(p) || p <= 0) continue;
    const st = ensureState(row.state);
    const cityName = String(row.city || '').trim();
    const prev = st.citiesMap.get(cityName) || { city: cityName, diesel: null, petrol: null };
    prev.diesel = p;
    st.citiesMap.set(cityName, prev);
  }

  for (const row of (d.petrol || [])) {
    const p = Number(row.price);
    if (!Number.isFinite(p) || p <= 0) continue;
    const st = ensureState(row.state);
    const cityName = String(row.city || '').trim();
    const prev = st.citiesMap.get(cityName) || { city: cityName, diesel: null, petrol: null };
    prev.petrol = p;
    st.citiesMap.set(cityName, prev);
  }

  let allDieselSum = 0, allDieselCnt = 0;
  let allPetrolSum = 0, allPetrolCnt = 0;

  const states = [];
  for (const entry of stateMap.values()) {
    const cities = Array.from(entry.citiesMap.values()).sort((a, b) => a.city.localeCompare(b.city));
    const diesels = cities.map(c => c.diesel).filter(v => v != null);
    const petrols = cities.map(c => c.petrol).filter(v => v != null);
    if (diesels.length === 0 && petrols.length === 0) continue;

    const dSum = diesels.reduce((s, v) => s + v, 0);
    const pSum = petrols.reduce((s, v) => s + v, 0);
    allDieselSum += dSum; allDieselCnt += diesels.length;
    allPetrolSum += pSum; allPetrolCnt += petrols.length;

    const dieselAvg = diesels.length ? Number((dSum / diesels.length).toFixed(2)) : 0;
    const petrolAvg = petrols.length ? Number((pSum / petrols.length).toFixed(2)) : 0;
    const dieselMin = diesels.length ? Math.min(...diesels) : 0;
    const dieselMax = diesels.length ? Math.max(...diesels) : 0;
    const petrolMin = petrols.length ? Math.min(...petrols) : 0;
    const petrolMax = petrols.length ? Math.max(...petrols) : 0;

    states.push({
      state: entry.state,
      cityCount: cities.length,
      dieselAvg,
      dieselMin,
      dieselMax,
      petrolAvg,
      petrolMin,
      petrolMax,
      diffFromBengaluruDiesel: Number((dieselAvg - price.diesel).toFixed(2)),
      diffFromBengaluruPetrol: Number((petrolAvg - price.petrol).toFixed(2)),
      cities,
    });
  }

  states.sort((a, b) => a.dieselAvg - b.dieselAvg);

  return {
    current: price,
    updated: d.last_updated_ist || price.updated,
    source: d.source || price.source,
    nationalAverage: {
      diesel: allDieselCnt ? Number((allDieselSum / allDieselCnt).toFixed(2)) : price.diesel,
      petrol: allPetrolCnt ? Number((allPetrolSum / allPetrolCnt).toFixed(2)) : price.petrol,
    },
    cheapestDieselState: states[0] || null,
    costliestDieselState: states[states.length - 1] || null,
    totalCities: allDieselCnt,
    states,
  };
}

module.exports = { getPrice, priceFor, refreshPrice, getCachedPrice, getAllStateComparison };
