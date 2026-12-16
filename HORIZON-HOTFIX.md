# Lomirium 0.1.2 Alpha — Horizon Hotfix

DKLabs · Ubuntu Touch 24.04-2.x ARM64 · Kernarium 66be6aed · Bundle ID space.dksocial.lomirium

## Build 4 e rede

A inspeção da EROFS publicada na build 3 encontrou `nameserver 127.0.0.53` em `/etc/resolv.conf`. O script copiava o arquivo do host para baixar pacotes durante o build. O Ubuntu convidado não tinha um serviço escutando nesse endereço. A interface VirtIO recebia endereço e rota por DHCP e as consultas de nomes falhavam.

A nova imagem aponta `/etc/resolv.conf` para a configuração que o NetworkManager gera em `/run`. O serviço migra os links de systemd-resolved e o arquivo antigo de DNS que traz apenas o stub do build. Preserva servidores configurados manualmente. A rede virtual usa a conexão ativa do iPhone.

O Morph Browser usa Qt 6 e os Ajustes usam Qt 5. Os dois recebem a plataforma cliente Wayland e Mesa EGL pelos seus launchers. O teste ARM64 reproduziu o erro de TLS estático dos Ajustes ao carregar o Libhybris, mesmo usando Wayland. O launcher dos Ajustes aplica a reserva de 16 KiB já usada na sessão Lomiri. O Morph conserva o sandbox do WebEngine. A imagem inclui Galculator, Mousepad, Ristretto e Xarchiver por APT.

## Diagnóstico

O compositor do sistema alcançou READY e o PAM autenticou phablet. O login do LightDM iniciou a sessão c1. O diretório do logind apareceu como phablet com modo 0700. O alvo ubuntu-touch-session-unencrypted.target requer lomiri-full-greeter.service. O modo full-shell inativo, por si só, não indica falha. O Polkit tem uma espera explícita de três segundos antes da execução.

Na reprodução ARM64, ambas as migrações terminaram. QtMir detectou Virtual-1 em 540 × 960. O último erro do processo foi a falta de TLS estático para libhybris/linker/q.so. A dependência da sessão falhou e o LightDM iniciou o greeter, que também registrou a falha de TLS. O status de fscrypt em OverlayFS e a ausência do tablet na API de touchscreen foram reproduzidos separadamente. Nenhum dos dois impediu o lançamento do QtMir.

## Mudanças

- GLVND seleciona Mesa. A imagem também registra o provedor EGL Android. A seleção do Mesa sozinha não eliminou todos os acessos ao Libhybris. A sessão recebe reserva de TLS de 16 KiB para carregamento tardio. O wrapper QtMir conserva mirserver e o protocolo de prontidão original. O sistema testa GBM e permite llvmpipe. O spinner continua controlado pelo compositor.
- O login consulta candidatos a PartOf em lote. A construção configura fscrypt sem criptografar diretórios. As migrações e as sessões PAM permanecem habilitadas.
- O serviço de entrada tenta os sockets do sistema e do usuário separadamente. Um tablet absoluto QEMU é diferente do multitouch Kernarium. O convidado restringe suspensão por systemd e gravações diretas de repowerd.
- Perfil equilibrado de 2 vCPUs e até 3072 MiB. JIT continua opcional. O limite de apresentação Metal não controla a frequência da CPU. Os avisos RCU permanecem habilitados.
- O initramfs dispensa grep. Somente discos novos com marcador podem ser formatados no modo persistente. Um disco desconhecido ou uma falha grave do e2fsck interrompe a montagem. O modo temporário utiliza outro arquivo.
- A rede DHCP usa SLiRP e a rota ativa do iPhone. O Ubuntu vê Ethernet e pode usar dados móveis. Não recebe credenciais do Wi-Fi.
- O agente aceita cmd e op. Developer Tools oferece reinício de LightDM ou Lomiri e seleção de software ou modo automático. Refresh Export coleta o journal do boot até 2,5 MB e até 400 KB finais por arquivo de log. Revise dados pessoais antes de compartilhar.

## Atualização e validação

Desligue o sistema, faça um backup do disco e mantenha o mesmo Bundle ID e assinatura compatível. Importe a EROFS nos ajustes sem apagar os dados. O app e a imagem devem ser atualizados juntos. A camada superior pode preservar arquivos antigos em /etc. Mantenha a imagem anterior para reversão.

No QEMU TCG com Linux Debian 6.12.117 ARM64 foram observados EROFS, EXT4, DHCP 10.0.2.15, login, llvmpipe, persistência de arquivo e desligamento systemd. Os ensaios curtos com 1, 4 e 6 vCPUs montaram a imagem e calcularam SHA-256 antes do desligamento. O teste com 6 registrou atraso de hrtimer. Esses testes não isolam a causa dos stalls no interpretador do Kernarium.

A validação no iPhone precisa confirmar tela inicial, teclado, gestos, VirGL, reconexão de rede, desligamento, recuperação e estabilidade sob pressão de memória. O IPA de CI pode exigir assinatura antes da instalação.

## Segunda falha reproduzida

Na execução seguinte, o servidor aninhado registrou QMirServer - Mir failed to start. A primeira tentativa iniciou às 19h47min03s e falhou às 19h47min07s após iniciar o processo Qt às 19h46min53s. A tentativa seguinte passou de 19h47min27s a 19h47min38s. O servidor do sistema permaneceu ativo. O greeter de contingência recebeu configuração explícita de EGL e TLS porque o LightDM o inicia fora do gerenciador de phablet.

Na compilação ARM64 59ab05 de QtMir, MirServerThread::waitForMirStartup seleciona 10 segundos ou 100 segundos sob instrumentação. O helper lomirium-qtmir-startup escolhe o prazo já existente de 100 segundos para o convidado emulado. Verifica o SHA-256 de toda a biblioteca e a instrução original antes de gerar uma cópia em /run. Não altera a biblioteca do APT. Uma atualização desconhecida conserva o comportamento do fornecedor. O processo ainda precisa confirmar prontidão. O limite do serviço e os detectores do RCU permanecem intactos.

O journal registrou NoReply em ofono-setup apesar de o modem estar desativado. Os serviços de configuração e indicador de telefonia agora verificam se o oFono está ativo. As interfaces de rede virtuais continuam independentes.

## Build 3 e desempenho

O Lomirium usa o caminho gráfico do Kernarium compartilhado com Andarium. No iPhone, o Linux usa Mesa e VirGL sobre VirtIO GPU. O host traduz os comandos em Metal usando Zink e KosmicKrisp. Ativamos o cache compartilhado de shaders antes de carregar o runtime.

O seletor consulta a capacidade 3D via DRM, abre uma superfície GBM, limpa um pixel em GLES, verifica o valor lido e confirma a troca de buffers. O diagnóstico mostra o nome do renderizador ou o motivo da seleção de llvmpipe. Com interpretador ou software forçado, a escala adaptativa nominal cai para 65% da dimensão nativa. Em 1179 × 2556 isso reduz a área renderizada para cerca de 42%.

O novo fluxo de JIT permite usar qualquer provedor que implemente a preparação de memória do Kernarium e tenha permissão de depuração para o processo. A opção de conectar um provedor espera por até 90 segundos. O loader valida a região para a configuração real da VM. O StikDebug é um atalho para o mesmo fluxo. A preparação real com cada provedor exige teste físico e assinatura compatível.

O usuário relatou que a versão anterior abriu o Lomiri no iPhone e apresentou lentidão. Em QEMU ARM64, o novo probe passou com `virgl (LLVMPIPE)` via Xvfb e selecionou llvmpipe com VirtIO 2D ou com a opção de software forçada. O compositor do sistema usou Mesa KMS e VirGL. LightDM autenticou phablet, o QtMir iniciou o Mir aninhado e o agente concluiu um desligamento pelo systemd. A janela de teste terminou com o spinner visível. O renderizador do host de testes era llvmpipe. A tela inicial, a latência e o backend Metal precisam de validação no iPhone.
