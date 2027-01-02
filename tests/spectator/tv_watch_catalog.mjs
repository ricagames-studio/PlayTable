// Percorre os 46 jogos pela página real de quem assiste, /tv/p/<id>, em loopback.
//
// Uso, no diretório do PlayTable, com Node 22, Playwright e ws 8 no NODE_PATH
//   cargo build --locked --manifest-path ../RicaGames/rust/tv/Cargo.toml
//   python3 -B tests/spectator/all_games.py --export .gut_report/mesas.json
//   node tests/spectator/tv_watch_catalog.mjs .gut_report/mesas.json [chromium|firefox|webkit]
//
// O motor padrão é chromium e usa o Chrome instalado, como em preview45.mjs.
// O serviço sobe em porta livre, só para este processo, e termina com ele.
// As 28 modalidades de sala usam concessões de teste. O aceite de cada
// participante é conferido em tests/net/tv_consent.gd, não aqui.
// As 18 por convite abrem a sessão v2 com o aceite explícito do protocolo.
// A página só é lida. Nenhum dado do DOM é alterado e nenhum banco é usado.
import { createRequire } from 'node:module';
import { readFileSync } from 'node:fs';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { fileURLToPath } from 'node:url';
import { randomBytes } from 'node:crypto';
import { createServer } from 'node:net';
import { setTimeout as delay } from 'node:timers/promises';
import assert from 'node:assert/strict';

const WAIT = 45_000;
// Tempo para uma mudança aparecer antes de tentar a posição seguinte.
const CHANGE_WAIT = 15_000;
// Acima dos mínimos do serviço, para um atraso da CPU não juntar dois envios.
const SEND_GAP = 500;
// A concessão vence em 10 s e o convite também cai após 10 s de silêncio.
const RENEW = 2_500;
// A raiz da mesa montada pelo leitor da TV.
const TABLE = '.watch-mount > *';
const INVITE_ONLY = new Set([
    'solitario', 'campo_minado', 'sudoku', 'caca_palavras', 'palavras_cruzadas', 'cruzadinha_express', 'hanoi',
    'caminho_numerico', 'paciencia', 'paciencia_spider', 'onde_esta_as',
    'roleta_americana', 'keno', 'baccarat', 'caca_niqueis', 'roda_da_fortuna',
    'dragon_tiger', 'video_poker',
].map(id => 'playtable/' + id));

const [input, engine = 'chromium'] = process.argv.slice(2);
assert.ok(input, 'Informe o JSON exportado por all_games.py');
assert.ok(['chromium', 'firefox', 'webkit'].includes(engine), 'Motor desconhecido');
// O emissor é um aplicativo. A API WebSocket do Node inclui cabeçalhos
// Sec-Fetch de navegador que o servidor recusa na abertura de convites.
// O leitor continua usando o WebSocket do próprio navegador.
const WebSocket = createRequire(import.meta.url)('ws');

const samples = JSON.parse(readFileSync(input, 'utf8'));
const games = Object.keys(samples);
assert.equal(games.length, 46, 'O arquivo precisa ter os 46 jogos');
assert.equal(games.filter(game => INVITE_ONLY.has(game)).length, 18, 'Faltam jogos só por convite');

const playwright = createRequire(import.meta.url)('playwright');
const secret = randomBytes(32).toString('hex');
const port = await freePort();
const base = 'http://127.0.0.1:' + port;
const api = base + '/api/tv/v1';

// ------------------------------------------------------------------ utilidades

async function freePort() {
    const probe = createServer();
    probe.listen(0, '127.0.0.1');
    await once(probe, 'listening');
    const { port: number } = probe.address();
    await new Promise(resolve => probe.close(resolve));
    return number;
}

async function until(label, probe, limit = WAIT, pause = 100) {
    const end = performance.now() + limit;
    for (;;) {
        const value = await probe();
        if (value) return value;
        if (performance.now() >= end) throw new Error('Prazo esgotado ao esperar ' + label);
        await delay(pause);
    }
}

// Ids de convite e chaves são hexadecimais longos e não vão para o terminal.
function clean(error) {
    return String(error?.message ?? error).replace(/[0-9a-f]{32,}/gi, '[oculto]').slice(0, 400);
}

function canonical(value) {
    return JSON.stringify(value, (_, item) => item && typeof item === 'object' && !Array.isArray(item)
        ? Object.fromEntries(Object.entries(item).sort(([a], [b]) => (a < b ? -1 : 1)))
        : item);
}

// Só a posição pública, sem o envelope.
function bodyOf({ v, game, generation, seq, ...body }) {
    return body;
}

function sameBody(frame, body) {
    return canonical(bodyOf(frame)) === canonical(body);
}

// Posições em ordem. A terminal fica por último, pois depois dela a partida é outra.
function positions(game) {
    const bodies = samples[game].map(bodyOf);
    const over = body => (body.view ? body.view.finished === true : body.result !== 'playing');
    const list = [...bodies.filter(body => !over(body)), ...bodies.filter(over).slice(0, 1)];
    const distinct = list.filter((body, i) => i === 0 || canonical(body) !== canonical(list[i - 1]));
    assert.ok(distinct.length >= 2, 'São necessárias duas posições diferentes');
    return distinct;
}

function request(url, options = {}) {
    return fetch(url, { ...options, redirect: 'error', signal: AbortSignal.timeout(10_000) });
}

async function liveIds() {
    const response = await request(api + '/live');
    assert.equal(response.status, 200, 'Catálogo ao vivo indisponível');
    return (await response.json()).live.map(item => item.id);
}

async function readState(id) {
    const response = await request(`${api}/broadcasts/${id}/state`);
    const text = await response.text();
    return { status: response.status, frame: response.ok && text ? JSON.parse(text) : null };
}

// ------------------------------------------------------------------- emissores

async function grant(values) {
    const response = await request(base + '/internal/tv/grant', {
        method: 'POST',
        headers: { Authorization: 'Bearer ' + secret, 'Content-Type': 'application/json' },
        body: JSON.stringify(values),
    });
    await response.arrayBuffer();
    assert.equal(response.status, 200, 'Concessão de teste recusada');
}

async function openSocket(path) {
    const socket = new WebSocket(api.replace('http:', 'ws:') + path);
    const replies = [];
    socket.addEventListener('message', event => replies.push(JSON.parse(event.data)));
    socket.addEventListener('error', () => {});
    const check = () => {
        const refusal = replies.find(reply => reply.error);
        if (refusal) throw new Error('O serviço recusou o envio. ' + canonical(refusal.error));
        if (socket.readyState >= WebSocket.CLOSING) throw new Error('O serviço fechou o emissor');
    };
    try {
        await until('a conexão do emissor', () => {
            check();
            return socket.readyState === WebSocket.OPEN;
        });
    } catch (error) {
        socket.close();
        throw error;
    }
    return { socket, replies, check };
}

// Envia as posições, mantém a transmissão ativa e revoga uma única vez.
function createSource({ id, link, encode, renew, end }) {
    const stopper = new AbortController();
    let last = '';
    let turn = Promise.resolve();
    let nextAt = 0;
    let fault = null;
    let revoked = false;

    // Uma fila só, para renovação e posição nova nunca saírem coladas.
    function send() {
        turn = turn.then(async () => {
            await delay(Math.max(0, nextAt - performance.now()));
            if (link.socket.readyState === WebSocket.OPEN) link.socket.send(last);
            nextAt = performance.now() + SEND_GAP;
        });
        return turn;
    }

    const renewal = (async () => {
        while (!stopper.signal.aborted) {
            await delay(RENEW, undefined, { signal: stopper.signal });
            await renew();
            if (last) await send();
        }
    })().catch(error => {
        if (!stopper.signal.aborted) fault = error;
    });

    return {
        id,
        async publish(body) {
            last = encode(body);
            await send();
            return until('a posição no serviço', async () => {
                link.check();
                if (fault) throw fault;
                const { frame } = await readState(id);
                return frame && sameBody(frame, body) ? frame : null;
            });
        },
        async revoke() {
            if (revoked) return;
            revoked = true;
            // Espera a renovação em curso, que poderia chegar depois da revogação.
            stopper.abort();
            await renewal;
            await turn;
            try {
                await end();
            } finally {
                link.socket.close();
            }
            if (fault) throw fault;
        },
    };
}

async function openRoom(game, listed) {
    const id = randomBytes(16).toString('hex');
    const values = { id, game, generation: 1, publisher: randomBytes(32).toString('hex') };
    const allow = () => grant({ ...values, listed, active: true });
    const end = () => grant({ ...values, listed: false, active: false });
    await allow();
    let link;
    try {
        link = await openSocket(`/broadcasts/${id}/publish`);
    } catch (error) {
        await end();
        throw error;
    }
    link.socket.send(JSON.stringify({ publisher: values.publisher }));
    let seq = 0;
    return createSource({
        id, link, renew: allow, end,
        encode: body => JSON.stringify({ v: 1, game, generation: 1, seq: ++seq, ...body }),
    });
}

async function openInvitation(game) {
    const link = await openSocket('/private');
    try {
        link.socket.send(JSON.stringify({ v: 2, consent: true, game }));
        const reply = await until('o convite', () => {
            link.check();
            return link.replies[0];
        });
        assert.deepEqual(Object.keys(reply), ['id'], 'Resposta do convite fora do contrato');
        assert.match(reply.id, /^[0-9a-f]{32}$/, 'Identificador do convite fora do contrato');
        return createSource({
            id: reply.id, link,
            renew: async () => {},
            // Fechar o emissor é a revogação do convite.
            end: async () => {},
            encode: body => JSON.stringify(body),
        });
    } catch (error) {
        link.socket.close();
        throw error;
    }
}

// --------------------------------------------------------------------- leitura

// Observa o que a própria página recebe, sem abrir outra conexão por ela.
function observe(page, id) {
    const watch = { socket: null, frames: [], faults: [] };
    page.on('pageerror', error => watch.faults.push('Erro na página. ' + clean(error)));
    page.on('request', item => {
        const url = new URL(item.url());
        if (/^https?:$/.test(url.protocol) && url.origin !== base) {
            watch.faults.push('A página tentou um acesso externo a ' + url.hostname);
        }
    });
    page.on('websocket', socket => {
        const url = new URL(socket.url());
        if (url.host !== '127.0.0.1:' + port) {
            watch.faults.push('A página tentou um WebSocket externo a ' + url.hostname);
            return;
        }
        if (url.pathname !== `/api/tv/v1/broadcasts/${id}/watch`) return;
        watch.socket = socket;
        watch.frames = [];
        socket.on('framereceived', ({ payload }) => {
            if (watch.socket !== socket) return;
            let frame;
            try {
                frame = JSON.parse(String(payload));
            } catch {
                return;
            }
            if (!Number.isInteger(frame?.seq)) return;
            if (frame.seq < (watch.frames.at(-1)?.seq ?? 1)) {
                watch.faults.push('A sequência voltou para trás');
            }
            watch.frames.push(frame);
        });
    });
    return watch;
}

function received(watch, state) {
    return until('a posição na página', () => watch.frames.find(
        frame => frame.seq >= state.seq && sameBody(frame, bodyOf(state))));
}

// A imagem só vale quando duas capturas seguidas coincidem.
async function picture(table) {
    let last = null;
    await until('a mesa parar de mudar', async () => {
        const next = await table.screenshot({ animations: 'disabled' });
        const settled = last !== null && last.equals(next);
        last = next;
        return settled;
    }, WAIT, 300);
    return last;
}

const markup = table => table.evaluate(node => node.outerHTML);

async function look(table) {
    await table.waitFor({ state: 'visible', timeout: WAIT });
    const image = await picture(table);
    return { image, html: await markup(table) };
}

async function checkListing(id, listed) {
    if (listed) {
        await until('a mesa no catálogo', async () => (await liveIds()).includes(id));
    } else {
        assert.ok(!(await liveIds()).includes(id), 'Uma sessão não autorizada apareceu no catálogo');
    }
}

// Publica até uma posição mudar o DOM e também a imagem da mesa.
async function showChange(source, watch, table, bodies, first, firstSeq) {
    let before = first;
    let seq = firstSeq;
    for (const body of bodies) {
        const state = await source.publish(body);
        assert.ok(state.seq > seq, 'A sequência não avançou com a posição nova');
        seq = state.seq;
        await received(watch, state);
        const end = performance.now() + CHANGE_WAIT;
        while (await markup(table) === before.html && performance.now() < end) await delay(150);
        const after = await look(table);
        if (after.html !== before.html && !after.image.equals(before.image)) return state;
        before = after;
    }
    throw new Error('Nenhuma posição mudou a mesa de forma visível');
}

async function checkCleared(page, table, source) {
    const root = await table.elementHandle();
    const kind = await root.evaluate(node => [node.tagName, node.getAttribute('class')]);
    await source.revoke();
    await until('a retirada da mesa', async () => {
        if (await root.evaluate(node => node.isConnected)) return false;
        return page.locator(TABLE).evaluateAll((nodes, [tag, name]) => nodes.every(
            node => node.tagName !== tag || node.getAttribute('class') !== name), kind);
    });
    await until('o fim do acesso', async () => [404, 410].includes((await readState(source.id)).status));
    await until('a saída do catálogo', async () => !(await liveIds()).includes(source.id));
}

async function checkGame(context, game, listed) {
    const [opening, ...others] = positions(game);
    const source = INVITE_ONLY.has(game) ? await openInvitation(game) : await openRoom(game, listed);
    let page;
    try {
        const start = await source.publish(opening);
        assert.equal(start.game, game, 'O serviço trocou o jogo');
        page = await context.newPage();
        const watch = observe(page, source.id);
        const table = page.locator(TABLE).first();

        const response = await page.goto(`${base}/tv/p/${source.id}`, { waitUntil: 'load' });
        assert.equal(response.status(), 200, 'A rota do convite não abriu');
        await received(watch, start);
        const first = await look(table);
        await checkListing(source.id, listed);

        const current = await showChange(source, watch, table, others, first, start.seq);

        // Descarta a conexão anterior para só aceitar o que vier depois da recarga.
        watch.socket = null;
        watch.frames = [];
        const again = await page.reload({ waitUntil: 'load' });
        assert.equal(again.status(), 200, 'A recarga não abriu');
        await received(watch, current);
        assert.ok(sameBody(watch.frames[0], bodyOf(current)), 'A recarga começou por uma posição antiga');
        await look(table);
        await checkListing(source.id, listed);

        await checkCleared(page, table, source);
        assert.deepEqual([...new Set(watch.faults)], [], 'A página registrou falhas');
    } finally {
        try {
            await source.revoke();
        } finally {
            await page?.close();
        }
    }
}

// -------------------------------------------------------------------- execução

const executable = fileURLToPath(new URL('../../../RicaGames/rust/tv/target/debug/ricagames-tv', import.meta.url));
const service = spawn(executable, [], {
    env: { TV_PORT: String(port), TV_ROOMS_PORT: '0', TV_INTERNAL_SECRET: secret },
    stdio: 'ignore',
});
let spawnError = null;
service.on('error', error => { spawnError = error; });
// Cobre também a interrupção pelo terminal, em que os blocos finally não rodam.
process.on('exit', () => {
    if (service.exitCode === null && service.signalCode === null) service.kill('SIGKILL');
});
for (const signal of ['SIGINT', 'SIGTERM']) process.once(signal, () => process.exit(130));

const serviceEnded = () => spawnError !== null || service.exitCode !== null || service.signalCode !== null;

async function stopService() {
    if (serviceEnded()) return;
    const ended = once(service, 'exit');
    service.kill('SIGTERM');
    await Promise.race([ended, delay(5_000, undefined, { ref: false })]);
    if (!serviceEnded()) {
        service.kill('SIGKILL');
        await ended;
    }
}

// Fora do loopback nada resolve. Sem interceptar as respostas locais, o que já
// causou falha no WebKit durante a troca de página.
function launchOptions() {
    if (engine === 'chromium') {
        return {
            headless: true, channel: 'chrome',
            args: ['--host-resolver-rules=MAP * ~NOTFOUND , EXCLUDE 127.0.0.1'],
        };
    }
    return { headless: true, proxy: { server: 'http://127.0.0.1:1', bypass: '127.0.0.1' } };
}

const failures = [];
let browser;
try {
    await until('o serviço de TV', async () => {
        if (serviceEnded()) throw new Error('O binário da TV não iniciou. Compile a versão de debug');
        try {
            return (await request(api + '/live')).ok;
        } catch {
            return false;
        }
    });
    browser = await playwright[engine].launch({ ...launchOptions(), timeout: 120_000 });
    const context = await browser.newContext({
        viewport: { width: 1440, height: 900 }, locale: 'pt-BR', reducedMotion: 'reduce',
        serviceWorkers: 'block',
    });
    context.setDefaultTimeout(WAIT);
    context.setDefaultNavigationTimeout(WAIT);

    let rooms = 0;
    for (const game of games) {
        // Salas alternam entre listadas e só por link. Convites nunca são listados.
        const listed = !INVITE_ONLY.has(game) && rooms++ % 2 === 0;
        try {
            if (serviceEnded()) throw new Error('O serviço de TV terminou antes da hora');
            await checkGame(context, game, listed);
            console.log('OK', game, listed ? 'listado' : 'só por link');
        } catch (error) {
            failures.push(game);
            console.error('FALHA', game, clean(error));
        }
    }
} catch (error) {
    failures.push('preparação');
    console.error('FALHA', clean(error));
} finally {
    try {
        await browser?.close();
    } finally {
        await stopService();
    }
}

if (failures.length) {
    console.error(failures.length, 'falhas em', engine);
    process.exitCode = 1;
} else {
    console.log('PASSOU', games.length, 'jogos em', engine);
}
