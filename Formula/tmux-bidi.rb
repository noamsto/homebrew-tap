class TmuxBidi < Formula
  desc "Terminal multiplexer with FriBidi bidirectional text layout"
  homepage "https://github.com/noamsto/tmux-og"
  url "https://github.com/tmux/tmux/archive/9c427b7d94110a6b7d6d4a651c84a10795bd677d.tar.gz"
  version "3.9-next-20261214-9c427b7"
  sha256 "6e90faa35eca5066475eb1907a5c27867a7c267b97630359285c3645750a2591"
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

  conflicts_with "tmux", because: "both install a `tmux` binary"

  patch do
    url "https://raw.githubusercontent.com/noamsto/tmux-og/604f5ff1a46381de010ae55d21f0e6bf4aab3901/patches/tmux-display-popup-control-client.patch"
    sha256 "78555ad48b9816a5a9a31bb96f23b898ce66d40369b8df131f00ad148d26a618"
  end

  patch do
    url "https://raw.githubusercontent.com/noamsto/tmux-og/604f5ff1a46381de010ae55d21f0e6bf4aab3901/patches/tmux-bidi-fribidi.patch"
    sha256 "4f8dd3c9f1c203ef6775ccdb597e6fe7e769e5e6363f44c4cf81b84342deab53"
  end

  patch do
    url "https://raw.githubusercontent.com/noamsto/tmux-og/604f5ff1a46381de010ae55d21f0e6bf4aab3901/patches/tmux-bidi-layout-cells.patch"
    sha256 "194529163d01d5adfa84e665d2144044286a6392c7849f1e622c04cfd9e49159"
  end

  patch do
    url "https://raw.githubusercontent.com/noamsto/tmux-og/604f5ff1a46381de010ae55d21f0e6bf4aab3901/patches/tmux-scroll-layout.patch"
    sha256 "b2a06f7497c989e25dda7c7d4cfc7e3d6d9bef1f07a13d5d1588b24f0dcbcce1"
  end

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
    assert_match "next-3.9", shell_output("#{bin}/tmux -V")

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
