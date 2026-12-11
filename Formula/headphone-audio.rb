class HeadphoneAudio < Formula
  desc "Menu bar Bluetooth music playback with automatic codec selection"
  homepage "https://github.com/pasichDev/homebrew-headphone-audio"
  url "https://github.com/pasichDev/homebrew-headphone-audio.git",
      tag: "v0.2.0", revision: "2f4e1ac663de8190e480cee8e693b35fc1d5d37a"
  version "0.2.0"
  license all_of: ["MIT", "Apache-2.0"]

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
    system "cmake", "-S", ".", "-B", "build", *std_cmake_args,
                    "-DHEADPHONE_EXTENDED_CODECS=#{extended ? "ON" : "OFF"}"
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
    output = shell_output("#{bin}/headphone-audio --check-codecs")
    assert_match "AAC: 4 configurations passed", output
    assert_match "SBC: 4 configurations passed", output
  end
end
