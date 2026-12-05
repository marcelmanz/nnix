# hookup 0.8 and glirc 2.41 cap base <4.21, which rejects GHC 9.12.
# ponytail: delete this overlay once nixpkgs relaxes or bumps their bounds.
final: prev: {
  haskellPackages = prev.haskellPackages.override (old: {
    overrides = prev.lib.composeExtensions (old.overrides or (_: _: {})) (hfinal: hprev: {
      hookup = prev.haskell.lib.compose.doJailbreak hprev.hookup;
      glirc = prev.haskell.lib.compose.doJailbreak hprev.glirc;
    });
  });
}
