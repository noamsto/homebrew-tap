#!/usr/bin/env bash
# Keep Formula/tmux-bidi.rb in step with noamsto/tmux-og main.
#
#   sync-formula.sh          rewrite the formula if tmux-og drifted
#   sync-formula.sh --check  exit 1 if the formula is not current
#
# Drift means: the pinned tmux upstream rev, the mkTmux patch list, a patch's
# content, or the tmux version string changed. A newer tmux-og commit that
# leaves all of those alone is not drift, so the patch URLs keep their pin.
set -euo pipefail

OG_REPO=noamsto/tmux-og
TMUX_REPO=tmux/tmux
FORMULA=$(cd "$(dirname "$0")/.." && pwd)/Formula/tmux-bidi.rb

mode="write"
case "${1:-}" in
	"") ;;
	--check) mode="check" ;;
	*)
		echo "usage: $0 [--check]" >&2
		exit 2
		;;
esac

tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

curl_gh() {
	local auth=()
	[ -n "${GITHUB_TOKEN:-}" ] && auth=(-H "Authorization: Bearer $GITHUB_TOKEN")
	curl -fsSL --retry 3 "${auth[@]}" "$@"
}

sha256() {
	if command -v sha256sum >/dev/null; then
		sha256sum | cut -d' ' -f1
	else
		shasum -a 256 | cut -d' ' -f1
	fi
}

og_raw() { curl_gh "https://raw.githubusercontent.com/$OG_REPO/$1/$2"; }

main_sha=$(curl_gh -H 'Accept: application/vnd.github.sha' \
	"https://api.github.com/repos/$OG_REPO/commits/main")
[[ $main_sha =~ ^[0-9a-f]{40}$ ]] || {
	echo "unexpected tmux-og main sha: $main_sha" >&2
	exit 1
}

og_raw "$main_sha" flake.nix >"$tmp/flake.nix"
og_raw "$main_sha" flake.lock >"$tmp/flake.lock"

# A second tmux-upstream node belongs to a sub-input; resolve via root.inputs.
rev=$(jq -r '.nodes[.nodes.root.inputs["tmux-upstream"]].locked.rev' "$tmp/flake.lock")
[[ $rev =~ ^[0-9a-f]{40}$ ]] || {
	echo "cannot resolve tmux-upstream rev from flake.lock: $rev" >&2
	exit 1
}

# The mkTmux block runs up to its configureFlags.
sed -n '/mkTmux = /,/configureFlags/p' "$tmp/flake.nix" >"$tmp/mktmux.nix"
mapfile -t patches < <(grep -o '\./patches/[^ ]*\.patch' "$tmp/mktmux.nix" | sed 's|^\./patches/||')
[ "${#patches[@]}" -gt 0 ] || {
	echo "no patches found in mkTmux" >&2
	exit 1
}
nix_version=$(sed -n 's/^[[:space:]]*version = "\(next-[^"]*\)";.*/\1/p' "$tmp/mktmux.nix" | head -n1)
[ -n "$nix_version" ] || {
	echo "no next-* version found in mkTmux" >&2
	exit 1
}

commit_date=$(curl_gh "https://api.github.com/repos/$TMUX_REPO/commits/$rev" |
	jq -r '.commit.committer.date[0:10] | gsub("-"; "")')
version="${nix_version#next-}-next-${commit_date}-${rev:0:7}"

declare -A patch_sha
for p in "${patches[@]}"; do
	patch_sha[$p]=$(og_raw "$main_sha" "patches/$p" | sha256)
done

# Fields currently in the formula; the tarball checksum and the tmux-og pin
# are reused from there when the pinned rev is unchanged.
cur_rev=
cur_tarball_sha=
cur_pin=
if [ -f "$FORMULA" ]; then
	cur_rev=$(sed -n 's|^  url "https://github.com/tmux/tmux/archive/\([0-9a-f]*\)\.tar\.gz"$|\1|p' "$FORMULA")
	cur_tarball_sha=$(sed -n '/archive\//{n;n;s/^  sha256 "\([0-9a-f]*\)"$/\1/p;}' "$FORMULA")
	cur_pin=$(sed -n 's|.*raw.githubusercontent.com/noamsto/tmux-og/\([0-9a-f]\{40\}\)/patches/.*|\1|p' "$FORMULA" | head -n1)
fi

if [ "$rev" = "$cur_rev" ] && [ -n "$cur_tarball_sha" ]; then
	tarball_sha=$cur_tarball_sha
else
	tarball_sha=$(curl_gh "https://github.com/$TMUX_REPO/archive/$rev.tar.gz" | sha256)
fi

render() { # $1 = tmux-og commit the patch URLs point at
	cat <<EOF
class TmuxBidi < Formula
  desc "Terminal multiplexer with FriBidi bidirectional text layout"
  homepage "https://github.com/$OG_REPO"
  url "https://github.com/$TMUX_REPO/archive/$rev.tar.gz"
  version "$version"
  sha256 "$tarball_sha"
  license "ISC"

  livecheck do
    skip "Tracks tmux-og; bumped by the sync-tmux-og workflow"
  end

  depends_on "autoconf" => :build
  depends_on "automake" => :build
  depends_on "bison" => :build
  depends_on "pkgconf" => :build
  depends_on "fribidi"
  depends_on "libevent"
  depends_on "libpng"
  depends_on "ncurses"
  depends_on "utf8proc"

  uses_from_macos "zlib"

  on_macos do
    depends_on "jemalloc"
  end

  conflicts_with "tmux", because: "both install a \`tmux\` binary"

EOF
	for p in "${patches[@]}"; do
		cat <<EOF
  patch do
    url "https://raw.githubusercontent.com/$OG_REPO/$1/patches/$p"
    sha256 "${patch_sha[$p]}"
  end

EOF
	done
	cat <<EOF
  # runs a server as a test
  allow_network_access! :test

  def install
    system "sh", "autogen.sh"

    args = %W[
      --disable-asan
      --enable-bidi
      --enable-sixel
      --enable-utf8proc
      --sysconfdir=#{etc}
    ]
    args << "--enable-jemalloc" if OS.mac?

    system "./configure", *args, *std_configure_args
    system "make", "install"

    pkgshare.install "example_tmux.conf"
  end

  def caveats
    <<~EOS
      Bidirectional layout needs a terminal that does not do its own bidi
      (stock kitty, Ghostty, iTerm2). Add to ~/.tmux.conf:

        set -as terminal-features '*:bidi'
        set -g bidi-layout on

      Outside tmux there is no bidi: only text inside tmux panes is laid out.

      Example configuration has been installed to:
        #{opt_pkgshare}
    EOS
  end

  test do
    assert_match "$nix_version", shell_output("#{bin}/tmux -V")

    socket = testpath/"tmux.sock"
    tmux = [bin/"tmux", "-S", socket, "-f", File::NULL]
    begin
      system(*tmux, "new-session", "-d", "-s", "test")
      system(*tmux, "set-option", "-p", "bidi-layout", "on")
      # 1 only when tmux was built with FriBidi
      assert_equal "1", shell_output("#{tmux.join(" ")} display-message -p '\#{pane_bidi_layout}'").chomp
    ensure
      quiet_system(*tmux, "kill-server")
    end
  end
end
EOF
}

# Current = the committed formula, rendered from its own tmux-og pin.
if [ -n "$cur_pin" ] && render "$cur_pin" | cmp -s - "$FORMULA"; then
	echo "formula is current (tmux $rev, tmux-og pin ${cur_pin:0:7})"
	exit 0
fi

if [ "$mode" = check ]; then
	echo "formula drifted from tmux-og ${main_sha:0:7} (tmux $rev):" >&2
	render "$main_sha" | diff -u "$FORMULA" - >&2 || true
	exit 1
fi

mkdir -p "$(dirname "$FORMULA")"
render "$main_sha" >"$FORMULA"
echo "formula rewritten for tmux $rev, tmux-og ${main_sha:0:7}"
