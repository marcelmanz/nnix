(() => {
  const repoIdPattern = "z[1-9A-HJ-NP-Za-km-z]+";
  const path = location.pathname;
  const crumbs = [["CI", "/ci/"]];

  const repoPage = path.match(new RegExp(`/ci/(${repoIdPattern})\\.html$`));
  if (repoPage) {
    const name = document.querySelector("code.repo-name");
    crumbs.push([name ? name.textContent : repoPage[1], null]);
  } else if (path.includes("/runs/")) {
    const repoLine = [...document.querySelectorAll("li")]
      .map((item) => item.textContent)
      .find((text) => text.startsWith("Repository id:"));
    const repo = repoLine && repoLine.match(new RegExp(`rad:(${repoIdPattern})\\s*(.*)$`));
    if (repo) crumbs.push([repo[2].trim() || repo[1], `/ci/${repo[1]}.html`]);
    crumbs.push([`run ${path.split("/").slice(-2)[0].slice(0, 8)}`, null]);
  } else {
    return;
  }

  const nav = document.createElement("nav");
  nav.className = "crumbs";
  crumbs.forEach(([label, href], index) => {
    if (index)
      nav.append(
        Object.assign(document.createElement("span"), { className: "sep", textContent: "/" }),
      );
    const node = href
      ? Object.assign(document.createElement("a"), { href })
      : document.createElement("span");
    node.textContent = label;
    nav.append(node);
  });
  document.body.prepend(nav);
})();
