# Lomirium 0.1.0 Alpha (Horizon) — Session Recovery Checkpoint

Generated: 2026-12-15T06:25:00Z (Pre-Graphics-Fix Incremental Checkpoint)
Workspace: `/home/antigravity/Toucharium` (branch `toucharium/horizon-0.1.0-alpha`, upstream Kernarium base `66be6aed2249be376ee43760ae4b54e72cc95b9e`)

---

## 1. Estado Real dos Componentes

### Concluído e Verificado (Linux x86_64 host + QEMU ARM64 TCG)
- **P0 (Preservação)**: Baseline commitado em `380aaf005`; 1.043 pacotes APT `.deb` preservados em `.build/toucharium-rootfs/cache/apt-archives/`; 9 apps OpenStore `.click` preservados em `.build/toucharium-rootfs/cache/clicks/`.
- **P1 (Upstream GPL-2.0-or-later)**: `kobewang126/Kernarium` `release` (`c86faa29ce00dda0aa63b7010b2c725fff12a32d`) analisado e documentado em `UPSTREAM.md`. Verificado match byte-a-byte da ABI Mesa 24.0.9 (`libgbm.so.1.0.0`, `libEGL_mesa.so.0.0.0`).
- **P3 (Identidade Lomirium + SVG Horizon)**:
  - SVG mestre oficial salvo em `Branding/Lomirium-Horizon.svg` + 6 variantes + prancha `Branding/Branding-Preview.png` + `Branding/Lomirium-AppIcon-1024.png` (RGB opaco 1024×1024), todos validados visualmente.
  - App SwiftUI migrado para `Lomirium/` (`space.dksocial.lomirium`, `Lomirium.xcodeproj`, `LomiriumCore`, `Horizon.icon`, `AppIcon.appiconset`, workflows `.github/workflows/*.yml`, `Distribution/lomirium-source.json`, `manifests/rootfs-manifest.json`).
  - Validação estática iOS (`validate-ios-project.py`): OK; testes unitários `boot-ramdisk/init` (`test_boot_ramdisk_persist.py`): 5/5 OK; contrato C++20 `KernariumRuntime.h` (API 58): PASS.
- **RootFS ARM64 Lomirium OS 0.1.0 Alpha (1.108 pacotes Ubuntu Touch 24.04-2.x)**:
  - `.build/toucharium-rootfs/Lomirium-RootFS-arm64.tar.zst`: `614868966` bytes — SHA-256 `dd463496f756ae0f3b6ab6d924c7f84a50aa828385b5c1bba2e723027c729f39`
  - `.build/toucharium-rootfs/Lomirium-RootFS-arm64.erofs`: `1045880832` bytes (`lz4hc,9`, 57.487 inodes, `fsck.erofs` OK) — SHA-256 `c358ca9677ae99f64b7486e84b5b0f412866dd0b057a3554a73ea42c1bcf1f59`
- **QEMU ARM64 Boot 1 (`.build/qemu-boot/qemu-boot1-serial.log`) — Verificado via Serial**:
  - Kernel ARM64 `6.8.0-155-generic`, EROFS `/dev/vda` + OverlayFS ext4 persistente `/dev/vdb` (`UML_BOOT_PERSIST_FORMAT` no boot 1 e `UML_BOOT_PERSIST_CHECK` com `e2fsck` no boot 2, sem reformatar).
  - `systemd 255.4`, `D-Bus`, `udev`, `polkitd`, `upower`, `repowerd`, `NetworkManager` (`enp0s6 10.0.2.15/24`), `PulseAudio`, `accounts-daemon`, `lomirium-locale.service`, `toucharium-agent.sock`.
  - `LightDM 1.30.0` ativo, autenticou `phablet` (UID 32011) na sessão `c1` (`seat0`).
  - `lomiri-system-compositor` (Mir 1.8.2) abriu `/dev/dri/card0` (`virtio-gpu`), detectou `Output 1: Virtual connected, used`, modo `540x960`, inicializou `EGL 1.5 Mesa Project` + `llvmpipe` (OpenGL ES 3.2 Mesa 24.0.9) e abriu `/run/mir_socket`.
  - Branding persistente verificado ao vivo (`hostname=lomirium`, `PRETTY_NAME="Lomirium OS 0.1.0 Alpha (Horizon)"`, GSettings dark/OLED/`#8B5CF6`, herança para novo usuário `brandtest` e override de wallpaper pelo usuário preservando compatibilidade APT `ID=ubuntu`/`noble`).

---

## 2. Bloqueio Crítico Atual — Falha na Saída Gráfica QEMU

- **Sintoma confirmado**: QMP `screendump` capturou imagem `540x960` exibindo exclusivamente o texto placeholder do QEMU: **`"Display output is not active."`** — ou seja, **o teste gráfico NÃO passou**.
- **Evidências já coletadas antes da sessão interativa**:
  1. `/usr/share/glvnd/egl_vendor.d/` contém `10_libhybris.json` com prioridade maior que `50_mesa.json`, fazendo `eglinfo` (e possivelmente clientes EGL/Qt) falhar em `libhybris` (`cannot allocate memory in static TLS block` / `dlopen failed: library "libEGL.so" not found`).
  2. `liblomirium-mir-gpu.so` foi pré-carregado incondicionalmente nas units `lomiri-*.service.d/99-lomirium-gpu.conf`, embora no upstream `kobewang126/Kernarium` (`setup.py`) ele seja destinado ao caminho `native_gpu=True` (hardware Virgl/KosmicKrisp), não necessariamente ao fallback `llvmpipe` / QEMU 2D KMS.
  3. `/usr/libexec/lomiri-systemd-wrapper` faz `unset LIBGL_ALWAYS_SOFTWARE` e comenta `# Lomiri cannot work with software rendering`, enquanto `toucharium-device-init` grava `MESA_LOADER_DRIVER_OVERRIDE=kms_swrast` + `LIBGL_ALWAYS_SOFTWARE=1`.
  4. `lomiri` (o shell do usuário `phablet`) NÃO apareceu no `ps` no Boot 1 (apenas `lomiri-system-compositor` e `lomiri-system-compositor-spinner`); `/home/phablet/.xsession-errors` e o journal da unit `lomiri-full-greeter.service` ainda não foram inspecionados ao vivo.
  5. `getty@tty1.service` não estava mascarado (potencial conflito com `--vt 1` do `lomiri-system-compositor`).
  6. `test-qemu-boot.py` fazia `if "lomiri" in ps_gfx.lower()` (falsamente casando `lomiri-system-compositor`) e não rejeitava screenshots com placeholder `"Display output is not active."` ou quase-pretas.

---

## 3. Plano Imediato (Sessão Interativa Única no QEMU — Sem Reboots Cegos)

1. Manter **uma única instância QEMU ARM64** rodando com `.build/qemu-boot/userdata.ext4` (já populado), serial socket + QMP socket + `-device virtio-gpu-pci,id=gpu0,xres=540,yres=960`.
2. Coletar diagnóstico completo ao vivo: `/dev/dri`, `/sys/class/drm`, `lsmod`, `dmesg`, conectores/KMS DRM (`modetest` ou ioctl DRM), `eglinfo` (com e sem `50_mesa.json`), `systemctl status lightdm`, `systemctl --failed`, `journalctl -b -u lightdm`, `loginctl seat-status seat0`, `/home/phablet/.xsession-errors`, `systemctl --user status lomiri-full-greeter.service`, logs completos do Mir e Lomiri, e teste QMP `screendump` com `device`/`head` explícitos.
3. Validar em camadas isoladas (uma variável por vez):
   - Camada 1: Saída DRM/KMS direta (ativar scanout no `virtio-gpu-pci` e confirmar pixels reais no QMP `screendump`).
   - Camada 2: EGL/GBM + Mesa `llvmpipe` (testando `EGL_VENDOR_LIBRARY_FILENAMES` / `10_libhybris.json`).
   - Camada 3: `lomiri-system-compositor` (Mir) com e sem `MIR_MESA_KMS_DISABLE_MODESET_PROBE` / `MESA_LOADER_DRIVER_OVERRIDE`.
   - Camada 4: `lomiri` (`lomiri-full-greeter` / `lomiri-full-shell`) com e sem `liblomirium-mir-gpu.so`, até renderizar a interface real do Lomirium OS e responder a toque!
4. Aplicar correção mínima e limpa no rootfs (sem reconstruir os 1.108 pacotes; `INSTALL_CLICKS=0 RESUME_FROM_STEP5=1`), endurecer `test-qemu-boot.py` para rejeitar telas pretas/placeholders, preservar AppArmor na imagem final, atualizar docs/hashes e montar o release.

---

## 4. Comandos de Retomada

```bash
# Reempacotar rootfs sem baixar nem reconfigurar os 1.108 pacotes:
INSTALL_CLICKS=0 RESUME_FROM_STEP5=1 bash tools/rootfs/toucharium/build-rootfs.sh

# Validar projeto iOS SwiftUI e testes unitários de ramdisk:
python3 tools/rootfs/toucharium/validate-ios-project.py
python3 -m unittest tests/tooling/rootfs/test_boot_ramdisk_persist.py -v
```
