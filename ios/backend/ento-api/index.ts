// ento-api: the only backend the Ento app talks to.
// Devices authenticate with a random per-install id and secret (only the SHA-256 is stored).
// The service-role key stays here on the server and never ships in the app.
import { createClient } from "npm:@supabase/supabase-js@2";

const supabase = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
  auth: { persistSession: false },
});

const BUCKET = "ento-photos";
const ROLES = ["owner", "admin", "member", "viewer"];
const RANK: Record<string, number> = { owner: 3, admin: 2, member: 1, viewer: 0 };
const CONFIG_KINDS = ["field", "template", "settings"];
const KINDS = ["item", "folder", "list", "tag", "field", "txn", "workflow", "alert", "reminder", "activity", "template", "settings"];
const MAX_PUSH = 500;
const MAX_PAYLOAD = 200_000;
const PAGE = 1000;

class HttpError extends Error {
  constructor(public status: number, public code: string, message: string) {
    super(message);
  }
}

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json" } });
}

async function sha256(text: string) {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return Array.from(new Uint8Array(digest)).map((b) => b.toString(16).padStart(2, "0")).join("");
}

function str(v: unknown, name: string, min: number, max: number): string {
  if (typeof v !== "string") throw new HttpError(400, "bad_request", `${name} is required`);
  const s = v.trim();
  if (s.length < min || s.length > max) throw new HttpError(400, "bad_request", `${name} must be ${min}-${max} characters`);
  return s;
}

function newCode() {
  const alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
  const bytes = crypto.getRandomValues(new Uint8Array(6));
  return Array.from(bytes).map((b) => alphabet[b % alphabet.length]).join("");
}

function check<T>(result: { data: T; error: { message: string } | null }): T {
  if (result.error) throw new HttpError(500, "server_error", result.error.message);
  return result.data;
}

type Member = { id: string; team_id: string; name: string; role: string; removed: boolean; secret_hash: string };

async function authenticate(body: Record<string, unknown>): Promise<Member> {
  const teamId = str(body.teamId, "teamId", 36, 36);
  const deviceId = str(body.deviceId, "deviceId", 16, 64);
  const secret = str(body.secret, "secret", 16, 128);
  const member = check(
    await supabase.from("ento_members").select("id, team_id, name, role, removed, secret_hash")
      .eq("team_id", teamId).eq("device_id", deviceId).maybeSingle(),
  ) as Member | null;
  if (!member || member.secret_hash !== (await sha256(secret))) throw new HttpError(401, "unauthorized", "Unknown device");
  if (member.removed) throw new HttpError(403, "removed", "You were removed from this inventory");
  return member;
}

async function teamInfo(member: Member) {
  const team = check(await supabase.from("ento_teams").select("id, name, code").eq("id", member.team_id).single()) as
    { id: string; name: string; code: string };
  const members = check(
    await supabase.from("ento_members").select("id, name, role, joined_at, removed").eq("team_id", member.team_id)
      .order("joined_at"),
  ) as { id: string; name: string; role: string; joined_at: string; removed: boolean }[];
  return {
    team: { id: team.id, name: team.name, code: RANK[member.role] >= RANK.admin ? team.code : "" },
    me: { id: member.id, role: member.role, name: member.name },
    members: members.map((m) => ({
      id: m.id, name: m.name, role: m.role, joinedAt: new Date(m.joined_at).getTime(), removed: m.removed,
    })),
  };
}

async function createTeam(body: Record<string, unknown>) {
  const deviceId = str(body.deviceId, "deviceId", 16, 64);
  const secret = str(body.secret, "secret", 16, 128);
  const name = str(body.name, "name", 1, 60);
  const teamName = str(body.teamName ?? "Inventory", "teamName", 1, 80);
  let team: { id: string } | null = null;
  for (let attempt = 0; attempt < 5 && !team; attempt++) {
    const res = await supabase.from("ento_teams").insert({ name: teamName, code: newCode() }).select("id").single();
    if (!res.error) team = res.data;
  }
  if (!team) throw new HttpError(500, "server_error", "Could not create inventory");
  const member = check(
    await supabase.from("ento_members")
      .insert({ team_id: team.id, device_id: deviceId, secret_hash: await sha256(secret), name, role: "owner" })
      .select("id, team_id, name, role, removed, secret_hash").single(),
  ) as Member;
  return teamInfo(member);
}

async function joinTeam(body: Record<string, unknown>) {
  const deviceId = str(body.deviceId, "deviceId", 16, 64);
  const secret = str(body.secret, "secret", 16, 128);
  const name = str(body.name, "name", 1, 60);
  const code = str(body.code, "code", 6, 6).toUpperCase();
  const team = check(await supabase.from("ento_teams").select("id").eq("code", code).maybeSingle()) as { id: string } | null;
  if (!team) throw new HttpError(404, "not_found", "No inventory uses that code");
  const hash = await sha256(secret);
  const existing = check(
    await supabase.from("ento_members").select("id, team_id, name, role, removed, secret_hash")
      .eq("team_id", team.id).eq("device_id", deviceId).maybeSingle(),
  ) as Member | null;
  if (existing) {
    if (existing.secret_hash !== hash) throw new HttpError(401, "unauthorized", "Unknown device");
    if (existing.removed) throw new HttpError(403, "removed", "You were removed from this inventory");
    return teamInfo(existing);
  }
  const member = check(
    await supabase.from("ento_members")
      .insert({ team_id: team.id, device_id: deviceId, secret_hash: hash, name, role: "member" })
      .select("id, team_id, name, role, removed, secret_hash").single(),
  ) as Member;
  return teamInfo(member);
}

async function sync(member: Member, body: Record<string, unknown>) {
  const cursor = Number.isFinite(Number(body.cursor)) ? Math.max(0, Math.floor(Number(body.cursor))) : 0;
  const push = Array.isArray(body.push) ? body.push : [];
  if (push.length > MAX_PUSH) throw new HttpError(413, "too_large", `Push at most ${MAX_PUSH} records at a time`);

  const accepted: Record<string, unknown>[] = [];
  let rejected = 0;
  for (const raw of push) {
    const r = raw as Record<string, unknown>;
    const ok = typeof r.kind === "string" && KINDS.includes(r.kind) &&
      typeof r.id === "string" && r.id.length > 0 && r.id.length <= 64 &&
      typeof r.payload === "string" && r.payload.length <= MAX_PAYLOAD &&
      typeof r.updatedAt === "number" && Number.isFinite(r.updatedAt);
    const allowed = member.role !== "viewer" && (RANK[member.role] >= RANK.admin || !CONFIG_KINDS.includes(String(r.kind)));
    if (ok && allowed) {
      accepted.push({ kind: r.kind, id: r.id, payload: r.payload, updatedAt: Math.floor(r.updatedAt as number), deleted: r.deleted === true });
    } else rejected++;
  }
  if (accepted.length > 0) {
    check(await supabase.rpc("ento_push", { p_team: member.team_id, p_member: member.id, p_records: accepted }));
  }

  const rows = check(
    await supabase.from("ento_records").select("kind, id, payload, updated_at, deleted, seq")
      .eq("team_id", member.team_id).gt("seq", cursor).order("seq").limit(PAGE),
  ) as { kind: string; id: string; payload: string; updated_at: number; deleted: boolean; seq: number }[];

  const name = typeof body.name === "string" ? body.name.trim().slice(0, 60) : "";
  const patch: Record<string, unknown> = { last_seen: new Date().toISOString() };
  if (name && name !== member.name) {
    patch.name = name;
    member.name = name;
  }
  await supabase.from("ento_members").update(patch).eq("id", member.id);

  return {
    records: rows.map((r) => ({ kind: r.kind, id: r.id, payload: r.payload, updatedAt: Number(r.updated_at), deleted: r.deleted })),
    cursor: rows.length > 0 ? Number(rows[rows.length - 1].seq) : cursor,
    hasMore: rows.length === PAGE,
    rejected,
    ...(await teamInfo(member)),
  };
}

async function target(member: Member, body: Record<string, unknown>) {
  const memberId = str(body.memberId, "memberId", 36, 36);
  const other = check(
    await supabase.from("ento_members").select("id, team_id, name, role, removed, secret_hash")
      .eq("team_id", member.team_id).eq("id", memberId).maybeSingle(),
  ) as Member | null;
  if (!other) throw new HttpError(404, "not_found", "No such member");
  return other;
}

async function ownerCount(teamId: string) {
  const owners = check(
    await supabase.from("ento_members").select("id").eq("team_id", teamId).eq("role", "owner").eq("removed", false),
  ) as { id: string }[];
  return owners.length;
}

async function setRole(member: Member, body: Record<string, unknown>) {
  const role = str(body.role, "role", 5, 6);
  if (!ROLES.includes(role)) throw new HttpError(400, "bad_request", "Unknown role");
  const other = await target(member, body);
  const isOwner = member.role === "owner";
  const adminMay = member.role === "admin" && RANK[other.role] < RANK.admin && RANK[role] < RANK.admin;
  if (!isOwner && !adminMay) throw new HttpError(403, "forbidden", "Your role cannot make this change");
  if (other.role === "owner" && role !== "owner" && (await ownerCount(member.team_id)) <= 1) {
    throw new HttpError(409, "last_owner", "An inventory needs at least one owner");
  }
  check(await supabase.from("ento_members").update({ role }).eq("id", other.id));
  if (other.id === member.id) member.role = role;
  return teamInfo(member);
}

async function removeMember(member: Member, body: Record<string, unknown>) {
  const other = await target(member, body);
  if (other.id === member.id) throw new HttpError(400, "bad_request", "Use leave to remove yourself");
  const may = member.role === "owner" || (member.role === "admin" && RANK[other.role] < RANK.admin);
  if (!may) throw new HttpError(403, "forbidden", "Your role cannot remove this member");
  if (other.role === "owner" && (await ownerCount(member.team_id)) <= 1) {
    throw new HttpError(409, "last_owner", "An inventory needs at least one owner");
  }
  check(await supabase.from("ento_members").update({ removed: true }).eq("id", other.id));
  return teamInfo(member);
}

async function leave(member: Member) {
  const active = check(
    await supabase.from("ento_members").select("id").eq("team_id", member.team_id).eq("removed", false),
  ) as { id: string }[];
  if (member.role === "owner" && active.length > 1 && (await ownerCount(member.team_id)) <= 1) {
    throw new HttpError(409, "last_owner", "Make someone else an owner before leaving");
  }
  check(await supabase.from("ento_members").delete().eq("id", member.id));
  return { left: true };
}

async function updateTeam(member: Member, body: Record<string, unknown>) {
  if (RANK[member.role] < RANK.admin) throw new HttpError(403, "forbidden", "Only owners and admins can do this");
  const patch: Record<string, unknown> = {};
  if (typeof body.teamName === "string") patch.name = str(body.teamName, "teamName", 1, 80);
  if (body.newCode === true) patch.code = newCode();
  if (Object.keys(patch).length > 0) check(await supabase.from("ento_teams").update(patch).eq("id", member.team_id));
  return teamInfo(member);
}

function photoPath(member: Member, body: Record<string, unknown>) {
  const photoId = str(body.photoId, "photoId", 8, 64);
  if (!/^[a-z0-9-]+$/.test(photoId)) throw new HttpError(400, "bad_request", "Invalid photo id");
  return `${member.team_id}/${photoId}.jpg`;
}

async function photoUpload(member: Member, body: Record<string, unknown>) {
  if (member.role === "viewer") throw new HttpError(403, "forbidden", "Viewers cannot add photos");
  const path = photoPath(member, body);
  const res = await supabase.storage.from(BUCKET).createSignedUploadUrl(path, { upsert: true });
  if (res.error) throw new HttpError(500, "server_error", res.error.message);
  return { url: res.data.signedUrl };
}

async function photoDownload(member: Member, body: Record<string, unknown>) {
  const path = photoPath(member, body);
  const res = await supabase.storage.from(BUCKET).createSignedUrl(path, 600);
  if (res.error) throw new HttpError(404, "not_found", "Photo not uploaded yet");
  return { url: res.data.signedUrl };
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  try {
    const text = await req.text();
    if (text.length > 12_000_000) throw new HttpError(413, "too_large", "Request too large");
    const body = JSON.parse(text) as Record<string, unknown>;
    switch (body.action) {
      case "create_team": return json(await createTeam(body));
      case "join_team": return json(await joinTeam(body));
    }
    const member = await authenticate(body);
    switch (body.action) {
      case "sync": return json(await sync(member, body));
      case "set_role": return json(await setRole(member, body));
      case "remove_member": return json(await removeMember(member, body));
      case "leave": return json(await leave(member));
      case "update_team": return json(await updateTeam(member, body));
      case "photo_upload": return json(await photoUpload(member, body));
      case "photo_download": return json(await photoDownload(member, body));
      default: throw new HttpError(400, "bad_request", "Unknown action");
    }
  } catch (e) {
    if (e instanceof HttpError) return json({ error: e.code, message: e.message }, e.status);
    if (e instanceof SyntaxError) return json({ error: "bad_request", message: "Invalid JSON" }, 400);
    console.error(e);
    return json({ error: "server_error", message: "Something went wrong" }, 500);
  }
});
