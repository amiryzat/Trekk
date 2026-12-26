// Changes to a login that Supabase's own calls can't make. The user id never changes, so no data moves.
//   adopt_email {proof}  An account without an address gets a real one. Supabase would also send a code to the old,
//                        invented address, which nobody can read. The app instead logs in to the new address with a code;
//                        that login's token is the proof, and the login itself is removed.
//   adopt_google         Checks the Google account that was just connected. If its address is another account's, Google is
//                        disconnected again. An account without an address gets this one.
//   keep_password        Gives an account made with Google an email login, so Google can be disconnected.
// The caller is whoever the token in Authorization belongs to. Answers {"email"} or {"error_code"}.
// The secret key is put here by Supabase. It is never in this repository or in an app.
const url = Deno.env.get("SUPABASE_URL")!;
const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const noEmail = "@username.trekk.invalid";
// Everything a login can own. A login that has any of it is someone's account and not a proof.
const owned = ["usernames", "profiles", "accounts", "categories", "transactions", "items"];

type User = {
  id: string; email?: string; created_at: string; email_confirmed_at?: string;
  user_metadata?: Record<string, unknown>;
  identities?: { identity_id: string; provider: string; identity_data?: Record<string, unknown> }[];
};

const reply = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json", "Cache-Control": "no-store" } });
// 400 and not 429: older apps read 429 as "can't reach the server".
const no = (error_code: string) => reply(400, { error_code });

const ask = (method: string, path: string, body?: unknown, token = key) =>
  fetch(`${url}/${path}`, {
    method,
    headers: { apikey: key, Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
    body: body === undefined ? undefined : JSON.stringify(body),
  });

async function json(answer: Response) {
  if (!answer.ok) throw new Error(`status ${answer.status}`);
  return await answer.json();
}

/** Who a token belongs to, as the login server says. */
async function whose(token: string): Promise<User | undefined> {
  const answer = await ask("GET", "auth/v1/user", undefined, token);
  if (answer.ok) return await answer.json();
  await answer.body?.cancel();
  if (answer.status >= 500 || answer.status === 429) throw new Error(`user ${answer.status}`);
}

/** Also adds the email login when there is none yet. */
async function setEmail(user: User, email: string) {
  const answer = await ask("PUT", `auth/v1/admin/users/${user.id}`, { email, email_confirm: true });
  if (answer.status === 422 || answer.status === 400) { await answer.body?.cancel(); return no("email_exists"); }
  await json(answer);
  // The one typed at sign-up has done its work. If this fails it only stays a second way to write the same login.
  await ask("PATCH", `rest/v1/usernames?user_id=eq.${user.id}`, { email: null }).then((one) => one.body?.cancel(), () => {});
  return reply(200, { email });
}

async function adoptEmail(user: User, proof: string) {
  if (!user.email?.endsWith(noEmail)) return no("not_needed");
  const other = await whose(proof);
  if (!other?.email || !other.email_confirmed_at || other.id === user.id) return no("otp_expired");
  // A login made by asking for a code and by nothing else. Anything more is an account someone uses.
  const isUnused = !other.user_metadata?.has_password &&
    (other.identities ?? []).every((one) => one.provider === "email");
  if (!isUnused) return no("email_exists");
  const rows = await Promise.all(owned.map(async (table) =>
    (await json(await ask("GET", `rest/v1/${table}?select=user_id&user_id=eq.${other.id}&limit=1`))).length));
  if (rows.some((count) => count > 0)) return no("email_exists");
  await json(await ask("DELETE", `auth/v1/admin/users/${other.id}`));
  // If this fails, nothing is lost: the address is free again and the user repeats it.
  return await setEmail(user, other.email);
}

async function adoptGoogle(user: User, token: string) {
  const google = user.identities?.find((one) => one.provider === "google");
  const email = google?.identity_data?.email;
  if (!google || typeof email !== "string" || google.identity_data?.email_verified !== true) return no("identity_not_found");
  if (await json(await ask("POST", "rest/v1/rpc/trekk_email_of_another", { address: email, me: user.id }))) {
    const gone = await ask("DELETE", `auth/v1/user/identities/${google.identity_id}`, undefined, token);
    await gone.body?.cancel();
    if (!gone.ok) throw new Error(`disconnect ${gone.status}`);
    return no("identity_already_exists");
  }
  if (!user.email?.endsWith(noEmail)) return reply(200, { email: user.email });
  // Fails with 500 when someone once asked for a code to this address and never used it: that login still holds it.
  // Google is connected all the same, so that is no mistake to show.
  const adopted = await setEmail(user, email).catch(() => undefined);
  return adopted?.ok ? adopted : reply(200, {});
}

async function keepPassword(user: User) {
  if (!user.email || !user.email_confirmed_at || !user.user_metadata?.has_password) return no("no_password");
  if (user.identities?.some((one) => one.provider === "email")) return reply(200, { email: user.email });
  return await setEmail(user, user.email);
}

Deno.serve(async (request) => {
  if (request.method !== "POST") return reply(405, {});
  let body: Record<string, unknown>;
  try { body = await request.json(); } catch { return reply(400, {}); }
  const { action, proof } = body ?? {};
  try {
    const token = (request.headers.get("Authorization") ?? "").replace(/^Bearer /i, "");
    const user = await whose(token);
    if (!user) return reply(401, {});
    if (!await json(await ask("POST", "rest/v1/rpc/trekk_attempt", { keys: [`account ${user.id}`], limits: [10], minutes: 15 }))) {
      return no("too_many_tries");
    }
    if (action === "adopt_email" && typeof proof === "string" && proof.length < 5000) return await adoptEmail(user, proof);
    if (action === "adopt_google") return await adoptGoogle(user, token);
    if (action === "keep_password") return await keepPassword(user);
    return reply(400, {});
  } catch (error) {
    console.error(action, error instanceof Error ? error.message : "failed"); // never an address or a token
    return reply(503, {});
  }
});
