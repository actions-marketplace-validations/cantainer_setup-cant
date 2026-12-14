#!/usr/bin/env bash
# Installs a Cantainer release (cant and canx) for the rest of the job. Run by action.yml.
#
# Every download is checked before use: SHA256SUMS must be signed by Cantainer's package
# key (fingerprint below, the one docs/getting-started/install.md names), and the file must
# match its line there. Nothing is run that wasn't checked.
set -euo pipefail

key_fpr=93B111A25A4873A32AFAEF6DDEC03DB83F0D540B
key_url=https://cantainer.github.io/packages/signing-key.asc
releases=https://github.com/cantainer/cantainer/releases

fail() { echo "::error title=setup-cant::$*" >&2; exit 1; }
fetch() { curl -fsSL --retry 5 --retry-all-errors --retry-delay 3 -o "$1" "$2"; }

[ "$(uname -s)" = Linux ] || fail "cant runs on Linux only; this runner is ${RUNNER_OS:-$(uname -s)}"
case "$(uname -m)" in
  x86_64) deb_arch=amd64 target=x86_64-unknown-linux-musl ;;
  aarch64 | arm64) deb_arch=arm64 target=aarch64-unknown-linux-musl ;;
  *) fail "no Cantainer release for $(uname -m) (x86_64 and aarch64 only)" ;;
esac

# --- the version -------------------------------------------------------------------------
version="${INPUT_VERSION:-}"
version="${version#v}"
if [ -z "$version" ]; then
  version="$(tr -d '[:space:]' < "$GITHUB_ACTION_PATH/VERSION")"
elif [ "$version" = latest ]; then
  location="$(curl -fsSI --retry 5 --retry-all-errors --retry-delay 3 "$releases/latest" \
    | tr -d '\r' | sed -n 's/^[Ll]ocation: .*\/tag\/v//p')"
  version="$location"
fi
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "'$version' is not a release version (0.0.37, or latest)"

# --- how ---------------------------------------------------------------------------------
sudo=()
if [ "$(id -u)" != 0 ]; then
  if command -v sudo >/dev/null && sudo -n true 2>/dev/null; then sudo=(sudo -n); else sudo=(none); fi
fi
can_deb() { command -v dpkg >/dev/null && [ "${sudo[0]:-}" != none ]; }
method="${INPUT_METHOD:-auto}"
case "$method" in
  auto) if can_deb; then method=deb; else method=tarball; fi ;;
  deb) can_deb || fail "method deb needs dpkg and root (or passwordless sudo)" ;;
  tarball) ;;
  *) fail "method must be auto, deb or tarball, not '$method'" ;;
esac
command -v gpg >/dev/null || fail "gpg is needed to check the release's signature (install gnupg first)"
command -v sha256sum >/dev/null || fail "sha256sum is needed to check the download (coreutils)"

# --- download and check ------------------------------------------------------------------
dl="${RUNNER_TEMP:-/tmp}/setup-cant-$version"
rm -rf "$dl"
mkdir -p "$dl"
cd "$dl"
if [ "$method" = deb ]; then
  file="cantainer_$version-1_$deb_arch.deb"
else
  file="cant-v$version-$target.tar.gz"
fi
base="$releases/download/v$version"
for f in "$file" SHA256SUMS SHA256SUMS.asc; do
  fetch "$f" "$base/$f" || fail "couldn't download $base/$f"
done
fetch signing-key.asc "$key_url" || fail "couldn't download the signing key from $key_url"
export GNUPGHOME="$dl/gnupg"
mkdir -m 0700 "$GNUPGHOME"
gpg --batch --quiet --import signing-key.asc 2>/dev/null
# VALIDSIG ends with the primary key's fingerprint, also when a subkey signed.
gpg --batch --status-fd 1 --verify SHA256SUMS.asc SHA256SUMS 2>/dev/null \
  | grep -Eq "^\[GNUPG:\] VALIDSIG .* $key_fpr\$" \
  || fail "SHA256SUMS of $version is not signed by Cantainer's key $key_fpr"
grep -q "  $file\$" SHA256SUMS || fail "SHA256SUMS of $version doesn't list $file"
grep "  $file\$" SHA256SUMS | sha256sum --check --quiet - || fail "$file doesn't match SHA256SUMS"

# --- install -----------------------------------------------------------------------------
if [ "$method" = deb ]; then
  # The package has no dependencies: dpkg alone, no package lists to update. Its postinst
  # loads cant's AppArmor profile where AppArmor restricts user namespaces (Ubuntu 23.10+).
  "${sudo[@]}" dpkg -i "$file" >/dev/null || fail "dpkg couldn't install $file"
  bin=/usr/bin
else
  tar -xzf "$file"
  unpacked="$dl/cant-v$version-$target"
  if [ "${sudo[0]:-}" != none ]; then
    # With root: a directory that only root can write, nor any directory above it (GitHub's
    # images leave /usr/local/bin and /opt writable by everyone, which cant refuses), and the
    # AppArmor profile Ubuntu 24.04+ needs before cant may create the namespace that enforces
    # host allow lists.
    # --force: the version asked for, even over a newer one.
    bin=/usr/lib/cantainer/bin
    "${sudo[@]}" install -d -m 0755 -o root -g root /usr/lib/cantainer "$bin" \
      || fail "couldn't create $bin"
    "${sudo[@]}" "$unpacked/cant" install --system --dir "$bin" --force \
      || fail "cant install --system failed"
    echo "$bin" >> "$GITHUB_PATH"
  else
    # Without root: the tool cache, on PATH for the rest of the job (no AppArmor profile).
    dest="${RUNNER_TOOL_CACHE:-$dl}/cant/$version/$deb_arch"
    rm -rf "$dest"
    mkdir -p "$dest"
    cp -a "$unpacked/." "$dest/"
    bin="$dest"
    echo "$bin" >> "$GITHUB_PATH"
  fi
fi
got="$("$bin/cant" --version)"
[ "$got" = "cant $version" ] || fail "installed '$got', expected 'cant $version'"
cd /

# --- what this runner enforces -----------------------------------------------------------
# `cant check` exits 1 when cants can't run here at all (no Landlock or seccomp).
check="$("$bin/cant" check 2>&1)" || { echo "$check"; fail "cants can't run on this runner"; }
echo "$check"
if grep -q "host allowlists are enforced" <<<"$check"; then hosts=true; else hosts=false; fi
if [ "$hosts" = false ]; then
  if [ "${INPUT_REQUIRE_HOSTS_ENFORCED:-true}" = true ]; then
    fail "cant can't enforce host allow lists here (see the netns line above); set require-hosts-enforced: false to run cants with allow lists limited to ports"
  fi
  echo "::warning title=setup-cant::host allow lists are not enforced on this runner; cants with allow lists are limited to ports only"
fi

{
  echo "version=$version"
  echo "path=$bin"
  echo "method=$method"
  echo "hosts-enforced=$hosts"
} >> "$GITHUB_OUTPUT"
echo "setup-cant: cant $version ($method) in $bin, host allow lists enforced: $hosts"
