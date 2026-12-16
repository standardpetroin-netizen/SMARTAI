/**
 * Cloudflare Workers entry point for SmartAI Society.
 *
 * The Express application in server.ts runs unchanged on the Workers Node.js
 * HTTP server runtime. This file only injects what an edge runtime cannot read
 * from disk: the sql.js WebAssembly engine, the seed database and a KV-backed
 * persistence store.
 */
import { httpServerHandler } from 'cloudflare:node';
import SQLJS_WASM_MODULE from './sql-wasm.wasm';
import { SEED_SQLITE_BASE64 } from './seed-db';

const runtime = globalThis as unknown as {
  __SQLJS_WASM_BINARY__?: Uint8Array;
  __SQLJS_CONFIG__?: Record<string, unknown>;
  __SMARTAI_SEED__?: Uint8Array;
  __SMARTAI_STORE__?: {
    load(): Promise<Uint8Array | null>;
    save(bytes: Uint8Array): Promise<void>;
  };
};

// sql.js is an Emscripten build that reads self.location.href while detecting
// its environment. A Worker has no location object, so provide a placeholder;
// the wasm binary is injected below, so nothing is ever fetched from it.
const globalScope = globalThis as unknown as {
  self?: { location?: { href?: string } };
  location?: { href?: string };
};
if (typeof globalScope.self === 'undefined') {
  globalScope.self = globalThis as unknown as { location?: { href?: string } };
}
if (!globalScope.self.location) {
  globalScope.self.location = { href: 'https://smartai-society.invalid/sql-wasm.js' };
}

function base64ToBytes(base64: string): Uint8Array {
  const binary = atob(base64);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i += 1) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes;
}

// Injected before server.ts is imported, so the first request can boot the DB.
// Workers disallow compiling WebAssembly at runtime, so the engine is shipped as
// a precompiled module that sql.js instantiates through this hook.
runtime.__SQLJS_CONFIG__ = {
  instantiateWasm(
    imports: WebAssembly.Imports,
    receiveInstance: (instance: WebAssembly.Instance, module: WebAssembly.Module) => void
  ) {
    WebAssembly.instantiate(SQLJS_WASM_MODULE, imports).then((instance) => {
      receiveInstance(instance, SQLJS_WASM_MODULE);
    });
    return {};
  },
};
runtime.__SMARTAI_SEED__ = base64ToBytes(SEED_SQLITE_BASE64);

interface KvNamespaceLike {
  get(key: string, type: 'arrayBuffer'): Promise<ArrayBuffer | null>;
  put(key: string, value: ArrayBuffer | Uint8Array): Promise<void>;
}

const DB_KEY = 'smartaisociety.sqlite';

function installStore(env: { DB_KV?: KvNamespaceLike } | undefined, ctx: { waitUntil(p: Promise<unknown>): void } | undefined) {
  const kv = env?.DB_KV;
  if (!kv) {
    runtime.__SMARTAI_STORE__ = undefined;
    return;
  }
  runtime.__SMARTAI_STORE__ = {
    async load() {
      const buffer = await kv.get(DB_KEY, 'arrayBuffer');
      return buffer ? new Uint8Array(buffer) : null;
    },
    async save(bytes: Uint8Array) {
      const copy = bytes.slice();
      const write = kv.put(DB_KEY, copy);
      if (ctx?.waitUntil) {
        ctx.waitUntil(write);
        return;
      }
      await write;
    },
  };
}

// Side-effect import: starts the Express app on process.env.PORT.
await import('../server.ts');

const handler = httpServerHandler({ port: Number(process.env.PORT || 8080) });

export default {
  fetch(request: Request, env: Record<string, unknown>, ctx: unknown) {
    installStore(env as { DB_KV?: KvNamespaceLike }, ctx as { waitUntil(p: Promise<unknown>): void });
    return handler.fetch(request, env, ctx);
  },
};
