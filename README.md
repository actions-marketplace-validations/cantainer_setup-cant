# Setup Cantainer

Installs [Cantainer](https://cantainer.github.io/cantainer/)'s `cant` and `canx` in a GitHub
Actions job, so the tools your workflow runs each run as a sandboxed capsule. A cant reads and
writes only what its manifest and its command line grant, and reaches the network only if it
may. Your job's tokens, `~/.ssh` and the rest of the runner stay out of its reach.

*By default, you can't.*

```yaml
steps:
  - uses: actions/checkout@v4
  - uses: cantainer/setup-cant@v0
  - run: cant run cat README.md            # reads the file it was given, nothing else
  # A signed can from ghcr.io/cantainer. With no terminal to ask on, approve it first:
  # this prints what it may do (no network, no files).
  - run: cant approve ghcr.io/cantainer/mcp-server-time
  - run: canx ghcr.io/cantainer/mcp-server-time --help
```

For agents, `canx --approve-if-within NAME` runs any can whose rights fit a policy you wrote,
and refuses the rest ([approval](https://cantainer.github.io/cantainer/guides/using-cans/#approval)).

`@v0` follows every Cantainer release. To stay on one, use its tag (`@v0.0.37`) or pin the
commit.

## Inputs

| Input | Default | |
|---|---|---|
| `version` | the release this tag of the action was made for | A Cantainer version (`0.0.37`) or `latest`. |
| `method` | `auto` | `auto`: the `.deb` where `dpkg` and root or passwordless `sudo` are available, else the static binary. Or `deb`, `tarball`. With root, the static binary goes to `/usr/lib/cantainer/bin` (owned by root) through `cant install --system`; either way `cant`'s AppArmor profile is loaded, so Ubuntu 24.04+ lets it enforce host allow lists. Without root it goes to the tool cache, with no profile. |
| `require-hosts-enforced` | `true` | Fail when `cant` can't enforce network host allow lists on this runner. In a container job (Docker's default seccomp profile refuses user namespaces) set it to `false`: cants with allow lists then run limited to ports, and `canx` asks for `--allow-ports-only`. |

## Outputs

| Output | |
|---|---|
| `version` | The installed version. |
| `path` | The directory holding `cant` and `canx` (on `PATH`). |
| `method` | `deb` or `tarball` (always `tarball` on macOS). |
| `hosts-enforced` | `true` or `false`. |

## What it checks

Every download is verified before anything runs: `SHA256SUMS` must be signed by Cantainer's
package key (`93B1 11A2 5A48 73A3 2AFA EF6D DEC0 3DB8 3F0D 540B`), and the file must match it.
Then `cant check` reports what the runner's kernel enforces (Landlock, seccomp, namespaces),
and the job fails if cants can't run there.

Linux runners (x86_64 and arm64), GitHub-hosted or self-hosted, and macOS runners on Apple
silicon (`macos-15` and later; Cantainer 0.0.45 and later, experimental), where the tarball goes
into the tool cache and host allow lists are always enforced (a filtering proxy is a cant's only
way out). Needs `curl`, `gpg` and `sha256sum` (or `shasum` on macOS), which GitHub's Ubuntu and
macOS images have.

## Without the action

The same binary installs from npm or PyPI too, in a `run` step:

```yaml
- run: npx -y -p @cantainer/canx cant install     # cant and canx in ~/.local/bin
- run: uvx --from canx cant install                # the same, from PyPI
```

These don't load the AppArmor profile, so on Ubuntu 24.04+ host allow lists aren't enforced
(`sudo ~/.local/bin/cant install --system` adds it). The action also checks the release's
signature with Cantainer's own key.

## More

- [Cantainer documentation](https://cantainer.github.io/cantainer/), including
  [agents in CI](https://cantainer.github.io/cantainer/agents/) and the
  [security model](https://cantainer.github.io/cantainer/security/)
- [Releases and changelog](https://github.com/cantainer/cantainer/releases)

Licensed under either of [Apache-2.0](LICENSE-APACHE) or [MIT](LICENSE-MIT), at your option.
