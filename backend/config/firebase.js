// config/firebase.js
// Firebase Admin SDK initialization (optional / graceful fallback if serviceAccountKey.json is absent)

const admin = require('firebase-admin');
const fs = require('fs');
const path = require('path');

const keyPath = process.env.FIREBASE_SERVICE_ACCOUNT || path.join(__dirname, '../serviceAccountKey.json');

try {
  if (fs.existsSync(keyPath)) {
    const serviceAccount = require(keyPath);
    admin.initializeApp({
      credential: admin.credential.cert(serviceAccount)
    });
    console.log('✅ Firebase Admin SDK initialized successfully');
  } else {
    console.warn('⚠️  serviceAccountKey.json not found — running in local mode without Firebase Admin');
  }
} catch (err) {
  console.warn('⚠️  Failed to initialize Firebase Admin SDK:', err.message);
}

module.exports = admin;

