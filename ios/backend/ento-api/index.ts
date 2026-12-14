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
const WAIT_MS = 25_000;
const WAIT_STEP_MS = 1_000;
const PAIR_MS = 5 * 60_000;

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

// `id` is the person's identity: for an extra device linked by QR it is the id of the member it belongs to.
// `device_row` is always this device's own row.
type Member = {
  id: string; team_id: string; name: string; role: string; removed: boolean; secret_hash: string;
  linked_to?: string | null; device_row?: string;
};
const MEMBER_COLUMNS = "id, team_id, name, role, removed, secret_hash, linked_to";

/** Makes an extra device act as the member it is linked to. */
async function resolve(row: Member): Promise<Member> {
  row.device_row = row.id;
  if (!row.linked_to) return row;
  const primary = check(
    await supabase.from("ento_members").select(MEMBER_COLUMNS).eq("id", row.linked_to).maybeSingle(),
  ) as Member | null;
  if (!primary || primary.removed) throw new HttpError(403, "removed", "You were removed from this inventory");
  return { ...row, id: primary.id, name: primary.name, role: primary.role };
}

async function authenticate(body: Record<string, unknown>): Promise<Member> {
  const teamId = str(body.teamId, "teamId", 36, 36);
  const deviceId = str(body.deviceId, "deviceId", 16, 64);
  const secret = str(body.secret, "secret", 16, 128);
  const member = check(
    await supabase.from("ento_members").select(MEMBER_COLUMNS)
      .eq("team_id", teamId).eq("device_id", deviceId).maybeSingle(),
  ) as Member | null;
  if (!member || member.secret_hash !== (await sha256(secret))) throw new HttpError(401, "unauthorized", "Unknown device");
  if (member.removed) throw new HttpError(403, "removed", "You were removed from this inventory");
  return resolve(member);
}

async function teamInfo(member: Member) {
  const team = check(await supabase.from("ento_teams").select("id, name, code").eq("id", member.team_id).single()) as
    { id: string; name: string; code: string };
  const members = check(
    await supabase.from("ento_members").select("id, name, role, joined_at, removed").eq("team_id", member.team_id)
      .is("linked_to", null).order("joined_at"),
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
      .select(MEMBER_COLUMNS).single(),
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
    await supabase.from("ento_members").select(MEMBER_COLUMNS)
      .eq("team_id", team.id).eq("device_id", deviceId).maybeSingle(),
  ) as Member | null;
  if (existing) {
    if (existing.secret_hash !== hash) throw new HttpError(401, "unauthorized", "Unknown device");
    if (existing.removed) throw new HttpError(403, "removed", "You were removed from this inventory");
    return teamInfo(await resolve(existing));
  }
  const member = check(
    await supabase.from("ento_members")
      .insert({ team_id: team.id, device_id: deviceId, secret_hash: hash, name, role: "member" })
      .select(MEMBER_COLUMNS).single(),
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
  const seen = { last_seen: patch.last_seen };
  await supabase.from("ento_members").update(seen).eq("id", member.device_row ?? member.id);
  if (patch.name) await supabase.from("ento_members").update({ name: patch.name }).eq("id", member.id);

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
    await supabase.from("ento_members").select(MEMBER_COLUMNS)
      .eq("team_id", member.team_id).eq("id", memberId).is("linked_to", null).maybeSingle(),
  ) as Member | null;
  if (!other) throw new HttpError(404, "not_found", "No such member");
  return other;
}

async function ownerCount(teamId: string) {
  const owners = check(
    await supabase.from("ento_members").select("id").eq("team_id", teamId).eq("role", "owner").eq("removed", false)
      .is("linked_to", null),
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
    await supabase.from("ento_members").select("id").eq("team_id", member.team_id).eq("removed", false)
      .is("linked_to", null),
  ) as { id: string }[];
  if (member.device_row && member.device_row !== member.id) {
    // An extra device only unlinks itself; the member stays in the inventory.
    check(await supabase.from("ento_members").delete().eq("id", member.device_row));
    return { left: true };
  }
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

/** Holds the request open until another device writes, so changes show up within a second or two. */
async function wait(member: Member, body: Record<string, unknown>) {
  const cursor = Number.isFinite(Number(body.cursor)) ? Math.max(0, Math.floor(Number(body.cursor))) : 0;
  const deadline = Date.now() + WAIT_MS;
  while (true) {
    const rows = check(
      await supabase.from("ento_records").select("seq").eq("team_id", member.team_id).gt("seq", cursor).limit(1),
    ) as { seq: number }[];
    if (rows.length > 0) return { changed: true };
    if (Date.now() >= deadline) return { changed: false };
    await new Promise((r) => setTimeout(r, WAIT_STEP_MS));
  }
}

function randomToken() {
  return Array.from(crypto.getRandomValues(new Uint8Array(24))).map((b) => b.toString(16).padStart(2, "0")).join("");
}

/** A new device asks to be linked; it shows the returned id and token as a QR code. */
async function pairStart(body: Record<string, unknown>) {
  const deviceId = str(body.deviceId, "deviceId", 16, 64);
  const secret = str(body.secret, "secret", 16, 128);
  const deviceName = str(body.deviceName ?? "New device", "deviceName", 1, 40);
  await supabase.from("ento_pairings").delete().lt("expires_at", new Date().toISOString());
  const token = randomToken();
  const row = check(
    await supabase.from("ento_pairings").insert({
      token_hash: await sha256(token), device_id: deviceId, secret_hash: await sha256(secret), device_name: deviceName,
      expires_at: new Date(Date.now() + PAIR_MS).toISOString(),
    }).select("id").single(),
  ) as { id: string };
  return { pairingId: row.id, token, expiresIn: Math.floor(PAIR_MS / 1000) };
}

type Pairing = { id: string; token_hash: string; device_id: string; secret_hash: string; device_name: string; team_id: string | null; expires_at: string };

/** The new device polls this; once approved it receives the inventory it now belongs to. */
async function pairStatus(body: Record<string, unknown>) {
  const pairingId = str(body.pairingId, "pairingId", 36, 36);
  const deviceId = str(body.deviceId, "deviceId", 16, 64);
  const secret = str(body.secret, "secret", 16, 128);
  const pairing = check(await supabase.from("ento_pairings").select("*").eq("id", pairingId).maybeSingle()) as Pairing | null;
  if (!pairing || pairing.device_id !== deviceId || pairing.secret_hash !== (await sha256(secret))) {
    return { status: "expired" };
  }
  if (!pairing.team_id) {
    return { status: new Date(pairing.expires_at).getTime() < Date.now() ? "expired" : "pending" };
  }
  const row = check(
    await supabase.from("ento_members").select(MEMBER_COLUMNS).eq("team_id", pairing.team_id).eq("device_id", deviceId)
      .maybeSingle(),
  ) as Member | null;
  if (!row) return { status: "expired" };
  await supabase.from("ento_pairings").delete().eq("id", pairing.id);
  return { status: "linked", ...(await teamInfo(await resolve(row))) };
}

/** A signed-in device scanned the QR: add the new device as another device of the same person. */
async function pairApprove(member: Member, body: Record<string, unknown>) {
  const pairingId = str(body.pairingId, "pairingId", 36, 36);
  const token = str(body.token, "token", 16, 128);
  const pairing = check(await supabase.from("ento_pairings").select("*").eq("id", pairingId).maybeSingle()) as Pairing | null;
  if (!pairing || pairing.token_hash !== (await sha256(token)) || pairing.team_id ||
      new Date(pairing.expires_at).getTime() < Date.now()) {
    throw new HttpError(410, "expired", "That code has expired. Show a new one on the other device.");
  }
  const existing = check(
    await supabase.from("ento_members").select("id, linked_to").eq("team_id", member.team_id)
      .eq("device_id", pairing.device_id).maybeSingle(),
  ) as { id: string; linked_to: string | null } | null;
  if (existing && (existing.id === member.id || existing.id === member.device_row)) throw new HttpError(400, "bad_request", "That is this device");
  if (existing && existing.linked_to !== member.id) {
    throw new HttpError(409, "conflict", "That device already belongs to someone in this inventory");
  }
  const values = { secret_hash: pairing.secret_hash, name: member.name, role: member.role, removed: false, linked_to: member.id };
  if (existing) check(await supabase.from("ento_members").update(values).eq("id", existing.id));
  else check(await supabase.from("ento_members").insert({ team_id: member.team_id, device_id: pairing.device_id, ...values }));
  check(await supabase.from("ento_pairings").update({ team_id: member.team_id }).eq("id", pairing.id));
  return { linked: true, deviceName: pairing.device_name };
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
      case "pair_start": return json(await pairStart(body));
      case "pair_status": return json(await pairStatus(body));
    }
    const member = await authenticate(body);
    switch (body.action) {
      case "sync": return json(await sync(member, body));
      case "wait": return json(await wait(member, body));
      case "pair_approve": return json(await pairApprove(member, body));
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
