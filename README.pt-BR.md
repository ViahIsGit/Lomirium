<p align="center">
  <img src="Branding/Lomirium-Horizon-Transparent.svg" alt="Logo Lomirium Horizon" width="160" />
</p>

<h1 align="center">Lomirium</h1>

<p align="center">
  <strong>Lomirium — Ubuntu Touch on iOS. Free and open source.</strong><br/>
  <code>0.1.0-alpha</code> (Codename: <strong>Horizon</strong>) · Build Experimental · Mantido pela <strong>DKLabs</strong><br/>
  Bundle ID: <code>space.dksocial.lomirium</code> · Licença: <code>GPL-2.0-or-later</code>
</p>

<p align="center">
  <a href="README.md">English</a> ·
  <a href="BUILD.md">Guia de Compilação</a> ·
  <a href="TEST-REPORT.md">Relatório de Testes</a> ·
  <a href="UPSTREAM.md">Créditos Upstream</a> ·
  <a href="CHECKPOINT.md">Checkpoint</a>
</p>

---

> [!WARNING]
> **Build Experimental Alpha**: O boot do kernel Linux ARM64, overlay persistente EROFS + ext4, `systemd`, `D-Bus`, LightDM, Mir (`lomiri-system-compositor` `540x960` em Mesa EGL 1.5 / LLVMpipe) e branding persistente do Lomirium OS foram validados via console serial no QEMU ARM64. **A renderização gráfica do Lomiri ainda NÃO foi validada visualmente no QEMU nem em dispositivos iOS físicos.**

## Visão Geral

O **Lomirium** é um aplicativo iOS nativo em SwiftUI, gratuito e open source, mantido pela **DKLabs**, projetado para executar **Ubuntu Touch ARM64 real (`24.04-2.x` mainline)** — kernel Linux, `systemd`, `D-Bus`, **Mir**, **Lomiri**, Qt, Maliit e Mesa — **localmente e offline no iOS (iOS 26.0+)**, sem jailbreak, sem LiveContainer, sem anúncios ou paywalls e sem WebView ou streaming remoto.

Baseado no runtime open source [**Kernarium**](https://github.com/imxieyi/Kernarium) (`GPL-2.0-or-later`), com adaptações seletivas sob `GPL-2.0-or-later` documentadas em [UPSTREAM.md](UPSTREAM.md).

## Documentação

- [BUILD.md](BUILD.md) — Instruções de compilação do runtime, aplicativo iOS e rootfs Linux
- [PORTING.md](PORTING.md) — Notas técnicas do port mainline do Ubuntu Touch `24.04-2.x`
- [COMPATIBILITY.md](COMPATIBILITY.md) — Matriz de compatibilidade de subsistemas e recursos
- [TEST-REPORT.md](TEST-REPORT.md) — Relatório transparente de validações (Linux, QEMU e iOS)
- [UPSTREAM.md](UPSTREAM.md) — Créditos upstream, commits utilizados e licenças

## Créditos Upstream e Licença

Distribuído sob **GPL-2.0-or-later** ([LICENSE](LICENSE)), preservando todos os créditos de [**imxieyi/Kernarium**](https://github.com/imxieyi/Kernarium), adaptações seletivas de [**kobewang126/Kernarium**](https://github.com/kobewang126/Kernarium/tree/release) ([UPSTREAM.md](UPSTREAM.md)), **Ubuntu 24.04.5 LTS**, **UBports / Lomiri**, **Canonical Mir** e **Mesa**.
