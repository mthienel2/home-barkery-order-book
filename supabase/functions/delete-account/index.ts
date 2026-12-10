// In-app account deletion (App Store requirement): removes the caller's order photos,
// then deletes the auth user, which cascades to the bakery and every row under it.
import { adminClient, caller, cors, json } from "../_shared/util.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  try {
    const admin = adminClient();
    const user = await caller(req, admin);
    if (!user) return json({ error: "Not signed in." }, 401);

    const { data: bakery, error: lookupError } = await admin
      .from("bakeries").select("id").eq("owner_user_id", user.id).maybeSingle();
    if (lookupError) throw lookupError;

    if (bakery) {
      // Photos live at <bakery_id>/<order_id>/<photo_id>.jpg
      const bucket = admin.storage.from("order-photos");
      const { data: orderFolders } = await bucket.list(bakery.id, { limit: 1000 });
      for (const folder of orderFolders ?? []) {
        const prefix = `${bakery.id}/${folder.name}`;
        const { data: files } = await bucket.list(prefix, { limit: 1000 });
        const paths = (files ?? []).map((f) => `${prefix}/${f.name}`);
        if (paths.length) await bucket.remove(paths);
      }
    }

    const { error: deleteError } = await admin.auth.admin.deleteUser(user.id);
    if (deleteError) throw deleteError;
    return json({ result: "deleted" });
  } catch (e) {
    return json({ error: e instanceof Error ? e.message : String(e) }, 500);
  }
});
