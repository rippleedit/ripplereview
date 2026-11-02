// The data layer. Everything the screens need goes through `api`, which is
// either the real one (Supabase + the Dropbox server function) or the demo.

import { DEMO, SUPABASE_KEY, SUPABASE_URL } from "./config.js";

async function realApi() {
  const { createClient } = await import("https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.116.0/+esm");
  const sb = createClient(SUPABASE_URL, SUPABASE_KEY);

  async function server(action, args = {}) {
    const { data, error } = await sb.functions.invoke("dropbox", { body: { action, ...args } });
    if (error) {
      let message = error.message;
      try { message = (await error.context.json()).error || message; } catch {}
      throw new Error(message);
    }
    return data;
  }

  function check({ data, error }) {
    if (error) throw new Error(error.message);
    return data;
  }

  let profile = null;

  return {
    demo: false,

    async session() {
      const { data } = await sb.auth.getSession();
      if (!data.session) return null;
      if (!profile) {
        const columns = "id, name, avatar, is_admin, client_folder";
        const own = () => sb.from("profiles").select(columns).eq("id", data.session.user.id).single();
        // team_role arrives with database update 8; before it, everyone is a leader.
        let result = await sb.from("profiles").select(`${columns}, team_role`).eq("id", data.session.user.id).single();
        if (result.error) result = await own();
        const row = check(result);
        profile = { ...row, email: data.session.user.email ?? "" };
      }
      return profile;
    },
    async signIn(email, password) {
      const { error } = await sb.auth.signInWithPassword({ email, password });
      if (error) throw new Error(error.message === "Invalid login credentials" ? "Wrong email or password." : error.message);
      profile = null;
      return this.session();
    },
    async signOut() {
      profile = null;
      await sb.auth.signOut();
    },

    library: (folder) => server("library", { folder }),
    link: async (fileId) => (await server("link", { fileId })).url,
    // An approved cut's master: { name, size, specs, url }.
    master: (fileId) => server("master", { fileId }),
    // A Dropbox share link to that master ({ url }), and turning it off again.
    shareLink: (fileId) => server("share_link", { fileId }),
    revokeShareLink: (fileId) => server("revoke_share_link", { fileId }),
    thumbs: async (paths) => (await server("thumbs", { paths })).thumbs,
    // Title & thumbnail ideas shortlisted in RippleLab, by project folder name.
    packaging: async (folder) => (await server("packaging", { folder })).ideas ?? {},
    // Studio only: tell RippleLab each job's stage ({ "SIM-20": "notes" }) for its badges.
    stages: (stages) => server("stages", { stages }),

    async summary(fileIds) {
      if (!fileIds.length) return { comments: [], approvals: [] };
      const [comments, approvals] = await Promise.all([
        sb.from("comments").select("file_id, done, parent_id, author_is_admin").in("file_id", fileIds),
        sb.from("approvals").select("*").in("file_id", fileIds),
      ]);
      return { comments: check(comments), approvals: check(approvals) };
    },
    async comments(fileId) {
      return check(await sb.from("comments").select("*").eq("file_id", fileId).order("created_at"));
    },
    async addComment(comment) {
      return check(await sb.from("comments").insert(comment).select().single());
    },
    async updateComment(id, patch) {
      return check(await sb.from("comments").update(patch).eq("id", id).select().single());
    },
    async deleteComment(id) {
      check(await sb.from("comments").delete().eq("id", id));
    },
    // Reactions: one emoji per person per note. `emoji` null takes yours back.
    async reactions(fileId) {
      return check(await sb.from("reactions").select("comment_id, user_id, emoji").eq("file_id", fileId).order("created_at"));
    },
    async react(commentId, emoji) {
      const { data } = await sb.auth.getSession();
      check(await sb.from("reactions").delete().eq("comment_id", commentId).eq("user_id", data.session?.user.id));
      if (emoji) check(await sb.from("reactions").insert({ comment_id: commentId, emoji }));
    },
    async approval(fileId) {
      return check(await sb.from("approvals").select("*").eq("file_id", fileId).maybeSingle());
    },
    async approve(fileId, folder) {
      return check(await sb.from("approvals").insert({ file_id: fileId, client_folder: folder }).select().single());
    },
    async unapprove(fileId) {
      check(await sb.from("approvals").delete().eq("file_id", fileId));
    },

    async setProfile(fields) {
      const row = (await server("set_profile", fields)).profile;
      profile = { ...row, email: profile?.email ?? "" };
      return profile;
    },

    // Everyone sharing a space: used for the faces beside notes.
    async people(folder) {
      return check(await sb.from("profiles").select("id, name, avatar, is_admin, client_folder, last_seen"));
    },

    // Project status: the studio marks a project finished.
    async statuses(folder) {
      return check(await sb.from("project_status").select("*").eq("client_folder", folder.toLowerCase()));
    },
    async setFinished(folder, project, finished) {
      return check(await sb.from("project_status")
        .upsert({ client_folder: folder.toLowerCase(), project, finished, updated_at: new Date().toISOString() })
        .select().single());
    },

    // "Done reviewing", and the trail it leaves.
    notesSubmitted: (fileId, title) => server("notes_submitted", { fileId, title }),
    approvalChanged: (fileId, title, approved) => server("approval_changed", { fileId, title, approved }),
    async submissions(fileIds) {
      if (!fileIds.length) return [];
      return check(await sb.from("submissions").select("*").in("file_id", fileIds).order("created_at", { ascending: false }));
    },

    // Presence: this login says it is here; only the studio ever reads it.
    async touch() {
      const { data } = await sb.auth.getSession();
      if (!data.session) return;
      await sb.from("profiles").update({ last_seen: new Date().toISOString() }).eq("id", data.session.user.id);
    },

    clients: () => server("clients"),
    createClient: (fields) => server("create_client", fields),
    updateClient: (fields) => server("update_client", fields),
    setPassword: (userId, password) => server("set_password", { userId, password }),
    removeLogin: (userId, purge = false) => server("remove_login", { userId, purge }),
  };
}

export const api = DEMO ? (await import("./demo.js")).demoApi() : await realApi();
