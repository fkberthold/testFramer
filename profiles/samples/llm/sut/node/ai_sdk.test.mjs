// The AI SDK's mock model stands in for a provider above HTTP. The SUT's
// parser still checks what it returns.
import assert from 'node:assert/strict';
import { test } from 'node:test';

import { generateText } from 'ai';
import { MockLanguageModelV4 } from 'ai/test';

import { parseReply } from './triage.mjs';

function result(text) {
  return {
    content: [{ type: 'text', text }],
    finishReason: { unified: 'stop', raw: undefined },
    usage: {
      inputTokens: { total: 10, noCache: 10, cacheRead: undefined, cacheWrite: undefined },
      outputTokens: { total: 10, text: 10, reasoning: undefined },
    },
    warnings: [],
  };
}

test('the mock model reply goes through the parser', async () => {
  const model = new MockLanguageModelV4({
    doGenerate: result('Sure.\n{"category": "Billing", "urgency": "HIGH"}'),
  });
  const { text } = await generateText({ model, prompt: 'I was charged twice!' });
  assert.deepEqual(parseReply(text), { category: 'billing', urgency: 'high' });
  assert.equal(model.doGenerateCalls.length, 1);
});
