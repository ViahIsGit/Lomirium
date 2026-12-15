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
> **Build Experimental Alpha**: O boot do kernel Linux ARM64, overlay persistente EROFS + ext4, `systemd`, `D-Bus`, LightDM, Mir (`lomiri-system-compositor` `540x960` em Mesa EGL 1.5 / LLVMpipe) e branding persistente do Lomirium OS foram validados via console serial no QEMU ARM64. **A renderização gráfica do Lomiri ainda NÃO foi validada visualmente no QEMU nem em iPhone físico.** O iPhone 16 (iOS 27.3, mínimo iOS 26.0) é o alvo prioritário de validação.

## Visão Geral

O **Lomirium** é um aplicativo iOS nativo em SwiftUI, gratuito e open source, mantido pela **DKLabs**, projetado para executar **Ubuntu Touch ARM64 real (`24.04-2.x` mainline)** — kernel Linux, `systemd`, `D-Bus`, **Mir**, **Lomiri**, Qt, Maliit e Mesa — **localmente e offline no iPhone**, sem jailbreak, sem LiveContainer, sem anúncios ou paywalls e sem WebView ou streaming remoto.

Baseado no runtime open source [**Kernarium**](https://github.com/imxieyi/Kernarium) (`GPL-2.0-or-later`), com adaptações seletivas sob `GPL-2.0-or-later` documentadas em [UPSTREAM.md](UPSTREAM.md).

## Compilando o IPA Experimental pelo GitHub Actions (Sem Mac Físico)

1. Envie este repositório para o GitHub na branch `main`.
2. Crie o GitHub Release `v0.1.0-alpha` e anexe os arquivos grandes separados (`Lomirium-RootFS-arm64.erofs`, `Lomirium-RootFS-arm64.tar.zst`, `rootfs-manifest.json`, `SHA256SUMS`).
3. Abra **Actions → Build Lomirium iOS ARM64 Runtime & Experimental IPA → Run workflow** (informe `release_tag` = `v0.1.0-alpha` se quiser anexar o `.ipa` automaticamente ao Release).
4. Baixe o `Lomirium-0.1.0-alpha.ipa` (IPA ARM64 não assinado pronto para assinatura via **SideStore**, **AltStore** ou **Sideloadly**).

## Instalação e Diagnóstico no iPhone 16

1. Assine e instale `Lomirium-0.1.0-alpha.ipa` usando SideStore, AltStore ou Sideloadly (iOS 26.0+ obrigatório; sem jailbreak e sem LiveContainer).
2. Abra o **Lomirium** e use o assistente de instalação para baixar o `Lomirium-RootFS-arm64.erofs` com verificação SHA-256 automática, ou importe o `.erofs` manualmente pelo aplicativo Arquivos do iOS.
3. **JIT opcional**: funciona em modo interpretador sem JIT e permite ativação via **StikDebug** quando disponível.
4. **Diagnóstico físico**: toque no ícone de terminal (`>_` — **Developer Tools**) para acompanhar o console do kernel em tempo real, inspecionar serviços Mir/Lomiri, iniciar em **Recovery Mode** ou exportar o pacote de logs via **Export Logs**.

## Créditos Upstream e Licença

Distribuído sob **GPL-2.0-or-later** ([LICENSE](LICENSE)), preservando todos os créditos de [**imxieyi/Kernarium**](https://github.com/imxieyi/Kernarium), adaptações seletivas de [**kobewang126/Kernarium**](https://github.com/kobewang126/Kernarium/tree/release) ([UPSTREAM.md](UPSTREAM.md)), **Ubuntu 24.04.5 LTS**, **UBports / Lomiri**, **Canonical Mir** e **Mesa**.
