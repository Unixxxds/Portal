/**
 * Portal Store — Frontend Logic (Portal Premium & Sparks)
 */

document.addEventListener('DOMContentLoaded', () => {
  const API_BASE = window.location.protocol === 'file:' ? 'https://web.portalmsg.ru' : '';

  const usernameForm = document.getElementById('username-form');
  const usernameInput = document.getElementById('username-input');
  const lookupBtn = document.getElementById('lookup-btn');
  const lookupError = document.getElementById('lookup-error');

  const userBadge = document.getElementById('user-badge');
  const userAvatar = document.getElementById('user-avatar');
  const userDisplayName = document.getElementById('user-display-name');
  const userPremiumTag = document.getElementById('user-premium-tag');
  const userHandle = document.getElementById('user-handle');
  const userSparksBalance = document.getElementById('user-sparks-balance');
  const changeUserBtn = document.getElementById('change-user-btn');

  const storeContent = document.getElementById('store-content');
  const tabButtons = document.querySelectorAll('.store-tab');
  const panelPremium = document.getElementById('panel-premium');
  const panelSparks = document.getElementById('panel-sparks');

  const buyPremiumButtons = document.querySelectorAll('.buy-premium-btn');
  const sparksAmountInput = document.getElementById('sparks-amount-input');
  const sparksTotalPrice = document.getElementById('sparks-total-price');
  const buySparksBtn = document.getElementById('buy-sparks-btn');
  const presetChips = document.querySelectorAll('.preset-chip');
  const toastEl = document.getElementById('store-toast');

  let activeUser = null;
  let toastTimer = null;

  function showToast(message, type = 'success') {
    if (!toastEl) return;
    toastEl.textContent = message;
    toastEl.className = `store-toast is-${type}`;
    toastEl.hidden = false;
    if (toastTimer) clearTimeout(toastTimer);
    toastTimer = setTimeout(() => {
      toastEl.hidden = true;
    }, 3600);
  }

  function showLookupError(message) {
    if (!lookupError) return;
    if (!message) {
      lookupError.hidden = true;
      lookupError.textContent = '';
    } else {
      lookupError.textContent = message;
      lookupError.hidden = false;
    }
  }

  function formatRub(value) {
    const num = Number(value) || 0;
    return Number.isInteger(num)
      ? `${num.toLocaleString('ru-RU')} ₽`
      : `${num.toLocaleString('ru-RU', { minimumFractionDigits: 1, maximumFractionDigits: 2 })} ₽`;
  }

  function renderUser(user) {
    activeUser = user;
    if (!user) {
      userBadge.hidden = true;
      storeContent.hidden = true;
      return;
    }

    const fullName = [user.first_name, user.last_name].filter(Boolean).join(' ').trim() || `@${user.username}`;
    userDisplayName.textContent = fullName;
    userHandle.textContent = `@${user.username}`;
    userSparksBalance.textContent = Number(user.sparks ?? 0).toLocaleString('ru-RU');
    userPremiumTag.hidden = !user.is_premium;

    if (user.avatar) {
      const avatarSrc = user.avatar.startsWith('/') ? `${API_BASE}${user.avatar}` : user.avatar;
      userAvatar.innerHTML = `<img src="${avatarSrc}" alt="${fullName}">`;
    } else {
      userAvatar.textContent = (fullName[0] || 'P').toUpperCase();
    }

    userBadge.hidden = false;
    storeContent.hidden = false;
  }

  function resetSelection() {
    activeUser = null;
    userBadge.hidden = true;
    storeContent.hidden = true;
    showLookupError('');
    usernameInput.focus();
  }

  async function lookupUsername(raw) {
    const clean = raw.trim().replace(/^@+/, '');
    if (!clean) {
      showLookupError('Введите юзернейм пользователя');
      return;
    }

    showLookupError('');
    lookupBtn.disabled = true;
    const originalLabel = lookupBtn.querySelector('.btn-label')?.textContent || 'Продолжить';
    if (lookupBtn.querySelector('.btn-label')) {
      lookupBtn.querySelector('.btn-label').textContent = 'Поиск...';
    }

    try {
      const res = await fetch(`${API_BASE}/api/store/user?username=${encodeURIComponent(clean)}`);
      const data = await res.json();

      if (!res.ok || !data.exists || !data.user) {
        renderUser(null);
        showLookupError(data.error || 'Пользователь с таким юзернеймом не найден');
        return;
      }

      renderUser(data.user);
    } catch (_) {
      renderUser(null);
      showLookupError('Не удалось связаться с сервером. Попробуйте позже.');
    } finally {
      lookupBtn.disabled = false;
      if (lookupBtn.querySelector('.btn-label')) {
        lookupBtn.querySelector('.btn-label').textContent = originalLabel;
      }
    }
  }

  usernameForm?.addEventListener('submit', (e) => {
    e.preventDefault();
    lookupUsername(usernameInput.value);
  });

  usernameInput?.addEventListener('input', () => {
    showLookupError('');
    const currentClean = usernameInput.value.trim().replace(/^@+/, '').toLowerCase();
    if (activeUser && activeUser.username.toLowerCase() !== currentClean) {
      renderUser(null);
    }
  });

  changeUserBtn?.addEventListener('click', () => {
    usernameInput.value = '';
    resetSelection();
  });

  // Tabs switching
  tabButtons.forEach((btn) => {
    btn.addEventListener('click', () => {
      const target = btn.dataset.tab;
      tabButtons.forEach((b) => {
        const isActive = b === btn;
        b.classList.toggle('is-active', isActive);
        b.setAttribute('aria-selected', isActive ? 'true' : 'false');
      });

      const showPremium = target === 'premium';
      panelPremium.hidden = !showPremium;
      panelPremium.classList.toggle('is-active', showPremium);
      panelSparks.hidden = showPremium;
      panelSparks.classList.toggle('is-active', !showPremium);
    });
  });

  // Buy Portal Premium
  buyPremiumButtons.forEach((btn) => {
    btn.addEventListener('click', async () => {
      if (!activeUser) {
        showToast('Сначала укажите юзернейм', 'error');
        return;
      }
      const plan = btn.dataset.plan;
      const originalText = btn.textContent;
      btn.disabled = true;
      btn.textContent = 'Переход к оплате...';

      try {
        const res = await fetch(`${API_BASE}/api/store/buy-premium`, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            username: activeUser.username,
            plan,
          }),
        });
        const data = await res.json();

        if (!res.ok || !data.success || !data.paymentUrl) {
          showToast(data.error || 'Не удалось создать платёж Portal Premium', 'error');
          return;
        }

        window.location.href = data.paymentUrl;
      } catch (_) {
        showToast('Ошибка соединения с сервером', 'error');
      } finally {
        btn.disabled = false;
        btn.textContent = originalText;
      }
    });
  });

  // Sparks price calculation (1 Sparks = 0.5 RUB)
  function updateSparksPrice() {
    const amount = Math.max(0, Math.floor(Number(sparksAmountInput?.value) || 0));
    const total = amount * 0.5;
    if (sparksTotalPrice) {
      sparksTotalPrice.textContent = formatRub(total);
    }
    if (buySparksBtn) {
      buySparksBtn.disabled = amount < 1;
    }
  }

  sparksAmountInput?.addEventListener('input', updateSparksPrice);
  updateSparksPrice();

  presetChips.forEach((chip) => {
    chip.addEventListener('click', () => {
      const val = Number(chip.dataset.amount) || 100;
      if (sparksAmountInput) {
        sparksAmountInput.value = String(val);
        updateSparksPrice();
      }
    });
  });

  // Buy Sparks
  buySparksBtn?.addEventListener('click', async () => {
    if (!activeUser) {
      showToast('Сначала укажите юзернейм', 'error');
      return;
    }

    const amount = Math.floor(Number(sparksAmountInput?.value));
    if (!Number.isFinite(amount) || amount < 1) {
      showToast('Введите корректное количество Sparks', 'error');
      return;
    }

    const originalText = buySparksBtn.textContent;
    buySparksBtn.disabled = true;
    buySparksBtn.textContent = 'Переход к оплате...';

    try {
      const res = await fetch(`${API_BASE}/api/store/buy-sparks`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          username: activeUser.username,
          amount,
        }),
      });
      const data = await res.json();

      if (!res.ok || !data.success || !data.paymentUrl) {
        showToast(data.error || 'Не удалось создать платёж Sparks', 'error');
        return;
      }

      window.location.href = data.paymentUrl;
    } catch (_) {
      showToast('Ошибка соединения с сервером', 'error');
    } finally {
      buySparksBtn.disabled = false;
      buySparksBtn.textContent = originalText;
      updateSparksPrice();
    }
  });

  // Check payment redirect result (?payment=success&orderId=...)
  async function checkPaymentReturn() {
    const params = new URLSearchParams(window.location.search);
    const paymentState = params.get('payment');
    const orderId = params.get('orderId');
    if (!paymentState && !orderId) return;

    if (window.history?.replaceState) {
      window.history.replaceState({}, document.title, window.location.pathname);
    }

    if (!orderId) {
      if (paymentState === 'failed') {
        showToast('Оплата была отменена', 'error');
      }
      return;
    }

    showToast('Проверяем статус оплаты...', 'success');

    for (let attempt = 0; attempt < 5; attempt++) {
      try {
        const res = await fetch(`${API_BASE}/api/store/order-status?orderId=${encodeURIComponent(orderId)}`);
        const data = await res.json();

        if (data.user) {
          usernameInput.value = data.user.username;
          renderUser(data.user);
        }

        if (data.status === 'CONFIRMED' || data.credited) {
          const itemLabel = data.itemType === 'premium'
            ? 'Portal Premium активирован!'
            : `Начислено ${Number(data.sparksAmount || 0).toLocaleString('ru-RU')} Sparks!`;
          showToast(`Оплата прошла успешно. ${itemLabel}`, 'success');
          return;
        }

        if (data.status === 'CANCELED' || paymentState === 'failed') {
          showToast('Оплата отменена или не завершена', 'error');
          return;
        }
      } catch (_) {}

      await new Promise((r) => setTimeout(r, 1500));
    }

    showToast('Платёж обрабатывается. Как только подтвердится, начисление произойдёт автоматически.', 'success');
  }

  checkPaymentReturn();

  // Subtle ambient stardust canvas
  const canvas = document.getElementById('ambient-canvas');
  if (canvas) {
    const ctx = canvas.getContext('2d');
    let width = 0;
    let height = 0;
    const dpr = Math.min(window.devicePixelRatio || 1, 2);

    function resize() {
      width = window.innerWidth;
      height = window.innerHeight;
      canvas.width = Math.floor(width * dpr);
      canvas.height = Math.floor(height * dpr);
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    }
    resize();
    window.addEventListener('resize', resize, { passive: true });

    const count = Math.min(42, Math.floor((width * height) / 28000));
    const stars = Array.from({ length: count }, () => ({
      x: Math.random() * width,
      y: Math.random() * height,
      r: Math.random() * 1.4 + 0.4,
      vy: -(Math.random() * 0.22 + 0.08),
      a: Math.random() * 0.35 + 0.1,
    }));

    function draw() {
      ctx.clearRect(0, 0, width, height);
      for (const s of stars) {
        s.y += s.vy;
        if (s.y < -6) {
          s.y = height + 6;
          s.x = Math.random() * width;
        }
        ctx.beginPath();
        ctx.arc(s.x, s.y, s.r, 0, Math.PI * 2);
        ctx.fillStyle = `rgba(255, 255, 255, ${s.a})`;
        ctx.fill();
      }
      requestAnimationFrame(draw);
    }
    draw();
  }
});
