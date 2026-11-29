async function redirect(r) {
  const name = r.uri.slice(1);
  const reply = await r.subrequest("/api/v1/repos", { args: "show=all" });
  if (reply.status === 200) {
    const repo = JSON.parse(reply.responseText).find((repo) => {
      const project = repo.payloads["xyz.radicle.project"];
      return (
        project &&
        project.data.name === name &&
        repo.delegates.some((delegate) => delegate.id === r.variables.radicle_owner)
      );
    });
    if (repo) {
      const host = r.variables.host;
      return r.return(302, `https://${host}/nodes/${host}/${repo.rid}`);
    }
  }
  r.internalRedirect("/index.html");
}

export default { redirect };
