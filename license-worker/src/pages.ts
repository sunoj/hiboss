// HTML pages for post-checkout license delivery and cancellation with strict CSP headers.
// Exports renderSuccessPage, renderCancelledPage, and CSP_HEADER.

export const CSP_HEADER = [
  "default-src 'none'",
  "style-src 'unsafe-inline'",
  "script-src 'unsafe-inline' https://*.stripe.com",
  "connect-src 'self' https://*.stripe.com",
  "frame-src https://*.stripe.com",
  "img-src 'self' data:",
  "base-uri 'none'",
  "form-action 'none'",
].join('; ');

const pageStyles = `
  <style>
    :root {
      color-scheme: light dark;
    }
    body {
      font-family: -apple-system, BlinkMacSystemFont, sans-serif;
      margin: 0;
      padding: 48px 20px;
      display: flex;
      justify-content: center;
    }
    main {
      max-width: 560px;
      width: 100%;
      border: 1px solid rgba(128,128,128,.25);
      border-radius: 16px;
      padding: 28px;
    }
    .badge {
      display: inline-block;
      padding: 4px 10px;
      border-radius: 999px;
      font-weight: 700;
      font-size: 12px;
      letter-spacing: .06em;
      background: linear-gradient(135deg,#f59e0b,#f97316);
      color: #fff;
    }
    h1 {
      margin: 14px 0 8px;
      font-size: 24px;
    }
    p {
      line-height: 1.5;
      opacity: .82;
    }
    pre {
      overflow-x: auto;
      padding: 14px;
      border-radius: 10px;
      background: rgba(128,128,128,.12);
      font-size: 12px;
      word-break: break-all;
      white-space: pre-wrap;
    }
    .actions:not([hidden]) {
      display: flex;
      gap: 10px;
      flex-wrap: wrap;
      margin-top: 16px;
    }
    .btn {
      display: inline-flex;
      align-items: center;
      justify-content: center;
      padding: 10px 16px;
      border-radius: 10px;
      text-decoration: none;
      font-weight: 600;
      font-size: 14px;
      cursor: pointer;
      border: 0;
    }
    .btn-primary {
      background: linear-gradient(135deg,#f59e0b,#f97316);
      color: #fff;
    }
    .btn-secondary {
      background: rgba(128,128,128,.16);
      color: inherit;
    }
  </style>`;

function escapeHtml(raw: string): string {
  return raw
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

export function renderSuccessPage(sessionId: string): string {
  const safeId = escapeHtml(sessionId);
  return `<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width,initial-scale=1" />
  <title>HiBoss Pro — License Key</title>
${pageStyles}
</head>
<body>
  <main>
    <span class="badge">PRO · LIFETIME</span>
    <h1>Thank you for supporting HiBoss!</h1>
    <p id="status">Confirming your payment and issuing your offline license key…</p>
    <pre id="key" hidden></pre>
    <div class="actions" id="actions" hidden>
      <a class="btn btn-primary" id="activate-link" href="#">Activate in HiBoss Island</a>
      <button class="btn btn-secondary" id="copy-btn" type="button">Copy License Key</button>
    </div>
  </main>
${deliveryScript(safeId)}
</body>
</html>`;
}

function deliveryScript(safeId: string): string {
  return `<script>
    const sessionId = ${JSON.stringify(safeId)};
    const statusEl = document.getElementById('status');
    const keyEl = document.getElementById('key');
    const actionsEl = document.getElementById('actions');
    const activateEl = document.getElementById('activate-link');
    const copyBtn = document.getElementById('copy-btn');
    let attempts = 0;

    async function poll() {
      attempts += 1;
      try {
        const res = await fetch('/v1/licenses/by-session/' + encodeURIComponent(sessionId));
        if (res.ok) {
          const data = await res.json();
          if (data.status === 'fulfilled' && data.license_key) {
            statusEl.textContent = 'Your lifetime license is ready. Activate it on your Mac. ' +
              'Connect your iPhone to the same HiBoss server to sync it.';
            keyEl.textContent = data.license_key;
            keyEl.hidden = false;
            activateEl.href = 'hiboss://activate?key=' + encodeURIComponent(data.license_key);
            actionsEl.hidden = false;
            copyBtn.onclick = async () => {
              await navigator.clipboard.writeText(data.license_key);
              copyBtn.textContent = 'Copied!';
            };
            return;
          }
          if (data.status === 'failed') {
            statusEl.textContent = 'Payment did not complete. Return to HiBoss Island to try again.';
            return;
          }
        }
      } catch (_) {}
      if (attempts < 20) {
        setTimeout(poll, 1500);
      } else {
        statusEl.textContent = 'Payment is still confirming. Refresh this page to check again.';
      }
    }
    poll();
  </script>`;
}

export function renderCancelledPage(): string {
  return `<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width,initial-scale=1" />
  <title>HiBoss Pro — Checkout Cancelled</title>
${pageStyles}
</head>
<body>
  <main>
    <h1>Checkout cancelled</h1>
    <p>No charge was made. You can return to HiBoss Island anytime to unlock HiBoss Pro.</p>
  </main>
</body>
</html>`;
}
