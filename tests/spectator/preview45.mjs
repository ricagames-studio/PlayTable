// Test the actual TV viewer in a browser with the sanitized frames of all_games.py.
// NODE_PATH should contain Playwright. No login, publication or database needed.
import { createRequire } from 'node:module';
import { readFileSync } from 'node:fs';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { fileURLToPath } from 'node:url';
import { randomBytes } from 'node:crypto';
import { createServer } from 'node:net';
import { setTimeout as delay } from 'node:timers/promises';
import assert from 'node:assert/strict';

const data = JSON.parse(readFileSync(process.argv[2], 'utf8'));
const engines = createRequire(import.meta.url)('playwright');
const portCheck = createServer();
portCheck.listen(0, '127.0.0.1');
await once(portCheck, 'listening');
const port = portCheck.address().port;
await new Promise(resolve => portCheck.close(resolve));
const local = 'http://127.0.0.1:' + port;
const executable = fileURLToPath(new URL('../../../RicaGames/rust/tv/target/debug/ricagames-tv', import.meta.url));
const service = spawn(executable, [], { env: { TV_PORT: String(port), TV_INTERNAL_SECRET: randomBytes(32).toString('hex') } });
const failures = [];

async function check(engine) {
    const browser = await engines[engine].launch({headless: true, ...(engine === 'chromium' ? {channel:'chrome'} : {})});
    try {
        const page = await browser.newPage({reducedMotion:'reduce'});
        page.on('pageerror', e => failures.push([engine, e.message]));
        const response = await page.goto(local+'/tv/');
        assert.equal(response.status(), 200);
        await page.evaluate(async objects => {
            const {findViewer} = await import('/tv/viewers.js');
            const {createI18n} = await import('/tv/i18n.js');
            const {readEnvelope} = await import('/tv/envelope.js');
            window.testAllTables = async lang => {
                const i18n = createI18n(lang);
                const host = document.createElement('div');
                host.className='watch';
                const stage = document.createElement('div');
                stage.className='watch-stage';
                const mount = document.createElement('div');
                mount.className='watch-mount';
                stage.append(mount);
                host.append(stage);
                document.body.replaceChildren(host);
                const errors = [];
                let count = 0;
                for (const [id, examples] of Object.entries(objects)) {
                    try {
                        const viewer = findViewer(id);
                        if (!viewer) throw Error('missing viewer');
                        const ui = viewer.createView({document,i18n});
                        mount.replaceChildren(ui.element);
                        for(const frame of examples) {
                            if(readEnvelope(JSON.stringify(frame),findViewer).error) throw Error('invalid');
                            ui.update(frame);
                            count++;
                        }
                        ui.relabel();
                        const rect = ui.element.getBoundingClientRect();
                        if(rect.width<1 || rect.height<1 || !ui.element.childElementCount) throw Error('empty');
                        if(document.documentElement.scrollWidth>window.innerWidth+3) throw Error('viewport overflow');
                        if(ui.element.textContent.includes('undefined') || ui.element.textContent.includes('NaN')) throw Error('bad label');
                        if(viewer.inviteOnly && ui.element.querySelector('a[href],form,input,button')) throw Error('action in private table');
                        ui.destroy?.();
                    } catch(e) { errors.push([id,e.message]); }
                }
                return {count, errors};
            };
        }, data);
        for (const [width,height,lang] of [[390,844,'pt'],[844,390,'en'],[1440,900,'es'],[1920,1080,'pt']]) {
            await page.setViewportSize({width,height});
            const {count,errors} = await page.evaluate(lang => window.testAllTables(lang),lang);
            console.log(engine,width,height,lang,count,'frames',errors.length,'errors');
            failures.push(...errors);
        }
    } finally { await browser.close(); }
}

try {
    for(let i=0;i<160;i++) {
        try { if((await fetch(local+'/tv/')).ok) break; } catch {}
        await delay(50);
    }
    for (const engine of process.argv.slice(3).length ? process.argv.slice(3) : ['chromium']) await check(engine);
    assert.equal(Object.keys(data).length,45);
    if (failures.length) {
        console.error(JSON.stringify([...new Set(failures.map(f=>JSON.stringify(f)))]));
        process.exitCode=1;
    }
} finally {
    service.kill('SIGTERM');
}
