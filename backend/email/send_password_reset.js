const { SESClient, SendEmailCommand } = require('@aws-sdk/client-ses');

// Same SES setup as send_receipt.js — region/credentials come from the
// environment (AWS_REGION + instance role on EB, or .env keys locally).
const sesClient = new SESClient({ region: process.env.AWS_REGION || 'eu-west-1' });

const FROM_EMAIL =
  process.env.SES_NOREPLY_EMAIL ||
  process.env.SES_FROM_EMAIL ||
  'noreply@awehpay.co.za';

function escapeHtml(str) {
  return String(str ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

function buildHtml(resetLink) {
  const safeLink = escapeHtml(resetLink);
  return `
  <div style="font-family:Arial,Helvetica,sans-serif;max-width:480px;margin:0 auto;padding:24px;color:#272A2F;">
    <h2 style="margin:0 0 4px;color:#6C5CE7;">AwehBiz</h2>
    <p style="margin:0 0 20px;color:#9B9B9B;font-size:13px;">Password reset</p>

    <p style="font-size:14px;line-height:1.6;">
      We received a request to reset the password for your AwehBiz account.
      Click the button below to choose a new password. This link expires in
      1 hour.
    </p>

    <p style="margin:24px 0;">
      <a href="${safeLink}"
         style="display:inline-block;background:#6C5CE7;color:#ffffff;text-decoration:none;
                padding:12px 28px;border-radius:8px;font-size:14px;font-weight:bold;">
        Reset Password
      </a>
    </p>

    <p style="font-size:12px;color:#9B9B9B;line-height:1.6;">
      If the button doesn't work, copy and paste this link into your browser:<br/>
      <a href="${safeLink}" style="color:#6C5CE7;word-break:break-all;">${safeLink}</a>
    </p>

    <p style="font-size:12px;color:#9B9B9B;line-height:1.6;margin-top:20px;">
      If you didn't request a password reset, you can safely ignore this email —
      your password will not change.
    </p>
  </div>`;
}

function buildText(resetLink) {
  return `AwehBiz - Password reset\n\nWe received a request to reset the password for your AwehBiz account.\n\nReset your password here (link expires in 1 hour):\n${resetLink}\n\nIf you didn't request a password reset, you can safely ignore this email — your password will not change.`;
}

/**
 * Send a Firebase password-reset link via AWS SES so the email comes from our
 * own domain (noreply@awehpay.co.za) instead of Firebase's default
 * noreply@<project>.firebaseapp.com sender. Resolves with { sent: false } on
 * failure instead of throwing.
 */
async function sendPasswordResetEmail({ toEmail, resetLink }) {
  if (!toEmail || !toEmail.includes('@') || !resetLink) {
    return { sent: false, reason: 'missing recipient or reset link' };
  }

  try {
    const command = new SendEmailCommand({
      Source: FROM_EMAIL,
      Destination: { ToAddresses: [toEmail] },
      Message: {
        Subject: {
          Data: 'Reset your AwehBiz password',
          Charset: 'UTF-8',
        },
        Body: {
          Html: { Data: buildHtml(resetLink), Charset: 'UTF-8' },
          Text: { Data: buildText(resetLink), Charset: 'UTF-8', },
        },
      },
    });

    const result = await sesClient.send(command);
    return { sent: true, messageId: result.MessageId };
  } catch (error) {
    console.error('send_password_reset error:', error.message);
    return { sent: false, reason: error.message };
  }
}

module.exports = { sendPasswordResetEmail };
