<p align="center"><img src="Branding/Zyrium-Mark.svg" width="144" alt="Zyrium"></p>
<h1 align="center">Zyrium</h1>
<p align="center">ztOS no iPhone · DKLabs · 0.2.1 Alpha · Horizon · Fuji</p>
<p align="center"><a href="README.md">English</a> · <a href="https://github.com/ViahIsGit/Lomirium/releases/tag/v0.2.1-alpha">Baixar versão</a> · <a href="ZTOS.md">Relatório técnico</a> · <a href="BUILD.md">Compilação</a> · <a href="UPSTREAM.md">Créditos</a></p>

**O Lomirium agora se chama Zyrium.** Esta versão roda o [ztOS](https://github.com/Zerone-Laboratories/ztOS) da Zerone Laboratories localmente no iOS 26 ou superior. O sistema usa Arch Linux ARM e a interface ztMETRO sobre Wayland. O app mantém o SwiftUI, o Kernarium, o teclado, o toque, o terminal, os backups e as ferramentas de diagnóstico.

<img align="right" src="Branding/Zyrium-Horizon.png" width="150" alt="Papel de parede Fuji">

## Atualizar a partir da 0.2.0

Desligue o ztOS e faça backup. Instale o IPA com a mesma identidade de assinatura, sem excluir o app. Toque em **Update ztOS · Keep data** na tela inicial do Zyrium. A mudança no Settings exige a nova imagem EROFS. O disco de dados EXT4 continua em uso. Se você já escolheu outro fundo no ztOS, a configuração pessoal continua valendo.

## Ethernet e Sobre

Escolha o Wi-Fi nos Ajustes do iPhone. O Zyrium mostra a conexão ativa do iOS em **Settings → Network**. Dentro do ztOS, abra **Settings → Ethernet** para ver endereço IPv4, gateway e DNS. O botão **Reconnect Ethernet** solicita uma nova ativação ao NetworkManager e testa o DNS. A conexão pode usar dados móveis quando o iPhone sai do Wi-Fi. A VM recebe uma placa Ethernet virtual, sem acesso direto ao rádio ou à lista de redes próximas.

Em **Settings → about**, consulte a versão do Zyrium, o kernel em uso, CPU, memória, gráficos e os créditos. O novo símbolo em SVG acompanha o wallpaper Fuji original em 3840 × 2160.

## Instalação

1. Desligue o sistema e faça backup antes de atualizar. Exporte os arquivos pessoais que deseja usar no ztOS. **Não apague o app** se quiser manter os dados antigos.
2. Baixe o [IPA do Zyrium](https://github.com/ViahIsGit/Lomirium/releases/download/v0.2.1-alpha/Zyrium-0.2.1-alpha.ipa). Assine o arquivo com uma ferramenta de instalação compatível ou sua conta de desenvolvimento Apple. Para atualizar, preserve a assinatura e o contêiner da instalação anterior.
3. Em **ztOS Setup**, toque em **Download & Install**. Se preferir instalar pelo app Arquivos, confira o SHA-256 e importe a [imagem EROFS do Zyrium](https://github.com/ViahIsGit/Lomirium/releases/download/v0.2.1-alpha/Zyrium-ztOS-arm64.erofs). O disco QEMU original e o TAR.ZST servem para outros usos.
4. Comece com **2 vCPUs, 3072 MiB, gráficos automáticos e Interpreter**. A Ethernet virtual usa a conexão ativa do iPhone, inclusive dados móveis quando o iOS sair do Wi-Fi.
5. O usuário local da imagem original é `zerone`, com senha inicial `toor`. Troque a senha com `passwd` no primeiro uso. O SSH vem desativado.

[Capturas da interface e testes ARM64 no QEMU](TEST-REPORT.md) · [Trechos do log de boot](docs/zyrium/qemu-arm64.txt)

## Dados e recuperação

O ztOS começa com um disco EXT4 separado. Seus dados do Ubuntu Touch continuam no contêiner antigo se o iOS o preservar. Os arquivos não migram automaticamente. Para voltar, reinstale o [Lomirium 0.1.3](https://github.com/ViahIsGit/Lomirium/releases/tag/v0.1.3-alpha) por cima com a mesma identidade de assinatura. O Bundle ID continua sendo `space.dksocial.lomirium`.

O modo automático testa VirGL com EGL e usa llvmpipe se a aceleração falhar. **Developer Tools → Recovery** permite reiniciar o ztMETRO e trocar o renderizador até o próximo boot. Salve o trabalho aberto antes de reiniciar a sessão. O JIT é opcional e requer um provedor compatível com o protocolo do Kernarium.

A interface e o desempenho no iPhone precisam de validação física. Consulte os [testes](TEST-REPORT.md). [Logo](Branding/Zyrium-Mark.svg) · [Papel de parede](Branding/Zyrium-Horizon.png) · [Alterações](CHANGELOG.md)

Zyrium, Kernarium e Andarium usam GPL-2.0-or-later. O espaço de usuário do ztOS usa GPL-3.0-or-later. Os pacotes mantêm as licenças originais. Consulte os [créditos e fontes](UPSTREAM.md).
