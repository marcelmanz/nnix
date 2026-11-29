async function findRepo(r, name) {
  const reply = await r.subrequest("/api/v1/repos", { args: "show=all" });
  if (reply.status !== 200) {
    return undefined;
  }
  return JSON.parse(reply.responseText).find((repo) => {
    const project = repo.payloads["xyz.radicle.project"];
    return (
      project &&
      project.data.name === name &&
      repo.delegates.some((delegate) => delegate.id === r.variables.radicle_owner)
    );
  });
}

async function redirect(r) {
  const repo = await findRepo(r, r.uri.slice(1));
  if (repo) {
    const host = r.variables.host;
    return r.return(302, `https://${host}/nodes/${host}/${repo.rid}`);
  }
  r.internalRedirect("/index.html");
}

async function gitRedirect(r) {
  const match = r.uri.match(/^\/([^/.]+)\.git(\/.*)?$/);
  const rest = match[2] || "";
  const repo = await findRepo(r, match[1]);
  if (repo) {
    const id = repo.rid.replace(/^rad:/, "");
    const query = r.variables.args ? `?${r.variables.args}` : "";
    return r.return(302, `https://${r.variables.host}/${id}.git${rest}${query}`);
  }
  r.return(404);
}

export default { redirect, gitRedirect };
