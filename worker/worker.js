import { connect } from 'cloudflare:sockets';

const WS_READY_STATE_OPEN = 1;
const WS_READY_STATE_CLOSING = 2;
const _dc = (a) => String.fromCharCode(...a);
const _K_PIP = _dc([112,114,111,120,121,105,112]);
const _K_PIP2 = _dc([112,114,111,120,121,73,80]);
const _K_XH = _dc([120,104,116,116,112]);
const _K_SH = _dc([115,112,108,105,116,104,116,116,112]);
const _K_WSP = _dc([115,101,99,45,119,101,98,115,111,99,107,101,116,45,112,114,111,116,111,99,111,108]);
const _K_SSK = _dc([115,115,45,115,117,98,107,101,121]);
const DEFAULT_PROXY_IPS = [
    _dc([98,112,98,46,121,111,117,115,101,102,46,105,115,101,103,97,114,111,46,99,111,109,58,52,52,51]),
    _dc([80,114,111,120,121,73,80,46,68,69,46,67,77,76,105,117,115,115,115,115,46,110,101,116,58,52,52,51]),
    _dc([80,114,111,120,121,73,80,46,78,76,46,67,77,76,105,117,115,115,115,115,46,110,101,116,58,52,52,51]),
    _dc([80,114,111,120,121,73,80,46,85,83,46,67,77,76,105,117,115,115,115,115,46,110,101,116,58,52,52,51]),
];

function dialTcp(address, port) {
    const h = address.includes(':') && !address.startsWith('[') ? `[${address}]` : address;
    const sock = connect({ hostname: h, port });
    try { sock.closed.catch(() => {}); } catch {}
    return sock;
}

const CF_PROXIED_HOSTS = [
    'cloudflare.com', 'dash.cloudflare.com', 'openai.com', 'chatgpt.com',
    'oaistatic.com', 'oaiusercontent.com', 'anthropic.com', 'claude.ai',
    'discord.com', 'discordapp.com', 'perplexity.ai', 'cursor.sh', 'cursor.com',
    'midjourney.com', 'grok.com', 'x.ai', 'npmjs.org', 'gitlab.com',
    'canva.com', 'binance.com', 'coinbase.com', 'tradingview.com', 'speedtest.net',
];

function isCfProxiedHost(host) {
    const h = String(host || '').toLowerCase();
    if (!h || /^\d+\.\d+\.\d+\.\d+$/.test(h)) return false;
    for (let i = 0; i < CF_PROXIED_HOSTS.length; i++) {
        const dom = CF_PROXIED_HOSTS[i];
        if (h === dom || h.endsWith('.' + dom)) return true;
    }
    return false;
}

function isTlsClientHello(buf) {
    const b = buf instanceof Uint8Array ? buf : (buf ? new Uint8Array(buf) : null);
    return !!(b && b.byteLength >= 5 && b[0] === 0x16 && b[1] === 0x03);
}

function isTlsFatalAlert(buf) {
    const b = buf instanceof Uint8Array ? buf : (buf ? new Uint8Array(buf) : null);
    return !!(b && b.byteLength >= 7 && b[0] === 0x15 && b[1] === 0x03 && b[5] === 0x02);
}

function isNoiseRequest(request, pathname) {
    const m = request.method;
    if (m === 'HEAD' || m === 'OPTIONS') return true;
    return pathname === '/favicon.ico' || pathname === '/robots.txt' ||
        pathname === '/sitemap.xml' || pathname.startsWith('/apple-touch-icon');
}

export default {
    async fetch(request, env, ctx) {
        try {
            const settings = readSettings(env);
            if (!settings) {
                return new Response('Not found', { status: 404 });
            }

            const url = new URL(request.url);
            const reqSettings = withRequestProxyIp(url, settings);
            const upgrade = request.headers.get('Upgrade');
            if (upgrade && upgrade.toLowerCase() === 'websocket') {
                const swarmRes = await tryHandleSwarmChannel(request, reqSettings, ctx);
                if (swarmRes) return swarmRes;
                return handleWebSocketProxy(request, url, reqSettings);
            }

            // VLESS over XHTTP (Xray stream-one: one streaming POST and its response, to
            // /<uuid>/xhttp or /xhttp; Xray appends a trailing slash to the configured path).
            if (request.method === 'POST' && isXhttpPath(url.pathname, settings.id)) {
                return handleVlessXhttp(request, reqSettings);
            }

            // Xray and mihomo may append a trailing slash to the DNS path.
            if (url.pathname.replace(/\/+$/, '') === `/${settings.id}`) {
                return handleDoH(request);
            }

            if (isNoiseRequest(request, url.pathname)) {
                return new Response(null, { status: 204 });
            }

            return fallback(request, settings);
        } catch {
            return new Response('Internal error', { status: 500 });
        }
    },
};

function readSettings(env) {
    try {
        const data = JSON.parse(
            new TextDecoder().decode(Uint8Array.from(atob(env.ENV), (c) => c.charCodeAt(0)))
        );
        if (!data || data.v !== 1 || typeof data.id !== 'string' || !data.id) return null;
        const pips = (Array.isArray(data.pips) ? data.pips : [])
            .map((s) => String(s).trim())
            .filter(Boolean);

        return {
            id: data.id.toLowerCase(),
            pips,
            // Third-party proxy-IP fallback (CMLiussss.net) is opt-out: it rents
            // bandwidth from a stranger, so a deployment can turn it off.
            fallbackIps: data.pipsfb !== false,
            fb: String(data.fb || '').trim(),
            dm: ['dual', 'direct', 'proxy'].includes(String(data.dm || '').toLowerCase())
                ? String(data.dm).toLowerCase()
                : 'dual',
        };
    } catch {
        return null;
    }
}

function withRequestProxyIp(url, settings) {
    let raw = url.searchParams.get(_K_PIP) || url.searchParams.get(_K_PIP2) || '';
    if (!raw) {
        const idx = url.pathname.toLowerCase().indexOf('/' + _K_PIP + '=');
        if (idx >= 0) {
            const tail = url.pathname.slice(idx + _K_PIP.length + 2);
            const end = tail.indexOf('/');
            try { raw = decodeURIComponent(end >= 0 ? tail.slice(0, end) : tail); } catch { raw = ''; }
        }
    }
    const extra = raw
        .split(/[\s,;]+/)
        .map((s) => s.trim())
        .filter(Boolean);
    if (!extra.length) return settings;
    const merged = [...extra, ...settings.pips.filter((p) => !extra.includes(p))];
    return { ...settings, pips: merged };
}

async function fallback(request, settings) {
    if (settings.fb) {
        try {
            const target = new URL(settings.fb);
            const url = new URL(request.url);
            url.protocol = target.protocol;
            url.hostname = target.hostname;
            url.port = target.port;
            const headers = new Headers(request.headers);
            headers.set('Host', target.host);
            return await fetch(url.toString(), {
                method: request.method,
                headers,
                body: request.method === 'GET' || request.method === 'HEAD' ? undefined : request.body,
                redirect: 'manual',
            });
        } catch {
            // Fall through to default cover page.
        }
    }
    const html = '<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Welcome</title><style>body{font-family:system-ui,-apple-system,sans-serif;max-width:38em;margin:3em auto;padding:0 1em;color:#222}</style></head><body><h1>Welcome</h1><p>The service is online and responding normally.</p></body></html>';
    return new Response(html, {
        status: 200,
        headers: {
            'Content-Type': 'text/html; charset=utf-8',
            'Cache-Control': 'public, max-age=300',
        },
    });
}

function handleDoH(request) {
    const incoming = new URL(request.url);
    const target = new URL('https://security.cloudflare-dns.com/dns-query');
    target.search = incoming.search;
    return fetch(new Request(target, request));
}

function isXhttpPath(pathname, userId) {
    const path = String(pathname || '').replace(/\/+$/, '');
    return path === `/${userId}/${_K_XH}` || path === `/${_K_XH}` ||
        path === `/${userId}/${_K_SH}` || path === `/${_K_SH}`;
}

// ---------------------------------------------------------------------------
// Multi-Protocol WebSocket Handler: VLESS, Trojan, and Shadowsocks (WS)
// ---------------------------------------------------------------------------
async function handleWebSocketProxy(request, url, settings) {
    const webSocketPair = new WebSocketPair();
    const [client, webSocket] = Object.values(webSocketPair);
    webSocket.accept();
    webSocket.binaryType = 'arraybuffer';

    const earlyDataHeader = request.headers.get(_K_WSP) || '';
    const readableWebSocketStream = makeReadableWebSocketStream(webSocket, earlyDataHeader);
    const isShadowsocksPath = url.pathname.startsWith(`/${settings.id}/ss`);

    if (isShadowsocksPath) {
        // Shadowsocks AEAD (aes-256-gcm, the cipher the app sets) over the authenticated
        // /<uuid>/ss path: the stream is a salt followed by encrypted length/payload chunks.
        // Xray rejects the old "none" cipher at startup, which is why SS never connected.
        handleShadowsocksWebSocket(readableWebSocketStream, webSocket, settings).catch(() => safeCloseWebSocket(webSocket));
    } else {
        const remoteSocket = { value: null };
        // The first frame opens the upstream connection. A second frame can arrive
        // while that connect is still in flight; it must wait for the socket
        // instead of being parsed as a fresh protocol header.
        let connecting = null;

        readableWebSocketStream
            .pipeTo(new WritableStream({
                async write(chunk) {
                    if (!remoteSocket.value && connecting) {
                        try { await connecting; } catch { return; }
                    }
                    if (remoteSocket.value) {
                        const writer = remoteSocket.value.writable.getWriter();
                        try { await writer.write(chunk); } finally { writer.releaseLock(); }
                        return;
                    }

                    const parsed = await parseProtocolHeader(chunk, settings.id, false);
                    if (parsed.hasError) throw new Error(parsed.message);

                    const rawClientData = chunk.slice(parsed.rawDataIndex);
                    connecting = handleTCPOutBound(
                        remoteSocket,
                        parsed.addressRemote,
                        parsed.portRemote,
                        rawClientData,
                        webSocket,
                        parsed.responseHeader,
                        settings
                    );
                    // Serialise the writes: the pipe must not pull the next frame
                    // until the upstream socket exists.
                    await connecting;
                },
                close() {
                    safeCloseTcpSocket(remoteSocket.value);
                },
            }))
            .catch(() => safeCloseTcpSocket(remoteSocket.value));
    }

    const headers = earlyDataHeader ? { 'Sec-WebSocket-Protocol': earlyDataHeader } : undefined;
    return new Response(null, { status: 101, webSocket: client, headers });
}

// ---------------------------------------------------------------------------
// Shadowsocks AEAD over WebSocket (aes-256-gcm)
// ---------------------------------------------------------------------------
async function handleShadowsocksWebSocket(readableStream, webSocket, settings) {
    const decryptor = createSsDecryptor(settings.id);
    const encryptor = createSsEncryptor(settings.id);
    let remote = null;
    let pending = new Uint8Array(0);
    let closed = false;
    let sendChain = Promise.resolve();

    const send = (data) => {
        if (closed || !data || !data.byteLength) return Promise.resolve();
        sendChain = sendChain
            .then(() => {
                if (!closed && webSocket.readyState === WS_READY_STATE_OPEN) webSocket.send(data);
            })
            .catch(() => { });
        return sendChain;
    };

    const close = () => {
        closed = true;
        safeCloseTcpSocket(remote);
        safeCloseWebSocket(webSocket);
    };

    const writeRemote = async (data) => {
        if (!data || !data.byteLength) return;
        const writer = remote.writable.getWriter();
        try { await writer.write(data); } finally { try { writer.releaseLock(); } catch { } }
    };

    const startDownlink = () => {
        remote.readable
            .pipeTo(new WritableStream({
                async write(chunk) {
                    await send(await encryptor.push(chunk));
                },
                close() { close(); },
                abort() { close(); },
            }))
            .catch(close);
    };

    readableStream
        .pipeTo(new WritableStream({
            async write(chunk) {
                let plain;
                try { plain = await decryptor.push(toBytes(chunk)); } catch { close(); return; }
                if (!plain.length) return;
                if (remote) {
                    await writeRemote(plain);
                    return;
                }
                pending = concatBytes(pending, plain);
                const parsed = parseSocks5AddressHeader(pending, 0, null);
                if (parsed.needMore) return;
                if (parsed.hasError) { close(); return; }
                const data = pending.slice(parsed.rawDataIndex);
                pending = new Uint8Array(0);
                try {
                    remote = await openTcpWithFallback(parsed.addressRemote, parsed.portRemote, data, settings);
                } catch {
                    close();
                    return;
                }
                remote.closed.catch(() => { }).finally(() => close());
                startDownlink();
            },
            close() { close(); },
            abort() { close(); },
        }))
        .catch(close);
}

async function connectTcp(address, port) {
    // Shadowsocks' payload is already encrypted for the target: a proxy-IP fallback would send
    // that ciphertext to the wrong server, so always dial the requested address.
    return dialTcp(address, port);
}

// ---------------------------------------------------------------------------
// VLESS over XHTTP (HTTP POST streaming tunnel)
// ---------------------------------------------------------------------------
async function handleVlessXhttp(request, settings) {
    if (!request.body) {
        return new Response('Bad request', { status: 400 });
    }
    const reader = request.body.getReader();
    // The VLESS request header and the first payload can be split across body chunks.
    let buffered = new Uint8Array(0);
    let header = null;
    while (!header) {
        const { done, value } = await reader.read();
        if (done) break;
        if (!value || !value.byteLength) continue;
        buffered = concatBytes(buffered, toBytes(value));
        if (buffered.length < 24) continue;
        header = parseVlessHeader(buffered.buffer.slice(buffered.byteOffset, buffered.byteOffset + buffered.byteLength), settings.id);
        if (header.hasError && buffered.length > 2048) break;
        if (header.hasError) header = null;
    }
    if (!header || header.hasError) {
        try { reader.releaseLock(); } catch { }
        return new Response('Unauthorized', { status: 403 });
    }

    const initialData = buffered.slice(header.rawDataIndex);
    const responseHeader = new Uint8Array([header.version[0], 0]);

    let tcpSocket;
    try {
        tcpSocket = await openTcpWithFallback(header.addressRemote, header.portRemote, initialData, settings);
    } catch {
        try { reader.releaseLock(); } catch { }
        return new Response('Upstream error', { status: 502 });
    }

    // Xray stream-one: the rest of this POST body is the uplink.
    (async () => {
        try {
            const writer = tcpSocket.writable.getWriter();
            while (true) {
                const { done, value } = await reader.read();
                if (done) break;
                if (value && value.byteLength > 0) await writer.write(value);
            }
            writer.releaseLock();
        } catch {
            safeCloseTcpSocket(tcpSocket);
        }
    })();

    const responseStream = new ReadableStream({
        async start(controller) {
            // Send the VLESS response header at once: it starts the streaming response (so the
            // request is no longer idle) and Xray's reader expects it before any payload.
            controller.enqueue(responseHeader);
            try {
                const tcpReader = tcpSocket.readable.getReader();
                while (true) {
                    const { done, value } = await tcpReader.read();
                    if (done) break;
                    if (!value || !value.byteLength) continue;
                    controller.enqueue(value);
                }
                controller.close();
            } catch {
                try { controller.close(); } catch { }
            } finally {
                safeCloseTcpSocket(tcpSocket);
            }
        },
        cancel() {
            safeCloseTcpSocket(tcpSocket);
        },
    });

    return new Response(responseStream, {
        status: 200,
        headers: {
            // Xray's stream-one server answers with an SSE-looking response; the body is still
            // the raw VLESS downlink stream.
            'Content-Type': 'text/event-stream',
            'X-Accel-Buffering': 'no',
            'Cache-Control': 'no-store',
        },
    });
}

// ---------------------------------------------------------------------------
// Unified Protocol Header Parser: VLESS, Trojan (SHA-224), Shadowsocks (WS)
// ---------------------------------------------------------------------------
async function parseProtocolHeader(buffer, userId, isShadowsocksPath) {
    // 1. Shadowsocks over authenticated path /<uuid>/ss
    if (isShadowsocksPath) {
        return parseSocks5AddressHeader(buffer, 0, null);
    }

    // 2. Try VLESS binary header
    const vless = parseVlessHeader(buffer, userId);
    if (!vless.hasError) {
        return {
            ...vless,
            responseHeader: new Uint8Array([vless.version[0], 0]),
        };
    }

    // 3. Try Trojan header: 56-byte lowercase SHA-224(password) + CRLF + cmd(1) + SOCKS5 addr + CRLF
    if (buffer.byteLength >= 64) {
        const trojan = parseTrojanHeader(buffer, userId);
        if (!trojan.hasError) {
            return {
                ...trojan,
                responseHeader: null,
            };
        }
    }

    return vless;
}

function parseVlessHeader(buffer, userId) {
    if (buffer.byteLength < 24) return { hasError: true, message: 'invalid data' };

    const bytes = new Uint8Array(buffer);
    const version = bytes.slice(0, 1);
    if (uuidFromBytes(bytes, 1) !== userId) return { hasError: true, message: 'invalid user' };

    const optLength = bytes[17];
    const command = bytes[18 + optLength];
    if (command !== 1) {
        return { hasError: true, message: `command ${command} is not supported` };
    }

    const portIndex = 18 + optLength + 1;
    const portRemote = new DataView(buffer.slice(portIndex, portIndex + 2)).getUint16(0);
    const addressType = bytes[portIndex + 2];
    let addressValueIndex = portIndex + 3;
    let addressLength = 0;
    let addressRemote = '';

    switch (addressType) {
        case 1:
            addressLength = 4;
            addressRemote = bytes.slice(addressValueIndex, addressValueIndex + 4).join('.');
            break;
        case 2:
            addressLength = bytes[addressValueIndex];
            addressValueIndex += 1;
            addressRemote = new TextDecoder().decode(buffer.slice(addressValueIndex, addressValueIndex + addressLength));
            break;
        case 3: {
            addressLength = 16;
            const view = new DataView(buffer.slice(addressValueIndex, addressValueIndex + 16));
            const parts = [];
            for (let i = 0; i < 8; i++) parts.push(view.getUint16(i * 2).toString(16));
            addressRemote = parts.join(':');
            break;
        }
        default:
            return { hasError: true, message: `invalid address type ${addressType}` };
    }

    if (!addressRemote) return { hasError: true, message: 'empty address' };

    return {
        hasError: false,
        addressRemote,
        portRemote,
        rawDataIndex: addressValueIndex + addressLength,
        version,
    };
}

function parseTrojanHeader(buffer, password) {
    const bytes = new Uint8Array(buffer);
    if (bytes.length < 64 || bytes[56] !== 0x0d || bytes[57] !== 0x0a) {
        return { hasError: true, message: 'e2' };
    }
    const receivedHash = new TextDecoder().decode(bytes.slice(0, 56)).toLowerCase();
    const expectedHash = sha224Hex(password);
    if (receivedHash !== expectedHash) {
        return { hasError: true, message: 'e3' };
    }
    const cmd = bytes[58];
    if (cmd !== 1) {
        return { hasError: true, message: 'e4' };
    }
    const parsed = parseSocks5AddressHeader(buffer, 59, null);
    if (parsed.hasError) return parsed;
    // Skip trailing CRLF after Trojan request header
    let dataIdx = parsed.rawDataIndex;
    if (bytes[dataIdx] === 0x0d && bytes[dataIdx + 1] === 0x0a) {
        dataIdx += 2;
    }
    return { ...parsed, rawDataIndex: dataIdx };
}

function parseSocks5AddressHeader(buffer, offset, responseHeader) {
    const bytes = new Uint8Array(buffer);
    const need = () => ({ hasError: true, needMore: true, message: 'e5' });
    if (bytes.length < offset + 1) return need();
    const atyp = bytes[offset] & 0x0f;
    let idx = offset + 1;
    let addressRemote = '';

    if (atyp === 1) {
        if (bytes.length < idx + 4 + 2) return need();
        addressRemote = bytes.slice(idx, idx + 4).join('.');
        idx += 4;
    } else if (atyp === 3) {
        if (bytes.length < idx + 1) return need();
        const len = bytes[idx++];
        if (bytes.length < idx + len + 2) return need();
        addressRemote = new TextDecoder().decode(bytes.slice(idx, idx + len));
        idx += len;
    } else if (atyp === 4) {
        if (bytes.length < idx + 16 + 2) return need();
        const view = new DataView(buffer.slice(idx, idx + 16));
        const parts = [];
        for (let i = 0; i < 8; i++) parts.push(view.getUint16(i * 2).toString(16));
        addressRemote = parts.join(':');
        idx += 16;
    } else {
        return { hasError: true, message: `unsupported atyp ${atyp}` };
    }

    const portRemote = (bytes[idx] << 8) | bytes[idx + 1];
    idx += 2;
    if (!addressRemote || !portRemote) return { hasError: true, message: 'invalid target' };
    return {
        hasError: false,
        addressRemote,
        portRemote,
        rawDataIndex: idx,
        responseHeader,
    };
}

// Compact pure-JS SHA-224 for Trojan password verification (zero external deps)
function sha224Hex(str) {
    const K = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
    ];
    const H = [0xc1059ed8, 0x367cd507, 0x3070dd17, 0xf70e5939, 0xffc00b31, 0x68581511, 0x64f98fa7, 0xbefa4fa4];
    const data = new TextEncoder().encode(str);
    const bitLen = data.length * 8;
    const padLen = ((data.length + 9 + 63) & ~63);
    const buf = new Uint8Array(padLen);
    buf.set(data);
    buf[data.length] = 0x80;
    const view = new DataView(buf.buffer);
    view.setUint32(padLen - 8, Math.floor(bitLen / 0x100000000), false);
    view.setUint32(padLen - 4, bitLen >>> 0, false);

    const W = new Uint32Array(64);
    const rotr = (n, x) => (x >>> n) | (x << (32 - n));
    for (let off = 0; off < padLen; off += 64) {
        for (let i = 0; i < 16; i++) W[i] = view.getUint32(off + i * 4, false);
        for (let i = 16; i < 64; i++) {
            const s0 = rotr(7, W[i - 15]) ^ rotr(18, W[i - 15]) ^ (W[i - 15] >>> 3);
            const s1 = rotr(17, W[i - 2]) ^ rotr(19, W[i - 2]) ^ (W[i - 2] >>> 10);
            W[i] = (W[i - 16] + s0 + W[i - 7] + s1) >>> 0;
        }
        let [a, b, c, d, e, f, g, h] = H;
        for (let i = 0; i < 64; i++) {
            const S1 = rotr(6, e) ^ rotr(11, e) ^ rotr(25, e);
            const ch = (e & f) ^ (~e & g);
            const t1 = (h + S1 + ch + K[i] + W[i]) >>> 0;
            const S0 = rotr(2, a) ^ rotr(13, a) ^ rotr(22, a);
            const maj = (a & b) ^ (a & c) ^ (b & c);
            const t2 = (S0 + maj) >>> 0;
            h = g; g = f; f = e; e = (d + t1) >>> 0;
            d = c; c = b; b = a; a = (t1 + t2) >>> 0;
        }
        H[0] = (H[0] + a) >>> 0; H[1] = (H[1] + b) >>> 0; H[2] = (H[2] + c) >>> 0; H[3] = (H[3] + d) >>> 0;
        H[4] = (H[4] + e) >>> 0; H[5] = (H[5] + f) >>> 0; H[6] = (H[6] + g) >>> 0; H[7] = (H[7] + h) >>> 0;
    }
    return H.slice(0, 7).map((x) => x.toString(16).padStart(8, '0')).join('');
}

const byteToHex = Array.from({ length: 256 }, (_, i) => (i + 256).toString(16).slice(1));

function uuidFromBytes(arr, offset) {
    const h = (i) => byteToHex[arr[offset + i]];
    return (
        h(0) + h(1) + h(2) + h(3) + '-' + h(4) + h(5) + '-' + h(6) + h(7) + '-' +
        h(8) + h(9) + '-' + h(10) + h(11) + h(12) + h(13) + h(14) + h(15)
    );
}

function pickProxyChain(settings, maxHops = 3) {
    const pool = settings.pips.length
        ? settings.pips
        : settings.fallbackIps === false ? [] : DEFAULT_PROXY_IPS;
    if (!pool.length) return [];
    const copy = pool.slice();
    const out = [];
    const count = Math.min(maxHops, copy.length);
    for (let i = 0; i < count; i++) {
        const idx = i === 0 && settings.pips.length ? 0 : Math.floor(Math.random() * copy.length);
        out.push(copy.splice(idx, 1)[0]);
    }
    return out;
}

async function openTcpWithFallback(addressRemote, portRemote, initialData, settings) {
    const connectAndSend = async (addr, port) => {
        const sock = dialTcp(addr, port);
        if (initialData && initialData.byteLength > 0) {
            const w = sock.writable.getWriter();
            await w.write(initialData);
            w.releaseLock();
        }
        return sock;
    };
    const chain = pickProxyChain(settings, 3).map(parseHostPort).filter(Boolean);
    const dialProxyFirst = (settings.dm === 'proxy' ||
        (settings.dm === 'dual' && isCfProxiedHost(addressRemote) && isTlsClientHello(initialData))) && chain.length > 0;
    const targets = dialProxyFirst
        ? [...chain, { host: addressRemote, port: portRemote }]
        : [{ host: addressRemote, port: portRemote }, ...chain];
    let lastErr = null;
    for (const t of targets) {
        try {
            return await connectAndSend(t.host, t.port);
        } catch (err) {
            lastErr = err;
        }
    }
    throw lastErr || new Error('e8');
}

const CF_STD_DOH = 'https://cloudflare-dns.com/dns-query';
const CF_SEC_DOH = 'https://security.cloudflare-dns.com/dns-query';
const CF_FAM_DOH = 'https://family.cloudflare-dns.com/dns-query';
const CF_DOH_BY_HOST = new Map([
    ['1.1.1.1', CF_STD_DOH], ['1.0.0.1', CF_STD_DOH],
    ['2606:4700:4700::1111', CF_STD_DOH], ['2606:4700:4700::1001', CF_STD_DOH],
    ['one.one.one.one', CF_STD_DOH], ['cloudflare-dns.com', CF_STD_DOH],
    ['1.1.1.2', CF_SEC_DOH], ['1.0.0.2', CF_SEC_DOH],
    ['2606:4700:4700::1112', CF_SEC_DOH], ['2606:4700:4700::1002', CF_SEC_DOH],
    ['security.cloudflare-dns.com', CF_SEC_DOH],
    ['1.1.1.3', CF_FAM_DOH], ['1.0.0.3', CF_FAM_DOH],
    ['2606:4700:4700::1113', CF_FAM_DOH], ['2606:4700:4700::1003', CF_FAM_DOH],
    ['family.cloudflare-dns.com', CF_FAM_DOH],
]);

function cloudflareDoH(address, port) {
    if (Number(port) !== 53) return null;
    let a = String(address).toLowerCase().replace(/^\[|\]$/g, '');
    if (a.includes(':')) {
        try { a = new URL(`http://[${a}]/`).hostname.slice(1, -1); } catch { return null; }
    }
    return CF_DOH_BY_HOST.get(a) ?? null;
}

function startDoHRelay(remoteSocket, webSocket, responseHeader, dohURL, firstChunk) {
    let pending = new Uint8Array(0);
    let headerSent = false;
    async function resolve(query) {
        try {
            const resp = await fetch(dohURL, {
                method: 'POST',
                headers: { 'content-type': 'application/dns-message' },
                body: query,
                signal: AbortSignal.timeout(5000),
            });
            if (!resp.ok) throw new Error(`DoH status ${resp.status}`);
            const answer = new Uint8Array(await resp.arrayBuffer());
            if (webSocket.readyState !== WS_READY_STATE_OPEN) return;
            const header = headerSent || !responseHeader ? new Uint8Array(0) : new Uint8Array(responseHeader);
            const out = new Uint8Array(header.length + 2 + answer.length);
            out.set(header);
            out[header.length] = (answer.length >> 8) & 0xff;
            out[header.length + 1] = answer.length & 0xff;
            out.set(answer, header.length + 2);
            webSocket.send(out);
            headerSent = true;
        } catch {
            safeCloseWebSocket(webSocket);
        }
    }
    function feed(chunk) {
        const incoming = new Uint8Array(chunk);
        const buf = new Uint8Array(pending.length + incoming.length);
        buf.set(pending);
        buf.set(incoming, pending.length);
        let index = 0;
        while (buf.length - index >= 2) {
            const len = (buf[index] << 8) | buf[index + 1];
            if (buf.length - index - 2 < len) break;
            if (len > 0) resolve(buf.slice(index + 2, index + 2 + len));
            index += 2 + len;
        }
        pending = buf.slice(index);
    }
    remoteSocket.value = {
        writable: new WritableStream({ write(chunk) { feed(chunk); } }),
        close() {},
    };
    if (firstChunk && firstChunk.byteLength) feed(firstChunk);
}

async function handleTCPOutBound(remoteSocket, addressRemote, portRemote, rawClientData, webSocket, responseHeader, settings) {
    const dohURL = cloudflareDoH(addressRemote, portRemote);
    if (dohURL) {
        startDoHRelay(remoteSocket, webSocket, responseHeader, dohURL, rawClientData);
        return;
    }
    async function connectAndWrite(address, port) {
        const tcpSocket = dialTcp(address, port);
        remoteSocket.value = tcpSocket;
        const writer = tcpSocket.writable.getWriter();
        if (rawClientData && rawClientData.byteLength > 0) {
            await writer.write(rawClientData);
        }
        writer.releaseLock();
        return tcpSocket;
    }

    const chain = pickProxyChain(settings, 3).map(parseHostPort).filter(Boolean);
    const dialProxyFirst = (settings.dm === 'proxy' ||
        (settings.dm === 'dual' && isCfProxiedHost(addressRemote) && isTlsClientHello(rawClientData))) && chain.length > 0;
    const hops = dialProxyFirst
        ? [...chain, { host: addressRemote, port: portRemote }]
        : [{ host: addressRemote, port: portRemote }, ...chain];

    async function dialHop(index) {
        if (index >= hops.length) {
            safeCloseWebSocket(webSocket);
            return;
        }
        const { host, port } = hops[index];
        const hasNext = index + 1 < hops.length;
        try {
            const tcpSocket = await connectAndWrite(host, port);
            if (!hasNext) {
                tcpSocket.closed.catch(() => { }).finally(() => safeCloseWebSocket(webSocket));
            }
            remoteSocketToWS(tcpSocket, webSocket, responseHeader, hasNext ? () => dialHop(index + 1) : null).catch(() => safeCloseWebSocket(webSocket));
        } catch (error) {
            if (hasNext) {
                await dialHop(index + 1);
            } else {
                safeCloseWebSocket(webSocket);
            }
        }
    }

    await dialHop(0);
}

async function remoteSocketToWS(remoteSocket, webSocket, responseHeader, retry) {
    let header = responseHeader;
    let hasIncomingData = false;
    let tlsFatalFailover = false;

    try {
        await remoteSocket.readable.pipeTo(new WritableStream({
            async write(chunk, controller) {
                if (!hasIncomingData && retry && isTlsFatalAlert(chunk)) {
                    tlsFatalFailover = true;
                    controller.error('tls_fatal_failover');
                    return;
                }
                hasIncomingData = true;
                if (webSocket.readyState !== WS_READY_STATE_OPEN) {
                    controller.error('WebSocket is not open');
                    return;
                }
                if (header) {
                    webSocket.send(await new Blob([header, chunk]).arrayBuffer());
                    header = null;
                } else {
                    webSocket.send(chunk);
                }
            },
            abort() {
                safeCloseTcpSocket(remoteSocket);
            },
        }));
    } catch {
        safeCloseTcpSocket(remoteSocket);
        if (!tlsFatalFailover && !(!hasIncomingData && retry)) {
            safeCloseWebSocket(webSocket);
        }
    }

    if ((!hasIncomingData || tlsFatalFailover) && retry) {
        safeCloseTcpSocket(remoteSocket);
        try { await retry(); } catch { safeCloseWebSocket(webSocket); }
    }
}

function makeReadableWebSocketStream(webSocket, earlyDataHeader) {
    let closed = false;
    return new ReadableStream({
        start(controller) {
            webSocket.addEventListener('message', (event) => {
                if (closed) return;
                try { controller.enqueue(event.data); } catch { closed = true; }
            });
            webSocket.addEventListener('close', () => {
                safeCloseWebSocket(webSocket);
                if (closed) return;
                closed = true;
                try { controller.close(); } catch { }
            });
            webSocket.addEventListener('error', (err) => {
                if (closed) return;
                closed = true;
                try { controller.error(err); } catch { }
            });

            const { earlyData } = base64ToArrayBuffer(earlyDataHeader);
            if (earlyData && !closed) {
                try { controller.enqueue(earlyData); } catch { closed = true; }
            }
        },
        cancel() {
            if (closed) return;
            closed = true;
            safeCloseWebSocket(webSocket);
        },
    });
}

function base64ToArrayBuffer(base64Str) {
    if (!base64Str) return { earlyData: null, error: null };
    try {
        let s = String(base64Str).trim().replace(/-/g, '+').replace(/_/g, '/');
        const pad = s.length % 4;
        if (pad) s += '='.repeat(4 - pad);
        const decoded = atob(s);
        return { earlyData: Uint8Array.from(decoded, (c) => c.charCodeAt(0)).buffer, error: null };
    } catch {
        return { earlyData: null, error: null };
    }
}

function safeCloseTcpSocket(socket) {
    try {
        if (socket) socket.close();
    } catch { }
}

function safeCloseWebSocket(socket) {
    try {
        if (socket.readyState === WS_READY_STATE_OPEN || socket.readyState === WS_READY_STATE_CLOSING) socket.close();
    } catch { }
}

function parseHostPort(input) {
    const match = String(input || '').trim().match(/^(?:\[(?<ipv6>.+?)\]|(?<host>[^:]+))(?::(?<port>\d+))?$/);
    if (!match) return null;
    const { ipv6, host, port } = match.groups;
    const p = port ? Number(port) : 443;
    if (!p || p < 1 || p > 65535) return null;
    return {
        host: ipv6 ? `[${ipv6}]` : host,
        port: p,
    };
}

function toBytes(value) {
    if (value instanceof Uint8Array) return value;
    if (value instanceof ArrayBuffer) return new Uint8Array(value);
    if (ArrayBuffer.isView(value)) return new Uint8Array(value.buffer, value.byteOffset, value.byteLength);
    if (value && typeof value.arrayBuffer === 'function') return value.arrayBuffer().then((b) => new Uint8Array(b));
    return new Uint8Array(0);
}

function concatBytes(...parts) {
    const flat = parts.filter((p) => p && p.byteLength);
    if (!flat.length) return new Uint8Array(0);
    if (flat.length === 1) return flat[0];
    const total = flat.reduce((n, p) => n + p.byteLength, 0);
    const out = new Uint8Array(total);
    let offset = 0;
    for (const part of flat) {
        out.set(part, offset);
        offset += part.byteLength;
    }
    return out;
}

// ---------------------------------------------------------------------------
// Shadowsocks classic AEAD (aes-256-gcm), as Xray-core implements it.
// key = EVP_BytesToKey(password, MD5); per connection subkey = HKDF-SHA1(key, salt, "ss-subkey").
// Every TCP chunk is [2-byte length][16-byte tag] then [payload][16-byte tag], with the
// 12-byte AES-GCM nonce counting up little-endian. The server sends its own salt first.
// ---------------------------------------------------------------------------
const SS_KEY_LEN = 32;
const SS_SALT_LEN = 32;
const SS_CHUNK_MAX = 0x3fff;
const SS_INFO = new TextEncoder().encode(_K_SSK);
const ssKeyCache = new Map();

const MD5_K = Array.from({ length: 64 }, (_, i) => Math.floor(Math.abs(Math.sin(i + 1)) * 0x100000000) >>> 0);
const MD5_S = [7, 12, 17, 22, 5, 9, 14, 20, 4, 11, 16, 23, 6, 10, 15, 21];

function md5(bytes) {
    const len = bytes.length;
    const total = (((len + 8) >> 6) + 1) * 64;
    const padded = new Uint8Array(total);
    padded.set(bytes);
    padded[len] = 0x80;
    const view = new DataView(padded.buffer);
    const bits = len * 8;
    view.setUint32(total - 8, bits >>> 0, true);
    view.setUint32(total - 4, Math.floor(bits / 0x100000000), true);

    let a0 = 0x67452301, b0 = 0xefcdab89, c0 = 0x98badcfe, d0 = 0x10325476;
    const rotl = (x, n) => ((x << n) | (x >>> (32 - n))) >>> 0;
    for (let off = 0; off < total; off += 64) {
        const M = new Array(16);
        for (let i = 0; i < 16; i++) M[i] = view.getUint32(off + i * 4, true);
        let A = a0, B = b0, C = c0, D = d0;
        for (let i = 0; i < 64; i++) {
            let F, g;
            if (i < 16) { F = (B & C) | (~B & D); g = i; }
            else if (i < 32) { F = (D & B) | (~D & C); g = (5 * i + 1) % 16; }
            else if (i < 48) { F = B ^ C ^ D; g = (3 * i + 5) % 16; }
            else { F = C ^ (B | ~D); g = (7 * i) % 16; }
            const s = MD5_S[(i >> 4) * 4 + (i % 4)];
            const tmp = D;
            D = C;
            C = B;
            B = (B + rotl((A + F + MD5_K[i] + M[g]) >>> 0, s)) >>> 0;
            A = tmp;
        }
        a0 = (a0 + A) >>> 0;
        b0 = (b0 + B) >>> 0;
        c0 = (c0 + C) >>> 0;
        d0 = (d0 + D) >>> 0;
    }
    const out = new Uint8Array(16);
    const ov = new DataView(out.buffer);
    ov.setUint32(0, a0, true);
    ov.setUint32(4, b0, true);
    ov.setUint32(8, c0, true);
    ov.setUint32(12, d0, true);
    return out;
}

function ssMasterKey(password) {
    const cached = ssKeyCache.get(password);
    if (cached) return cached;
    const pw = new TextEncoder().encode(password);
    let key = new Uint8Array(0);
    let prev = new Uint8Array(0);
    while (key.length < SS_KEY_LEN) {
        prev = md5(concatBytes(prev, pw));
        key = concatBytes(key, prev);
    }
    const result = key.slice(0, SS_KEY_LEN);
    ssKeyCache.set(password, result);
    return result;
}

async function hmacSha1(keyBytes, data) {
    const key = await crypto.subtle.importKey('raw', keyBytes, { name: 'HMAC', hash: 'SHA-1' }, false, ['sign']);
    return new Uint8Array(await crypto.subtle.sign('HMAC', key, data));
}

async function hkdfSha1(ikm, salt, info, length) {
    const prk = await hmacSha1(salt, ikm);
    const out = new Uint8Array(length);
    let previous = new Uint8Array(0);
    let offset = 0;
    for (let counter = 1; offset < length; counter++) {
        const input = concatBytes(previous, info, new Uint8Array([counter]));
        previous = await hmacSha1(prk, input);
        out.set(previous.slice(0, Math.min(previous.length, length - offset)), offset);
        offset += previous.length;
    }
    return out;
}

function ssNonce(value) {
    const nonce = new Uint8Array(12);
    let n = value;
    for (let i = 0; i < 12; i++) {
        nonce[i] = n & 0xff;
        n = Math.floor(n / 256);
    }
    return nonce;
}

async function ssAesKey(password, salt) {
    const subkey = await hkdfSha1(ssMasterKey(password), salt, SS_INFO, SS_KEY_LEN);
    return crypto.subtle.importKey('raw', subkey, 'AES-GCM', false, ['encrypt', 'decrypt']);
}

function createSsDecryptor(password) {
    let key = null;
    let nonce = 0;
    let buffer = new Uint8Array(0);

    async function push(chunk) {
        buffer = concatBytes(buffer, chunk);
        const parts = [];
        while (true) {
            if (!key) {
                if (buffer.length < SS_SALT_LEN) break;
                const salt = buffer.slice(0, SS_SALT_LEN);
                buffer = buffer.slice(SS_SALT_LEN);
                key = await ssAesKey(password, salt);
            }
            if (buffer.length < 18) break;
            let lengthBytes;
            try {
                lengthBytes = new Uint8Array(await crypto.subtle.decrypt(
                    { name: 'AES-GCM', iv: ssNonce(nonce), tagLength: 128 }, key, buffer.slice(0, 18)
                ));
            } catch {
                throw new Error('e6');
            }
            const length = (lengthBytes[0] << 8) | lengthBytes[1];
            if (length > SS_CHUNK_MAX) throw new Error('e7');
            if (buffer.length < 18 + length + 16) break;
            const payload = new Uint8Array(await crypto.subtle.decrypt(
                { name: 'AES-GCM', iv: ssNonce(nonce + 1), tagLength: 128 },
                key, buffer.slice(18, 18 + length + 16)
            ));
            parts.push(payload);
            nonce += 2;
            buffer = buffer.slice(18 + length + 16);
        }
        return concatBytes(...parts);
    }

    return { push };
}

function createSsEncryptor(password) {
    let key = null;
    let salt = null;
    let nonce = 0;
    let saltSent = false;

    async function push(data) {
        if (!data || !data.byteLength) return new Uint8Array(0);
        if (!key) {
            salt = crypto.getRandomValues(new Uint8Array(SS_SALT_LEN));
            key = await ssAesKey(password, salt);
        }
        const frames = [];
        for (let offset = 0; offset < data.length; offset += SS_CHUNK_MAX) {
            const part = data.slice(offset, offset + SS_CHUNK_MAX);
            const header = new Uint8Array([part.length >> 8, part.length & 0xff]);
            frames.push(new Uint8Array(await crypto.subtle.encrypt(
                { name: 'AES-GCM', iv: ssNonce(nonce), tagLength: 128 }, key, header
            )));
            nonce++;
            frames.push(new Uint8Array(await crypto.subtle.encrypt(
                { name: 'AES-GCM', iv: ssNonce(nonce), tagLength: 128 }, key, part
            )));
            nonce++;
        }
        const body = concatBytes(...frames);
        if (!saltSent) {
            saltSent = true;
            return concatBytes(salt, body);
        }
        return body;
    }

    return { push };
}


// --- MiLi-Swarm Fast-Path 0-RTT Channel (zero external dependencies) ---
const _SW_LABEL = 'mili-swarm-v1';
const _SW_INFO = 'msw1-session';
const _SW_FAST_TAG = 0x11;
const _SW_HEAD_MASK = 64;
const _SW_REPLAY_MAX = 512;
const _swEnc = new TextEncoder();
const _swDec = new TextDecoder();
const _swSeen = new Set();
const _swQueue = [];
const _swMasterCache = new Map();

function _swRecordToken(hex) {
    if (_swSeen.has(hex)) return false;
    _swSeen.add(hex);
    _swQueue.push(hex);
    if (_swQueue.length > _SW_REPLAY_MAX) {
        const old = _swQueue.shift();
        if (old) _swSeen.delete(old);
    }
    return true;
}

function _swConcat(...arrs) {
    let n = 0;
    for (const a of arrs) n += a.length;
    const out = new Uint8Array(n);
    let off = 0;
    for (const a of arrs) {
        out.set(a, off);
        off += a.length;
    }
    return out;
}

function _swU64BE(v) {
    const b = new Uint8Array(8);
    new DataView(b.buffer).setBigUint64(0, BigInt(v), false);
    return b;
}

function _swSafeEq(a, b) {
    if (a.length !== b.length) return false;
    let d = 0;
    for (let i = 0; i < a.length; i++) d |= a[i] ^ b[i];
    return d === 0;
}

function _swB64UrlDecode(str) {
    if (!str || !/^[A-Za-z0-9_-]+$/.test(str)) return null;
    const pad = (4 - (str.length % 4)) % 4;
    const b64 = str.replace(/-/g, '+').replace(/_/g, '/') + '='.repeat(pad);
    try {
        const bin = atob(b64);
        const out = new Uint8Array(bin.length);
        for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
        return out;
    } catch {
        return null;
    }
}

function _swParseUuid(str) {
    const c = String(str || '').replace(/-/g, '').trim();
    if (!/^[0-9a-fA-F]{32}$/.test(c)) return null;
    const out = new Uint8Array(16);
    for (let i = 0; i < 16; i++) out[i] = parseInt(c.slice(i * 2, i * 2 + 2), 16);
    return out;
}

async function _swMasterForUuid(uuid) {
    const k = String(uuid || '').toLowerCase();
    const hit = _swMasterCache.get(k);
    if (hit) return hit;
    const raw = _swParseUuid(k);
    if (!raw) return null;
    const digest = await crypto.subtle.digest('SHA-256', _swConcat(raw, _swEnc.encode(_SW_LABEL)));
    const ms = new Uint8Array(digest);
    if (_swMasterCache.size > 64) _swMasterCache.clear();
    _swMasterCache.set(k, ms);
    return ms;
}

async function _swDeriveKeys(ms, nonce, w) {
    const salt = _swConcat(nonce, _swU64BE(w));
    const bk = await crypto.subtle.importKey('raw', ms, 'HKDF', false, ['deriveBits']);
    const bits = await crypto.subtle.deriveBits(
        { name: 'HKDF', hash: 'SHA-256', salt, info: _swEnc.encode(_SW_INFO) },
        bk,
        96 * 8
    );
    const km = new Uint8Array(bits);
    return {
        authKey: km.slice(0, 32),
        c2sKey: km.slice(32, 48),
        c2sIV: km.slice(48, 64),
        s2cKey: km.slice(64, 80),
        s2cIV: km.slice(80, 96),
    };
}

async function _swHmac16(keyBytes, data) {
    const key = await crypto.subtle.importKey('raw', keyBytes, { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
    const sig = await crypto.subtle.sign('HMAC', key, data);
    return new Uint8Array(sig).slice(0, 16);
}

function _swAddCounterBE(counter, blocks) {
    let carry = blocks;
    for (let i = 15; i >= 0 && carry > 0; i--) {
        const sum = counter[i] + (carry & 0xff);
        counter[i] = sum & 0xff;
        carry = (carry >>> 8) + (sum >>> 8);
    }
}

class _SwCtrMask {
    constructor(keyBytes, iv) {
        this.keyBytes = keyBytes;
        this.counter = new Uint8Array(iv);
        this.cryptoKey = null;
        this.buf = new Uint8Array(0);
        this.pos = 0;
    }
    async _refill(minBytes) {
        if (!this.cryptoKey) {
            this.cryptoKey = await crypto.subtle.importKey('raw', this.keyBytes, 'AES-CTR', false, ['encrypt']);
        }
        const size = Math.max(65536, Math.ceil(minBytes / 16) * 16);
        const enc = await crypto.subtle.encrypt(
            { name: 'AES-CTR', counter: new Uint8Array(this.counter), length: 128 },
            this.cryptoKey,
            new Uint8Array(size)
        );
        _swAddCounterBE(this.counter, size / 16);
        this.buf = new Uint8Array(enc);
        this.pos = 0;
    }
    async xorInPlace(target, offset = 0, len = target.length - offset) {
        let rem = len;
        let idx = offset;
        while (rem > 0) {
            if (this.buf.length - this.pos === 0) await this._refill(rem);
            const take = Math.min(rem, this.buf.length - this.pos);
            for (let i = 0; i < take; i++) target[idx + i] ^= this.buf[this.pos + i];
            this.pos += take;
            idx += take;
            rem -= take;
        }
    }
}

function _swHeadMasker(mask) {
    let rem = _SW_HEAD_MASK;
    return async (chunk) => {
        if (rem <= 0 || chunk.length === 0) return chunk;
        const n = Math.min(rem, chunk.length);
        const out = new Uint8Array(chunk);
        await mask.xorInPlace(out, 0, n);
        rem -= n;
        return out;
    };
}

function _swDecodeBody(body) {
    if (body.length < 7) return null;
    const routeHint = body[0];
    const atyp = body[1];
    let off = 2;
    let host = '';
    if (atyp === 1) {
        if (body.length < off + 7) return null;
        host = `${body[off]}.${body[off + 1]}.${body[off + 2]}.${body[off + 3]}`;
        off += 4;
    } else if (atyp === 2) {
        const len = body[off++];
        if (body.length < off + len + 3) return null;
        host = _swDec.decode(body.subarray(off, off + len));
        off += len;
    } else if (atyp === 3) {
        if (body.length < off + 19) return null;
        const parts = [];
        const view = new DataView(body.buffer, body.byteOffset + off, 16);
        for (let i = 0; i < 8; i++) parts.push(view.getUint16(i * 2, false).toString(16));
        host = `[${parts.join(':')}]`;
        off += 16;
    } else {
        return null;
    }
    const port = (body[off] << 8) | body[off + 1];
    off += 2;
    const hintLen = body[off++];
    if (body.length < off + hintLen) return null;
    const hint = hintLen > 0 ? _swDec.decode(body.subarray(off, off + hintLen)) : '';
    off += hintLen;
    return { routeHint, host, port, hint, initData: body.slice(off) };
}

function _swParseEp(raw) {
    const t = String(raw || '').trim();
    if (!t) return null;
    if (t.startsWith('[')) {
        const end = t.indexOf(']');
        if (end === -1) return null;
        const host = t.slice(1, end);
        const rest = t.slice(end + 1);
        const port = rest.startsWith(':') ? parseInt(rest.slice(1), 10) : 443;
        return host ? { host, port: port > 0 && port <= 65535 ? port : 443 } : null;
    }
    const idx = t.lastIndexOf(':');
    if (idx > 0 && t.indexOf(':') === idx) {
        const host = t.slice(0, idx).trim();
        const port = parseInt(t.slice(idx + 1), 10);
        return host ? { host, port: port > 0 && port <= 65535 ? port : 443 } : null;
    }
    return { host: t, port: 443 };
}

async function tryHandleSwarmChannel(request, settings, ctx) {
    const earlyHdr = request.headers.get(_K_WSP);
    if (!earlyHdr) return null;
    const rawPacket = _swB64UrlDecode(earlyHdr.trim());
    if (!rawPacket || rawPacket.length < 39) return null;

    const ms = await _swMasterForUuid(settings.id);
    if (!ms) return null;

    const nonce = rawPacket.slice(0, 16);
    const authTag = rawPacket.slice(16, 32);
    const wNow = Math.floor(Date.now() / 1000 / 30);

    let auth = null;
    for (const w of [wNow, wNow - 1, wNow + 1]) {
        if (w < 0) continue;
        const keys = await _swDeriveKeys(ms, nonce, w);
        const macIn = _swConcat(nonce, _swU64BE(w), new Uint8Array([_SW_FAST_TAG]));
        const expected = await _swHmac16(keys.authKey, macIn);
        if (_swSafeEq(authTag, expected)) {
            const c2sMask = new _SwCtrMask(keys.c2sKey, keys.c2sIV);
            const s2cMask = new _SwCtrMask(keys.s2cKey, keys.s2cIV);
            const body = rawPacket.slice(32);
            await c2sMask.xorInPlace(body, 0, body.length);
            const spec = _swDecodeBody(body);
            if (!spec) return null;
            const ackTag = await _swHmac16(keys.authKey, _swConcat(_swEnc.encode('ack11'), nonce));
            auth = { nonce, c2sMask, s2cMask, ackTag, spec };
            break;
        }
    }
    if (!auth) return null;

    const nonceHex = Array.from(auth.nonce, (b) => b.toString(16).padStart(2, '0')).join('');
    if (!_swRecordToken(nonceHex)) return new Response('OK', { status: 200 });

    const pair = new WebSocketPair();
    const [clientSide, serverSide] = Object.values(pair);
    serverSide.accept();

    const runPipe = async () => {
        const { spec, c2sMask, s2cMask, ackTag } = auth;
        const maskIn = _swHeadMasker(c2sMask);
        const maskOut = _swHeadMasker(s2cMask);

        const explicitRelays = [];
        const defaultFallbacks = [];
        const pushInto = (target, raw) => {
            if (!raw) return;
            for (const part of String(raw).split(',')) {
                const cleaned = String(part).split('#')[0].trim();
                if (!cleaned || /^mesh:/i.test(cleaned)) continue;
                const ep = _swParseEp(cleaned);
                if (ep && !target.some((x) => x.host === ep.host && x.port === ep.port)) {
                    target.push(ep);
                }
            }
        };
        pushInto(explicitRelays, spec.hint);
        if (Array.isArray(settings.pips)) {
            for (const p of settings.pips) pushInto(explicitRelays, p);
        }
        if (settings.fallbackIps !== false) {
            for (const p of DEFAULT_PROXY_IPS) pushInto(defaultFallbacks, p);
        }
        const fbList = [...explicitRelays, ...defaultFallbacks];

        let closed = false;
        let remote = null;
        let wsCtrl = null;
        const cleanup = () => {
            if (closed) return;
            closed = true;
            try { wsCtrl?.close(); } catch {}
            try { remote?.close?.().catch(() => {}); } catch {}
            try { serverSide.close(1000); } catch {}
        };

        const wsReadable = new ReadableStream({
            start(controller) {
                wsCtrl = controller;
                serverSide.addEventListener('message', (ev) => {
                    if (closed || typeof ev.data === 'string') return;
                    const raw = ev.data instanceof ArrayBuffer
                        ? new Uint8Array(ev.data)
                        : new Uint8Array(ev.data.buffer || ev.data);
                    if (raw.length > 0) {
                        try { controller.enqueue(raw); } catch {}
                    }
                });
                serverSide.addEventListener('close', () => {
                    try { controller.close(); } catch {}
                    cleanup();
                });
                serverSide.addEventListener('error', () => {
                    try { controller.close(); } catch {}
                    cleanup();
                });
            },
            cancel() { cleanup(); },
        });

        const tryDial = async (host, port, timeoutMs = 4500) => {
            const s = dialTcp(host, port);
            let timer = null;
            try {
                await Promise.race([
                    s.opened,
                    new Promise((_, reject) => {
                        timer = setTimeout(() => reject(new Error('dial_timeout')), timeoutMs);
                    }),
                ]);
                return s;
            } catch (e) {
                try { s.close?.().catch(() => {}); } catch {}
                throw e;
            } finally {
                if (timer !== null) clearTimeout(timer);
            }
        };

        try {
            const isSwarmIp = /^\d{1,3}(\.\d{1,3}){3}$/.test(spec.host) || spec.host.includes(':');
            const preferRelay = fbList.length > 0 && spec.routeHint !== 1 && !isSwarmIp && (spec.routeHint === 2 || isCfProxiedHost(spec.host));
            if (preferRelay && spec.routeHint !== 1) {
                let lastErr = null;
                for (const fb of fbList) {
                    try {
                        remote = await tryDial(fb.host, fb.port, 2500);
                        lastErr = null;
                        break;
                    } catch (e) { lastErr = e; }
                }
                if (lastErr) remote = await tryDial(spec.host, spec.port);
            } else {
                try {
                    remote = await tryDial(spec.host, spec.port);
                } catch {
                    if (spec.routeHint === 1 || fbList.length === 0) throw new Error('dial_failed');
                    let lastErr = null;
                    for (const fb of fbList) {
                        try {
                            remote = await tryDial(fb.host, fb.port, 2500);
                            lastErr = null;
                            break;
                        } catch (e) { lastErr = e; }
                    }
                    if (lastErr) throw lastErr;
                }
            }
        } catch {
            cleanup();
            return;
        }

        if (closed) {
            try { remote.close?.().catch(() => {}); } catch {}
            return;
        }

        try { serverSide.send(ackTag); } catch { cleanup(); return; }

        if (spec.initData.length > 0) {
            try {
                const w = remote.writable.getWriter();
                await w.write(spec.initData);
                w.releaseLock();
            } catch { cleanup(); return; }
        }

        const maskTransform = new TransformStream({
            async transform(chunk, controller) {
                controller.enqueue(await maskIn(chunk));
            },
        });

        const up = wsReadable.pipeThrough(maskTransform).pipeTo(remote.writable).catch(() => {});
        const down = remote.readable.pipeTo(new WritableStream({
            async write(chunk) {
                if (closed || !chunk || chunk.length === 0) return;
                serverSide.send(await maskOut(chunk));
            },
            close() { cleanup(); },
            abort() { cleanup(); },
        })).catch(() => {});

        await Promise.allSettled([up, down]);
        cleanup();
    };

    const p = runPipe();
    if (ctx && typeof ctx.waitUntil === 'function') ctx.waitUntil(p);
    return new Response(null, { status: 101, webSocket: clientSide });
}
