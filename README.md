# Larp Deck

Launcher independente para Windows. Detecta a GPU, permite escolher o Larp para AMD, NVIDIA ou AMD comunitário e inicia o runner em modo Series S ou Series X. A interface está disponível em português, inglês e espanhol.

## Download

Baixe **Larp-Deck-Windows.zip** pela página de [Releases](https://github.com/filipe131115/larp-deck/releases), extraia a pasta completa e abra **Larp Deck.exe**. Caso o Windows bloqueie os scripts extraídos, use **Propriedades → Desbloquear** no ZIP antes de extrair novamente.

Escolha a pasta que contém **game_scarlett_master.exe**. O botão **Baixar / atualizar** instala o runner selecionado e permite abrir a engrenagem e ajustar as opções antes de jogar. O botão **Jogar** instala o runner na primeira vez, se necessário.

Os runners são instalados em **%LOCALAPPDATA%\LarpDeck**, separados por variante e versão. Cada pacote é conferido pelo SHA-256 divulgado na API do GitHub.

![Tela principal do Larp Deck](art/preview.png)

Para compilar o executável a partir do código-fonte no Windows, execute **src/Build-LarpDeck.ps1**. Ele usa o compilador do .NET Framework e os assemblies do Windows PowerShell.

## Créditos

- Larp para Windows AMD e NVIDIA por [larpcity/larp](https://github.com/larpcity/larp).
- Variante comunitária AMD por [iceboerg00/larp-amd](https://github.com/iceboerg00/larp-amd). O launcher da versão 4.5.1 serviu de referência para o painel de ajustes.
- Postal de Vice City por [Rockstar Games](https://www.rockstargames.com/VI/media/artwork-wallpapers).

O pacote do Larp Deck contém a interface do launcher e suas artes. O jogo e os runners são arquivos separados.
