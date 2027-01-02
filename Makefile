# Assemblium - 100% Pure x86-64 Assembly Web Browser
# Zero C, zero libc, zero shared libraries (Linux); pure NASM on Windows x64 & macOS x64 (Rosetta 2).

NASM       := nasm
LD         := ld
STRIP      := strip
LLD_LINK   := lld-link

NASM_FLAGS := -f elf64 -Iinclude/
NASM_DBG   := -f elf64 -g -F dwarf -Iinclude/
NASM_WIN64 := -f win64 -Iinclude/
NASM_MACOS := -f macho64 -Iinclude/

LD_FLAGS   := --nostdlib -static -z noexecstack -z noseparate-code -z max-page-size=0x1000 --gc-sections

# 51 shared pure x86-64 NASM modules (zero raw syscalls, 0 dir32 relocs, System V AMD64 ABI)
SRCS_COMMON := \
	src/main.asm \
	src/sys/extensions.asm \
	src/mem.asm \
	src/util.asm \
	src/net/dns.asm \
	src/net/x509.asm \
	src/net/mlkem768.asm \
	src/net/tls13.asm \
	src/net/quic.asm \
	src/net/h3.asm \
	src/net/h2.asm \
	src/net/inflate.asm \
	src/net/brotli.asm \
	src/net/http.asm \
	src/net/vp8_enc.asm \
	src/net/webrtc.asm \
	src/net/cdp.asm \
	src/net/mcp.asm \
	src/net/serve.asm \
	src/dom/html.asm \
	src/dom/css.asm \
	src/js/regex.asm \
	src/js/es_std.asm \
	src/js/modules.asm \
	src/js/sw.asm \
	src/js/vm.asm \
	src/js/jit.asm \
	src/js/wasm.asm \
	src/js/wasm_jit.asm \
	src/js/wasi.asm \
	src/render/png.asm \
	src/render/jpeg.asm \
	src/render/gif.asm \
	src/render/svg.asm \
	src/render/vp8.asm \
	src/render/h264.asm \
	src/render/aac.asm \
	src/render/audio_dec.asm \
	src/render/mp4.asm \
	src/render/woff.asm \
	src/render/woff2.asm \
	src/render/font.asm \
	src/render/ttf.asm \
	src/render/fb.asm \
	src/render/canvas.asm \
	src/render/webgl.asm \
	src/render/webgpu.asm \
	src/render/pdf.asm \
	src/render/pdf_view.asm \
	src/render/layout.asm \
	src/render/a11y.asm \
	src/render/devtools.asm \
	src/media/audio.asm \
	src/cli/markdown.asm \
	src/ui/textedit.asm

SRCS_LINUX := \
	src/sys.asm \
	src/sys/threads.asm \
	src/sys/ipc.asm \
	src/sys/isolation.asm \
	src/sys/alsa.asm \
	src/sys/storage.asm \
	src/render/x11.asm \
	src/render/wayland.asm \
	src/ui/clipboard.asm

SRCS_WIN64 := \
	src/sys/win64/sys_win64.asm \
	src/sys/win64/win32_gui.asm \
	src/sys/win64/win64_threads.asm \
	src/sys/win64/win64_audio.asm \
	src/sys/win64/win64_storage.asm \
	src/sys/win64/win64_isolation.asm \
	src/sys/win64/win64_clipboard.asm

SRCS_MACOS := \
	src/sys/macos/sys_macos.asm \
	src/sys/macos/cocoa_gui.asm \
	src/sys/macos/macos_threads.asm \
	src/sys/macos/macos_audio.asm \
	src/sys/macos/macos_storage.asm \
	src/sys/macos/macos_isolation.asm \
	src/sys/macos/macos_clipboard.asm

SRCS       := $(SRCS_COMMON) $(SRCS_LINUX)
OBJS       := $(patsubst src/%.asm,build/rel/%.o,$(SRCS))
DBG_OBJS   := $(patsubst src/%.asm,build/dbg/%.o,$(SRCS))
WIN64_OBJS := $(patsubst src/%.asm,build/win64/%.obj,$(SRCS_COMMON) $(SRCS_WIN64))
MACOS_OBJS := $(patsubst src/%.asm,build/macos/%.o,$(SRCS_COMMON) $(SRCS_MACOS))

WIN64_LIBS := kernel32.lib ws2_32.lib user32.lib gdi32.lib bcrypt.lib crypt32.lib winmm.lib
MACOS_SDK  ?= $(shell xcrun --show-sdk-path 2>/dev/null)
MACOS_LD_FLAGS := -arch x86_64 -platform_version macos 13.0 13.0 -e _main -dead_strip \
	-exported_symbol _main -no_function_starts -no_data_in_code_info \
	$(if $(MACOS_SDK),-syslibroot $(MACOS_SDK)) \
	-lSystem -lobjc -framework AppKit -framework CoreGraphics -framework Foundation -framework AudioToolbox

.PHONY: all clean distclean test bench bench-chromium verify release windows macos

all: assemblium assemblium-debug

build/rel/%.o: src/%.asm include/syscall.inc include/abi.inc
	@mkdir -p $(dir $@)
	$(NASM) $(NASM_FLAGS) $< -o $@

build/dbg/%.o: src/%.asm include/syscall.inc include/abi.inc
	@mkdir -p $(dir $@)
	$(NASM) $(NASM_DBG) $< -o $@

build/win64/%.obj: src/%.asm include/syscall.inc include/abi.inc
	@mkdir -p $(dir $@)
	$(NASM) $(NASM_WIN64) $< -o $@

build/macos/%.o: src/%.asm include/syscall.inc include/abi.inc
	@mkdir -p $(dir $@)
	$(NASM) $(NASM_MACOS) $< -o $@

assemblium-debug: $(DBG_OBJS)
	$(LD) $(LD_FLAGS) -o $@ $^

assemblium: $(OBJS)
	$(LD) $(LD_FLAGS) -o $@ $^
	$(STRIP) --strip-all --remove-section=.comment --remove-section=.note.gnu.property $@ 2>/dev/null || $(STRIP) --strip-all $@

build/win64/assemblium.res: windows/assemblium.rc windows/assemblium.manifest
	@mkdir -p build/win64
	llvm-rc /I windows /FO $@ $<

windows: assemblium.exe

assemblium.exe: $(WIN64_OBJS) build/win64/assemblium.res
	$(LLD_LINK) /subsystem:console /entry:_start /nodefaultlib /opt:ref /opt:icf /out:$@ $^ $(WIN64_LIBS)

macos: assemblium-macos-x64

assemblium-macos-x64: $(MACOS_OBJS)
	$(LD) $(MACOS_LD_FLAGS) -o $@ $^
	$(STRIP) $@ 2>/dev/null || $(STRIP) -x $@ 2>/dev/null || true
	codesign -s - --force --entitlements macos/entitlements.plist $@

verify: assemblium
	@echo "=== Binary Verification ==="
	@ls -lh assemblium
	@wc -c assemblium
	@echo "--- ldd ---"
	@ldd ./assemblium 2>&1 || true
	@echo "--- readelf -d ---"
	@readelf -d ./assemblium

test: assemblium
	@python3 tests/run_all.py

bench: assemblium
	@bash scripts/bench.sh

bench-chromium: assemblium
	@python3 benchmarks/run_chromium_bench.py

release: assemblium
	@mkdir -p build/release/assemblium-v0.11.0-linux-x86_64
	@cp assemblium LICENSE README.md BENCHMARKS.md Dockerfile build/release/assemblium-v0.11.0-linux-x86_64/
	@tar -czf build/release/assemblium-v0.11.0-linux-x86_64.tar.gz -C build/release assemblium-v0.11.0-linux-x86_64
	@(cd build/release && sha256sum assemblium-v0.11.0-linux-x86_64.tar.gz > SHA256SUMS)
	@ls -lh build/release/assemblium-v0.11.0-linux-x86_64.tar.gz
	@cat build/release/SHA256SUMS

clean:
	rm -rf build/rel build/dbg build/win64 build/macos build/release assemblium assemblium-debug assemblium.exe assemblium-macos-x64 tests/crypto_test

distclean:
	rm -rf build assemblium assemblium-debug assemblium.exe assemblium-macos-x64 tests/crypto_test
