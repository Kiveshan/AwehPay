const express = require('express');
const admin = require('firebase-admin');
const { sendPasswordResetEmail } = require('../email/send_password_reset');

const router = express.Router();
const auth = admin.auth();

// TEMPORARY diagnostic endpoint — returns the full underlying error from the
// Admin SDK credential's token fetch so we can see what "Error while making
// request" actually is on this host. Remove once the issue is resolved.
router.get('/debug-credentials', async (req, res) => {
  try {
    const credential = admin.app().options.credential;
    const token = await credential.getAccessToken();
    res.json({ ok: true, hasToken: !!token });
  } catch (error) {
    // Dump every own property (Error props are non-enumerable, so
    // JSON.stringify(error) alone would hide them).
    const dump = (err, depth = 0) => {
      if (!err || depth > 4) return null;
      const out = {};
      for (const key of Object.getOwnPropertyNames(err)) {
        if (key === 'stack') continue;
        const value = err[key];
        if (value instanceof Error) {
          out[key] = dump(value, depth + 1);
        } else if (value && typeof value === 'object') {
          try {
            out[key] = JSON.parse(JSON.stringify(value));
          } catch (_) {
            out[key] = String(value);
          }
        } else {
          out[key] = value;
        }
      }
      return out;
    };
    res.status(500).json({ ok: false, error: dump(error) });
  }
});

// TEMPORARY: raw HTTPS probes to a small allowlist of hosts, bypassing the
// auth libraries entirely. Tells us which destinations the instance can reach.
const PROBE_HOSTS = [
  'oauth2.googleapis.com',
  'accounts.google.com',
  'www.googleapis.com',
  'firestore.googleapis.com',
  'identitytoolkit.googleapis.com',
  'email.af-south-1.amazonaws.com',
  'api.paystack.co',
];

function probeHost(hostname) {
  return new Promise((resolve) => {
    const https = require('https');
    const dns = require('dns').promises;
    const started = Date.now();

    const finish = (extra) =>
      resolve({ host: hostname, ms: Date.now() - started, ...extra });

    dns
      .lookup(hostname, { all: true, verbatim: true })
      .then((addresses) => {
        const request = https.request(
          {
            hostname,
            path: '/',
            method: 'GET',
            timeout: 8000,
          },
          (response) => {
            response.resume();
            finish({ ok: true, status: response.statusCode, dns: addresses });
          }
        );
        request.on('timeout', () => request.destroy(new Error('timeout')));
        request.on('error', (error) => {
          finish({
            ok: false,
            name: error.name,
            message: error.message,
            code: error.code,
            dns: addresses,
          });
        });
        request.end();
      })
      .catch((error) => {
        finish({ ok: false, dnsError: error.message });
      });
  });
}

// Candidate IPs for oauth2.googleapis.com (resolved from a working network).
// We probe the IP directly with the real Host header to check reachability,
// ignoring TLS cert validation — this is only a connectivity test.
const PROBE_IPS = ['142.251.168.95', '172.217.112.4'];

function probeIp(ip) {
  return new Promise((resolve) => {
    const https = require('https');
    const started = Date.now();
    const request = https.request(
      {
        host: ip,
        hostname: ip,
        path: '/token',
        method: 'POST',
        rejectUnauthorized: false,
        timeout: 8000,
        headers: {
          Host: 'oauth2.googleapis.com',
          'Content-Type': 'application/x-www-form-urlencoded',
        },
      },
      (response) => {
        response.resume();
        resolve({ ip, ok: true, status: response.statusCode, ms: Date.now() - started });
      }
    );
    request.on('timeout', () => request.destroy(new Error('timeout')));
    request.on('error', (error) => {
      resolve({ ip, ok: false, ms: Date.now() - started, name: error.name, message: error.message, code: error.code });
    });
    request.end('grant_type=client_credentials');
  });
}

router.get('/debug-connectivity', async (req, res) => {
  const [results, ipResults] = await Promise.all([
    Promise.all(PROBE_HOSTS.map(probeHost)),
    Promise.all(PROBE_IPS.map(probeIp)),
  ]);

  // Probe the same endpoint through the other HTTP clients the auth
  // libraries might use: global fetch (undici) and node-fetch.
  const clientProbes = {};
  try {
    const started = Date.now();
    const r = await fetch('https://oauth2.googleapis.com/token', {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: 'grant_type=client_credentials',
      signal: AbortSignal.timeout(8000),
    });
    await r.text();
    clientProbes.undiciFetch = { ok: true, status: r.status, ms: Date.now() - started };
  } catch (e) {
    clientProbes.undiciFetch = {
      ok: false,
      ms: undefined,
      name: e.name,
      message: e.message,
      cause: e.cause ? { name: e.cause.name, message: e.cause.message, code: e.cause.code } : undefined,
    };
  }
  try {
    const nodeFetch = require('node-fetch');
    const started = Date.now();
    const r = await nodeFetch('https://oauth2.googleapis.com/token', {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: 'grant_type=client_credentials',
      timeout: 8000,
    });
    await r.text();
    clientProbes.nodeFetch = { ok: true, status: r.status, ms: Date.now() - started };
  } catch (e) {
    clientProbes.nodeFetch = { ok: false, name: e.name, message: e.message, code: e.code };
  }

  res.json({ results, ipResults, clientProbes });
});

// POST /auth/forgot-password
// Generates a Firebase password-reset link server-side and emails it via SES
// from our own domain, so users see noreply@awehpay.co.za instead of
// Firebase's default noreply@<project>.firebaseapp.com sender.
router.post('/forgot-password', async (req, res) => {
  try {
    const { email } = req.body || {};

    if (!email || typeof email !== 'string' || !email.includes('@')) {
      return res.status(400).json({ error: 'A valid email address is required' });
    }

    const normalizedEmail = email.trim().toLowerCase();

    // Surface "no account" explicitly — this is an internal business app, not
    // a public signup form, so account enumeration isn't a concern here.
    try {
      await auth.getUserByEmail(normalizedEmail);
    } catch (err) {
      if (err.code === 'auth/user-not-found') {
        return res.status(404).json({ error: 'No account found with that email address.' });
      }
      throw err;
    }

    const resetLink = await auth.generatePasswordResetLink(normalizedEmail);

    const result = await sendPasswordResetEmail({
      toEmail: normalizedEmail,
      resetLink,
    });

    if (!result.sent) {
      console.error('forgot-password: SES send failed:', result.reason);
      return res.status(502).json({ error: 'Unable to send reset email. Please try again.' });
    }

    res.json({ success: true, message: 'Password reset link sent' });
  } catch (error) {
    console.error('forgot-password error:', error.message);
    res.status(500).json({ error: error.message });
  }
});

module.exports = router;
