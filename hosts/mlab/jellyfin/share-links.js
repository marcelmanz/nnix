import crypto from "crypto";
import fs from "fs";

const LINK_LIFETIME_SECONDS = 7 * 24 * 60 * 60;
const STREAM_ROUTES = { Video: "Videos", Audio: "Audio" };

function signature(r, route, itemId, expires) {
  const secret = fs.readFileSync(r.variables.share_secret_file);
  return crypto
    .createHmac("sha256", secret)
    .update(`${route}/${itemId}/${expires}`)
    .digest("base64url");
}

async function create(r) {
  const itemId = r.args.itemId;
  if (!/^[0-9a-f]{32}$/.test(itemId)) {
    return r.return(400);
  }
  const reply = await r.subrequest(`/internal/jellyfin/item/${itemId}`);
  if (reply.status !== 200) {
    return r.return(reply.status === 401 ? 401 : 404);
  }
  const item = JSON.parse(reply.responseText);
  const route = STREAM_ROUTES[item.MediaType];
  if (!route || !item.CanDownload) {
    return r.return(403);
  }
  const extension = (item.Path || "").match(/\.\w+$/);
  const fileName = item.Name.replace(/[/\\]/g, "-") + (extension ? extension[0] : "");
  const expires = Math.floor(Date.now() / 1000) + LINK_LIFETIME_SECONDS;
  const token = signature(r, route, itemId, expires);
  r.headersOut["Content-Type"] = "application/json";
  r.headersOut["Cache-Control"] = "no-store";
  r.return(
    200,
    JSON.stringify({
      path: `share/${route}/${itemId}/${encodeURIComponent(fileName)}?expires=${expires}&token=${token}`,
    }),
  );
}

function open(r) {
  const match = r.uri.match(/^\/share\/(Videos|Audio)\/([0-9a-f]{32})\//);
  const expires = r.args.expires;
  const token = r.args.token;
  if (!match || !/^\d+$/.test(expires) || token !== signature(r, match[1], match[2], expires)) {
    return r.return(403);
  }
  if (Number(expires) < Date.now() / 1000) {
    return r.return(410, "This link has expired.\n");
  }
  if (r.args.download) {
    r.variables.share_disposition = "attachment";
  }
  r.internalRedirect(`/internal/jellyfin/stream/${match[1]}/${match[2]}/stream?static=true`);
}

function playbackKey(r, route) {
  const match = r.variables.request_uri.match(route);
  return match && `${r.variables.remote_addr}/${match[1].replace(/-/g, "").toLowerCase()}`;
}

function rememberPlayback(r) {
  const key = playbackKey(r, /^\/Items\/([0-9a-f-]{32,36})\/PlaybackInfo(?:\?|$)/i);
  if (key && r.status === 200) {
    ngx.shared.jellyfin_playbacks.set(key, "1");
  }
}

function isRecentPlayback(r) {
  const key = playbackKey(r, /^\/(?:Videos|Audio)\/([0-9a-f-]{32,36})\/stream(?:\.\w+)?(?:\?|$)/i);
  return key && ngx.shared.jellyfin_playbacks.has(key) ? "1" : "";
}

export default { create, open, rememberPlayback, isRecentPlayback };
