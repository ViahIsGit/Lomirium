<p align="center">
  <img src="Branding/Lomirium-Horizon-Transparent.svg" alt="Logo Lomirium Horizon" width="160" />
</p>

<h1 align="center">Lomirium</h1>

<p align="center">
  <strong>Lomirium — Ubuntu Touch on iOS. Free and open source.</strong><br/>
  Versão <code>0.1.3-alpha</code> (Codename: <strong>Horizon</strong>) · Build Experimental · Mantido pela <strong>DKLabs</strong><br/>
  Bundle ID: <code>space.dksocial.lomirium</code> · Hostname: <code>lomirium</code> · Licença: <code>GPL-2.0-or-later</code>
</p>

<p align="center">
  <a href="README.md">English</a> ·
  <a href="BUILD.md">Guia de Compilação</a> ·
  <a href="PORTING.md">Portabilidade</a> ·
  <a href="COMPATIBILITY.md">Compatibilidade</a> ·
  <a href="TEST-REPORT.md">Relatório de Testes</a> ·
  <a href="UPSTREAM.md">Créditos Upstream</a> ·
  <a href="CHECKPOINT.md">Checkpoint</a>
</p>

## 0.1.3 Alpha — Teclado

O app recupera o foco do teclado na tela quando a sessão aparece e reserva espaço para ele. O Ubuntu Touch mantém o Maliit disponível com o dispositivo de teclado virtual, incluindo uma migração única para instalações existentes. A validação em iPhone físico continua pendente.

## 0.1.2 Alpha — Horizon Hotfix

Instale o IPA build 4 e use a EROFS da mesma release. O Bundle ID continua `space.dksocial.lomirium`. Faça backup com o Ubuntu desligado. Use **Settings → Storage → Import Compatible Image** para trocar a EROFS e manter o disco de dados. [Downloads da release](https://github.com/ViahIsGit/Lomirium/releases/tag/v0.1.2-alpha)

- **Gráficos.** Selecione **Automatic (VirGL + fallback)**. O Ubuntu testa o VirtIO GPU pelo DRM, desenha via EGL e GBM e seleciona VirGL quando a renderização funciona. O iPhone usa o caminho Metal do Kernarium. A interface pode usar llvmpipe se a GPU falhar. **Developer Tools → Graphics** mostra o resultado da sondagem.
- **Desempenho.** Em modo adaptativo, o interpretador e o renderizador por software usam até 65% da escala nativa. O modo **Native Screen** continua disponível. O cache de shaders do Andarium foi ativado no Lomirium.
- **JIT.** Com a VM desligada, abra **Settings → JIT & Execution Engine → Connect External JIT Provider**. Conecte ao processo indicado um provedor que implemente o protocolo de memória executável do Kernarium e volte ao app. Aguarde **JIT Ready**. O StikDebug tem atalho próprio. Provedores que só anexam ou se desconectam sem preparar a região precisam de integração adicional. O interpretador continua sendo o caminho padrão.
- **Rede.** O NetworkManager configura o IP e o DNS por DHCP na Ethernet virtual. O Ubuntu usa a conexão ativa do iPhone, incluindo Wi-Fi. A atualização migra o resolvedor local inválido das imagens antigas e preserva configurações manuais.
- **Apps.** O Morph Browser e os Ajustes do Ubuntu Touch iniciam no Wayland do Lomiri. A imagem inclui Galculator, Mousepad, Ristretto e Xarchiver para cálculos, texto, imagens e arquivos compactados.
- **Identidade.** O Launcher, a tela Sobre e o splash usam a marca Horizon do Lomirium.

[Relatório técnico e validação](HORIZON-HOTFIX.md). As tabelas históricas abaixo incluem resultados da versão anterior.
---

> [!WARNING]
> Esta é uma versão alpha. O IPA do Actions precisa de assinatura compatível para instalar no iPhone. Os resultados em QEMU e a validação pendente em hardware estão no [relatório técnico](HORIZON-HOTFIX.md).

## Visão Geral

O **Lomirium** é um aplicativo nativo para **iOS (iOS 26.0+)** escrito em **SwiftUI**, totalmente **gratuito e open source**, desenvolvido pela **DKLabs** com o objetivo de executar um sistema **Ubuntu Touch ARM64 real** (`24.04-2.x` mainline) localmente e offline no dispositivo — **sem jailbreak**, **sem LiveContainer**, **sem anúncios ou paywalls**, e **sem WebView ou streaming de servidores remotos**.

Ao invés de simular visualmente a interface, o Lomirium executa um **kernel Linux ARM64 real** sobre a infraestrutura open source do [**Kernarium**](https://github.com/imxieyi/Kernarium), inicializando o userspace oficial do Ubuntu 24.04.5 LTS + UBports Ubuntu Touch 24.04-2.x (`systemd`, `D-Bus`, `udev`, `LightDM`, compositor **Mir**, shell **Lomiri**, Qt5/Qt6, Maliit e Mesa).

---

## Arquitetura Técnica

```text
Lomirium.app (space.dksocial.lomirium — SwiftUI nativo, iOS 26.0+)
├── Interface Nativa SwiftUI (Dark OLED, Liquid Glass, #8B5CF6 + coral/laranja)
│   ├── Tela Inicial (status, preview da sessão, Start/Stop/Restart, JIT, armazenamento)
│   ├── Assistente de Instalação (manifesto versionado, download retomável, SHA-256, importação local)
│   ├── Sessão Gráfica (multitouch, teclado virtual/Bluetooth, mouse/trackpad, rotação, tela cheia)
│   ├── Configurações (10 seções: Performance, Display, Storage, Input, Audio, Network, JIT, Advanced, Dev Tools, About)
│   └── Ferramentas de Desenvolvedor (console do kernel, logs, diagnóstico Mir/Lomiri, Export Logs, Recovery Mode)
├── LomiriumCore (SwiftPM — manifesto, storage, máquina de instalação, JIT, telemetria, protocolo VSOCK)
├── GuestHost (display, entrada multitouch/teclado/mouse e carregador de runtime upstream)
├── Kernarium Runtime (API 58 — KRuntime_6_18_4K, MesaEGL, MesaGallium, KosmicKrisp)
│   ├── Kernel Linux 6.18 ARM64 em User-Mode Linux (com CONFIG_SECURITY_APPARMOR=y)
│   ├── Execução ARM64 por interpretador (sem JIT obrigatório) + JIT opcional (ex.: StikDebug)
│   ├── Pipeline Gráfico: Virtio-GPU (Virgl → Zink → KosmicKrisp → Metal) + fallback Mesa LLVMpipe
│   ├── Armazenamento: RootFS EROFS somente leitura + camada persistente ext4 (ext4-persist com e2fsck)
│   ├── Rede e Ponte Host-Guest: SLiRP user-mode + agente AF_VSOCK (porta 5600)
└── Lomirium OS — Ubuntu Touch 24.04-2.x ARM64 (1.108 pacotes)
    ├── Ubuntu 24.04.5 LTS (Noble ARM64) + repositórios UBports 24.04-2.x
    ├── systemd, D-Bus, udev, NetworkManager, PulseAudio, repowerd, AccountsService
    ├── LightDM, Mir (lomiri-system-compositor), Wayland, Qt, Maliit, Lomiri
    └── Camada de branding persistente Lomirium OS (Horizon Dark OLED)
```

---

## Identidade Visual — Horizon

A marca **Horizon** representa as três camadas arquiteturais do sistema (runtime nativo, Linux convidado e Ubuntu Touch) coroadas pelo arco do horizonte. Os ativos vetoriais e variantes oficiais ficam em [`Branding/`](Branding/).

<p align="center">
  <img src="Branding/Branding-Preview.png" alt="Prancha de variações da identidade Horizon do Lomirium" width="760" />
</p>

### Branding Persistente do Lomirium OS

O sistema convidado recebe uma camada de identidade aplicada de forma idempotente via [`apply-branding.sh`](tools/rootfs/toucharium/apply-branding.sh):

* **Nome de exibição**: `Lomirium OS` · **Versão**: `0.1.2 Alpha` · **Codename**: `Horizon` · **Hostname**: `lomirium`
* **Tema padrão**: Escuro (`SuruDark` / `prefer-dark`) com cor de destaque roxa (`#8B5CF6`) e wallpaper exclusivo OLED `3200×3200` (`/usr/share/backgrounds/lomirium-horizon-oled.png`)
* **Splash e Launcher**: tema Plymouth `lomirium`, logo monocromática Horizon no launcher e banners About co-branded
* **Comportamento seguro**: aplicado automaticamente para novas contas de usuário, totalmente funcional offline, permite que o usuário troque o wallpaper e preferências sem ser sobrescrito em atualizações, e preserva integralmente `ID=ubuntu`, `ID_LIKE=debian` e `VERSION_CODENAME=noble` para total compatibilidade com APT/Ubuntu/UBports.

---

## Estado Real de Verificação

| Componente | Estado Atual | Evidência Técnica |
|---|---|---|
| **RootFS ARM64 (`24.04-2.x`, 1.108 pacotes)** | **Verificado (Linux + QEMU serial)** | EROFS `lz4hc,9` (`1.045.880.832` bytes, `fsck.erofs` OK) + TAR.ZST (`614.868.966` bytes), hashes SHA-256 validados |
| **Overlay Persistente (`ext4-persist`)** | **Verificado (QEMU + testes unitários)** | `UML_BOOT_PERSIST_FORMAT` no 1º boot e `UML_BOOT_PERSIST_CHECK` + `e2fsck` no 2º boot sem reformatar; `5/5` testes em `test_boot_ramdisk_persist.py` |
| **Kernel Linux ARM64, `systemd`, `D-Bus`, `LightDM`, `Mir`** | **Verificado via console serial (QEMU)** | `Linux 6.8.0-155-generic aarch64`, `systemd 255.4`, `NetworkManager` (`10.0.2.15/24`), `LightDM 1.30.0`, `Mir 1.8.2` (`540x960`, Mesa EGL 1.5 + LLVMpipe) |
| **Branding Persistente do Lomirium OS** | **Verificado ao vivo no convidado** | `hostname=lomirium`, `PRETTY_NAME`, GSettings dark/`#8B5CF6`/wallpaper, herança para novo usuário `brandtest` e override persistente |
| **App SwiftUI (`Lomirium/`) + Contrato C/C++ Kernarium** | **Validado estaticamente; CI macOS em andamento** | 23 arquivos Swift validados contra 278 símbolos C do Kernarium (API 58), plists, `Horizon.icon` e `Assets.xcassets` |
| **Sessão Gráfica Lomiri (Renderização na Tela)** | **Experimental (NÃO validado)** | Aguardando validação em dispositivo iOS físico sobre o backend nativo Metal/KosmicKrisp/Zink do Kernarium |

---

## Recursos Implementados

* **Execução local e offline**: após o download e verificação SHA-256 do rootfs EROFS, o sistema inicializa sem internet e sem servidor remoto.
* **Sem jailbreak e sem LiveContainer**: utiliza apenas entitlements padrão compatíveis com sideload (`extended-virtual-addressing` e `increased-memory-limit`).
* **JIT opcional e controle de desempenho**: inicializa em modo interpretador sem exigir JIT, com detecção real de disponibilidade, suporte opcional a StikDebug, presets de desempenho, ajuste de memória/vCPUs/resolução e telemetria real de memória, FPS e estado térmico do iOS.
* **Gerenciamento completo de sistema e armazenamento**: download com retomada, verificação SHA-256 em streaming, recuperação de instalações interrompidas, backup/restauração, importação local de imagens EROFS, redimensionamento seguro de disco e reset de fábrica com confirmação.
* **Ferramentas de Diagnóstico integradas (`Developer Tools`)**: console do kernel/serial (`ttyS0`), consulta ao vivo do agente `toucharium-agent` (`AF_VSOCK` porta 5600) para status de serviços Mir/Lomiri/DRM, exportação de logs via `ShareLink` e inicialização em **Recovery Mode** (`rescue.target`) preservando os dados do usuário.

---

## Limitações Conhecidas

* **Interface gráfica em estágio experimental**: a renderização visual completa do Lomiri ainda não foi confirmada em dispositivo iOS físico.
* **Hardware móvel virtualizado**: serviços de modem celular, telefonia, GPS, NFC e câmera não estão presentes no convidado virtualizado e são tratados de forma não bloqueante no boot.
* **Aplicativos Click opcionais**: os 9 pacotes `.click` da OpenStore (calculadora, calendário, relógio, gerenciador de arquivos, galeria, música, OpenStore, terminal e clima) estão preservados para instalação em ambiente compatível com `os.setgroups()`.
* **Compatibilidade de versão**: requer iOS `26.0` ou superior (API do runtime Kernarium + Metal 4 / KosmicKrisp no dispositivo).

---

## Documentação Complementar

* [BUILD.md](BUILD.md) — Guia de compilação do runtime Kernarium, aplicativo iOS e rootfs ARM64
* [PORTING.md](PORTING.md) — Detalhes técnicos da adaptação mainline do Ubuntu Touch `24.04-2.x`
* [COMPATIBILITY.md](COMPATIBILITY.md) — Matriz de compatibilidade de kernel, gráficos, entrada e subsistemas
* [TEST-REPORT.md](TEST-REPORT.md) — Relatório completo com separação explícita entre Linux host, QEMU e iOS
* [UPSTREAM.md](UPSTREAM.md) — Inventário de repositórios upstream, commits, arquivos reaproveitados e licenças
* [CHANGELOG.md](CHANGELOG.md) — Histórico de alterações do projeto
* [CHECKPOINT.md](CHECKPOINT.md) — Registro atualizado de artefatos, hashes SHA-256 e estado da build

---

## Créditos Upstream e Licença

O **Lomirium** é software livre distribuído sob a licença **GNU General Public License v2.0 ou posterior (`GPL-2.0-or-later`)** — consulte [LICENSE](LICENSE).

O projeto preserva integralmente os avisos de copyright e baseia-se nos seguintes projetos open source:

* [**Kernarium & Andarium**](https://github.com/imxieyi/Kernarium) (`GPL-2.0-or-later`, commit base `66be6aed2249be376ee43760ae4b54e72cc95b9e`) — runtime User-Mode Linux ARM64 para Darwin/iOS, pipeline Metal/KosmicKrisp/Zink e componentes `GuestHost`.
* [**kobewang126/Kernarium (`release`)**](https://github.com/kobewang126/Kernarium/tree/release) (`GPL-2.0-or-later`, commit `c86faa29ce00dda0aa63b7010b2c725fff12a32d`) — adaptações seletivas de compatibilidade Ubuntu Touch/Mir/input/locale/display documentadas individualmente em [UPSTREAM.md](UPSTREAM.md).
* **Ubuntu 24.04.5 LTS**, **UBports Foundation (Ubuntu Touch 24.04-2.x & Lomiri)**, **Canonical Mir**, **Qt**, **Maliit** e **Mesa**.

---

<p align="center">
  <strong>Lomirium 0.1.2 Alpha — Horizon Hotfix</strong><br/>
  Made by DKLabs · Powered by open source.
</p>
