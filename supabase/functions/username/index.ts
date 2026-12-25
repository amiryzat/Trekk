// Signing up and logging in with a username. Supabase itself only knows emails, and nobody may look up someone's
// email from their username, so that step happens here. Answers with the same session as Supabase's own login.
// The secret key is put here by Supabase. It is never in this repository or in an app.
const url = Deno.env.get("SUPABASE_URL")!;
const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
// Nobody can own an address that ends in .invalid, so no Google login can ever match one.
const noEmail = "username.trekk.invalid";

const reply = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json", "Cache-Control": "no-store" } });
// 400 and not 429: the apps read 429 as "can't reach the server".
const no = (error_code: string) => reply(400, { error_code });

const ask = (method: string, path: string, body?: unknown) =>
  fetch(`${url}/${path}`, {
    method,
    headers: { apikey: key, Authorization: `Bearer ${key}`, "Content-Type": "application/json" },
    body: body === undefined ? undefined : JSON.stringify(body),
  });

async function json(answer: Response) {
  if (!answer.ok) throw new Error(`status ${answer.status}`);
  return await answer.json();
}

/** The apps say "wait 15 minutes". */
const mayTry = async (tries: Record<string, number>): Promise<boolean> =>
  await json(await ask("POST", "rest/v1/rpc/trekk_attempt", { keys: Object.keys(tries), limits: Object.values(tries), minutes: 15 }));

/** Only called with a-z 0-9 _ . */
const owner = async (name: string): Promise<string | undefined> =>
  (await json(await ask("GET", `rest/v1/usernames?select=user_id&key=eq.${name.toLowerCase()}`)))[0]?.user_id;

/** The auth server's own answer, unless it is in trouble. */
async function session(email: string, password: string) {
  const answer = await ask("POST", "auth/v1/token?grant_type=password", { email, password });
  if (answer.ok) return reply(200, await answer.json());
  if (answer.status >= 500 || answer.status === 429) return reply(503, {});
  await answer.body?.cancel();
  return no("invalid_credentials");
}

async function logIn(username: string, password: string, ip: string) {
  const name = username.toLowerCase();
  if (!await mayTry({ [`login ${name} ${ip}`]: 10, [`login ${name}`]: 50, [`login ${ip}`]: 60 })) return no("too_many_tries");
  const id = await owner(name);
  if (!id) return no("invalid_credentials");
  const user = await json(await ask("GET", `auth/v1/admin/users/${id}`));
  return await session(user.email, password);
}

async function signUp(username: string, password: string, ip: string) {
  if (password.length < 15 || new TextEncoder().encode(password).length > 72) return no("weak_password");
  // Trying names that are taken doesn't use up the few accounts someone can make.
  if (!await mayTry({ [`name ${ip}`]: 40 })) return no("too_many_tries");
  if (await owner(username)) return no("username_taken");
  if (!await mayTry({ [`signup ${ip}`]: 10 })) return no("too_many_tries");
  const email = `${crypto.randomUUID()}@${noEmail}`;
  const made = await ask("POST", "auth/v1/admin/users",
    { email, password, email_confirm: true, user_metadata: { has_password: true } });
  if (made.status === 422 || made.status === 400) return no((await made.json()).error_code ?? "weak_password");
  const user = await json(made);
  // The database decides who has the name, also when two people ask at the same moment.
  const claimed = await ask("POST", "rest/v1/usernames", { user_id: user.id, username });
  if (!claimed.ok) {
    await ask("DELETE", `auth/v1/admin/users/${user.id}`);
    if (claimed.status === 409) return no("username_taken");
    throw new Error(`claim ${claimed.status}`);
  }
  return await session(email, password);
}

Deno.serve(async (request) => {
  if (request.method !== "POST") return reply(405, {});
  let body: Record<string, unknown>;
  try { body = await request.json(); } catch { return reply(400, {}); }
  const { action, username, password } = body ?? {};
  if (typeof username !== "string" || typeof password !== "string" || password.length > 200) return reply(400, {});
  const isName = /^[A-Za-z0-9_.]{3,20}$/.test(username);
  const ip = request.headers.get("cf-connecting-ip") ?? request.headers.get("x-forwarded-for")?.split(",")[0].trim() ?? "";
  try {
    if (action === "login") return isName ? await logIn(username, password, ip) : no("invalid_credentials");
    if (action === "signup") return isName ? await signUp(username, password, ip) : no("username_invalid");
    return reply(400, {});
  } catch (error) {
    console.error(action, error instanceof Error ? error.message : "failed");  // never the name or the password
    return reply(503, {});
  }
});
