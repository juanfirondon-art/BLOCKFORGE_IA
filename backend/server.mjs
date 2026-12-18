#!/usr/bin/env node
/*
 * BlockForge Build Backend (Node.js >= 18, sin dependencias externas).
 *
 * Responsabilidades:
 *  1. Cola de compilación de juegos de usuario → APK:
 *       POST /api/builds                 (app BlockForge envía {name, project})
 *       GET  /api/builds/:id             (estado para sondeo)
 *       GET  /api/builds/:id/artifact    (descarga del APK terminado)
 *       GET  /api/builds/:id/project     (lo descarga GitHub Actions con X-Build-Token)
 *       POST /api/builds/:id/artifact    (GitHub Actions sube el APK firmado)
 *       POST /api/builds/:id/fail        (GitHub Actions notifica un error)
 *  2. Proxy de IA para que la clave del proveedor NO viaje en la app:
 *       POST /api/ai/v1/chat/completions
 *       POST /api/ai/v1/images/generations
 *
 * Variables de entorno (ver backend/README.md):
 *   PORT=8787  PUBLIC_URL=https://mi-backend.example.com
 *   GITHUB_REPO=usuario/blockforge_ai  GITHUB_TOKEN=ghp_...  GITHUB_EVENT_TYPE=build-user-game
 *   AI_API_KEY=sk-...  AI_UPSTREAM_URL=https://api.openai.com/v1
 *   DATA_DIR=./data  ALLOWED_ORIGIN=*  MAX_PROJECT_BYTES=8388608
 */
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const DATA_DIR = path.resolve(process.env.DATA_DIR || path.join(__dirname, 'data'));
const JOBS_DIR = path.join(DATA_DIR, 'jobs');
const JOBS_FILE = path.join(DATA_DIR, 'jobs.json');

const PORT = Number(process.env.PORT || 8787);
const PUBLIC_URL = (process.env.PUBLIC_URL || `http://localhost:${PORT}`).replace(/\/+$/, '');
const GITHUB_REPO = (process.env.GITHUB_REPO || '').trim();
const GITHUB_TOKEN = (process.env.GITHUB_TOKEN || '').trim();
const GITHUB_EVENT_TYPE = (process.env.GITHUB_EVENT_TYPE || 'build-user-game').trim();
const MAX_PROJECT_BYTES = Number(process.env.MAX_PROJECT_BYTES || 8 * 1024 * 1024);
const MAX_APK_BYTES = Number(process.env.MAX_APK_BYTES || 220 * 1024 * 1024);
const ALLOWED_ORIGIN = process.env.ALLOWED_ORIGIN || '*';

const AI_UPSTREAM_URL = (process.env.AI_UPSTREAM_URL || 'https://api.openai.com/v1').replace(/\/+$/, '');
const AI_API_KEY = (process.env.AI_API_KEY || '').trim();

const LIMITS = {
  projectActors: 40,
  projectSprites: 50,
  projectCustomBlocks: 30,
  projectBlocks: 4000,
  buildsPerHourPerIp: 10,
  aiRequestsPerHourPerIp: 80,
};

fs.mkdirSync(JOBS_DIR, { recursive: true });

/** @type {Record<string, any>} */
let jobs = {};
try {
  if (fs.existsSync(JOBS_FILE)) jobs = JSON.parse(fs.readFileSync(JOBS_FILE, 'utf8')) || {};
} catch (e) {
  console.error('[jobs] No se pudo leer jobs.json, se empieza vacío:', e.message);
  jobs = {};
}

function persistJobs() {
  const tmp = `${JOBS_FILE}.tmp`;
  fs.writeFileSync(tmp, JSON.stringify(jobs, null, 2));
  fs.renameSync(tmp, JOBS_FILE);
}

// ───────────────────────── Utilidades HTTP ─────────────────────────

function corsHeaders() {
  return {
    'Access-Control-Allow-Origin': ALLOWED_ORIGIN,
    'Access-Control-Allow-Methods': 'GET,POST,OPTIONS',
    'Access-Control-Allow-Headers': 'Content-Type, X-Build-Token',
    'Access-Control-Max-Age': '86400',
  };
}

function sendJson(res, status, payload) {
  const body = Buffer.from(JSON.stringify(payload));
  res.writeHead(status, {
    ...corsHeaders(),
    'Content-Type': 'application/json; charset=utf-8',
    'Content-Length': body.length,
    'Cache-Control': 'no-store',
  });
  res.end(body);
}

function sendError(res, status, message) {
  sendJson(res, status, { ok: false, error: message });
}

function readBody(req, limitBytes) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    let size = 0;
    let aborted = false;
    req.on('data', (chunk) => {
      if (aborted) return;
      size += chunk.length;
      if (size > limitBytes) {
        aborted = true;
        const err = new Error('payload_too_large');
        err.code = 'PAYLOAD_TOO_LARGE';
        reject(err);
        req.destroy();
        return;
      }
      chunks.push(chunk);
    });
    req.on('end', () => {
      if (!aborted) resolve(Buffer.concat(chunks));
    });
    req.on('error', (err) => {
      if (!aborted) reject(err);
    });
  });
}

async function readJson(req, limitBytes) {
  const buf = await readBody(req, limitBytes);
  if (!buf.length) return {};
  return JSON.parse(buf.toString('utf8'));
}

function clientIp(req) {
  const fwd = req.headers['x-forwarded-for'];
  if (typeof fwd === 'string' && fwd.length) return fwd.split(',')[0].trim();
  return req.socket.remoteAddress || 'unknown';
}

const rateBuckets = new Map();
function checkRate(ip, bucket, limit, windowMs = 3600 * 1000) {
  const key = `${bucket}:${ip}`;
  const now = Date.now();
  let entry = rateBuckets.get(key);
  if (!entry || entry.resetAt <= now) {
    entry = { count: 0, resetAt: now + windowMs };
    rateBuckets.set(key, entry);
  }
  entry.count++;
  if (rateBuckets.size > 5000) {
    for (const [k, v] of rateBuckets) if (v.resetAt <= now) rateBuckets.delete(k);
  }
  return entry.count <= limit;
}

function safeTokenEquals(a, b) {
  if (typeof a !== 'string' || typeof b !== 'string') return false;
  const ba = Buffer.from(a);
  const bb = Buffer.from(b);
  if (ba.length !== bb.length) return false;
  return crypto.timingSafeEqual(ba, bb);
}

// ───────────────────────── Validación de proyectos ─────────────────────────

function countBlocks(list) {
  if (!Array.isArray(list)) return 0;
  let total = 0;
  for (const item of list) {
    if (!item || typeof item !== 'object') continue;
    total++;
    const inputs = item.inputs;
    if (inputs && typeof inputs === 'object') {
      for (const v of Object.values(inputs)) {
        if (Array.isArray(v)) total += countBlocks(v);
        else if (v && typeof v === 'object' && typeof v.type === 'string') total += countBlocks([v]);
      }
    }
  }
  return total;
}

function validateProject(project) {
  if (!project || typeof project !== 'object' || Array.isArray(project)) return 'El proyecto debe ser un objeto JSON.';
  if (project.schema !== 'blockforge.project') return 'schema inválido: se esperaba "blockforge.project".';
  if (typeof project.version !== 'number' || project.version > 1) return 'Versión de proyecto no soportada.';
  if (!Array.isArray(project.scenes) || project.scenes.length === 0) return 'El proyecto no tiene escenas.';
  const scene = project.scenes[0];
  const actors = Array.isArray(scene.actors) ? scene.actors : [];
  if (actors.length === 0) return 'El proyecto no tiene objetos en la escena principal.';
  if (actors.length > LIMITS.projectActors) return `Demasiados objetos (${actors.length}; máximo ${LIMITS.projectActors}).`;
  const sprites = Array.isArray(project.sprites) ? project.sprites : [];
  if (sprites.length > LIMITS.projectSprites) return `Demasiados sprites (máximo ${LIMITS.projectSprites}).`;
  const custom = Array.isArray(project.customBlocks) ? project.customBlocks : [];
  if (custom.length > LIMITS.projectCustomBlocks) return `Demasiados bloques personalizados (máximo ${LIMITS.projectCustomBlocks}).`;
  let blocks = 0;
  for (const actor of actors) {
    if (!actor || typeof actor.id !== 'string' || typeof actor.name !== 'string') return 'Hay un objeto con formato inválido.';
    for (const script of actor.scripts || []) blocks += countBlocks(script && script.blocks);
  }
  for (const cb of custom) blocks += countBlocks(cb && cb.body);
  if (blocks <= 0) return 'El juego no tiene ningún bloque programado.';
  if (blocks > LIMITS.projectBlocks) return `Demasiados bloques (${blocks}; máximo ${LIMITS.projectBlocks}).`;
  return null;
}

function slugify(text) {
  const s = String(text || '')
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '')
    .slice(0, 32);
  return s || 'juego';
}

function cleanGameName(text) {
  const s = String(text || '')
    .replace(/[^\p{L}\p{N} _\-!¡?¿.:]/gu, '')
    .replace(/\s+/g, ' ')
    .trim()
    .slice(0, 28);
  return s || 'BlockForge Game';
}

function validJobId(id) {
  return typeof id === 'string' && /^[a-f0-9]{32}$/.test(id);
}

function jobDir(id) {
  return path.join(JOBS_DIR, id);
}

function jobView(job) {
  return {
    id: job.id,
    name: job.name,
    status: job.status,
    error: job.error || null,
    createdAt: job.createdAt,
    updatedAt: job.updatedAt,
    sizeBytes: job.sizeBytes || null,
    downloadUrl: job.status === 'done' ? `${PUBLIC_URL}/api/builds/${job.id}/artifact` : null,
  };
}

// ───────────────────────── Endpoints de compilación ─────────────────────────

async function createBuild(req, res) {
  const ip = clientIp(req);
  if (!checkRate(ip, 'build', LIMITS.buildsPerHourPerIp)) {
    return sendError(res, 429, 'Demasiadas compilaciones desde esta IP. Inténtalo más tarde.');
  }
  let body;
  try {
    body = await readJson(req, MAX_PROJECT_BYTES);
  } catch (e) {
    if (e.code === 'PAYLOAD_TOO_LARGE') return sendError(res, 413, 'El proyecto supera el tamaño máximo permitido.');
    return sendError(res, 400, 'JSON inválido.');
  }
  const project = body.project || body;
  const name = cleanGameName(body.name || (project && project.name));
  const invalid = validateProject(project);
  if (invalid) return sendError(res, 400, invalid);

  const id = crypto.randomUUID().replace(/-/g, '');
  const token = crypto.randomBytes(24).toString('hex');
  const now = new Date().toISOString();
  const job = {
    id,
    name,
    slug: slugify(name),
    status: 'queued',
    error: null,
    token,
    createdAt: now,
    updatedAt: now,
    sizeBytes: null,
    ip,
  };
  fs.mkdirSync(jobDir(id), { recursive: true });
  fs.writeFileSync(path.join(jobDir(id), 'project.json'), JSON.stringify(project));
  jobs[id] = job;
  persistJobs();

  if (!GITHUB_REPO || !GITHUB_TOKEN) {
    job.status = 'failed';
    job.error = 'El servidor no tiene configurado GITHUB_REPO / GITHUB_TOKEN (ver backend/README.md).';
    job.updatedAt = new Date().toISOString();
    persistJobs();
    return sendJson(res, 202, { ok: true, ...jobView(job) });
  }

  try {
    const ghRes = await fetch(`https://api.github.com/repos/${GITHUB_REPO}/dispatches`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${GITHUB_TOKEN}`,
        Accept: 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
        'User-Agent': 'blockforge-build-backend',
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        event_type: GITHUB_EVENT_TYPE,
        client_payload: {
          jobId: id,
          token,
          projectUrl: `${PUBLIC_URL}/api/builds/${id}/project`,
          callbackUrl: PUBLIC_URL,
          gameName: name,
          packageSlug: job.slug,
        },
      }),
    });
    if (!ghRes.ok) {
      const detail = (await ghRes.text()).slice(0, 300);
      job.status = 'failed';
      job.error = `GitHub rechazó la compilación (${ghRes.status}): ${detail}`;
    }
  } catch (e) {
    job.status = 'failed';
    job.error = `No se pudo contactar con GitHub Actions: ${e.message}`;
  }
  job.updatedAt = new Date().toISOString();
  persistJobs();
  return sendJson(res, 202, { ok: true, ...jobView(job) });
}

function getBuild(res, id) {
  const job = validJobId(id) ? jobs[id] : null;
  if (!job) return sendError(res, 404, 'Compilación no encontrada.');
  return sendJson(res, 200, { ok: true, ...jobView(job) });
}

function getProject(req, res, id, token) {
  const job = validJobId(id) ? jobs[id] : null;
  if (!job) return sendError(res, 404, 'Compilación no encontrada.');
  if (!safeTokenEquals(token, job.token)) return sendError(res, 403, 'Token de compilación inválido.');
  const file = path.join(jobDir(id), 'project.json');
  if (!fs.existsSync(file)) return sendError(res, 404, 'Proyecto no encontrado.');
  const buf = fs.readFileSync(file);
  res.writeHead(200, { ...corsHeaders(), 'Content-Type': 'application/json; charset=utf-8', 'Content-Length': buf.length, 'Cache-Control': 'no-store' });
  res.end(buf);
}

function uploadArtifact(req, res, id, token) {
  const job = validJobId(id) ? jobs[id] : null;
  if (!job) return sendError(res, 404, 'Compilación no encontrada.');
  if (!safeTokenEquals(token, job.token)) return sendError(res, 403, 'Token de compilación inválido.');
  const dir = jobDir(id);
  fs.mkdirSync(dir, { recursive: true });
  const target = path.join(dir, 'game.apk');
  const tmp = `${target}.part`;
  const out = fs.createWriteStream(tmp);
  let size = 0;
  let failed = false;
  const fail = (status, message) => {
    if (failed) return;
    failed = true;
    out.destroy();
    try { fs.rmSync(tmp, { force: true }); } catch (_) { /* nada */ }
    sendError(res, status, message);
  };
  req.on('data', (chunk) => {
    size += chunk.length;
    if (size > MAX_APK_BYTES) {
      req.unpipe(out);
      fail(413, 'APK demasiado grande.');
    }
  });
  req.on('error', () => fail(400, 'Error al recibir el APK.'));
  out.on('error', () => fail(500, 'No se pudo escribir el APK en disco.'));
  out.on('finish', () => {
    if (failed) return;
    try {
      const fd = fs.openSync(tmp, 'r');
      const magic = Buffer.alloc(4);
      fs.readSync(fd, magic, 0, 4, 0);
      fs.closeSync(fd);
      if (magic[0] !== 0x50 || magic[1] !== 0x4b) {
        fs.rmSync(tmp, { force: true });
        return sendError(res, 400, 'El archivo recibido no parece un APK (ZIP) válido.');
      }
      fs.renameSync(tmp, target);
      job.status = 'done';
      job.error = null;
      job.sizeBytes = size;
      job.updatedAt = new Date().toISOString();
      persistJobs();
      sendJson(res, 200, { ok: true, id, sizeBytes: size });
    } catch (e) {
      sendError(res, 500, `Error al validar el APK: ${e.message}`);
    }
  });
  req.pipe(out);
}

function failBuild(req, res, id, token) {
  const job = validJobId(id) ? jobs[id] : null;
  if (!job) return sendError(res, 404, 'Compilación no encontrada.');
  if (!safeTokenEquals(token, job.token)) return sendError(res, 403, 'Token de compilación inválido.');
  readJson(req, 16 * 1024).then((body) => {
    job.status = 'failed';
    job.error = String((body && body.error) || 'La compilación falló en el servidor de build.').slice(0, 1200);
    job.updatedAt = new Date().toISOString();
    persistJobs();
    sendJson(res, 200, { ok: true });
  }).catch(() => {
    job.status = 'failed';
    job.error = 'La compilación falló (sin detalle).';
    job.updatedAt = new Date().toISOString();
    persistJobs();
    sendJson(res, 200, { ok: true });
  });
}

function downloadArtifact(req, res, id) {
  const job = validJobId(id) ? jobs[id] : null;
  if (!job) return sendError(res, 404, 'Compilación no encontrada.');
  const file = path.join(jobDir(id), 'game.apk');
  if (job.status !== 'done' || !fs.existsSync(file)) return sendError(res, 409, 'El APK todavía no está listo.');
  const stat = fs.statSync(file);
  res.writeHead(200, {
    ...corsHeaders(),
    'Content-Type': 'application/vnd.android.package-archive',
    'Content-Disposition': `attachment; filename="${job.slug || 'juego'}.apk"`,
    'Content-Length': stat.size,
    'Cache-Control': 'no-store',
  });
  fs.createReadStream(file).pipe(res);
}

// ───────────────────────── Proxy de IA ─────────────────────────

async function proxyAi(req, res, upstreamPath, bodyLimit) {
  const ip = clientIp(req);
  if (!checkRate(ip, 'ai', LIMITS.aiRequestsPerHourPerIp)) {
    return sendError(res, 429, 'Demasiadas peticiones de IA desde esta IP. Espera unos minutos.');
  }
  if (!AI_API_KEY) return sendError(res, 503, 'El proxy de IA no tiene AI_API_KEY configurada.');
  let raw;
  try {
    raw = await readBody(req, bodyLimit);
  } catch (e) {
    if (e.code === 'PAYLOAD_TOO_LARGE') return sendError(res, 413, 'Petición demasiado grande.');
    return sendError(res, 400, 'No se pudo leer la petición.');
  }
  try {
    JSON.parse(raw.toString('utf8') || '{}');
  } catch (_) {
    return sendError(res, 400, 'El cuerpo debe ser JSON válido.');
  }
  try {
    const upstream = await fetch(`${AI_UPSTREAM_URL}${upstreamPath}`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${AI_API_KEY}`,
        'Content-Type': 'application/json',
      },
      body: raw,
    });
    const buf = Buffer.from(await upstream.arrayBuffer());
    res.writeHead(upstream.status, {
      ...corsHeaders(),
      'Content-Type': upstream.headers.get('content-type') || 'application/json; charset=utf-8',
      'Content-Length': buf.length,
      'Cache-Control': 'no-store',
    });
    res.end(buf);
  } catch (e) {
    sendError(res, 502, `No se pudo contactar con el proveedor de IA: ${e.message}`);
  }
}

// ───────────────────────── Router ─────────────────────────

const server = http.createServer(async (req, res) => {
  const started = Date.now();
  const method = req.method || 'GET';
  const url = new URL(req.url || '/', PUBLIC_URL);
  const pathname = url.pathname.replace(/\/+$/, '') || '/';

  if (method === 'OPTIONS') {
    res.writeHead(204, corsHeaders());
    return res.end();
  }

  try {
    if (method === 'GET' && pathname === '/health') {
      return sendJson(res, 200, { ok: true, service: 'blockforge-backend', githubConfigured: Boolean(GITHUB_REPO && GITHUB_TOKEN), aiProxyConfigured: Boolean(AI_API_KEY) });
    }

    if (method === 'POST' && pathname === '/api/builds') {
      return await createBuild(req, res);
    }

    const m = pathname.match(/^\/api\/builds\/([^/]+)(?:\/(project|artifact|fail))?$/);
    if (m) {
      const id = m[1];
      const action = m[2];
      if (!action && method === 'GET') return getBuild(res, id);
      if (action === 'project' && method === 'GET') return getProject(req, res, id, req.headers['x-build-token']);
      if (action === 'artifact' && method === 'GET') return downloadArtifact(req, res, id);
      if (action === 'artifact' && method === 'POST') return uploadArtifact(req, res, id, req.headers['x-build-token']);
      if (action === 'fail' && method === 'POST') return failBuild(req, res, id, req.headers['x-build-token']);
      return sendError(res, 405, 'Método no permitido.');
    }

    if (method === 'POST' && pathname === '/api/ai/v1/chat/completions') {
      return await proxyAi(req, res, '/chat/completions', 512 * 1024);
    }
    if (method === 'POST' && pathname === '/api/ai/v1/images/generations') {
      return await proxyAi(req, res, '/images/generations', 64 * 1024);
    }

    return sendError(res, 404, 'Ruta no encontrada.');
  } catch (e) {
    console.error(`[error] ${method} ${pathname}:`, e);
    if (!res.headersSent) sendError(res, 500, 'Error interno del servidor.');
    else res.end();
  } finally {
    if (process.env.LOG_REQUESTS === '1') {
      console.log(`${method} ${pathname} → ${res.statusCode} (${Date.now() - started} ms)`);
    }
  }
});

server.listen(PORT, () => {
  console.log(`BlockForge backend escuchando en http://localhost:${PORT}`);
  console.log(`  PUBLIC_URL      = ${PUBLIC_URL}`);
  console.log(`  GitHub build    = ${GITHUB_REPO && GITHUB_TOKEN ? `OK (${GITHUB_REPO}, evento "${GITHUB_EVENT_TYPE}")` : 'NO configurado'}`);
  console.log(`  Proxy IA        = ${AI_API_KEY ? `OK → ${AI_UPSTREAM_URL}` : 'NO configurado'}`);
  console.log(`  Datos           = ${DATA_DIR}`);
});
