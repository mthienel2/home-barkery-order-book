// Moves the bakery from an anonymous account to the Sign in with Apple account the app just signed into.
// Called with the Apple user's JWT; the body carries the anonymous session's access token as proof of ownership.
// Returns { result: "moved" } or { result: "existing", bakery_id } when the Apple account already has a bakery
// (e.g. set up on another device), in which case the app asks the baker which one to keep.
import { adminClient, caller, cors, json } from "../_shared/util.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  try {
    const admin = adminClient();
    const appleUser = await caller(req, admin);
    if (!appleUser) return json({ error: "Not signed in." }, 401);
    if (appleUser.is_anonymous) return json({ error: "Sign in with Apple first." }, 400);

    const { anon_access_token } = await req.json().catch(() => ({}));
    if (typeof anon_access_token !== "string") return json({ error: "Missing anon_access_token." }, 400);
    const { data: anonData, error: anonError } = await admin.auth.getUser(anon_access_token);
    const anonUser = anonData?.user;
    if (anonError || !anonUser) return json({ error: "The device session expired. Open the app again and retry." }, 400);
    if (!anonUser.is_anonymous) return json({ error: "That session isn't an anonymous one." }, 400);
    if (anonUser.id === appleUser.id) return json({ result: "moved" });

    const { data: existing, error: lookupError } = await admin
      .from("bakeries").select("id").eq("owner_user_id", appleUser.id).maybeSingle();
    if (lookupError) throw lookupError;
    if (existing) return json({ result: "existing", bakery_id: existing.id });

    const { error: moveError } = await admin
      .from("bakeries").update({ owner_user_id: appleUser.id }).eq("owner_user_id", anonUser.id);
    if (moveError) throw moveError;

    // The anonymous user owns nothing now; remove it.
    await admin.auth.admin.deleteUser(anonUser.id);
    return json({ result: "moved" });
  } catch (e) {
    return json({ error: e instanceof Error ? e.message : String(e) }, 500);
  }
});
