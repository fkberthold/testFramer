// The Node twin of triage.core: ask a model to label a support message.
// It reads ANTHROPIC_BASE_URL and ANTHROPIC_API_KEY unless the caller passes
// a client.
import Anthropic from '@anthropic-ai/sdk';

export const CATEGORIES = new Set(['billing', 'bug', 'account', 'other']);
export const URGENCIES = new Set(['low', 'high']);

const PROMPT =
  'Classify this support message. Reply with JSON only, like ' +
  '{"category": "billing", "urgency": "low"}. ' +
  'category is one of billing, bug, account, other. urgency is low or high.\n\n' +
  'Message: ';

export class TriageError extends Error {}

export function parseReply(text) {
  const match = text.match(/\{[\s\S]*\}/);
  if (!match) throw new TriageError(`no JSON object in reply: ${text}`);
  let data;
  try {
    data = JSON.parse(match[0]);
  } catch (err) {
    throw new TriageError(`bad JSON in reply: ${err.message}`);
  }
  const category = String(data.category ?? '').trim().toLowerCase();
  const urgency = String(data.urgency ?? '').trim().toLowerCase();
  if (!CATEGORIES.has(category) || !URGENCIES.has(urgency)) {
    throw new TriageError(`labels outside the allowed set: ${match[0]}`);
  }
  return { category, urgency };
}

export async function triage(message, client = new Anthropic()) {
  let response;
  try {
    response = await client.messages.create({
      model: process.env.TRIAGE_MODEL ?? 'claude-opus-5-5',
      max_tokens: 256,
      messages: [{ role: 'user', content: PROMPT + message }],
    });
  } catch (err) {
    if (err instanceof Anthropic.APIError) {
      throw new TriageError(`model call failed: ${err.message}`, { cause: err });
    }
    throw err;
  }
  const text = response.content
    .filter((block) => block.type === 'text')
    .map((block) => block.text)
    .join('');
  return parseReply(text);
}
