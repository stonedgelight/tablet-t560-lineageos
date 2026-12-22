# O que correu mal, e o que mudou por causa disso

Lista dos problemas encontrados na migração de 7 e 8 de dezembro de 2026 e no regresso à ROM anterior. Os números vêm dos registos dessas execuções. Os registos não são publicados, porque têm identificadores do aparelho.

## Antes do backup

### 1. O micro SD estava "adotado"

O cartão estava formatado como memória interna, cifrado. Assim não servia para backups.

O que mudou: as aplicações passaram para a memória interna e o cartão foi formatado como portátil. O `Tablet-Migracao.ps1` só procura volumes públicos e pára com "Nenhum micro SD portatil montado" se não houver nenhum.

## Backup e cópia para o PC

### 2. Cópia para o PC incompleta, sem aviso

No tablet o backup correu bem: 18 aplicações em cerca de três minutos, zero com problemas. A cópia para o PC é que falhou. A ligação caiu a 83% de um APK. Chegaram 93 de 171 ficheiros, um deles cortado a meio. O script assinalou só quatro somas diferentes, todas na mesma pasta.

A causa: o script não olhava para o resultado do `adb pull` e só verificava os ficheiros que tinham chegado.

O que mudou:

- O manifesto `sha256.txt` é gerado no tablet, por aplicação.
- A cópia faz-se pasta a pasta, com até três tentativas.
- Um ficheiro do manifesto que não exista no PC conta como erro.
- Há um modo `CopiarPC` para repetir só a cópia.

Na segunda execução, a pasta `sistema` e as 18 pastas das aplicações ficaram verificadas em cerca de 25 minutos. Uma delas precisou de três tentativas, uma das quais com o tablet dado como desligado.

### 3. A imagem de sistema do TWRP nunca chegava inteira

Na primeira cópia da pasta TWRP chegaram 14 de 16 ficheiros. A imagem de sistema, de 984 MB, falhou cinco tentativas seguidas de `adb pull`: uma parou a 70%, outras nem começaram. O ficheiro `.md5` correspondente também falhou. O `adb pull` recomeça sempre do zero, por isso repetir não resolvia.

O que mudou: os ficheiros com mais de 64 MB passaram a ser copiados em blocos de 32 MB. Cada bloco é cortado com `dd` no tablet, o MD5 é calculado lá, o bloco vem por `adb exec-out` e é comparado no PC. Um bloco que falhe é repetido. No fim, o ficheiro montado é comparado com o `.md5` gravado pelo TWRP.

Na segunda execução, os ficheiros já corretos foram saltados e os 31 blocos chegaram em cerca de 15 minutos, todos à primeira.

### 4. Sessões ADB a cair durante operações longas

As sessões ADB caíam a meio das operações longas.

O que mudou: o trabalho é feito por scripts de shell que correm no próprio tablet. O PC só os envia e lê as linhas de resultado. No restauro desta migração, os scripts foram lançados no tablet com `nohup`, para não dependerem da sessão. O `Tablet-Migracao.ps1` publicado chama-os diretamente.

### 5. Aspas e erros do `adb` no PowerShell 5.1

Os comandos compostos partiam-se nas aspas entre o PowerShell e a shell do Android. O `adb` escreve avisos no canal de erros, e o PowerShell tratava-os como falhas. Um redirecionamento binário feito pelo PowerShell 5.1 corrompe os dados.

O que mudou:

- Os scripts são enviados para `/data/local/tmp` em cada execução, em vez de comandos longos na linha.
- `ErrorActionPreference` fica em `Continue` e os erros são tratados à mão.
- O bloco binário é redirecionado por `cmd /c`.

## Na ROM nova

### 6. Sem serviços Google e sem root para o ADB

A LineageOS 16 acabada de instalar não tinha a Play Store nem root para o ADB.

O que mudou: OpenGApps instalado pelo TWRP, e "Acesso root: Só ADB" nas opções de programador. O script verifica o root logo ao início e explica onde se ativa.

### 7. Uma aplicação grande, com APK dividido, falhou a instalação

Das 18 aplicações, 17 ficaram instaladas com dados à primeira, em cerca de dez minutos. Uma, com dois APK que somam cerca de 170 MB, ficou como "FALTA_INSTALAR". À segunda tentativa instalou sem erro.

O que mudou: o `restore_device.sh` repete a instalação uma vez, cinco segundos depois, antes de desistir.

### 8. Ligações simbólicas partidas num leitor de livros

Os dados da aplicação tinham seis ligações simbólicas para as bibliotecas nativas da instalação antiga. Na ROM nova a pasta de instalação tem outro nome, e as ligações ficaram a apontar para o vazio. O sinal foram seis erros do `chcon` com "No such file or directory".

O que mudou: a função `relink_libs` procura as ligações partidas que apontavam para uma pasta `lib` de instalação e refá-las para a pasta atual.

### 9. Fuso horário e "manter ativo" errados

As definições vindas do sistema antigo traziam o fuso Europe/London e `stay_on_while_plugged_in=0`.

O que mudou: o modo `definicoes` força três valores, que são variáveis no topo do `restore_device.sh`: o fuso, `wifi_sleep_policy` e `stay_on_while_plugged_in`.

### 10. Mensagens "Broken pipe" no registo do restauro

A linha `Failed to write while dumping service package: Broken pipe` aparece várias vezes. Vem de `dumpsys package` ligado a um `grep -m1`, que fecha o canal ao primeiro resultado. As aplicações em causa ficaram com estado OK.

## Depois da migração

### 11. A ROM nova não durou

A LineageOS 16 era mais rápida e tinha a câmara a funcionar. Em poucos dias corrompeu a partição de dados por erro de cifra, duas vezes, sem recuperação possível.

O que mudou: regresso à LineageOS 15.1 com o backup do TWRP. Os passos estão em `reverter-los151.md`.

### 12. O micro SD estragou-se no regresso

O cartão ficou com o sistema de ficheiros estragado. O diagnóstico apontou para o leitor de cartões USB do PC.

O que valeu: a cópia da pasta TWRP feita dias antes para o PC, verificada por MD5 com o `Copiar-TWRP.ps1`. Era a garantia de que o backup continuava inteiro.

### 13. Family Link bloqueia o ADB

Com uma conta supervisionada pelo Family Link como conta principal, o Android bloqueia as opções de programador e o ADB deixa de estar disponível.

O que mudou: o restauro faz-se antes de associar essa conta.
