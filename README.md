# Tablet T560: mudar de ROM sem perder as apps

> Scripts para levar as aplicações, os dados e as definições de um Samsung Galaxy Tab E de uma ROM LineageOS para outra, com cópias verificadas para o PC e um caminho de regresso documentado.

**English summary:** A small kit (PowerShell on the PC, shell scripts on the device) that backs up user apps with their private data, permissions and settings from a rooted-ADB LineageOS tablet, copies everything to the PC with SHA-256 and MD5 verification over an unreliable Wi-Fi ADB link, and restores it on a freshly flashed ROM. It was written for a Galaxy Tab E (SM-T560/T561) moving from LineageOS 15.1 to 16.0. The migration worked; the new ROM did not last, and the kit's verified TWRP copy is what made the rollback possible.

## Porquê

O tablet é um Samsung Galaxy Tab E de 9,6 polegadas, usado sobretudo pelo meu filho. Corria uma LineageOS 15.1 não oficial (Android 8.1), estável no Wi-Fi mas fraca nos jogos e com a câmara sem funcionar. Havia uma LineageOS 16 (Android 9) com relatos de melhor desempenho.

Mudar de ROM apaga tudo. Um backup do TWRP serve para voltar à ROM antiga, mas não serve para levar as aplicações para a ROM nova, e com elas vão as definições e o progresso dos jogos.

Faltava portanto uma ferramenta que fizesse três coisas: guardar cada aplicação com os seus dados, repô-la num sistema acabado de instalar, e garantir pelo caminho que as cópias no PC estão mesmo inteiras, porque a ligação ADB por Wi-Fi deste tablet cai com frequência.

## O que faz

- **Inventário**: lista as aplicações instaladas pelo utilizador, com data, loja de origem e versão, e compara com um catálogo editável (`apps.csv`).
- **Backup por aplicação** (no tablet, como root): APK e divisões, dados privados, dados protegidos do dispositivo, dados externos, OBB, permissões concedidas, operações de aplicação (`appops`) e um manifesto SHA-256.
- **Backup de definições**: definições do Android, propriedades do sistema, lista de pacotes, redes Wi-Fi e lista de contas.
- **Cópia para o PC com verificação**: pasta a pasta, com novas tentativas, comparando cada ficheiro com o manifesto gerado no tablet.
- **Cópia do backup do TWRP para o PC**: ficheiros grandes em blocos de 32 MB, cada bloco verificado por MD5 e repetido se falhar; retoma onde parou.
- **Verificação sem tablet**: confirma no PC, a qualquer momento, que as aplicações e o backup do TWRP continuam íntegros e, se for indicado, também o ficheiro da ROM.
- **Restauro na ROM nova**: instala a partir dos APK guardados; se faltar algum, tenta a Play Store (abre a página e carrega em "Instalar") ou, para o SmartTube, a última versão publicada no GitHub. Depois injeta os dados com o dono, o grupo e o contexto SELinux certos, repõe permissões e uma lista segura de definições.
- **Guia de regresso** à ROM anterior pelo TWRP.

O script principal nunca formata, nunca apaga backups e nunca reinicia o tablet.

## Como funciona

```
PC (PowerShell)                          Tablet (shell, root por ADB)
Tablet-Migracao.ps1  --adb push-->       backup_device.sh / restore_device.sh / inventario.sh
        |                                        |
        |  <------ linhas de resultado ----------+
        |
        +-- adb pull, por pasta, com SHA-256  -->  backup\T560_backup\
Copiar-TWRP.ps1      -- blocos de 32 MB, MD5 -->   backup\TWRP\
Verificar-Backup.ps1 (só no PC)
```

O PC orquestra; o trabalho é feito no próprio tablet por três scripts de shell enviados para `/data/local/tmp` em cada execução. Assim evitam-se os problemas de aspas entre o PowerShell e a shell do Android, e os comandos longos não dependem da ligação.

**O que se guarda por aplicação**

| Ficheiro | Conteúdo |
|---|---|
| `apk/*.apk` | APK base e divisões, copiados da pasta de instalação |
| `data.tgz` | `/data/data/<pacote>`, sem `lib`, `cache` e `code_cache` |
| `user_de.tgz` | `/data/user_de/0/<pacote>` |
| `ext_data.tgz`, `obb.tar` | `Android/data` e `Android/obb` do armazenamento partilhado |
| `perms.txt`, `appops.txt` | permissões concedidas e operações de aplicação |
| `meta.txt` | versão, instalador e data da primeira instalação |
| `sha256.txt` | soma de verificação de cada ficheiro da pasta |

**O restauro, passo a passo, para cada aplicação**

1. Se não estiver instalada, instala os APK guardados numa sessão `pm install-create` (suporta APK divididos) e indica a Play Store como instalador, para as atualizações continuarem a chegar. Repete uma vez se falhar.
2. Se a versão instalada for mais antiga do que a do backup, não injeta dados (os dados de uma versão mais nova podem não abrir numa mais antiga).
3. Pára a aplicação, limpa os dados e extrai o `data.tgz`.
4. Corrige o dono para o novo identificador da aplicação (que muda de uma instalação para outra), o grupo e o modo das pastas de cache, e copia o contexto SELinux da pasta de dados acabada de criar.
5. Refaz as ligações simbólicas que apontavam para as bibliotecas nativas da instalação antiga.
6. Copia os dados externos pela vista `/sdcard`, para o sistema tratar dos donos.
7. Volta a conceder as permissões e repõe as operações de aplicação relevantes.

**Verificar, porque a ligação cai.** Na primeira cópia para o PC chegaram 93 de 171 ficheiros, um deles cortado a meio, e o script só assinalou quatro somas diferentes: não olhava para o resultado do `adb pull` e só verificava os ficheiros que tinham chegado. Daí em diante a regra passou a ser: o manifesto é gerado no tablet, e no PC um ficheiro em falta conta como erro.

Para a imagem de sistema do TWRP (984 MB) nem as novas tentativas chegavam, porque o `adb pull` recomeça sempre do zero. A solução foi cortar em blocos com `dd` no tablet, calcular lá o MD5 de cada bloco, trazer o bloco por `adb exec-out` e comparar. Uma queda do Wi-Fi custa no máximo um bloco de 32 MB.

## Hardware e requisitos

- **Tablet**: Samsung Galaxy Tab E 9.6. O sistema identifica-se como SM-T561 (ROM `gtel3g`). Tenho-o como um SM-T560 a correr a ROM do T561.
- **ROM de origem**: LineageOS 15.1 não oficial, compilação de 20/08/2024 (Android 8.1).
- **ROM de destino testada**: LineageOS 16.0 não oficial (Android 9), com OpenGApps pico ARM 9.0.
- **Recovery**: TWRP 3.5.2_9-0.
- **Cartão micro SD** formatado como armazenamento portátil (não "adotado").
- **PC**: Windows com PowerShell 5.1 e `adb` (Android platform-tools).

No tablet são precisos: depuração ADB, ADB por rede ou cabo USB, e acesso root para o ADB (em LineageOS: Opções de programador, "Acesso root", "Só ADB").

As ROM, o OpenGApps e o TWRP são de terceiros e não vêm no repositório.

## Instalação

1. Instalar as platform-tools e confirmar que `adb devices` vê o tablet.
2. Copiar a pasta do repositório para um disco local com espaço. Não usar uma pasta sincronizada com a nuvem: os backups têm vários GB.
3. Copiar `apps.exemplo.csv` para `apps.csv` e pôr lá as aplicações a migrar (uma por linha):

```
Pacote;Nome;Loja;Restaurar;Instalada_em;Versao;Notas
org.exemplo.app;Aplicação de exemplo;Play;Sim;2026-01-01;1.0;
```

`Loja` pode ser `Play`, `GitHub` ou outro texto; só as duas primeiras têm instalação automática de recurso.

## Utilização

Na ROM antiga:

```powershell
.\Tablet-Migracao.ps1 -Modo Inventario          # ver o que está instalado e o que falta no catálogo
.\Tablet-Migracao.ps1 -Modo Backup              # guarda no micro SD e copia para .\backup no PC
.\Tablet-Migracao.ps1 -Modo CopiarPC            # só repete a cópia para o PC, se tiver falhado
```

Depois de fazer o backup completo no TWRP (Boot, System, Data e EFS) para o micro SD:

```powershell
.\Copiar-TWRP.ps1 -Dev <ip-do-tablet>:5555      # traz a pasta TWRP para o PC, verificada por MD5
.\Verificar-Backup.ps1                          # confirma tudo no PC antes de apagar o tablet
.\Verificar-Backup.ps1 -RomZip <ficheiro-da-rom.zip> -RomSha <sha256>   # idem, mais o zip da ROM na pasta-mãe
```

Instalar a ROM nova pelo TWRP, ativar a depuração e o root para o ADB, e então:

```powershell
.\Tablet-Migracao.ps1 -Modo Restaurar
.\Tablet-Migracao.ps1 -Modo Restaurar -PreferirPlay -Wifi   # versões da Play e redes Wi-Fi
```

Parâmetros úteis: `-Ip` (salta a procura na rede), `-SemCopiaPC`, `-SemDefinicoes`, `-TimeoutPlayMin`, `-ModeloEsperado` (padrão do modelo; se não bater, só mostra um aviso).

Sem `-Ip`, o script usa o primeiro dispositivo que o `adb` já conhece; se não houver nenhum, procura a porta 5555 nas redes `/24` do PC.

## Estrutura do repositório

```
Tablet-Migracao.ps1      orquestrador no PC: Inventario, Backup, CopiarPC, Restaurar
backup_device.sh         corre no tablet: guarda aplicações, dados e definições
restore_device.sh        corre no tablet: instala, injeta dados, permissões, definições, Wi-Fi
inventario.sh            corre no tablet: lista as aplicações do utilizador
Copiar-TWRP.ps1          cópia da pasta TWRP em blocos verificados
Verificar-Backup.ps1     verificação de tudo no PC, sem tablet
apps.exemplo.csv         catálogo de exemplo
docs/
  reverter-los151.md     regresso à ROM anterior pelo TWRP, passo a passo
  o-que-correu-mal.md    a lista completa de problemas e correções
README.md
LICENSE                  MIT
.gitignore
.gitattributes
```

## Objetivos e decisões

**Objetivo.** Experimentar uma ROM mais recente sem perder as aplicações e os dados, e poder voltar atrás.

**O que foi atingido**

- Backup de 18 aplicações com dados e definições: 1,1 GB, 171 ficheiros, verificado no micro SD e no PC.
- Backup do TWRP (Boot, System, Data, EFS): 16 ficheiros, 4,2 GB, verificado por MD5 nos dois sítios.
- Restauro na LineageOS 16: as 18 aplicações instaladas com dados e permissões, 17 à primeira e uma à segunda tentativa.

**O que correu mal, e o que mudou por causa disso**

| Problema | Correção |
|---|---|
| O micro SD estava "adotado" como memória interna (cifrado), inútil para backups | Mover as aplicações para a memória interna e formatar o cartão como portátil |
| Cópia para o PC incompleta sem aviso | Verificação contra o manifesto do tablet, tentativas por pasta, modo `CopiarPC` |
| Imagem de 984 MB nunca chegava inteira por Wi-Fi | Cópia em blocos de 32 MB com MD5 por bloco |
| Sessões ADB a cair durante operações longas | Trabalho feito por scripts no tablet; no restauro, lançados com `nohup` |
| Aspas e erros do `adb` no PowerShell 5.1 | Scripts enviados para o tablet; `ErrorActionPreference` em `Continue` e erros tratados à mão; redirecionamento binário por `cmd /c` |
| A ROM nova vinha sem serviços Google e sem root para o ADB | OpenGApps instalado pelo TWRP; root "Só ADB" nas opções de programador |
| Uma aplicação grande, com APK dividido, falhou a instalação | Segunda tentativa automática |
| Num leitor de livros, as ligações simbólicas dos dados apontavam para as bibliotecas da instalação antiga | Função que refaz essas ligações depois de injetar os dados |
| Fuso horário e "manter ativo" errados vindos do sistema antigo | Valores passaram a ser forçados no restauro |

**E o final, que não foi o esperado.** A LineageOS 16 era mais rápida e tinha a câmara a funcionar, mas em poucos dias corrompeu a partição de dados por erro de cifra, duas vezes, sem recuperação possível. Decidi voltar à 15.1 com o backup do TWRP.

O regresso teve o seu próprio acidente: o micro SD ficou com o sistema de ficheiros estragado (o diagnóstico apontou para o leitor de cartões USB do PC). Nessa altura, a cópia verificada no PC, feita dias antes com `Copiar-TWRP.ps1`, era a garantia de que o backup continuava inteiro.

Outra descoberta: com uma conta supervisionada pelo Family Link como conta principal, o Android bloqueia as opções de programador e o ADB deixa de estar disponível. O restauro tem de ser feito antes de associar essa conta.

## Estado e limitações

Arquivado. O tablet voltou à LineageOS 15.1 e está em uso; o kit fica como ferramenta para uma próxima tentativa.

- Testado uma vez, de Android 8.1 para Android 9, num único aparelho.
- Precisa de root para o ADB. Não serve para ROM de fábrica sem root.
- Não guarda contas nem sessões de serviços: é preciso voltar a iniciar sessão. Também ficam por fazer à mão os widgets, o ecrã inicial e o papel de parede.
- A instalação automática pela Play Store depende do texto dos botões (português e inglês) e de haver uma conta Google no tablet.
- Repor as redes Wi-Fi substitui o ficheiro de configuração do sistema; só faz sentido entre versões próximas do Android.
- O fuso horário e duas definições de energia são forçados no restauro. Os valores estão em variáveis no topo do `restore_device.sh` (por omissão, Europe/Lisbon).
- O armazenamento interno (fotografias, transferências) não é coberto: copiar à parte, por USB.

## Segurança e privacidade

- Os backups contêm dados privados das aplicações, as palavras-passe das redes Wi-Fi guardadas, os nomes das contas do tablet e, no backup do TWRP, a partição EFS (identidade do aparelho). **Nunca** devem ir para um repositório nem para uma pasta sincronizada.
- O root por ADB e o ADB por rede dão controlo total do tablet a quem estiver na mesma rede. Ligar só durante a migração e desligar no fim.
- O restauro corre `pm clear` em cada aplicação antes de injetar os dados: os dados que estiverem na ROM nova são substituídos.
- O repositório não inclui backups, registos de execução, o catálogo real de aplicações, ROM, GApps nem identificadores do aparelho.

## Como foi feito

Feito por mim em sessões de trabalho com o Claude Code, entre 7 e 12 de dezembro de 2026, com todos os passos executados no tablet real por ADB.

## Licença

MIT. Dependências de terceiros mantêm as suas licenças (LineageOS, TWRP, OpenGApps, SmartTube); nenhuma é redistribuída aqui.

---
André Carmo · andrecarmo.pt
