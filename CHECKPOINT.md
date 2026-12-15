# Lomirium 0.1.0 Alpha (Horizon) — Session Recovery Checkpoint

Generated: 2026-12-15T04:39:00Z (P0 Recovery Snapshot — prior to Toucharium -> Lomirium migration & upstream patch integration)
Workspace: `/home/antigravity/Toucharium` (branch `toucharium/horizon-0.1.0-alpha`, upstream Kernarium base `66be6aed2249be376ee43760ae4b54e72cc95b9e`)

---

## 1. Estado Encontrado na Recuperação (P0)

- **Processos ativos**: Nenhum processo residual (`qemu`, `dpkg`, `mkfs`, `zstd`, `apt`) ativo.
- **Espaço em disco**: 79 GiB livres em `/home/antigravity` (`15G` usados de `98G`).
- **Branch Git atual**: `toucharium/horizon-0.1.0-alpha` baseada em `upstream/main` (`66be6aed2` — `imxieyi/Kernarium`).
  - Upstream `imxieyi/Kernarium` `main` remoto atual: `7c5d3382c3bdda81eb94c5da0f95de3b5493b41e`.
  - Referência upstream `kobewang126/Kernarium` `release` (tag `v3.0`): `c86faa29ce00dda0aa63b7010b2c725fff12a32d` (verificada disponível).
- **Alterações não commitadas preservadas neste checkpoint**:
  - Modificados: `.gitignore`, `Kernarium/Runtime/KernariumRuntime.h`, `Kernarium/Runtime/KernariumRuntime.mm`, `README.md`, `tests/unit/kernarium/display_edges_tests.cpp`, `tests/unit/kernarium/loader_memory_pressure_tests.mm`, `tools/rootfs/boot-ramdisk/README.md`, `tools/rootfs/boot-ramdisk/init`.
  - Novos: `.github/`, `BUILD.md`, `CHANGELOG.md`, `COMPATIBILITY.md`, `PORTING.md`, `Toucharium/`, `kernel/mainline-6.18/config/toucharium-apparmor.fragment`, `manifests/rootfs-manifest.json`, `sideload/toucharium-source.json`, `sideload/toucharium.png`, `tests/tooling/rootfs/test_boot_ramdisk_persist.py`, `tools/rootfs/toucharium/`.

---

## 2. Artefatos Gerados e Verificados (Integridade SHA-256)

Todos os artefatos abaixo foram verificados com `sha256sum -c` e `stat` em 2026-12-15:

| Artefato | Caminho Local | Tamanho (bytes) | SHA-256 | Status |
|---|---|---|---|---|
| RootFS TAR.ZST | `.build/toucharium-rootfs/Toucharium-RootFS-arm64.tar.zst` | `614754455` (587 MiB) | `560b7b658ae1bd2f517b3aae03225bd7f45bf7819a7095727214fd3dfdd96687` | **OK (`sha256sum -c`)** |
| RootFS EROFS (`lz4hc,9`) | `.build/toucharium-rootfs/Toucharium-RootFS-arm64.erofs` | `1045823488` (998 MiB) | `701acac3658a09e8a0a8e14575a5a6c73dc65632d253232942632d7e860e1572` | **OK (`sha256sum -c` + `fsck.erofs`)** |
| Manifesto de pacotes | `.build/toucharium-rootfs/installed-packages.tsv` | `58 KiB` | — | **1.108 pacotes ARM64 (`install ok installed`)** |
| Manifesto RootFS | `manifests/rootfs-manifest.json` | JSON v1 | Refere-se aos hashes acima | **Criado (aguarda migração para Lomirium)** |
| Kernel ARM64 QEMU | `.build/qemu-boot/Image` | `57 MiB` | — | **Pronto (`linux-image-6.8.0-155-generic`)** |
| Initrd QEMU | `.build/qemu-boot/initrd.cpio.gz` | `141 MiB` | — | **Requer `modules.dep` para `.ko` descomprimidos** |
| Wallpaper OLED 3200×3200 | `tools/rootfs/toucharium/branding/toucharium-horizon-oled.png` | `934 KiB` | — | **Pronto e validado visualmente** |

### Caches Preservados (NÃO apagar / NÃO baixar novamente)
- **APT ARM64 `.deb`s**: `.build/toucharium-rootfs/cache/apt-archives/` (**1.043 pacotes**).
- **RootFS descompactado e configurado**: `.build/toucharium-rootfs/work/rootfs/` (**1.108 pacotes 100% configurados**).
- **Apps OpenStore Click (9 pacotes preservados)**: `.build/toucharium-rootfs/cache/clicks/` (`calculator`, `calendar`, `clock`, `filemanager`, `gallery`, `music`, `openstore`, `terminal`, `weather`).
- **Kernel `.deb`s QEMU**: `.build/qemu-boot/debs/` (`linux-image`, `linux-modules`, `linux-modules-extra`, `busybox-static`).
- **Logs QEMU**: `.build/qemu-boot/qemu-boot1-serial.log`, `.build/qemu-boot/boot-report.json`.
- **Screenshots existentes**: `Screenshots/` vazio (ainda não houve captura gráfica bem-sucedida).

---

## 3. Últimos Erros Encontrados e Correções Realizadas

1. **Unprivileged `chown` -> `EINVAL`**: Resolvido com `tools/rootfs/toucharium/fakechown.c` compilado para x86_64 e aarch64 (`libfakechown.so`, removido antes do empacotamento; UIDs/GIDs/SUID restaurados por `finalize-tar.py --unprivileged`).
2. **`rsync -a` sobrescrevendo symlink `/lib -> usr/lib`**: Resolvido movendo `overlay/lib/netplan` para `overlay/usr/lib/netplan` e usando `rsync -aK`.
3. **`mkfs.erofs 1.7.1` sem suporte a `zstd`**: Alterado para `-zlz4hc,9` (compatível com Linux 6.8 e 6.18).
4. **Apps Click (`PermissionError` em `os.setgroups()` dentro de userns)**: Adiados conforme instrução; todos os 9 `.click` preservados em cache.
5. **QEMU Boot Tentativa 1 (`devtmpfs: Device or resource busy`)**: Kernel Ubuntu tem `CONFIG_DEVTMPFS_MOUNT=y`. Corrigido em `tools/rootfs/boot-ramdisk/init` verificando `/proc/mounts` antes de montar `/dev`, `/proc`, `/sys`.
6. **QEMU Boot Tentativa 2 (`mount /dev/vda on /lower failed: No such device`)**: Módulos Ubuntu 24.04 são `.ko.zst` e BusyBox `modprobe` só carrega `.ko` (não `.ko.zst`). Módulos essenciais já foram descomprimidos em `.build/qemu-boot/initrd/lib/modules/6.8.0-155-generic/`, mas o comando interrompido pela cota falhou ao procurar `modules.dep` porque o host não possui `/usr/sbin/depmod` (BusyBox no initrd ou script Python de dependências/carregamento `insmod` resolve imediatamente).

---

## 4. Comandos de Retomada Rápida

```bash
# Reempacotar rootfs sem baixar nem reconfigurar os 1.108 pacotes:
INSTALL_CLICKS=0 RESUME_FROM_STEP5=1 bash tools/rootfs/toucharium/build-rootfs.sh

# Validar sintaxe/contrato do projeto iOS SwiftUI e runtime C++:
python3 tools/rootfs/toucharium/validate-ios-project.py
python3 -m unittest tests/tooling/rootfs/test_boot_ramdisk_persist.py -v

# Executar boot ARM64 no QEMU (após gerar modules.dep / ordem insmod no initrd):
python3 tools/rootfs/toucharium/test-qemu-boot.py \
    --erofs .build/toucharium-rootfs/Toucharium-RootFS-arm64.erofs \
    --kernel-dir .build/qemu-boot \
    --screenshots-dir Screenshots \
    --report-json .build/qemu-boot/boot-report.json
```

---

## 5. Estado Real de Cada Componente

- **Confirmado (Linux host)**:
  - Build do rootfs ARM64 Ubuntu Touch 24.04-2.x (1.108 pacotes configurados), EROFS `lz4hc,9` (`fsck.erofs` OK) e `.tar.zst` (SHA-256 OK).
  - Contrato C/C++ `KernariumRuntime.h` (`KERNARIUM_RUNTIME_API_VERSION = 58U`, `g++ -std=c++20 -fsyntax-only` OK).
  - Testes unitários de `boot-ramdisk/init` (`test_boot_ramdisk_persist.py`: 5/5 OK) e validação estática do projeto iOS (`validate-ios-project.py`: OK).
  - Kernel ARM64 6.8.0-155 inicia no QEMU `virt` e detecta `vda` (EROFS 997 MiB) e `vdb` (ext4 2 GiB).
- **Ainda NÃO verificado**:
  - Montagem EROFS + `switch_root` + `systemd` + `D-Bus` + `LightDM` + `Mir` + `Lomiri` ao vivo no QEMU.
  - Captura de screenshots reais do Lomiri/branding.
  - Integração seletiva dos drivers/patches open-source de `kobewang126/Kernarium` (`release`).
  - Migração completa para **Lomirium** (`space.dksocial.lomirium`, SVG mestre **Horizon**, hostname `lomirium`).
  - Compilação Xcode / iOS Simulator / IPA (requer runner macOS com Xcode — indisponível neste host Linux x86_64).
  - Execução no runtime Kernarium em iPhone 16 / iOS 27.3 físico (pendente de dispositivo físico).

---

## 6. Próximas Etapas (Ordem Obrigatória)

1. **P0 (agora)**: Commit incremental do estado recuperado no Git local.
2. **P1**: Inspecionar `kobewang126/Kernarium` (`release` / `v3.0`) e `toucharium-site/image-guide.html`, verificar licenças, documentar em `UPSTREAM.md` e integrar seletivamente patches compatíveis de boot/gráficos/input/Mir/Lomiri.
3. **P2**: Corrigir carregamento de módulos `.ko` no initrd QEMU e validar boot completo (kernel → EROFS → OverlayFS ext4 persistente → `systemd` → `D-Bus` → `LightDM` → `Mir` → `Lomiri` + screenshots reais QMP + persistência pós-reboot).
4. **P3**: Migrar identidade completa para **Lomirium** (`space.dksocial.lomirium`, `Lomirium OS`, hostname `lomirium`), integrar SVG mestre oficial **Horizon** + todas as variantes + prancha PNG, atualizar branding persistente e reempacotar EROFS/TAR.ZST + manifesto com novos hashes.
5. **P4**: Validar projeto SwiftUI/Xcode, runtime Kernarium e testes unitários/integração; preparar workflows GitHub Actions para macOS/Xcode e Linux.
6. **P5**: Organizar distribuição final (`README.md` EN + PT-BR, `TEST-REPORT.md`, `UPSTREAM.md`, `CHECKPOINT.md`, `Branding/`, `Screenshots/`, `Logs/`, `Distribution/`, `Lomirium-Source.zip`, `SHA256SUMS`).
