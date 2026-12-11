class HeadphoneAudio < Formula
  desc "Menu bar Bluetooth music playback with automatic codec selection"
  homepage "https://github.com/pasichDev/homebrew-headphone-audio"
  url "https://github.com/pasichDev/homebrew-headphone-audio.git",
      tag: "v0.2.1", revision: "3c400ad628d99cceac07efd8bb491b5628b1e6ac"
  # libfreeaptx is included only when building with extended codecs.
  license all_of: ["MIT", "Apache-2.0", "LGPL-2.1-or-later"]
  head "https://github.com/pasichDev/homebrew-headphone-audio.git", branch: "main"

  option "with-extended-codecs", "Build LDAC, aptX HD and aptX from upstream sources"

  depends_on "cmake" => :build
  depends_on :macos
  on_macos do
    depends_on macos: :sonoma
  end

  resource "extended-codecs" do
    url "https://github.com/jonathanlu98/bluebloom.git",
        revision: "7c4b2fa03b2e785d13d5e650a30f8751dab54c1a"
  end

  def install
    odie "Headphone Audio needs macOS 14.2 or newer." if MacOS.version < "14.2"
    extended = build.with? "extended-codecs"
    if extended
      destination = buildpath/"vendor/bluebloom/third_party"
      resource("extended-codecs").stage do
        cp_r ["third_party/libldac", "third_party/libfreeaptx"], destination
      end
    end
    codecs = extended ? "ON" : "OFF"
    system "cmake", "-S", ".", "-B", "build", *std_cmake_args, "-DHEADPHONE_EXTENDED_CODECS=#{codecs}"
    system "cmake", "--build", "build"
    prefix.install "build/HeadphoneAudio.app"
    (bin/"headphone-audio").write <<~SH
      #!/bin/sh
      if [ "$#" -eq 0 ]; then
        exec /usr/bin/open "#{opt_prefix}/HeadphoneAudio.app"
      fi
      exec "#{opt_prefix}/HeadphoneAudio.app/Contents/MacOS/HeadphoneAudio" "$@"
    SH
    chmod 0755, bin/"headphone-audio"
  end

  test do
    # Apple's AAC encoder service is unavailable inside the Homebrew test sandbox.
    output = shell_output("#{bin}/headphone-audio --check-codecs --bundled")
    assert_match "SBC: 4 configurations passed", output
    system "/usr/bin/codesign", "--verify", "--deep", "--strict", prefix/"HeadphoneAudio.app"
  end
end
