// Signing up, and logging in with a username or an email. Supabase itself only knows emails, and nobody may look up
// someone's email from their username, so that step happens here. Answers with the same session as Supabase's own login.
//   login  {username, password}          `username` can also be an email.
//   signup {username, password, email?}  Older apps send no email.
//   email  {email}                       {"free": true or false}, before a code goes out to make an account with it.
//   reset  {email}                       {}, or why a reset email can't reach that address. The apps then ask Supabase for it.
// With "google": true beside "free": false or a refused login, the account signs in with Google and has no password yet.
// An email typed here isn't proven, so it is only kept in `usernames.email` and never becomes the login's own address:
// Supabase would open that login for whoever really owns the address and comes with Google, next to its maker.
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

/** Whose typed address this is. */
const ownerOfEmail = async (email: string): Promise<string | undefined> =>
  (await json(await ask("GET", `rest/v1/usernames?select=user_id&email_key=eq.${encodeURIComponent(email.toLowerCase())}`)))[0]?.user_id;

const isTaken = async (email: string): Promise<boolean> =>
  await json(await ask("POST", "rest/v1/rpc/trekk_email_taken", { address: email }));

const isGoogleOnly = async (email: string): Promise<boolean> =>
  await json(await ask("POST", "rest/v1/rpc/trekk_google_only", { address: email }));

const isEmail = (text: string) => text.length <= 254 && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(text) && !text.toLowerCase().endsWith(noEmail);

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
  const isAddress = name.includes("@");
  if (isAddress) {
    // A proven address comes first, whoever else typed it.
    const answer = await session(name, password);
    if (answer.status !== 400) return answer;
  }
  let address = isAddress ? name : undefined;
  const id = isAddress ? await ownerOfEmail(name) : await owner(name);
  if (id) {
    const user = await json(await ask("GET", `auth/v1/admin/users/${id}`));
    const answer = await session(user.email, password);
    if (answer.status !== 400) return answer;
    address ??= user.email;
  }
  // Any password is wrong for an account that never had one, and only this tells its owner why.
  const google = address !== undefined && await isGoogleOnly(address);
  return reply(400, { error_code: "invalid_credentials", ...(google && { google }) });
}

async function signUp(username: string, password: string, typed: string | undefined, ip: string) {
  if (password.length < 8 || new TextEncoder().encode(password).length > 72) return no("weak_password");
  // Trying names that are taken doesn't use up the few accounts someone can make.
  if (!await mayTry({ [`name ${ip}`]: 40 })) return no("too_many_tries");
  if (await owner(username)) return no("username_taken");
  if (typed && await isTaken(typed)) return no("email_exists");
  if (!await mayTry({ [`signup ${ip}`]: 10 })) return no("too_many_tries");
  const email = `${crypto.randomUUID()}@${noEmail}`;
  const made = await ask("POST", "auth/v1/admin/users",
    { email, password, email_confirm: true, user_metadata: { has_password: true, ...(typed && { typed_email: typed }) } });
  if (made.status === 422 || made.status === 400) return no((await made.json()).error_code ?? "weak_password");
  const user = await json(made);
  // The database decides who has the name and the address, also when two people ask at the same moment.
  const claimed = await ask("POST", "rest/v1/usernames", { user_id: user.id, username, ...(typed && { email: typed }) });
  if (!claimed.ok) {
    await ask("DELETE", `auth/v1/admin/users/${user.id}`);
    if (claimed.status === 409) return no(await owner(username) ? "username_taken" : "email_exists");
    throw new Error(`claim ${claimed.status}`);
  }
  return await session(email, password);
}

async function checkEmail(email: string, ip: string) {
  if (!await mayTry({ [`email ${ip}`]: 20 })) return no("too_many_tries");
  if (!await isTaken(email)) return reply(200, { free: true });
  return reply(200, { free: false, google: await isGoogleOnly(email) });
}

async function checkReset(email: string, ip: string) {
  if (!await mayTry({ [`email ${ip}`]: 20 })) return no("too_many_tries");
  const answer = await json(await ask("POST", "rest/v1/rpc/trekk_can_reset", { address: email }));
  return answer === "yes" ? reply(200, {}) : no(answer === "unverified" ? "reset_unverified" : "reset_unknown");
}

Deno.serve(async (request) => {
  if (request.method !== "POST") return reply(405, {});
  let body: Record<string, unknown>;
  try { body = await request.json(); } catch { return reply(400, {}); }
  const { action, username, password } = body ?? {};
  const email = typeof body?.email === "string" ? body.email.trim() : undefined;
  const ip = request.headers.get("cf-connecting-ip") ?? request.headers.get("x-forwarded-for")?.split(",")[0].trim() ?? "";
  if (email !== undefined && !isEmail(email)) return no("email_address_invalid");
  if ((action === "email" || action === "reset") && email) {
    try { return await (action === "email" ? checkEmail : checkReset)(email, ip); } catch (error) {
      console.error(action, error instanceof Error ? error.message : "failed");
      return reply(503, {});
    }
  }
  if (typeof username !== "string" || typeof password !== "string" || password.length > 200) return reply(400, {});
  const isName = /^[A-Za-z0-9_.]{3,20}$/.test(username);
  try {
    if (action === "login") return isName || isEmail(username) ? await logIn(username, password, ip) : no("invalid_credentials");
    if (action === "signup") return isName ? await signUp(username, password, email, ip) : no("username_invalid");
    return reply(400, {});
  } catch (error) {
    console.error(action, error instanceof Error ? error.message : "failed");  // never a name, an address or a password
    return reply(503, {});
  }
});
