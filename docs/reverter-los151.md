# Reverter o SM-T560 para LineageOS 15.1 (backup TWRP `los151_ok`)

Backup feito a 2026-12-07 às 23:11 com o TWRP 3.5.2_9-0, o mesmo que está no tablet.

- **Partições:** Boot, System, Data e EFS.
- **Data:** 3,2 GB, sem encriptação. Inclui as 18 apps já no armazenamento interno, com os dados e as definições.
- **System:** já inclui a Google Play, o GMS e o GSF, por isso **não se instala OpenGApps**.
- **Cópias:** no micro SD em `TWRP/BACKUPS/<série-do-aparelho>/los151_ok` e no PC em `backup\TWRP\...`, com os MD5 conferidos.

## Passos no TWRP

1. Com o tablet desligado, mantém **Power + Home + Vol+** para entrar no TWRP.
2. **Wipe > Format Data**, escreve `yes`.
   - É obrigatório, porque a encriptação corrompida da LOS 16 só sai assim.
   - Apaga o armazenamento interno, que já está perdido de qualquer forma.
   - Não toca no micro SD.
3. **Reboot > Recovery**, para o TWRP voltar a montar a /data já formatada.
4. **Wipe > Advanced Wipe** e marca só **Dalvik/ART Cache, System, Cache**.
   - **Não** marques Micro SD nem Internal Storage.
5. **Restore** e, em *Select Storage*, escolhe **Micro SD**. Abre `los151_ok`:
   - marca **Boot, System, Data**;
   - **não marques EFS**, porque a ROM não lhe mexe e só se repõe se o Wi-Fi ou o número de série desaparecerem;
   - liga *Enable MD5 verification* e faz swipe para restaurar.
6. **Reboot > System**.
   - Se perguntar por *Install TWRP App*, escolhe **Do not install**.
   - O primeiro arranque pode demorar 5 a 10 minutos.

## Depois do arranque

- As apps e os dados ficam como estavam a 7/12 às 23h. As apps instaladas depois disso na LOS 16 não estão no backup e têm de ser reinstaladas pela Play.
- **Não ativar a encriptação** em Definições > Segurança.
- O Family Link pode voltar a ser associado à conta supervisionada. As Opções de programador e o ADB ficam bloqueados, o que é o esperado.
- Se alguma app falhar, há um plano B: o backup por app em `T560_backup` (micro SD e PC). Repõe-se com `.\Tablet-Migracao.ps1 -Modo Restaurar` e precisa de ADB com root.

## Se o restauro falhar

- **Se o TWRP disser que o MD5 não confere:** usa a cópia do PC. Copia a pasta `backup\TWRP\BACKUPS\<série-do-aparelho>\los151_ok` para o mesmo caminho no micro SD e repete a partir do passo 5.
- **Se não arrancar (bootloop):** volta ao TWRP, repete os passos 2 a 6 e copia o `recovery.log` (em Advanced > Copy Log) para analisar.
