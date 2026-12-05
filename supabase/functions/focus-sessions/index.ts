// focus-sessions CRUD with last-write-wins and tombstones (see supabase/API.md "Projects")
import { withHttp } from "../_shared/http.ts";
import { focusSessionsSpec, handleResource } from "../_shared/resource.ts";
import { authenticate, focusSessionStore } from "../_shared/supabase.ts";

Deno.serve(withHttp(async (req) => {
  const caller = await authenticate(req);
  return handleResource(req, focusSessionsSpec, focusSessionStore(caller.client));
}));
