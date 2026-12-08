/**
 * Portal Unified Site Router
 * - "/" -> Portal Store (Donate / Premium & Sparks)
 * - "/username" / "/@username" / "?u=username" / "#username" -> Public Profile & Channel Card
 */

const MEDIA_BASE_URL = 'https://web.portalmsg.ru';
const IS_FILE_PROTOCOL = window.location.protocol === 'file:';
const API_BASE_URL =
  IS_FILE_PROTOCOL ||
  (window.location.hostname !== 'portalmsg.ru' &&
    window.location.hostname !== 'www.portalmsg.ru' &&
    window.location.hostname !== 'web.portalmsg.ru')
    ? 'https://web.portalmsg.ru'
    : '';

let _profileBgInitialized = false;

document.addEventListener('DOMContentLoaded', () => {
  handleRouting();
  window.addEventListener('popstate', handleRouting);
  window.addEventListener('hashchange', handleRouting);
});

function navigateTo(username) {
  const clean = String(username || '').trim().replace(/^@+/, '');
  if (IS_FILE_PROTOCOL) {
    window.location.hash = clean ? `#${clean}` : '';
    handleRouting();
  } else {
    history.pushState(null, '', clean ? `/${encodeURIComponent(clean)}` : '/');
    handleRouting();
  }
}

function getTargetRoute() {
  const url = new URL(window.location.href);

  if (url.searchParams.has('u')) {
    return { type: 'entity', value: url.searchParams.get('u').trim().replace(/^@+/, '') };
  }

  if (window.location.hash) {
    const hash = window.location.hash.replace(/^#\/?/, '').trim();
    if (hash && hash !== 'tgme_background') {
      return { type: 'entity', value: hash.replace(/^@+/, '') };
    }
  }

  if (!IS_FILE_PROTOCOL) {
    const path = window.location.pathname.replace(/^\/+|\/+$/g, '').trim();
    if (path && path !== 'index.html') {
      return { type: 'entity', value: path.replace(/^@+/, '') };
    }
  }

  return { type: 'home', value: '' };
}

async function handleRouting() {
  const route = getTargetRoute();
  const storeRoot = document.getElementById('portal_store_root');
  const profileRoot = document.getElementById('portal_profile_root');
  const profileBg = document.getElementById('portal_profile_bg');

  if (route.type === 'home' || !route.value) {
    if (storeRoot) storeRoot.style.display = 'block';
    if (profileRoot) profileRoot.style.display = 'none';
    if (profileBg) profileBg.style.display = 'none';
    document.title = 'Portal Store — Portal Premium и Sparks';
    return;
  }

  if (storeRoot) storeRoot.style.display = 'none';
  if (profileRoot) profileRoot.style.display = 'flex';
  if (profileBg) profileBg.style.display = 'block';

  if (!_profileBgInitialized) {
    _profileBgInitialized = true;
    initMonochromeBackgroundCanvas();
  }

  await loadAndRenderEntity(route.value);
}

function escapeHtml(str) {
  return String(str || '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

function formatMediaUrl(path) {
  if (!path) return '';
  if (path.startsWith('http://') || path.startsWith('https://')) return path;
  const clean = path.startsWith('/') ? path : '/' + path;
  return MEDIA_BASE_URL + clean;
}

function getInitials(name) {
  const parts = String(name || '').trim().split(/\s+/).filter(Boolean);
  if (parts.length >= 2) {
    return (parts[0][0] + parts[1][0]).toUpperCase();
  }
  return (parts[0] ? parts[0].slice(0, 2) : 'P').toUpperCase();
}

function formatSubscribers(count) {
  const n = Number(count || 0);
  const mod10 = n % 10;
  const mod100 = n % 100;
  if (mod10 === 1 && mod100 !== 11) return `${n} подписчик`;
  if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14)) return `${n} подписчика`;
  return `${n} подписчиков`;
}

function showToast(msg) {
  const el = document.getElementById('portal_toast');
  if (!el) return;
  el.textContent = msg;
  el.classList.add('show');
  setTimeout(() => el.classList.remove('show'), 2600);
}

function buildAppDeepLink({ type, username, id, chatId }) {
  const params = new URLSearchParams();
  params.set('type', type);
  params.set('username', username);
  if (id) params.set('id', String(id));
  if (chatId) params.set('chatId', String(chatId));
  return `portal://open?${params.toString()}`;
}

function openPortalApp(deepLink) {
  const startedAt = Date.now();
  window.location.href = deepLink;

  setTimeout(() => {
    if (document.visibilityState === 'visible' && Date.now() - startedAt < 2200) {
      showToast('Если приложение не открылось, скачайте Portal APK');
    }
  }, 1400);
}

function renderLoadingView(username) {
  const container = document.getElementById('portal_page_content');
  if (!container) return;
  container.innerHTML = `
    <div class="tgme_page">
      <div class="tgme_page_photo">
        <div class="tgme_avatar_fallback">${escapeHtml(getInitials(username))}</div>
      </div>
      <h1 class="tgme_page_title">@${escapeHtml(username)}</h1>
      <div class="tgme_page_extra">Поиск в Portal...</div>
    </div>
  `;
}

function renderNotFoundView(username) {
  document.title = `@${username} — Не найдено | Portal`;
  const container = document.getElementById('portal_page_content');
  if (!container) return;

  container.innerHTML = `
    <div class="tgme_page">
      <div class="tgme_page_photo">
        <div class="tgme_avatar_fallback">?</div>
      </div>
      <h1 class="tgme_page_title">@${escapeHtml(username)}</h1>
      <div class="tgme_page_extra">Пользователь или канал не найден</div>
      <div class="tgme_page_description">
        Проверьте правильность имени пользователя или перейдите в Portal Store.
      </div>
      <div class="tgme_actions_wrap">
        <a href="#" class="tgme_action_button_primary" onclick="event.preventDefault(); navigateTo('');">
          В Portal Store
        </a>
      </div>
    </div>
  `;
}

async function loadAndRenderEntity(username) {
  renderLoadingView(username);
  try {
    const res = await fetch(`${API_BASE_URL}/api/public/resolve/${encodeURIComponent(username)}`);
    const data = await res.json();
    if (!res.ok || !data.found || !data.entity) {
      renderNotFoundView(username);
      return;
    }

    const type = data.type;
    const entity = data.entity;
    const displayName = type === 'channel'
      ? (entity.title || entity.username)
      : ([entity.first_name, entity.last_name].filter(Boolean).join(' ') || `@${entity.username}`);
    const uname = entity.username || username;
    const avatarUrl = formatMediaUrl(entity.avatar);
    const isVerified = entity.verification && entity.verification !== 'none';
    const extraText = type === 'channel'
      ? `@${uname} • ${formatSubscribers(entity.subscribers_count)}`
      : `@${uname}`;
    const descText = entity.description || (type === 'channel'
      ? 'Официальный канал в Portal Messenger.'
      : 'Профиль пользователя в Portal Messenger.');

    const deepLink = buildAppDeepLink({
      type,
      username: uname,
      id: entity.id,
      chatId: entity.chat_id || null,
    });

    document.title = `${displayName} (@${uname}) — Portal`;

    const container = document.getElementById('portal_page_content');
    if (!container) return;

    const avatarHtml = avatarUrl
      ? `<img class="tgme_page_photo_image" src="${escapeHtml(avatarUrl)}" alt="${escapeHtml(displayName)}" onerror="this.style.display='none'; this.nextElementSibling.style.display='flex';" /><div class="tgme_avatar_fallback" style="display:none;">${escapeHtml(getInitials(displayName))}</div>`
      : `<div class="tgme_avatar_fallback">${escapeHtml(getInitials(displayName))}</div>`;

    const verifiedHtml = isVerified
      ? `<img class="tgme_verified_badge" src="assets/verif.svg" alt="Verified" />`
      : '';

    const shareUrl = `https://portalmsg.ru/${encodeURIComponent(uname)}`;

    container.innerHTML = `
      <div class="tgme_page">
        <div class="tgme_page_photo">${avatarHtml}</div>
        <h1 class="tgme_page_title">
          <span>${escapeHtml(displayName)}</span>
          ${verifiedHtml}
        </h1>
        <div class="tgme_page_extra">${escapeHtml(extraText)}</div>
        <div class="tgme_page_description">${escapeHtml(descText)}</div>

        <div class="tgme_actions_wrap">
          <a id="portal_open_app_btn" href="${escapeHtml(deepLink)}" class="tgme_action_button_primary">
            Написать
          </a>
          <div class="tgme_actions_grid">
            <button id="portal_copy_btn" type="button" class="tgme_action_button_pill" style="cursor:pointer;">
              Копировать ссылку
            </button>
            <a href="https://web.portalmsg.ru/downloads/portal.apk" target="_blank" rel="noopener noreferrer" class="tgme_action_button_pill">
              Скачать Portal
            </a>
          </div>
        </div>
      </div>
    `;

    const openBtn = document.getElementById('portal_open_app_btn');
    if (openBtn) {
      openBtn.addEventListener('click', (e) => {
        e.preventDefault();
        openPortalApp(deepLink);
      });
    }

    const copyBtn = document.getElementById('portal_copy_btn');
    if (copyBtn) {
      copyBtn.addEventListener('click', async () => {
        try {
          await navigator.clipboard.writeText(shareUrl);
          showToast('Ссылка скопирована');
        } catch (_) {
          showToast(shareUrl);
        }
      });
    }
  } catch (err) {
    renderNotFoundView(username);
  }
}

function initMonochromeBackgroundCanvas() {
  const canvas = document.getElementById('tgme_background');
  if (!canvas) return;
  const ctx = canvas.getContext('2d');
  let width = 0;
  let height = 0;
  let particles = [];

  function resize() {
    width = canvas.width = window.innerWidth;
    height = canvas.height = window.innerHeight;
    particles = Array.from({ length: 42 }, () => ({
      x: Math.random() * width,
      y: Math.random() * height,
      r: Math.random() * 1.6 + 0.4,
      vy: -(Math.random() * 0.25 + 0.08),
      a: Math.random() * 0.35 + 0.1,
    }));
  }

  function tick() {
    ctx.clearRect(0, 0, width, height);
    for (const p of particles) {
      p.y += p.vy;
      if (p.y < -4) {
        p.y = height + 4;
        p.x = Math.random() * width;
      }
      ctx.beginPath();
      ctx.arc(p.x, p.y, p.r, 0, Math.PI * 2);
      ctx.fillStyle = `rgba(255, 255, 255, ${p.a})`;
      ctx.fill();
    }
    requestAnimationFrame(tick);
  }

  resize();
  window.addEventListener('resize', resize);
  tick();
}
