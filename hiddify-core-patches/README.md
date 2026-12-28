# Patches on hiddify-core

CI builds the Windows core from the hiddify-core release named in `dependencies.properties` with these
patches on top (`windows-core` in `.github/workflows/build.yml`). A local `make windows-libs` still
downloads the released core, without them.

- `kill-switch-tailscale.patch`: with "Allow local network" on and Tailscale installed, the kill
  switch's Windows firewall also lets out Tailscale's addresses (100.64.0.0/10) and its service.
