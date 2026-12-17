import test from 'node:test';
import assert from 'node:assert/strict';

import { roleMayUse, surfaceOf, isPublicPath } from '../src/server/permissions.js';

test('a resident reaches their own portal and nothing else', () => {
  // OWNER 17 Dec: "guard ho yaa resident yaa admin sb access kr rahe hai hr features" - the
  // treasury, the staff roster, the SQL export and the site console were open to every token.
  assert.equal(roleMayUse('resident', '/api/invoices', 'GET'), true);
  assert.equal(roleMayUse('resident', '/api/invoices/pay', 'POST'), true);
  assert.equal(roleMayUse('resident', '/api/notices', 'GET'), true);
  assert.equal(roleMayUse('resident', '/api/complaints', 'POST'), true);
  assert.equal(roleMayUse('resident', '/api/society-panel/stats', 'GET'), false);
  assert.equal(roleMayUse('resident', '/api/society-panel/staff', 'GET'), false);
  assert.equal(roleMayUse('resident', '/api/sql/query', 'POST'), false);
  assert.equal(roleMayUse('resident', '/api/export-sql', 'GET'), false);
  assert.equal(roleMayUse('resident', '/api/guard/scan', 'POST'), false);
  assert.equal(roleMayUse('resident', '/api/drone/dispatch', 'POST'), false);
  assert.equal(roleMayUse('resident', '/api/water/pumps/toggle', 'POST'), false);
  assert.equal(roleMayUse('resident', '/api/iot/devices', 'GET'), false);
  assert.equal(roleMayUse('resident', '/api/vps/system-metrics', 'GET'), false);
});

test('a guard holds the gate and never the treasury or the hardware', () => {
  assert.equal(roleMayUse('guard', '/api/guard/scan', 'POST'), true);
  assert.equal(roleMayUse('guard', '/api/guard/duty-status', 'GET'), true);
  assert.equal(roleMayUse('guard', '/api/visitors', 'POST'), true);
  assert.equal(roleMayUse('guard', '/api/visitor-invites/verify-otp', 'POST'), true);
  assert.equal(roleMayUse('guard', '/api/deliveries', 'PUT'), true);
  assert.equal(roleMayUse('guard', '/api/security/alerts', 'POST'), true);
  assert.equal(roleMayUse('guard', '/api/cctv/cameras', 'GET'), true);
  assert.equal(roleMayUse('guard', '/api/invoices', 'GET'), false);
  assert.equal(roleMayUse('guard', '/api/invoices/pay', 'POST'), false);
  assert.equal(roleMayUse('guard', '/api/society-panel/stats', 'GET'), false);
  assert.equal(roleMayUse('guard', '/api/water/pumps/toggle', 'POST'), false);
  assert.equal(roleMayUse('guard', '/api/drone/dispatch', 'POST'), false);
  assert.equal(roleMayUse('guard', '/api/sql/tables', 'GET'), false);
});

test('the admin keeps everything, and the login endpoints stay public', () => {
  assert.equal(roleMayUse('admin', '/api/sql/query', 'POST'), true);
  assert.equal(roleMayUse('admin', '/api/water/pumps/toggle', 'POST'), true);
  assert.equal(roleMayUse('admin', '/api/society-panel/staff', 'GET'), true);
  for (const p of ['/api/health', '/api/ping', '/api/colonies/unlock', '/api/colonies/lookup', '/api/auth/login']) {
    assert.equal(isPublicPath(p), true, p);
  }
});

test('surfaces are read the way the routes are mounted', () => {
  assert.equal(surfaceOf('/api/society-panel/stats'), 'society-panel');
  assert.equal(surfaceOf('/api/security/alerts'), 'security/alerts');
  assert.equal(surfaceOf('/api/guard/scan'), 'guard');
  assert.equal(surfaceOf('/api/visitors/admit'), 'visitors');
});
