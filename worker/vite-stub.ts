/**
 * The Express app only imports Vite for the local dev middleware branch.
 * A Worker never serves that branch, so it is replaced by this stub to keep
 * the edge bundle free of Vite's Node-only build tooling.
 */
export function createServer(): never {
  throw new Error('Vite dev middleware is not available in the edge runtime.');
}

export default { createServer };
