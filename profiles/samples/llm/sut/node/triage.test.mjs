// msw stubs the Messages API for the Node SDK. The client points at a host
// under .invalid, which never resolves, so a request that msw misses fails
// to connect instead of reaching a provider. A dead port like 9 won't do,
// because Node's fetch refuses it before msw sees the request.
import assert from 'node:assert/strict';
import { after, afterEach, before, test } from 'node:test';

import Anthropic from '@anthropic-ai/sdk';
import { http, HttpResponse } from 'msw/http';
import { setupServer } from 'msw/node';

import { TriageError, triage } from './triage.mjs';

const BASE = 'http://model.invalid';

function messageBody(text) {
  return {
    id: 'msg_fake_1',
    type: 'message',
    role: 'assistant',
    model: 'fake',
    content: [{ type: 'text', text }],
    stop_reason: 'end_turn',
    stop_sequence: null,
    usage: { input_tokens: 10, output_tokens: 10 },
  };
}

const seen = [];
const server = setupServer();

before(() => server.listen({ onUnhandledFrame: 'error' }));
afterEach(() => {
  server.resetHandlers();
  seen.length = 0;
});
after(() => server.close());

function client() {
  return new Anthropic({ apiKey: 'test-key', baseURL: BASE, maxRetries: 0 });
}

test('a stubbed reply comes back as labels', async () => {
  server.use(
    http.post(`${BASE}/v1/messages`, async ({ request }) => {
      seen.push(await request.json());
      return HttpResponse.json(messageBody('```json\n{"category": "Billing", "urgency": "HIGH"}\n```'));
    }),
  );
  const labels = await triage('I was charged twice!', client());
  assert.deepEqual(labels, { category: 'billing', urgency: 'high' });
  assert.equal(seen.length, 1);
  assert.match(seen[0].messages[0].content, /charged twice/);
});

test('a provider error becomes a TriageError', async () => {
  server.use(
    http.post(`${BASE}/v1/messages`, () =>
      HttpResponse.json({ type: 'error', error: { type: 'overloaded_error', message: 'fake' } }, { status: 529 }),
    ),
  );
  await assert.rejects(triage('I was charged twice!', client()), (err) => {
    assert.ok(err instanceof TriageError);
    // The status proves the handler answered, not a failed connection.
    assert.equal(err.cause.status, 529);
    return true;
  });
});

test('an unmatched request reaches the SUT as a connection error', async () => {
  // No handler for this path, so onUnhandledFrame: 'error' rejects it.
  server.use(http.post(`${BASE}/v1/other`, () => HttpResponse.json({})));
  await assert.rejects(triage('I was charged twice!', client()), (err) => {
    assert.ok(err instanceof TriageError);
    assert.ok(err.cause instanceof Anthropic.APIConnectionError);
    // msw's refusal sits at the bottom of the cause chain.
    let cause = err;
    while (cause.cause) cause = cause.cause;
    assert.match(cause.message, /\[MSW\]/);
    return true;
  });
});
