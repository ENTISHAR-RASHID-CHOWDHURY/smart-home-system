const crypto = require("crypto");

const { initializeApp } = require("firebase-admin/app");
const { getFirestore, FieldValue, Timestamp } = require("firebase-admin/firestore");
const { getMessaging } = require("firebase-admin/messaging");
const { setGlobalOptions } = require("firebase-functions/v2");
const { onCall, onRequest, HttpsError } = require("firebase-functions/v2/https");
const { onSchedule } = require("firebase-functions/v2/scheduler");
const { logger } = require("firebase-functions");

initializeApp();
setGlobalOptions({ region: "us-central1", maxInstances: 5 });

const db = getFirestore();
const REGION = "us-central1";
const COMMAND_TTL_MS = 90 * 1000;
const READING_INTERVAL_MS = 5 * 60 * 1000;
const STALE_DEVICE_MS = 2 * 60 * 1000;
const STATUSES = new Set(["online", "offline", "error", "not_installed", "uncalibrated", "unknown"]);
const SENSOR_NAMES = new Set(["ds18b20", "lm35", "dht11", "bh1750", "ldr", "sht31", "pir", "mq2"]);
const INVITE_MINUTES = new Set([60, 1440, 10080]);
const ASSIGNABLE_ROLES = new Set(["admin", "member", "guest"]);

function sha256(value) {
  return crypto.createHash("sha256").update(value).digest("hex");
}

function safeEqualHex(left, right) {
  if (typeof left !== "string" || typeof right !== "string" || left.length !== right.length) {
    return false;
  }
  return crypto.timingSafeEqual(Buffer.from(left), Buffer.from(right));
}

function deviceSyncUrl() {
  if (process.env.DEVICE_SYNC_URL) {
    return process.env.DEVICE_SYNC_URL;
  }
  const project = process.env.GCLOUD_PROJECT || process.env.GCP_PROJECT || "PROJECT_ID";
  return `https://${REGION}-${project}.cloudfunctions.net/deviceSync`;
}

function requireAuth(request) {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Sign in required.");
  }
  return request.auth.uid;
}

function asTrimmedString(value, max) {
  if (typeof value !== "string") return "";
  return value.trim().slice(0, max);
}

function finiteNumber(value, min, max) {
  if (typeof value !== "number" || !Number.isFinite(value)) return null;
  if (value < min || value > max) return null;
  return value;
}

function requireNumber(value, min, max, message) {
  const number = finiteNumber(value, min, max);
  if (number === null) {
    throw new HttpsError("invalid-argument", message);
  }
  return number;
}

function requireInteger(value, min, max, message) {
  if (!Number.isInteger(value) || value < min || value > max) {
    throw new HttpsError("invalid-argument", message);
  }
  return value;
}

function requireBoolean(value, message) {
  if (typeof value !== "boolean") {
    throw new HttpsError("invalid-argument", message);
  }
  return value;
}

async function callerProfile(request) {
  const uid = requireAuth(request);
  const snap = await db.collection("users").doc(uid).get();
  const data = snap.data() || {};
  const email = request.auth.token.email || data.email || "";
  const displayName = asTrimmedString(data.displayName, 80) || asTrimmedString(request.auth.token.name, 80) || "User";
  return { uid, email, displayName };
}

async function requireMember(homeId, uid) {
  const snap = await db.collection("homes").doc(homeId).collection("members").doc(uid).get();
  if (!snap.exists || snap.data().status !== "active") {
    throw new HttpsError("permission-denied", "You do not have access to this home.");
  }
  return snap.data();
}

function accessRef(uid) {
  return db.collection("users").doc(uid).collection("access").doc("summary");
}

function nextHomes(accessSnap, entry) {
  const current = accessSnap.exists && Array.isArray(accessSnap.data().homes) ? accessSnap.data().homes : [];
  const filtered = current.filter((home) => home && home.homeId !== entry.homeId);
  if (entry.status === "active") {
    filtered.push({
      homeId: entry.homeId,
      name: entry.name,
      role: entry.role,
      status: "active",
      deviceId: entry.deviceId || null,
    });
  }
  return filtered;
}

function defaultAutomation(uid) {
  return {
    version: 1,
    mode: "manual",
    temperature: {
      enabled: false,
      onAboveC: 30,
      offBelowC: 28,
      minSwitchSeconds: 30,
      minSpeed: 40,
      maxSpeed: 100,
      speedSpanC: 4,
    },
    light: {
      enabled: false,
      targetLux: 250,
      minBrightness: 0,
      maxBrightness: 80,
    },
    motion: {
      enabled: false,
      onBrightness: 70,
      inactivitySeconds: 60,
    },
    updatedAt: FieldValue.serverTimestamp(),
    updatedBy: uid,
  };
}

function validateAutomation(input) {
  if (!input || typeof input !== "object") {
    throw new HttpsError("invalid-argument", "Automation settings are missing.");
  }
  const mode = input.mode === "automatic" || input.mode === "manual" ? input.mode : null;
  if (!mode) {
    throw new HttpsError("invalid-argument", "Mode must be automatic or manual.");
  }
  const temperature = input.temperature || {};
  const light = input.light || {};
  const motion = input.motion || {};
  const onAboveC = requireNumber(temperature.onAboveC, -20, 80, "Upper temperature threshold must be between -20 and 80 °C.");
  const offBelowC = requireNumber(temperature.offBelowC, -20, 80, "Lower temperature threshold must be between -20 and 80 °C.");
  if (onAboveC < offBelowC + 0.5) {
    throw new HttpsError("invalid-argument", "The upper temperature threshold must be at least 0.5 °C above the lower threshold.");
  }
  const minSpeed = requireInteger(temperature.minSpeed, 0, 100, "Minimum fan speed must be an integer from 0 to 100.");
  const maxSpeed = requireInteger(temperature.maxSpeed, 0, 100, "Maximum fan speed must be an integer from 0 to 100.");
  if (minSpeed > maxSpeed) {
    throw new HttpsError("invalid-argument", "Minimum fan speed cannot exceed maximum fan speed.");
  }
  const minBrightness = requireInteger(light.minBrightness, 0, 100, "Minimum brightness must be an integer from 0 to 100.");
  const maxBrightness = requireInteger(light.maxBrightness, 0, 100, "Maximum brightness must be an integer from 0 to 100.");
  if (minBrightness > maxBrightness) {
    throw new HttpsError("invalid-argument", "Minimum brightness cannot exceed maximum brightness.");
  }
  return {
    mode,
    temperature: {
      enabled: requireBoolean(temperature.enabled, "Temperature automation needs an enabled flag."),
      onAboveC,
      offBelowC,
      minSwitchSeconds: requireInteger(temperature.minSwitchSeconds, 5, 600, "Fan switch hold-off must be from 5 to 600 seconds."),
      minSpeed,
      maxSpeed,
      speedSpanC: requireNumber(temperature.speedSpanC, 0.5, 20, "Fan speed span must be from 0.5 to 20 °C."),
    },
    light: {
      enabled: requireBoolean(light.enabled, "Light automation needs an enabled flag."),
      targetLux: requireNumber(light.targetLux, 1, 100000, "Target illumination must be from 1 to 100000 lux."),
      minBrightness,
      maxBrightness,
    },
    motion: {
      enabled: requireBoolean(motion.enabled, "Motion automation needs an enabled flag."),
      onBrightness: requireInteger(motion.onBrightness, 0, 100, "Occupancy brightness must be an integer from 0 to 100."),
      inactivitySeconds: requireInteger(motion.inactivitySeconds, 5, 3600, "Inactivity time must be from 5 to 3600 seconds."),
    },
  };
}

function sanitizeStatus(value) {
  return STATUSES.has(value) ? value : "unknown";
}

function measurement(status, value) {
  if (status !== "online") return null;
  return value;
}

function sanitizeTemp(raw) {
  const source = raw && typeof raw === "object" ? raw : {};
  let status = sanitizeStatus(source.status);
  const temperature = finiteNumber(source.temperature, -55, 125);
  if (status === "online" && temperature === null) status = "error";
  const result = {
    temperature: measurement(status, temperature),
    unit: "C",
    status,
  };
  const rawAdc = finiteNumber(source.raw_adc, 0, 65535);
  if (rawAdc !== null) result.raw_adc = Math.round(rawAdc);
  return result;
}

function sanitizeDht(raw) {
  const source = raw && typeof raw === "object" ? raw : {};
  let status = sanitizeStatus(source.status);
  const temperature = finiteNumber(source.temperature, -55, 125);
  const humidity = finiteNumber(source.humidity, 0, 100);
  if (status === "online" && (temperature === null || humidity === null)) status = "error";
  return {
    temperature: measurement(status, temperature),
    humidity: measurement(status, humidity),
    unit_temperature: "C",
    unit_humidity: "%",
    status,
  };
}

function sanitizeSht(raw) {
  const source = raw && typeof raw === "object" ? raw : {};
  let status = sanitizeStatus(source.status);
  const temperature = finiteNumber(source.temperature, -40, 125);
  const humidity = finiteNumber(source.humidity, 0, 100);
  if (status === "online" && humidity === null) status = "error";
  return {
    temperature: measurement(status, temperature),
    humidity: measurement(status, humidity),
    unit_temperature: "C",
    unit_humidity: "%",
    status,
  };
}

function sanitizeLight(raw) {
  const source = raw && typeof raw === "object" ? raw : {};
  let status = sanitizeStatus(source.status);
  const illuminance = finiteNumber(source.illuminance, 0, 1000000);
  if (status === "online" && illuminance === null) status = "error";
  const result = {
    illuminance: measurement(status, illuminance),
    unit: "lux",
    status,
  };
  const rawAdc = finiteNumber(source.raw_adc, 0, 65535);
  if (rawAdc !== null) result.raw_adc = Math.round(rawAdc);
  return result;
}

function sanitizePir(raw) {
  const source = raw && typeof raw === "object" ? raw : {};
  let status = sanitizeStatus(source.status);
  const motion = typeof source.motion === "boolean" ? source.motion : null;
  if (status === "online" && motion === null) status = "error";
  return { motion: status === "online" ? motion : null, status };
}

function sanitizeMq2(raw) {
  const source = raw && typeof raw === "object" ? raw : {};
  let status = sanitizeStatus(source.status);
  const rawAdc = finiteNumber(source.raw_adc, 0, 65535);
  const ppm = finiteNumber(source.concentration_ppm, 0, 100000);
  const alert = typeof source.alert === "boolean" ? source.alert : null;
  if (status === "online" && rawAdc === null && ppm === null && alert === null) status = "error";
  const result = {
    raw_adc: status === "online" && rawAdc !== null ? Math.round(rawAdc) : null,
    concentration_ppm: status === "online" ? ppm : null,
    alert: status === "online" ? alert : null,
    status,
  };
  return result;
}

function sanitizeWeights(raw) {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return {};
  const weights = {};
  for (const [key, value] of Object.entries(raw)) {
    if (!SENSOR_NAMES.has(key)) continue;
    const weight = finiteNumber(value, 0, 1);
    if (weight !== null) weights[key] = weight;
  }
  return weights;
}

function sanitizeInputs(raw) {
  if (!Array.isArray(raw)) return [];
  return raw.filter((name) => typeof name === "string" && SENSOR_NAMES.has(name)).slice(0, 8);
}

function sanitizeFusion(raw, unit, min, max) {
  const source = raw && typeof raw === "object" ? raw : {};
  return {
    arithmetic_mean: finiteNumber(source.arithmetic_mean, min, max),
    weighted_mean: finiteNumber(source.weighted_mean, min, max),
    fused: finiteNumber(source.fused, min, max),
    unit,
    weights: sanitizeWeights(source.weights),
    inputs_used: sanitizeInputs(source.inputs_used),
  };
}

function sanitizeLevel(raw, levelKey) {
  const source = raw && typeof raw === "object" ? raw : {};
  const state = source.state === "on" || source.state === "off" ? source.state : null;
  const level = finiteNumber(source[levelKey], 0, 100);
  return {
    state,
    [levelKey]: level === null ? null : Math.round(level),
  };
}

function sanitizeRule(raw) {
  const source = raw && typeof raw === "object" ? raw : {};
  const status = ["disabled", "sensor_unavailable", "holding", "running"].includes(source.status)
    ? source.status
    : "unknown";
  return {
    enabled: typeof source.enabled === "boolean" ? source.enabled : null,
    active: typeof source.active === "boolean" ? source.active : null,
    status,
  };
}

function sanitizeTelemetry(body) {
  const sensors = body.sensors && typeof body.sensors === "object" ? body.sensors : {};
  const fusion = body.fusion && typeof body.fusion === "object" ? body.fusion : {};
  const appliances = body.appliances && typeof body.appliances === "object" ? body.appliances : {};
  const automation = body.automation && typeof body.automation === "object" ? body.automation : {};
  const wifi = body.wifi && typeof body.wifi === "object" ? body.wifi : {};
  const rules = automation.rules && typeof automation.rules === "object" ? automation.rules : {};
  return {
    deviceTimestamp: typeof body.timestamp === "string" ? body.timestamp.slice(0, 40) : null,
    firmware: asTrimmedString(body.firmware, 40) || null,
    wifi: {
      connected: typeof wifi.connected === "boolean" ? wifi.connected : null,
      rssi: (() => {
        const rssi = finiteNumber(wifi.rssi, -120, 0);
        return rssi === null ? null : Math.round(rssi);
      })(),
    },
    sensors: {
      ds18b20: sanitizeTemp(sensors.ds18b20),
      lm35: sanitizeTemp(sensors.lm35),
      dht11: sanitizeDht(sensors.dht11),
      bh1750: sanitizeLight(sensors.bh1750),
      ldr: sanitizeLight(sensors.ldr),
      sht31: sanitizeSht(sensors.sht31),
      pir: sanitizePir(sensors.pir),
      mq2: sanitizeMq2(sensors.mq2),
    },
    fusion: {
      temperature: sanitizeFusion(fusion.temperature, "C", -55, 125),
      light: sanitizeFusion(fusion.light, "lux", 0, 1000000),
      humidity: sanitizeFusion(fusion.humidity, "%", 0, 100),
    },
    appliances: {
      fan: sanitizeLevel(appliances.fan, "speed"),
      led: sanitizeLevel(appliances.led, "brightness"),
      buzzer: {
        state: appliances.buzzer && (appliances.buzzer.state === "on" || appliances.buzzer.state === "off")
          ? appliances.buzzer.state
          : null,
      },
    },
    automation: {
      mode: automation.mode === "automatic" || automation.mode === "manual" ? automation.mode : null,
      config_version: Number.isInteger(automation.config_version) ? automation.config_version : null,
      rules: {
        temperature: sanitizeRule(rules.temperature),
        light: sanitizeRule(rules.light),
        motion: sanitizeRule(rules.motion),
      },
    },
  };
}

function publicAutomation(data) {
  if (!data) {
    return {
      version: 0,
      mode: "manual",
      temperature: defaultAutomation("").temperature,
      light: defaultAutomation("").light,
      motion: defaultAutomation("").motion,
    };
  }
  return {
    version: data.version || 0,
    mode: data.mode === "automatic" ? "automatic" : "manual",
    temperature: data.temperature,
    light: data.light,
    motion: data.motion,
  };
}

function addAverage(updates, field, value) {
  if (typeof value !== "number" || !Number.isFinite(value)) return;
  updates[`${field}Sum`] = FieldValue.increment(value);
  updates[`${field}Count`] = FieldValue.increment(1);
}

async function writeHistory(homeRef, deviceId, telemetry) {
  const deviceRef = homeRef.collection("devices").doc(deviceId);
  const deviceSnap = await deviceRef.get();
  const last = deviceSnap.data()?.lastReadingAt;
  const lastMs = last && typeof last.toDate === "function" ? last.toDate().getTime() : 0;
  if (Date.now() - lastMs < READING_INTERVAL_MS) return;

  const receivedAt = Timestamp.now();
  const reading = {
    deviceId,
    receivedAt,
    ...telemetry,
  };
  await homeRef.collection("readings").add(reading);

  const hour = new Date();
  hour.setUTCMinutes(0, 0, 0);
  const hourId = hour.toISOString().slice(0, 13).replace(/[-:T]/g, "");
  const updates = {
    start: Timestamp.fromDate(hour),
    samples: FieldValue.increment(1),
  };
  const sensors = telemetry.sensors;
  const fusion = telemetry.fusion;
  addAverage(updates, "tempFused", fusion.temperature.fused);
  addAverage(updates, "tempMean", fusion.temperature.arithmetic_mean);
  addAverage(updates, "tempWeighted", fusion.temperature.weighted_mean);
  addAverage(updates, "ds18b20", sensors.ds18b20.temperature);
  addAverage(updates, "lm35", sensors.lm35.temperature);
  addAverage(updates, "dhtTemp", sensors.dht11.temperature);
  addAverage(updates, "dhtHum", sensors.dht11.humidity);
  addAverage(updates, "shtHum", sensors.sht31.humidity);
  addAverage(updates, "humFused", fusion.humidity.fused);
  addAverage(updates, "bh1750", sensors.bh1750.illuminance);
  addAverage(updates, "ldr", sensors.ldr.illuminance);
  addAverage(updates, "lightFused", fusion.light.fused);
  addAverage(updates, "lightMean", fusion.light.arithmetic_mean);
  addAverage(updates, "lightWeighted", fusion.light.weighted_mean);
  if (telemetry.appliances.fan.state === "on" || telemetry.appliances.fan.state === "off") {
    addAverage(updates, "fanSpeed", telemetry.appliances.fan.speed);
    if (telemetry.appliances.fan.state === "on") updates.fanOnCount = FieldValue.increment(1);
  }
  if (telemetry.appliances.led.state === "on" || telemetry.appliances.led.state === "off") {
    addAverage(updates, "led", telemetry.appliances.led.brightness);
    if (telemetry.appliances.led.state === "on") updates.ledOnCount = FieldValue.increment(1);
  }
  await homeRef.collection("rollups").doc(hourId).set(updates, { merge: true });
  await deviceRef.set({ lastReadingAt: receivedAt }, { merge: true });
}

async function notifyHome(homeId, title, body, prefKey) {
  try {
    const members = await db.collection("homes").doc(homeId).collection("members").where("status", "==", "active").get();
    const tokens = [];
    for (const member of members.docs) {
      const userSnap = await db.collection("users").doc(member.id).get();
      const user = userSnap.data() || {};
      const prefs = user.notificationPrefs || {};
      if (prefKey === "motionAlerts" || prefKey === "automationAlerts") {
        if (prefs[prefKey] !== true) continue;
      } else if (prefs[prefKey] === false) {
        continue;
      }
      if (typeof user.fcmToken === "string" && user.fcmToken.length > 10) {
        tokens.push(user.fcmToken);
      }
    }
    if (tokens.length === 0) return;
    await getMessaging().sendEachForMulticast({
      tokens,
      notification: { title, body },
    });
  } catch (error) {
    logger.warn("Notification delivery failed", { homeId, message: error.message });
  }
}

async function applyCommandResults(homeId, results) {
  if (!Array.isArray(results)) return;
  for (const result of results.slice(0, 10)) {
    if (!result || typeof result.command_id !== "string" || result.command_id.length > 128) continue;
    if (result.status !== "acknowledged" && result.status !== "failed") continue;
    const detail = typeof result.detail === "string" ? result.detail.slice(0, 200) : "";
    const ref = db.collection("homes").doc(homeId).collection("commands").doc(result.command_id);
    await db.runTransaction(async (transaction) => {
      const snap = await transaction.get(ref);
      if (!snap.exists || snap.data().status !== "pending") return;
      transaction.update(ref, {
        status: result.status,
        detail,
        resolvedAt: FieldValue.serverTimestamp(),
      });
    });
  }
}

async function expirePendingCommands(homeId) {
  const cutoff = Timestamp.fromDate(new Date(Date.now() - COMMAND_TTL_MS));
  let query = db.collectionGroup("commands").where("status", "==", "pending").where("createdAt", "<", cutoff);
  if (homeId) {
    query = db.collection("homes").doc(homeId).collection("commands").where("status", "==", "pending").where("createdAt", "<", cutoff);
  }
  const snap = await query.limit(100).get();
  if (snap.empty) return;
  const batch = db.batch();
  for (const doc of snap.docs) {
    batch.update(doc.ref, {
      status: "failed",
      detail: "The controller did not acknowledge the command before it expired.",
      resolvedAt: FieldValue.serverTimestamp(),
    });
  }
  await batch.commit();
}

function cleanCommand(type, payload) {
  if (type === "buzzer_set") {
    const state = payload && payload.state;
    if (state !== "on" && state !== "off") {
      throw new HttpsError("invalid-argument", "Buzzer state must be on or off.");
    }
    return { state };
  }
  const levelKey = type === "fan_set" ? "speed" : "brightness";
  const label = type === "fan_set" ? "Fan speed" : "Brightness";
  const state = payload && payload.state;
  const level = payload && payload[levelKey];
  if (state !== "on" && state !== "off") {
    throw new HttpsError("invalid-argument", "Appliance state must be on or off.");
  }
  if (!Number.isInteger(level) || level < 0 || level > 100) {
    throw new HttpsError("invalid-argument", `${label} must be an integer from 0 to 100.`);
  }
  if (state === "off" && level !== 0) {
    throw new HttpsError("invalid-argument", `Turn the appliance off with ${levelKey} 0.`);
  }
  if (state === "on" && level === 0) {
    throw new HttpsError("invalid-argument", `Turn the appliance on with ${levelKey} from 1 to 100.`);
  }
  return { state, [levelKey]: level };
}

async function findInvitation(token) {
  if (typeof token !== "string" || token.length < 20 || token.length > 200) {
    throw new HttpsError("invalid-argument", "This QR code is not a SmartSense Home invitation.");
  }
  const snap = await db.collectionGroup("invitations").where("tokenHash", "==", sha256(token)).limit(1).get();
  if (snap.empty) {
    throw new HttpsError("not-found", "This invitation is invalid.");
  }
  return snap.docs[0];
}

function invitationState(data) {
  const expiresAt = data.expiresAt && typeof data.expiresAt.toDate === "function" ? data.expiresAt.toDate() : null;
  if (data.status === "pending" && expiresAt && expiresAt.getTime() <= Date.now()) {
    return "expired";
  }
  return data.status || "invalid";
}

const callableOptions = { invoker: "public" };

exports.createHome = onCall(callableOptions, async (request) => {
  const profile = await callerProfile(request);
  const name = asTrimmedString(request.data?.name, 60);
  const info = asTrimmedString(request.data?.info, 300);
  if (name.length < 2) {
    throw new HttpsError("invalid-argument", "Enter a home name of at least 2 characters.");
  }
  const accessSnap = await accessRef(profile.uid).get();
  const owned = (accessSnap.data()?.homes || []).filter((home) => home.role === "owner" && home.status === "active");
  if (owned.length >= 3) {
    throw new HttpsError("resource-exhausted", "This account already owns the maximum of 3 homes.");
  }

  const homeRef = db.collection("homes").doc();
  const deviceId = `pico_${crypto.randomBytes(4).toString("hex")}`;
  const deviceKey = crypto.randomBytes(24).toString("base64url");
  const syncUrl = deviceSyncUrl();
  const entry = {
    homeId: homeRef.id,
    name,
    role: "owner",
    status: "active",
    deviceId,
  };

  await db.runTransaction(async (transaction) => {
    const access = await transaction.get(accessRef(profile.uid));
    transaction.set(homeRef, {
      name,
      info,
      ownerId: profile.uid,
      deviceId,
      createdAt: FieldValue.serverTimestamp(),
    });
    transaction.set(homeRef.collection("members").doc(profile.uid), {
      uid: profile.uid,
      email: profile.email,
      displayName: profile.displayName,
      role: "owner",
      status: "active",
      joinedAt: FieldValue.serverTimestamp(),
    });
    transaction.set(homeRef.collection("devices").doc(deviceId), {
      deviceId,
      homeId: homeRef.id,
      name: "Raspberry Pi Pico W",
      syncUrl,
      createdAt: FieldValue.serverTimestamp(),
      lastSeen: null,
      offlineNoticeSent: false,
    });
    transaction.set(homeRef.collection("devices").doc(deviceId).collection("secrets").doc("auth"), {
      keyHash: sha256(deviceKey),
      createdAt: FieldValue.serverTimestamp(),
    });
    transaction.set(homeRef.collection("automation").doc("config"), defaultAutomation(profile.uid));
    transaction.set(accessRef(profile.uid), {
      homes: nextHomes(access, entry),
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
  });

  return {
    homeId: homeRef.id,
    homeName: name,
    deviceId,
    deviceKey,
    syncUrl,
  };
});

exports.updateHome = onCall(callableOptions, async (request) => {
  const profile = await callerProfile(request);
  const homeId = asTrimmedString(request.data?.homeId, 128);
  const name = asTrimmedString(request.data?.name, 60);
  const info = asTrimmedString(request.data?.info, 300);
  if (name.length < 2) {
    throw new HttpsError("invalid-argument", "Enter a home name of at least 2 characters.");
  }
  const member = await requireMember(homeId, profile.uid);
  if (member.role !== "owner" && member.role !== "admin") {
    throw new HttpsError("permission-denied", "Only an owner or admin can edit home information.");
  }
  const homeRef = db.collection("homes").doc(homeId);
  await homeRef.update({ name, info });
  const members = await homeRef.collection("members").where("status", "==", "active").get();
  for (const memberDoc of members.docs) {
    const ref = accessRef(memberDoc.id);
    await db.runTransaction(async (transaction) => {
      const snap = await transaction.get(ref);
      if (!snap.exists) return;
      const homes = Array.isArray(snap.data().homes) ? snap.data().homes : [];
      transaction.update(ref, {
        homes: homes.map((home) => (home.homeId === homeId ? { ...home, name } : home)),
        updatedAt: FieldValue.serverTimestamp(),
      });
    });
  }
  return { ok: true };
});

exports.updateAutomation = onCall(callableOptions, async (request) => {
  const profile = await callerProfile(request);
  const homeId = asTrimmedString(request.data?.homeId, 128);
  const member = await requireMember(homeId, profile.uid);
  if (member.role !== "owner" && member.role !== "admin") {
    throw new HttpsError("permission-denied", "Only an owner or admin can change automation.");
  }
  const cleaned = validateAutomation(request.data?.config);
  const ref = db.collection("homes").doc(homeId).collection("automation").doc("config");
  const version = await db.runTransaction(async (transaction) => {
    const snap = await transaction.get(ref);
    const nextVersion = (snap.data()?.version || 0) + 1;
    transaction.set(ref, {
      ...cleaned,
      version: nextVersion,
      updatedAt: FieldValue.serverTimestamp(),
      updatedBy: profile.uid,
    });
    return nextVersion;
  });
  return { version };
});

exports.issueCommand = onCall(callableOptions, async (request) => {
  const profile = await callerProfile(request);
  const homeId = asTrimmedString(request.data?.homeId, 128);
  const type = request.data?.type;
  if (!["fan_set", "led_set", "buzzer_set"].includes(type)) {
    throw new HttpsError("invalid-argument", "Unknown appliance command.");
  }
  const member = await requireMember(homeId, profile.uid);
  if (!["owner", "admin", "member"].includes(member.role)) {
    throw new HttpsError("permission-denied", "Your role cannot control appliances.");
  }
  const homeSnap = await db.collection("homes").doc(homeId).get();
  if (!homeSnap.exists) {
    throw new HttpsError("not-found", "Home not found.");
  }
  const configSnap = await db.collection("homes").doc(homeId).collection("automation").doc("config").get();
  if ((configSnap.data()?.mode || "manual") === "automatic") {
    throw new HttpsError("failed-precondition", "Automatic mode is active. Switch to manual mode before sending appliance commands.");
  }
  const payload = cleanCommand(type, request.data?.payload);
  await expirePendingCommands(homeId);
  const commandRef = db.collection("homes").doc(homeId).collection("commands").doc();
  await commandRef.set({
    type,
    payload,
    status: "pending",
    requestedBy: profile.uid,
    homeId,
    deviceId: homeSnap.data().deviceId || null,
    createdAt: FieldValue.serverTimestamp(),
  });
  return { commandId: commandRef.id };
});

exports.createInvitation = onCall(callableOptions, async (request) => {
  const profile = await callerProfile(request);
  const homeId = asTrimmedString(request.data?.homeId, 128);
  const role = request.data?.role;
  const expiresInMinutes = request.data?.expiresInMinutes;
  const member = await requireMember(homeId, profile.uid);
  if (member.role !== "owner") {
    throw new HttpsError("permission-denied", "Only the owner can create invitations.");
  }
  if (!ASSIGNABLE_ROLES.has(role)) {
    throw new HttpsError("invalid-argument", "Choose an admin, member, or guest role.");
  }
  if (!INVITE_MINUTES.has(expiresInMinutes)) {
    throw new HttpsError("invalid-argument", "Choose an expiration of 1 hour, 24 hours, or 7 days.");
  }
  const homeSnap = await db.collection("homes").doc(homeId).get();
  const token = crypto.randomBytes(32).toString("base64url");
  const expiresAt = Timestamp.fromDate(new Date(Date.now() + expiresInMinutes * 60 * 1000));
  const inviteRef = db.collection("homes").doc(homeId).collection("invitations").doc();
  await inviteRef.set({
    homeId,
    tokenHash: sha256(token),
    role,
    status: "pending",
    createdBy: profile.uid,
    createdByName: profile.displayName,
    createdAt: FieldValue.serverTimestamp(),
    expiresAt,
    acceptedBy: null,
  });
  return {
    invitationId: inviteRef.id,
    token,
    role,
    homeName: homeSnap.data()?.name || "SmartSense Home",
    expiresAt: expiresAt.toDate().toISOString(),
    qrPayload: `smartsense://invite?t=${encodeURIComponent(token)}`,
  };
});

exports.previewInvitation = onCall(callableOptions, async (request) => {
  await callerProfile(request);
  const doc = await findInvitation(request.data?.token);
  const data = doc.data();
  const state = invitationState(data);
  if (state === "expired" && data.status === "pending") {
    await doc.ref.update({ status: "expired" });
  }
  if (state !== "pending") {
    const messages = {
      expired: "This invitation has expired.",
      revoked: "This invitation was revoked.",
      accepted: "This invitation has already been used.",
    };
    throw new HttpsError("failed-precondition", messages[state] || "This invitation is no longer valid.");
  }
  const homeSnap = await doc.ref.parent.parent.get();
  return {
    homeName: homeSnap.data()?.name || "Smart home",
    role: data.role,
    invitedBy: data.createdByName || "Home owner",
    expiresAt: data.expiresAt.toDate().toISOString(),
    status: "pending",
  };
});

exports.acceptInvitation = onCall(callableOptions, async (request) => {
  const profile = await callerProfile(request);
  const doc = await findInvitation(request.data?.token);
  const homeRef = doc.ref.parent.parent;
  await db.runTransaction(async (transaction) => {
    const fresh = await transaction.get(doc.ref);
    const home = await transaction.get(homeRef);
    const memberRef = homeRef.collection("members").doc(profile.uid);
    const existingMember = await transaction.get(memberRef);
    const access = await transaction.get(accessRef(profile.uid));
    if (!fresh.exists || !home.exists) {
      throw new HttpsError("not-found", "This invitation is invalid.");
    }
    const data = fresh.data();
    const state = invitationState(data);
    if (state !== "pending") {
      throw new HttpsError("failed-precondition", "This invitation is no longer valid.");
    }
    if (existingMember.exists && existingMember.data().status === "active") {
      throw new HttpsError("already-exists", "This account already has access to the home.");
    }
    transaction.update(doc.ref, {
      status: "accepted",
      acceptedBy: profile.uid,
      acceptedAt: FieldValue.serverTimestamp(),
    });
    transaction.set(memberRef, {
      uid: profile.uid,
      email: profile.email,
      displayName: profile.displayName,
      role: data.role,
      status: "active",
      joinedAt: FieldValue.serverTimestamp(),
    });
    transaction.set(accessRef(profile.uid), {
      homes: nextHomes(access, {
        homeId: homeRef.id,
        name: home.data().name,
        role: data.role,
        status: "active",
        deviceId: home.data().deviceId || null,
      }),
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
  });
  return { ok: true };
});

exports.revokeInvitation = onCall(callableOptions, async (request) => {
  const profile = await callerProfile(request);
  const homeId = asTrimmedString(request.data?.homeId, 128);
  const invitationId = asTrimmedString(request.data?.invitationId, 128);
  const member = await requireMember(homeId, profile.uid);
  if (member.role !== "owner") {
    throw new HttpsError("permission-denied", "Only the owner can revoke invitations.");
  }
  const ref = db.collection("homes").doc(homeId).collection("invitations").doc(invitationId);
  const snap = await ref.get();
  if (!snap.exists) {
    throw new HttpsError("not-found", "Invitation not found.");
  }
  if (snap.data().status !== "pending") {
    throw new HttpsError("failed-precondition", "Only a pending invitation can be revoked.");
  }
  await ref.update({ status: "revoked", revokedAt: FieldValue.serverTimestamp() });
  return { ok: true };
});

exports.updateMemberRole = onCall(callableOptions, async (request) => {
  const profile = await callerProfile(request);
  const homeId = asTrimmedString(request.data?.homeId, 128);
  const memberId = asTrimmedString(request.data?.memberId, 128);
  const role = request.data?.role;
  const actor = await requireMember(homeId, profile.uid);
  if (actor.role !== "owner") {
    throw new HttpsError("permission-denied", "Only the owner can change roles.");
  }
  if (!ASSIGNABLE_ROLES.has(role)) {
    throw new HttpsError("invalid-argument", "Choose an admin, member, or guest role.");
  }
  if (memberId === profile.uid) {
    throw new HttpsError("failed-precondition", "The owner role cannot be changed here.");
  }
  const homeSnap = await db.collection("homes").doc(homeId).get();
  const memberRef = db.collection("homes").doc(homeId).collection("members").doc(memberId);
  await db.runTransaction(async (transaction) => {
    const memberSnap = await transaction.get(memberRef);
    const access = await transaction.get(accessRef(memberId));
    if (!memberSnap.exists || memberSnap.data().status !== "active") {
      throw new HttpsError("not-found", "That person does not have active access.");
    }
    if (memberSnap.data().role === "owner") {
      throw new HttpsError("permission-denied", "The owner role cannot be changed here.");
    }
    transaction.update(memberRef, { role, updatedAt: FieldValue.serverTimestamp() });
    transaction.set(accessRef(memberId), {
      homes: nextHomes(access, {
        homeId,
        name: homeSnap.data()?.name || "Smart home",
        role,
        status: "active",
        deviceId: homeSnap.data()?.deviceId || null,
      }),
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
  });
  return { ok: true };
});

exports.revokeMember = onCall(callableOptions, async (request) => {
  const profile = await callerProfile(request);
  const homeId = asTrimmedString(request.data?.homeId, 128);
  const memberId = asTrimmedString(request.data?.memberId, 128);
  const actor = await requireMember(homeId, profile.uid);
  if (memberId === profile.uid) {
    throw new HttpsError("failed-precondition", "You cannot revoke your own access.");
  }
  const homeSnap = await db.collection("homes").doc(homeId).get();
  const memberRef = db.collection("homes").doc(homeId).collection("members").doc(memberId);
  await db.runTransaction(async (transaction) => {
    const memberSnap = await transaction.get(memberRef);
    const access = await transaction.get(accessRef(memberId));
    if (!memberSnap.exists || memberSnap.data().status !== "active") {
      throw new HttpsError("not-found", "That person does not have active access.");
    }
    const targetRole = memberSnap.data().role;
    if (targetRole === "owner") {
      throw new HttpsError("permission-denied", "Owner access cannot be revoked here.");
    }
    const adminMayRevoke = actor.role === "admin" && targetRole === "guest";
    const ownerMayRevoke = actor.role === "owner";
    if (!adminMayRevoke && !ownerMayRevoke) {
      throw new HttpsError("permission-denied", "You cannot revoke this person's access.");
    }
    transaction.update(memberRef, { status: "revoked", updatedAt: FieldValue.serverTimestamp() });
    transaction.set(accessRef(memberId), {
      homes: nextHomes(access, {
        homeId,
        name: homeSnap.data()?.name || "Smart home",
        role: targetRole,
        status: "revoked",
        deviceId: null,
      }),
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
  });
  return { ok: true };
});

exports.rotateDeviceKey = onCall(callableOptions, async (request) => {
  const profile = await callerProfile(request);
  const homeId = asTrimmedString(request.data?.homeId, 128);
  const member = await requireMember(homeId, profile.uid);
  if (member.role !== "owner") {
    throw new HttpsError("permission-denied", "Only the owner can rotate the controller key.");
  }
  const homeSnap = await db.collection("homes").doc(homeId).get();
  const deviceId = homeSnap.data()?.deviceId;
  if (!deviceId) {
    throw new HttpsError("failed-precondition", "This home has no controller record.");
  }
  const deviceKey = crypto.randomBytes(24).toString("base64url");
  await db.collection("homes").doc(homeId).collection("devices").doc(deviceId).collection("secrets").doc("auth").set({
    keyHash: sha256(deviceKey),
    rotatedAt: FieldValue.serverTimestamp(),
    rotatedBy: profile.uid,
  }, { merge: true });
  return {
    homeId,
    deviceId,
    deviceKey,
    syncUrl: homeSnap.data()?.syncUrl || deviceSyncUrl(),
    homeName: homeSnap.data()?.name || "Smart home",
  };
});

exports.expireCommands = onSchedule("every 2 minutes", async () => {
  await expirePendingCommands(null);
});

exports.expireInvitations = onSchedule("every 24 hours", async () => {
  const snap = await db.collectionGroup("invitations")
    .where("status", "==", "pending")
    .where("expiresAt", "<", Timestamp.now())
    .limit(200)
    .get();
  if (snap.empty) return;
  const batch = db.batch();
  for (const doc of snap.docs) {
    batch.update(doc.ref, { status: "expired" });
  }
  await batch.commit();
});

exports.notifyStaleDevices = onSchedule("every 5 minutes", async () => {
  const cutoff = Timestamp.fromDate(new Date(Date.now() - STALE_DEVICE_MS));
  const snap = await db.collectionGroup("devices")
    .where("offlineNoticeSent", "==", false)
    .where("lastSeen", "<", cutoff)
    .limit(50)
    .get();
  for (const doc of snap.docs) {
    const homeRef = doc.ref.parent.parent;
    if (!homeRef) continue;
    await notifyHome(
      homeRef.id,
      "Controller offline",
      "The Raspberry Pi Pico W has not reported to SmartSense Home.",
      "offlineAlerts",
    );
    await doc.ref.set({ offlineNoticeSent: true }, { merge: true });
  }
});

exports.deviceSync = onRequest({ invoker: "public", cors: false, timeoutSeconds: 30, memory: "256MiB" }, async (req, res) => {
  if (req.method !== "POST") {
    res.status(405).json({ ok: false, error: "method_not_allowed" });
    return;
  }
  try {
    const deviceKey = req.get("x-device-key");
    const body = req.body;
    if (typeof deviceKey !== "string" || deviceKey.length < 20 || deviceKey.length > 200 || !body || typeof body !== "object") {
      res.status(401).json({ ok: false, error: "unauthorized" });
      return;
    }
    const encoded = JSON.stringify(body);
    if (encoded.length > 100000) {
      res.status(413).json({ ok: false, error: "payload_too_large" });
      return;
    }
    const homeId = asTrimmedString(body.home_id, 128);
    const deviceId = asTrimmedString(body.device_id, 128);
    const deviceRef = db.collection("homes").doc(homeId).collection("devices").doc(deviceId);
    const secretRef = deviceRef.collection("secrets").doc("auth");
    const [deviceSnap, secretSnap] = await Promise.all([deviceRef.get(), secretRef.get()]);
    const dummy = sha256("missing-device");
    const actual = secretSnap.exists && typeof secretSnap.data().keyHash === "string" ? secretSnap.data().keyHash : dummy;
    if (!deviceSnap.exists || deviceSnap.data().homeId !== homeId || !safeEqualHex(actual, sha256(deviceKey))) {
      res.status(401).json({ ok: false, error: "unauthorized" });
      return;
    }

    const telemetry = sanitizeTelemetry(body);
    await applyCommandResults(homeId, body.command_results);
    await expirePendingCommands(homeId);

    const previousAlert = deviceSnap.data()?.lastGasAlert === true;
    const previousMotion = deviceSnap.data()?.lastMotion === true;
    const gasAlert = telemetry.sensors.mq2.status === "online" && telemetry.sensors.mq2.alert === true;
    const motion = telemetry.sensors.pir.status === "online" && telemetry.sensors.pir.motion === true;

    await deviceRef.collection("state").doc("current").set({
      deviceId,
      homeId,
      receivedAt: FieldValue.serverTimestamp(),
      ...telemetry,
    });
    await deviceRef.set({
      lastSeen: FieldValue.serverTimestamp(),
      firmware: telemetry.firmware,
      wifi: telemetry.wifi,
      offlineNoticeSent: false,
      lastGasAlert: gasAlert,
      lastMotion: motion,
    }, { merge: true });
    await writeHistory(db.collection("homes").doc(homeId), deviceId, telemetry);

    if (gasAlert && !previousAlert) {
      await notifyHome(homeId, "Gas sensor alert", "The MQ-2 sensor reported an alert condition.", "gasAlerts");
    }
    if (motion && !previousMotion) {
      await notifyHome(homeId, "Motion detected", "The PIR sensor reported movement.", "motionAlerts");
    }

    const configSnap = await db.collection("homes").doc(homeId).collection("automation").doc("config").get();
    const pending = await db.collection("homes").doc(homeId).collection("commands")
      .where("status", "==", "pending")
      .orderBy("createdAt")
      .limit(10)
      .get();

    res.status(200).json({
      ok: true,
      server_time: new Date().toISOString(),
      automation: publicAutomation(configSnap.data()),
      commands: pending.docs.map((doc) => ({
        id: doc.id,
        type: doc.data().type,
        payload: doc.data().payload || {},
      })),
    });
  } catch (error) {
    logger.error("deviceSync failed", { message: error.message });
    res.status(500).json({ ok: false, error: "sync_failed" });
  }
});
