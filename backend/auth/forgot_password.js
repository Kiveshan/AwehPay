const express = require('express');
const admin = require('firebase-admin');
const { sendPasswordResetEmail } = require('../email/send_password_reset');

const router = express.Router();
const auth = admin.auth();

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
