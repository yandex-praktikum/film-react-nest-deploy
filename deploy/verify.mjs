import { setTimeout as delay } from 'node:timers/promises';
import { parseArgs } from 'node:util';

const { values, positionals } = parseArgs({
  allowPositionals: true,
  options: {
    local: { type: 'boolean' },
    internal: { type: 'boolean' },
    asset: { type: 'boolean' },
    attempts: { type: 'string', default: '1' },
  },
});
const base = new URL(positionals[0]);
const attempts = Number(values.attempts);
if (positionals.length !== 1 || (values.local && values.internal) || base.pathname !== '/' || base.search || base.hash || base.username || base.password) {
  throw new Error('Укажите один базовый адрес сайта без пути или учётных данных.');
}
if (!Number.isInteger(attempts) || attempts < 1 || attempts > 30) {
  throw new Error('--attempts должно быть целым числом от 1 до 30.');
}
if (base.protocol !== 'https:' && !(base.protocol === 'http:' && (values.local || values.internal))) {
  throw new Error('Для внешней проверки нужен HTTPS.');
}

async function get(url, { redirect = 'error' } = {}) {
  return fetch(url, { redirect, signal: AbortSignal.timeout(3500) });
}

async function expectResponse(path, type) {
  const response = await get(new URL(path, base));
  const contentType = response.headers.get('content-type')?.toLowerCase() || '';
  if (response.status !== 200 || !contentType.startsWith(type)) {
    await response.body?.cancel();
    throw new Error(`${path}: HTTP ${response.status}, Content-Type ${contentType || 'отсутствует'}`);
  }
  return response;
}

async function verify() {
  if (!values.internal) {
    if (!values.local) {
      const http = new URL(`http://${base.hostname}`);
      const redirect = await get(http, { redirect: 'manual' });
      const location = redirect.headers.get('location');
      await redirect.body?.cancel();
      if (![301, 302, 307, 308].includes(redirect.status) || !location || new URL(location, http).href !== base.href) {
        throw new Error('HTTP не перенаправляет на HTTPS этого сайта.');
      }
    }
    const page = await expectResponse('/', 'text/html');
    if (!(await page.text()).trim()) throw new Error('Главная страница пуста.');
  }

  const films = await expectResponse('/api/afisha/films', 'application/json');
  const catalog = await films.json();
  if (!Array.isArray(catalog?.items) || catalog.items.length === 0) {
    throw new Error('/api/afisha/films: каталог пуст.');
  }
  if (values.asset) {
    const poster = catalog.items.find((film) => typeof film?.image === 'string' && film.image.trim())?.image;
    if (!poster) throw new Error('/api/afisha/films: у фильмов нет постера.');
    const imagePath = new URL(`/content/afisha/${poster.replace(/^\/+/, '')}`, base);
    if (!imagePath.pathname.startsWith('/content/afisha/') || imagePath.search || imagePath.hash) {
      throw new Error('Некорректный путь к постеру.');
    }
    const image = await expectResponse(imagePath.pathname, 'image/');
    if ((await image.arrayBuffer()).byteLength === 0) throw new Error('Файл постера пуст.');
  }
}

for (let attempt = 1; attempt <= attempts; attempt++) {
  try {
    await verify();
    console.log(`Проверка FILM! прошла: ${base.origin}`);
    break;
  } catch (error) {
    if (attempt === attempts) throw error;
    console.log(`Попытка ${attempt}/${attempts}: ${error.message}`);
    await delay(5000);
  }
}
