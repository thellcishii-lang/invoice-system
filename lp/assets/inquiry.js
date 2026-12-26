/* 見積・請求書システムLP 共通の問い合わせモーダル。
   全LPページから読み込まれ、右下ボタン「問い合わせする」からその場で送信できる。
   送信先はアプリ側 POST /inquiries（保存＋運営通知＋自動返信）。
   成功時に GA4 イベント generate_lead（contact_source=送信元パス）を送る。 */
(function () {
  if (window.__invoiceInquiryLoaded) return;
  window.__invoiceInquiryLoaded = true;

  var ENDPOINT = 'https://invoice-system-fsta.onrender.com/inquiries';

  var style = document.createElement('style');
  style.textContent = [
    '.inq-fab{position:fixed;right:16px;bottom:16px;z-index:9990;background:#0f2740;color:#fff;border:none;border-radius:999px;padding:13px 22px;font-size:15px;font-weight:700;cursor:pointer;box-shadow:0 6px 20px rgba(15,39,64,.35);font-family:inherit}',
    '.inq-fab:hover{background:#16395c}',
    '.inq-overlay{position:fixed;inset:0;z-index:9991;background:rgba(10,25,40,.55);display:none;align-items:center;justify-content:center;padding:16px}',
    '.inq-overlay.open{display:flex}',
    '.inq-modal{background:#fff;color:#1a2b3c;border-radius:16px;max-width:480px;width:100%;max-height:92vh;overflow:auto;padding:26px 26px 22px;box-shadow:0 20px 60px rgba(0,0,0,.35);font-family:inherit}',
    '.inq-modal h2{font-size:20px;font-weight:900;margin:0 0 6px;color:#0f2740}',
    '.inq-modal p.inq-lead{font-size:13.5px;line-height:1.7;color:#52687c;margin:0 0 16px}',
    '.inq-field{margin-bottom:13px}',
    '.inq-field label{display:block;font-size:13px;font-weight:700;margin-bottom:5px;color:#0f2740}',
    '.inq-field input,.inq-field textarea{width:100%;box-sizing:border-box;border:1px solid #b9c9d8;border-radius:9px;padding:10px 12px;font-size:15px;font-family:inherit;background:#fff;color:#1a2b3c}',
    '.inq-field textarea{min-height:110px;resize:vertical}',
    '.inq-honeypot{position:absolute;left:-9999px;top:-9999px;height:0;overflow:hidden}',
    '.inq-error{display:none;background:#fdf0f0;color:#b42318;border-radius:9px;padding:10px 13px;font-size:13.5px;line-height:1.6;margin-bottom:13px}',
    '.inq-actions{display:flex;gap:10px;justify-content:flex-end;margin-top:4px}',
    '.inq-cancel{background:#eef3f8;color:#33506b;border:none;border-radius:999px;padding:12px 20px;font-size:15px;font-weight:700;cursor:pointer;font-family:inherit}',
    '.inq-submit{background:#ff7a1a;color:#fff;border:none;border-radius:999px;padding:12px 26px;font-size:15px;font-weight:800;cursor:pointer;font-family:inherit}',
    '.inq-submit:disabled{opacity:.55;cursor:default}',
    '.inq-done{display:none;text-align:center;padding:18px 0 8px}',
    '.inq-done .inq-done-title{font-size:18px;font-weight:900;color:#0f2740;margin-bottom:8px}',
    '.inq-done p{font-size:14px;line-height:1.8;color:#52687c;margin:0}'
  ].join('\n');
  document.head.appendChild(style);

  var fab = document.createElement('button');
  fab.type = 'button';
  fab.className = 'inq-fab';
  fab.textContent = '問い合わせする';
  document.body.appendChild(fab);

  var productName = location.pathname.indexOf('/html-mail/') === 0 ? 'HTMLメール' : '見積・請求書システム';

  var overlay = document.createElement('div');
  overlay.className = 'inq-overlay';
  overlay.innerHTML =
    '<div class="inq-modal" role="dialog" aria-modal="true" aria-label="お問い合わせ">' +
      '<div class="inq-form-wrap">' +
        '<h2>お問い合わせ</h2>' +
        '<p class="inq-lead">' + productName + 'についてのご質問・ご相談はこちらから。担当より折り返しご連絡いたします。</p>' +
        '<div class="inq-error" role="alert"></div>' +
        '<div class="inq-field"><label for="inq-name">お名前（必須）</label><input id="inq-name" type="text" autocomplete="name" maxlength="100"></div>' +
        '<div class="inq-field"><label for="inq-company">会社名（屋号でも可）</label><input id="inq-company" type="text" autocomplete="organization" maxlength="200"></div>' +
        '<div class="inq-field"><label for="inq-email">メールアドレス（必須）</label><input id="inq-email" type="email" autocomplete="email" maxlength="255"></div>' +
        '<div class="inq-field"><label for="inq-message">お問い合わせ内容（必須）</label><textarea id="inq-message" maxlength="5000"></textarea></div>' +
        '<div class="inq-honeypot" aria-hidden="true"><label>ウェブサイト<input id="inq-website" type="text" tabindex="-1" autocomplete="off"></label></div>' +
        '<div class="inq-actions">' +
          '<button type="button" class="inq-cancel">閉じる</button>' +
          '<button type="button" class="inq-submit">問い合わせする</button>' +
        '</div>' +
      '</div>' +
      '<div class="inq-done">' +
        '<div class="inq-done-title">お問い合わせを受け付けました</div>' +
        '<p>ありがとうございます。確認メールをお送りしました。<br>担当より折り返しご連絡いたします。</p>' +
      '</div>' +
    '</div>';
  document.body.appendChild(overlay);

  var formWrap = overlay.querySelector('.inq-form-wrap');
  var done = overlay.querySelector('.inq-done');
  var errorBox = overlay.querySelector('.inq-error');
  var submitBtn = overlay.querySelector('.inq-submit');

  function open() {
    overlay.classList.add('open');
    document.body.style.overflow = 'hidden';
    var name = overlay.querySelector('#inq-name');
    if (name) name.focus();
  }
  function close() {
    overlay.classList.remove('open');
    document.body.style.overflow = '';
  }
  function showError(msg) {
    errorBox.textContent = msg;
    errorBox.style.display = 'block';
  }

  fab.addEventListener('click', open);
  overlay.querySelector('.inq-cancel').addEventListener('click', close);
  overlay.addEventListener('click', function (e) { if (e.target === overlay) close(); });
  document.addEventListener('keydown', function (e) {
    if (e.key === 'Escape' && overlay.classList.contains('open')) close();
  });

  submitBtn.addEventListener('click', function () {
    var payload = {
      name: overlay.querySelector('#inq-name').value.trim(),
      company: overlay.querySelector('#inq-company').value.trim(),
      email: overlay.querySelector('#inq-email').value.trim(),
      message: overlay.querySelector('#inq-message').value.trim(),
      website: overlay.querySelector('#inq-website').value,
      source: location.pathname
    };
    if (!payload.name || !payload.email || !payload.message) {
      showError('お名前・メールアドレス・お問い合わせ内容を入力してください。');
      return;
    }
    errorBox.style.display = 'none';
    submitBtn.disabled = true;
    submitBtn.textContent = '送信中…';

    fetch(ENDPOINT, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(payload)
    }).then(function (res) {
      if (!res.ok) {
        return res.json().catch(function () { return {}; }).then(function (data) {
          throw new Error((data.errors || []).join('／') || '送信に失敗しました。時間をおいてもう一度お試しください。');
        });
      }
      window.dataLayer = window.dataLayer || [];
      window.dataLayer.push({ event: 'generate_lead', contact_source: location.pathname });
      formWrap.style.display = 'none';
      done.style.display = 'block';
      setTimeout(close, 2600);
    }).catch(function (err) {
      showError(err.message || '送信に失敗しました。時間をおいてもう一度お試しください。');
    }).finally(function () {
      submitBtn.disabled = false;
      submitBtn.textContent = '問い合わせする';
    });
  });
})();
