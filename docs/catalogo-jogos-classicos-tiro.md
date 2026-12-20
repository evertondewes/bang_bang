# Catálogo de Jogos Clássicos de Tiro — o que a BangBang Engine consegue recriar

> **Documento de pesquisa e priorização.** Levanta os jogos de *light gun* (fliperama e consoles) que servem de referência para a BangBang Engine e classifica **o que dá para fazer com o hardware atual** — laser vermelho 650 nm + projetor 1920x1080 na parede + câmera USB + Godot 4.7.
> Complementa o [`README.md`](../README.md) (§5 e §7) e o [`plano-bangbang-engine.md`](plano-bangbang-engine.md).

**Última atualização:** 2026-12-12 · Fontes listadas no §9.

---

## 1. Resumo em 10 linhas

1. A BangBang Engine não é "um jogo": é um **gabinete de fliperama de tiro** com mira absoluta 1:1 na parede.
2. As famílias que encaixam **quase de graça** são as de **galeria de tiro** (Duck Hunt, Hogan's Alley, Barker Bill's, Police Trainer) e as de **precisão/festa** (Point Blank) — alvos que aparecem, tempo generoso, paleta controlada.
3. A família **faroeste/FMV** (Mad Dog McCree, Fast Draw Showdown) é o DNA original do projeto: exige vídeo, mas a engine já foi desenhada para FMV claro (detector R−G seletivo).
4. A família **rail shooter** (Operation Wolf, Lethal Enforcers, Virtua Cop, Deadstorm Pirates) é o maior salto de produção: precisa de cenário rolando, ondas e recarga.
5. O que **não** encaixa é o que depende de hardware do gabinete: mira telescópica (Silent Scope), sensor de corpo (Police 911), volante (Lucky & Wild), recuo/cadeira vibratória, 4 jogadores.
6. O maior limitador não é o laser: é a **latência de exibição de ~350 ms** (≈ 21 quadros a 60 fps). Ela empurra o design para **janelas de 1,2–2,5 s** e alvos com aviso (telegraph).
7. O segundo limitador é a **paleta R ≤ G**: nenhum elemento pode ter vermelho dominante, então arte "realista com sangue" precisa virar duotone ciano/âmbar — e isso vira **estilo**, não defeito.
8. O terceiro é a **ausência de botão**: recarga precisa ser automática, por ícone na tela, ou por "abaixar a arma" (laser apagado).
9. Com 3 adaptações de engine — **recarga sem botão**, **tiro contínuo** e **dois jogadores (laser verde)** — o catálogo viável quase dobra.
10. O melhor primeiro passo é um **Launcher de fliperama** (menu atirado com o laser) com 4–5 jogos curtos, em vez de um jogo grande.

---

## 2. O que a plataforma impõe ao design

### 2.1 As cinco travas reais

| Trava | Efeito prático | Contorno já existente / possível |
| :--- | :--- | :--- |
| **Mira absoluta por laser** | O ponto na parede **é** a mira. Não existe cursor, nem "mouse", nem mira relativa. | `BaseStage.process_shot()` recebe a coordenada já homografada em 1920x1080. |
| **Latência de exibição ~348–351 ms** (Miracast) | O que o jogador vê na parede é o passado. Reação pura fica injusta. | `BaseTarget.position_history` valida o tiro contra `[50%..100%]` da latência medida. Ainda assim, **alargue as janelas**. |
| **Paleta R ≤ G** | Nada de vermelho/laranja dominante no cenário. Sangue, pele, fogo e sangue de zumbi viram ciano/âmbar. | `AssetLoader.load_texture(path, true)` → `sanitize_image_for_red_laser()`; fundo `#001a33`. |
| **Um tiro por acionamento** | O tracker emite um pacote por **pulso** do laser; não existe estado "gatilho pressionado". Metralhadora não funciona hoje. | Extensão: emitir posição continuamente enquanto o laser estiver aceso (ver §6.2). |
| **Sem botão, sem pedal, sem recuo** | Recarga, cobertura, troca de arma e "sacar" não têm entrada física. | Recarga automática / ícone na tela / laser apagado; cobertura por timer (ver §6). |

### 2.2 Travas físicas do ambiente (fáceis de esquecer)

- **O corpo do jogador tapa a projeção e a câmera.** Ele fica entre projetor/parede e entre câmera/parede. Evite alvos na faixa central-baixa se o jogador ficar de frente; prefira que ele atire **de lado**, como no fliperama.
- **Luz ambiente** muda o piso de ruído do CMOS (`adaptive_threshold` de 28 a 44). Jogo com cenário muito claro (FMV) exige o caminho `gated_jump`, não o excesso de vermelho puro.
- **A parede tem limite.** HUD nos cantos extremos fica fora do campo útil de quem está de lado — mantenha informação vital no terço central.

### 2.3 Escala de viabilidade usada nas tabelas

| Nível | Significado | Esforço típico |
| :--- | :--- | :--- |
| 🟢 **A** | Encaixe direto: `BaseStage` + `BaseTarget` + sprites + som. Nenhuma capacidade nova da engine. | 1–4 dias |
| 🟡 **B** | Adaptação média: ondas, scroll, recarga, penalidade, estados de alvo. Ainda sem tocar no tracker. | 1–2 semanas |
| 🟠 **C** | Adaptação pesada: precisa de capacidade nova (vídeo, tiro contínuo, cobertura, ramificação, 2 jogadores, física). | 2–6 semanas |
| 🔴 **D** | Inviável/baixo retorno: depende de hardware que a plataforma não tem (mira óptica, sensor corporal, volante, recuo, 4 jogadores). | — |

---

## 3. Catálogo por família

### 3.1 Família A — Galeria de tiro pura (o DNA do *Duck Hunt*)

Alvos que surgem, valem ponto, e somem. É o encaixe perfeito: precisão absoluta, tempo controlado, paleta simples.

| Jogo (ano · empresa) | Mecânica-assinatura | Nível | Como fica na BangBang |
| :--- | :--- | :--- | :--- |
| **Duck Hunt** (1984 · Nintendo; *VS. Duck Hunt* arcade 1984) | Patos em parábola, **3 tiros por rodada**, 10 alvos, cão que zomba do erro | 🟢 A | `BaseTarget` com trajetória parabólica em `move()`; 3 tentativas por alvo; cão em sprite sanitizado. Já é a referência do README §5. |
| **Hogan's Alley** (1984 · Nintendo) | Alvos recortados sobem e descem; **não atirar em civis** | 🟢 A | O melhor uso "inteligente" do laser: alvo `criminal`/`civil` com penalidade. Custa 1 dia e ensina o jogador a mirar com calma. |
| **Wild Gunman** (1974 EM / 1984 Famicom · Nintendo) | Duelo: o fora-da-lei "saca" e atira primeiro | 🟡 B | Janela de saque de 1,2–2,5 s. Sem isso, os 350 ms comem o duelo. |
| **Shooting Range** (1989 · Bandai/Tose) | Galeria em rounds de 10 alvos | 🟢 A | Estrutura de round → pontuação → próximo round. |
| **Barker Bill's Trick Shooting** (1990 · Nintendo) | Truques: latas empilhadas, balões, pratos, pato | 🟢 A | Excelente **pacote de minigames** (4–6 provas curtas). |
| **To the Earth** (1989 · Cirque Verte/Nintendo) | Mísseis subindo; tiro antecipado | 🟡 B | Muitos projéteis lentos na tela. |
| **Gotcha! The Sport!** (1987 · Atlus/LJN) | Paintball: marcar sem "matar" | 🟢 A | Trocar furo/sangue por respingo de tinta — resolve o §4.1 do README. |
| **Freedom Force** (1988 · Sunsoft) | Terroristas × reféns, tiro rápido | 🟡 B | Alvos rápidos demais para 350 ms → alargar janelas. |
| **Laser Invasion** (1991 · Konami) | Galeria + chefe com barra de vida | 🟡 B | Introduz "chefe" na engine. |
| **Gumshoe** (1986 · Nintendo) | Plataforma em que **o tiro é o pulo** | 🟠 C | Precisa de estágio com física simples; ideia ótima e original na parede. |
| **Mechanized Attack** (1989 · SNK) | Rail militar, inimigos revidam | 🟡 B | Ver família D. |
| **Clay Pigeon** (1986 · Exidy) · **Skeet Shot** · **Triple Hunt** (1977) · **Shoot Away** (1977) | Pratos e skeet | 🟢 A | Timing curto funciona bem (o projétil já está "na tela"). |
| **Police Trainer** (1996 · P&P) · **Zero Point** (1998) · **Sharpshooter** (1998) · **Lethal Justice** (1996) · **One Shot One Kill** (1996) | Treino: precisão, tempo, headshot, alvo errado | 🟢 A | **Modo treino** que também serve de calibração divertida da mira. |
| **Crackshot** (1985 · Exidy) | Tiro de precisão em alvos pequenos | 🟢 A | |

> **Veredito da família:** das 14 linhas da tabela, **8 são 🟢 A**, 5 são 🟡 B e 1 é 🟠 C. É a família que deve virar o "pacote de lançamento" da engine.

### 3.2 Família B — Faroeste, duelo e "abaixar a arma" (o DNA do *Mad Dog McCree*)

| Jogo (ano · empresa) | Mecânica-assinatura | Nível | Como fica na BangBang |
| :--- | :--- | :--- | :--- |
| **Mad Dog McCree** (1990 · American Laser Games) | FMV; **revólver de 6 tiros com recarga ao esvaziar**; 3 vidas; civil baleado = -1; **showdowns de saque** | 🟡 B | FMV + recarga automática + "abaixar a arma" por laser apagado. A engine já nasceu desse projeto (detector R−G). |
| **Mad Dog II: The Lost Gold** (1992 · ALG) | FMV com **escolha de caminho** | 🟠 C | Ramificação de vídeo (2–3 trilhas) e estado de campanha. |
| **The Last Bounty Hunter** (1994 · ALG) | FMV, 4 caçadores de recompensa | 🟡 B | Variante de Mad Dog com menos cenários. |
| **Fast Draw Showdown** (1994 · ALG) | Duelo puro: **abaixar a arma** e sacar no tempo | 🟡 B | "Abaixar" = sem laser por > 400 ms. Duelo curto, altíssima tensão. |
| **Shootout at Old Tucson** (1994 · ALG) | FMV de duelo em cenário real | 🟡 B | |
| **Gallagher's Gallery** (1992 · ALG) | Melancias, pratos, marreta — humor | 🟢 A | Alvos estáticos + física de "explodir". Ótimo para festa. |
| **Cheyenne** (1984 · Exidy) | Ondas de bandidos, munição contada | 🟡 B | Base para "horda" com munição. |
| **Crossbow** (1983 · Exidy) | Besta; proteger peregrinos (não atirar neles) | 🟡 B | Escudo/proteção em vez de vidas. |
| **Great Guns** (1983 · Stern) | Alvos móveis em cenário fixo | 🟡 B | |
| **Lethal Enforcers II: Gunfighters** (1994 · Konami) | Faroeste digitalizado, revólver de 6 | 🟡 B | Estética duotone combina com a regra R≤G. |
| **Wild West Guns** / **Gunslingers** (2008 · Wii) | Faroeste em minigames | 🟢 A | Pacote de provas curtas. |
| **Who Shot Johnny Rock?** (1991 · ALG) | FMV detetive: atirar em pistas | 🟠 C | Precisa de ramificação + inventário simples. |

> **Veredito:** o FMV faroeste é viável (🟡), mas **depende de vídeo** — que hoje *não existe* no `core_engine`. É o item de engine nº 1 do roadmap (§8).

### 3.3 Família C — FMV urbano/policial/ficção (American Laser Games + vizinhos)

| Jogo (ano · empresa) | Mecânica-assinatura | Nível | Como fica na BangBang |
| :--- | :--- | :--- | :--- |
| **Crime Patrol** (1993 · ALG) | FMV policial, reféns, "não atire no mocinho" | 🟡 B | |
| **Crime Patrol 2: Drug Wars** (1993 · ALG) | Sequência com mais ramificação | 🟠 C | |
| **Space Pirates** (1992 · ALG) | FMV de ficção científica | 🟡 B | Troca de cenário: nave em vez de cidade. |
| **Ground Zero Texas** (1993 · Digital Pictures, Sega CD) | FMV de invasão alienígena no Texas | 🟠 C | Muitos atores e cenas. |
| **Corpse Killer** (1994 · Digital Pictures) | FMV de zumbi | 🟠 C | Sangue vermelho → duotone. |
| **Marbella Vice** (1994 · Picmatic) | FMV espanhol de máfia | 🟠 C | |
| **Zorton Brothers** (1993 · Picmatic) | FMV faroeste | 🟠 C | |

> **Nota técnica de FMV na parede:** Godot 4 toca Ogg/Theora via `VideoStreamPlayer`, mas **o vídeo não pode violar R ≤ G**. Duas saídas: (a) *color grade* no arquivo (LUT puxando vermelhos para âmbar/verde) ou (b) aceitar vermelho no vídeo e contar **apenas** com o `selective_red_jump` já portado do Mad Dog, com o `adaptive_threshold` recalibrado. A saída (a) é mais segura e vira identidade visual.
> **Fonte de imagem:** filmes de faroeste em **domínio público** (Internet Archive: *The Great Train Robbery* 1903, *The General* 1926, *The Phantom Empire* 1935, dezenas de *Westerns* B) permitem montar um "Mad Dog" legal e gratuito.

### 3.4 Família D — Rail shooter com cenário rolando (*Operation Wolf*)

| Jogo (ano · empresa) | Mecânica-assinatura | Nível | Como fica na BangBang |
| :--- | :--- | :--- | :--- |
| **Operation Wolf** (1987 · Taito) | **Metralhadora**, reféns, granadas, scroll horizontal | 🟠 C | Precisa de tiro contínuo (§6.2) + Parallax scroll. |
| **Operation Thunderbolt** (1988 · Taito) | 2 jogadores, scroll vertical | 🟠 C | + 2 players. |
| **Operation Wolf 3** (1994 · Taito) | 2 jogadores, cenas de resgate | 🟠 C | |
| **Line of Fire** (1989 · Sega) | Pseudo-3D *Super Scaler*, 2P | 🟠 C | Pseudo-3D via sprites escalados dá para fazer em 2D. |
| **Mechanized Attack** (1989 · SNK) | Rail militar com chefes | 🟡 B | Alvos que revidam. |
| **Beast Busters** (1989 · SNK) | **3 jogadores**, zumbis | 🟠 C | |
| **Terminator 2: Judgment Day** (1991 · Midway) | Sprites **digitalizados**, 2P, metralhadora | 🟡 B | O duotone "foto tratada" é o estilo natural da paleta segura. |
| **Revolution X** (1994 · Midway) | 3 jogadores; o CD é arma | 🟠 C | |
| **Alien 3: The Gun** (1993 · Sega) | 2P, aliens | 🟠 C | |
| **Space Gun** (1990 · Taito) | Aliens, 2P | 🟠 C | |
| **Laser Ghost** (1990 · Sega) | Rail de terror | 🟠 C | |
| **Jurassic Park** (1993 · Sega) / **The Lost World** (1997) | Dinossauros em rail | 🟠 C | |
| **Deadstorm Pirates** (2010 · Namco) | Piratas, **timing generoso**, canhão | 🟡 B | Talvez o melhor "rail moderno" para adaptar: ritmo lento, alvos grandes. |
| **Rambo** (2008 · Sega) | Rail moderno com cobertura | 🟠 C | |
| **Let's Go Jungle!** (2006) / **Let's Go Island** (2011) | Rail com veículo | 🟠 C | |
| **Transformers: Human Alliance** (2013 · Sega) | Rail de ação | 🟠 C | |
| **Elevator Action Death Parade** (2008 · Taito) | Elevador; alvos por andar | 🟡 B | Estrutura de "andares" é fácil de fazer em 2D. |
| **Golgo 13** (1999 · Eighting/Raizing) | Sniper/rail | 🟠 C | |

> **Veredito:** a família é a mais "arcade" de todas, mas custa caro. **Duas capacidades novas** (tiro contínuo e scroll) liberam metade dela.

### 3.5 Família E — Policial/moderno com cobertura (*Virtua Cop* → *Time Crisis*)

| Jogo (ano · empresa) | Mecânica-assinatura | Nível | Como fica na BangBang |
| :--- | :--- | :--- | :--- |
| **Virtua Cop** (1994 · Sega) | Polígonos 3D, tiro rápido, **recarga automática** | 🟡 B | Sem 3D: silhuetas 2D em camadas + recarga automática (encaixe perfeito). |
| **Virtua Cop 2** (1995 · Sega) | Câmera dinâmica, 2P | 🟠 C | |
| **Virtua Cop 3** (2003 · Sega) | 3D, 2P | 🟠 C | |
| **Time Crisis** (1995 · Namco) | **Pedal de cobertura**, recuo, GunCon | 🟠 C | Cobertura adaptada (§6.3). Sem pedal, vira "timer de cobertura". |
| **Time Crisis II–V** (1997–2015) | Coop, armas variadas, chefes | 🟠 C | |
| **Crisis Zone** (1999 · Namco) | Metralhadora + escudo | 🟡 B | |
| **Confidential Mission** (2000 · Sega) | Espiões, 2P | 🟠 C | |
| **Ghost Squad** (2004 · Sega) | Metralhadoras com recuo, multi-arma | 🟠 C | |
| **Lethal Enforcers** (1992 · Konami) | **Revólver de 6 tiros, recarga automática**, sprites digitalizados | 🟡 B | O encaixe mais perfeito da família: sem botão de recarga e sem cobertura. |
| **Area 51** (1995 · Atari) | Recarga manual, granadas, FMV pré-renderizado | 🟡 B | Recarga por "tiro no ícone" (§6.1). |
| **Area 51: Site 4** (1998) / **Maximum Force** (1997) | Variantes | 🟡 B | |
| **2 SPICY** (2007 · Sega) | **PvP com cobertura** | 🔴 D | Exige 2 jogadores + cover simultâneo. |
| **Silent Scope** (1999 · Konami) | **Mira telescópica física** com zoom óptico | 🔴 D | Não há como replicar o zoom óptico do gabinete. Alternativa fraca: alvos pequenos. |
| **Police 911** (2000 · Konami) | **Sensor de movimento do corpo** (esquiva) | 🔴 D | Precisa de câmera de corpo inteiro + reconhecimento de pose. |

### 3.6 Família F — Terror e zumbis (*House of the Dead*)

| Jogo (ano · empresa) | Mecânica-assinatura | Nível | Como fica na BangBang |
| :--- | :--- | :--- | :--- |
| **The House of the Dead** (1996/97 · Sega) | Zumbis **rápidos**, headshot, resgate de civis | 🟠 C | Ritmo precisa ser freado ~40% por causa da latência. |
| **HOTD 2** (1998) / **III** (2002) / **4** (2005) / **Scarlet Dawn** (2018) | Coop, chefes, armas | 🟠 C | |
| **HOTD: Overkill** (2009 · Headstrong) | Trilha sonora, humor, **recarga por gesto** | 🟠 C | |
| **CarnEvil** (1998 · Midway) | Espingarda com **pump = recarga** | 🟠 C | Pump → segundo laser/sensor ou tecla. |
| **Zombie Raid** (1995 · American Sammy) | Zumbis, rail | 🟡 B | |
| **Crypt Killer** (1995 · Konami) | 3 jogadores, esqueletos | 🟠 C | |
| **Evil Night / Hell Night** (1998 · Konami) | Terror com escopeta | 🟠 C | |
| **Vampire Night** (2000 · Namco/Sega) | Vampiros | 🟠 C | |
| **Silent Hill: The Arcade** (2007 · Konami) | Terror psicológico | 🟠 C | |
| **Golly! Ghost!** (1990 · Namco) / **Bubble Trouble** (1994) | Fantasmas **cartoon**, alvos engraçados | 🟢 A | Perfeito: sem sangue, paleta fácil. |
| **Panic Museum / Haunted Museum** (2010 · Taito) | Museu assombrado | 🟡 B | |

> **Alerta de paleta:** a família inteira depende de **sangue vermelho**. Na BangBang, sangue vira **ciano escuro ou âmbar** — o que muda o tom de "terror gore" para "terror gráfico". Se quiser manter o gore, use o furo de bala com respingo já existente (`spawn_shot_marker`), que tem máscara anti-eco.

### 3.7 Família G — Caça e tiro esportivo (*Big Buck Hunter*)

| Jogo (ano · empresa) | Mecânica-assinatura | Nível | Como fica na BangBang |
| :--- | :--- | :--- | :--- |
| **Big Buck Hunter** e família (2000–2020 · Incredible Technologies / Raw Thrills) | Cervos e patos, **tiro preciso e limpo**, "buck" vale mais | 🟢 A | Alvo animal com `hitbox` pequena + pontuação por parte do corpo. |
| **Deer Hunting USA** (2000) / **Turkey Hunting USA** (2001) / **Trophy Hunting: Bear & Moose** (2003) / **Wing Shooting Championship** (2002) / **Extreme Hunting** (2005) | Variantes de caça | 🟢 A | |
| **Safari Hunt** (1986 · Sega, pack-in do Light Phaser) | Caça em 3 cenários | 🟢 A | |
| **Sega Clay Challenge** (2008) / **Clay Pigeon** (1986) | Pratos | 🟢 A | |
| **Carnival King** (2002) / **Mallet Madness** (1999) | Feira: balões, patos de borracha, toupeiras | 🟢 A | Ótimo para público infantil/festa. |

> **Veredito:** é a família mais **fácil e mais "vendável"** para uso doméstico na parede (crianças, festa, sem violência).

### 3.8 Família H — Festa e minigames de precisão (*Point Blank*)

| Jogo (ano · empresa) | Mecânica-assinatura | Nível | Como fica na BangBang |
| :--- | :--- | :--- | :--- |
| **Point Blank 1/2/3** (1994/99/2000 · Namco) | Minigames de ~10 s: precisão, reflexo, memória, tiro em alvo em movimento | 🟢 A | **O melhor formato para a engine**: 12–20 provas curtas, rejogabilidade infinita, cada prova é uma cena. |
| **Gun Bullet** (1994 · Namco) | Versão arcade japonesa do Point Blank | 🟢 A | |
| **Gunmania** (2000 · Konami) | Coletânea de minigames | 🟢 A | |
| **Ghoul Panic** (1999 · Eighting/Raizing) | Minigames de terror cartoon | 🟡 B | |
| **Tickee Tickats** (1994) / **Target Hits** (1994) | Galerias de festa | 🟢 A | |
| **Wii Play — Shooting Range** (2006) / **Link's Crossbow Training** (2007) | Provas curtas, alvos cartoon | 🟢 A | Referência de ritmo e "game feel". |

### 3.9 Família I — Consoles domésticos (referência de design, não de hardware)

Aqui o valor não é copiar o gabinete, e sim **o catálogo de regras** — porque cada arma doméstica impôs restrições parecidas com as da BangBang (sem recuo, sem pedal, sem metralhadora).

| Plataforma (ano) | Arma | Jogos que valem estudo | Nível |
| :--- | :--- | :--- | :--- |
| **NES** (1985) | Zapper | Duck Hunt, Hogan's Alley, Wild Gunman, Gumshoe, Barker Bill's Trick Shooting, To the Earth, Freedom Force, Gotcha!, Shooting Range, Laser Invasion, Mechanized Attack, Operation Wolf, Bayou Billy, Track & Field II, The Lone Ranger, Day Dreamin' Davey, Chiller, Baby Boomer | 🟢 A / 🟡 B |
| **Master System** (1986) | Light Phaser | Safari Hunt, Shooting Gallery, Gangster Town, Rescue Mission, Missile Defense 3-D, Wanted, Assault City | 🟢 A |
| **SNES** (1992) | Super Scope | Super Scope 6, Battle Clash, Metal Combat: Falcon's Revenge, Yoshi's Safari, Tin Star | 🟡 B |
| **Mega Drive** (1992) | Menacer / Justifier | Menacer 6-Game Cartridge, T2: The Arcade Game, Body Count, Lethal Enforcers I/II | 🟡 B |
| **PlayStation** (1997) | GunCon | Time Crisis, Point Blank 1–3, Elemental Gearbolt, Ghoul Panic, Ninja Assault, Vampire Night, Crisis Zone, Gunfighter, Endgame | 🟡 B / 🟠 C |
| **Dreamcast** (1999) | light gun | HOTD 2, Confidential Mission, Virtua Cop 2 | 🟠 C |
| **Wii** (2006) | Wii Remote + Zapper | Link's Crossbow Training, Ghost Squad, HOTD 2&3 Return, Overkill, RE Umbrella/Darkside Chronicles, Dead Space Extraction, Wild West Guns | 🟢 A / 🟡 B |

---

## 4. Placar do catálogo

| Nível | Aprox. | Perfil |
| :--- | :--- | :--- |
| 🟢 **A** — encaixe direto | **~35 jogos** | Galerias, caça, minigames, treino, truques |
| 🟡 **B** — adaptação média | **~25 jogos** | Faroeste, FMV simples, rail curto, Virtua Cop/Lethal Enforcers |
| 🟠 **C** — adaptação pesada | **~30 jogos** | Rail shooter longo, Time Crisis, HOTD, coop |
| 🔴 **D** — inviável | **~8 jogos** | Silent Scope, Police 911, Lucky & Wild, 2 SPICY, gabinetes com movimento |

**Conclusão quantitativa:** com o que a engine tem **hoje**, dá para fazer **~35 jogos** de verdade. Com as **3 extensões** do §6 (recarga, tiro contínuo, 2 jogadores) + FMV, o catálogo viável sobe para **~60**.

---

## 5. Top 12 — o que construir primeiro

Ordem por **retorno sobre esforço** na parede (não por fama do original).

| # | Projeto proposto | Inspiração | Esforço | Por que primeiro |
| :--- | :--- | :--- | :--- | :--- |
| 1 | **Pato na Parede** | Duck Hunt | 🟢 S (1–2 dias) | Já é o alvo natural do `BaseStage`; valida mira, áudio e pontuação de ponta a ponta. |
| 2 | **Beco dos Bandidos** | Hogan's Alley | 🟢 S (2–3 dias) | Prova o diferencial do laser: **decisão** (atirar ou não) além de precisão. |
| 3 | **Treino de Tiro** | Police Trainer / Zero Point | 🟢 S (1 dia) | Serve de **calibração jogável** da mira e de teste de regressão após cada mudança. |
| 4 | **Cabaré de Truques** | Barker Bill's Trick Shooting | 🟢 S/M (4–6 dias) | 5 provas curtas com objetos físicos (latas, balões, pratos) — ótimo em festa. |
| 5 | **Point Blank da Parede** | Point Blank | 🟢 M (1–2 sem) | Formato de minigames = **rejogabilidade infinita** com pouco asset. |
| 6 | **Caçada** | Big Buck Hunter / Safari Hunt | 🟢 M (1 sem) | Público familiar, sem violência, paleta fácil (verde/mata). |
| 7 | **Duelo ao Sol** | Wild Gunman / Fast Draw Showdown | 🟡 M (1–2 sem) | Implementa "abaixar a arma" (laser apagado) — capacidade reaproveitada em recarga. |
| 8 | **Xerife Digital** | Lethal Enforcers | 🟡 M/L (2 sem) | Estética **duotone digitalizada** transforma a regra R≤G em identidade; recarga automática. |
| 9 | **Mad Dog na Parede** | Mad Dog McCree (FMV) | 🟠 L (3–6 sem) | O projeto original; viabiliza a família FMV inteira e o vídeo de domínio público. |
| 10 | **Operação Lobo** | Operation Wolf | 🟠 L (3–4 sem) | Implementa **tiro contínuo + scroll** — destrava metade da família D. |
| 11 | **Zona de Cobertura** | Time Crisis-like | 🟡 M (1–2 sem) | Cobertura por timer/ícone; ensina o jogador a "esperar" (combina com 350 ms). |
| 12 | **Duelo Verde** | Vs. Duck Hunt / Virtua Cop 2 | 🟠 L (3–4 sem) | 2 jogadores com laser 532 nm + protocolo `player,x,y`. Multiplica o uso da parede. |

**Meta de fliperama:** um **Launcher** (menu atirado com o laser, já previsto no README §7) com 4–5 desses jogos curtos vale mais do que um jogo longo isolado.

---

## 6. Sete adaptações que destravam famílias inteiras

### 6.1 Recarga sem botão (destrava Lethal Enforcers, Area 51, Mad Dog, CarnEvil)
Três padrões, do mais barato ao mais caro:
1. **Automática** (Lethal Enforcers): 6 tiros, recarrega sozinho com animação de 1 s. **Custo zero.**
2. **Tiro no ícone / fora da tela** (comum em ports de Wii): um alvo "pente" fixo no canto, ou um tiro fora da moldura, recarrega. **Custo baixo.**
3. **Abaixar a arma** (Mad Dog/Fast Draw): ausência de pulso de laser por > 400 ms = arma baixa. **Custo baixo**, mas exige estado no `process_shot`/timer.

### 6.2 Tiro contínuo / metralhadora (destrava Operation Wolf, T2, Crisis Zone, Ghost Squad)
Hoje o tracker manda **um pacote por pulso**. Para metralhadora:
- `laser_tracker.py` passa a emitir `"HOLD,<x>,<y>"` a cada N ms enquanto o ponto estiver aceso;
- `BaseStage` converte HOLD em cadência (ex.: 8 tiros/s, com dispersão por `randf_range`);
- penalidade de precisão crescente (spread) para não virar "spray".

### 6.3 Cobertura (destrava Time Crisis, 2 SPICY, Rambo)
- **Automática por timer:** a cada 6 s o jogo força 1,5 s de cobertura (o jogador não atira).
- **Ícone de cobertura:** atirar no escudo entra em cover.
- **Segundo laser / pedal USB** (Arduino → UDP): o ideal, mas é hardware.

### 6.4 Dois jogadores (destrava Vs. Duck Hunt, Virtua Cop 2, HOTD 2, Point Blank 2P)
- **P1** laser vermelho 650 nm · **P2** laser verde 532 nm (já previsto no README §7).
- Protocolo vira `"<player_id>,<sx>,<sy>"`; `laser_tracker.py` roda duas máscaras de cor (R≫G,B e G≫R,B).
- Custo real: **uma segunda fonte laser** + separação de canais na detecção.

### 6.5 FMV (destrava Mad Dog, Crime Patrol, Ground Zero Texas)
- `VideoStreamPlayer` com Ogg/Theora em 1920x1080.
- **Grade de cor obrigatório** para manter R ≤ G (ou confiar no `selective_red_jump`, com threshold recalibrado).
- **Latência por cena:** o hitbox do FMV precisa do mesmo `position_history` — mas aqui o "alvo" é uma região do quadro que aparece em um instante conhecido (a cena é autoral, então a janela pode ser de 1–3 s).
- **Fonte:** filmes de domínio público (Internet Archive) permitem FMV legal e gratuito.

### 6.6 Tiro fora da tela (destrava menus e recarga "off-screen")
Se a câmera enxergar **além da moldura projetada**, a homografia devolve coordenadas fora de `0..1920`. Isso permite:
- recarregar atirando fora da tela (como vários jogos de Wii);
- navegar menus "atirando para o lado";
- detectar "abaixar a arma" de forma explícita.
Requer validar o campo de visão da XWF-1080P além do quadro.

### 6.7 Janelas e dificuldade (não destrava família, mas salva a jogabilidade)
- **Telegraph:** aviso visual/sonoro 400–600 ms antes do alvo valer ponto.
- **Janela mínima:** 1,2 s para alvos móveis, 2,5 s para duelos.
- **Hitbox:** `hitbox_half_size` ×1,3 e `tolerance_bonus` no `find_hit_target()`.
- **Dificuldade:** 3 níveis (como no Mad Dog doméstico) alterando janela, velocidade e número de alvos.

---

## 7. O que não vale a pena (e por quê)

| Jogo | Motivo |
| :--- | :--- |
| **Silent Scope** (1999) | O gabinete tem mira telescópica com zoom óptico real. Sem isso, o jogo perde o único diferencial. |
| **Police 911 / Police 24/7** (2000) | Depende de sensor de corpo inteiro (esquiva física). |
| **Lucky & Wild** (1993) | Volante + arma simultâneos. |
| **2 SPICY** (2007) | PvP com cobertura — precisa de 2 jogadores e cover ao mesmo tempo. |
| **HOTD 4 Special** (2006) | Cadeira vibratória e telas envolventes. |
| **Gunslinger Stratos** (2012) | Duas pistolas por jogador em arena PvP; o deslocamento é feito apontando as armas. |
| **Halo: Fireteam Raven** (2019) / **Star Trek: Voyager** (2002) | 4 jogadores. |
| **Rail Chase** (1991) / **Let's Go Island 3D** (2011) | Assento móvel / 3D estereoscópico. |
| **Music GunGun!** (2011 · Taito) | Ritmo + tiro ao mesmo tempo: a cadência tem de casar com a música, o que exige metralhadora e sincronia de áudio. |

**Regra:** se o jogo original depende de **um atuador físico** (recuo, pedal, volante, cadeira, zoom), a adaptação perde mais do que ganha.

---

## 8. Roadmap sugerido em 4 fases

### Fase 1 — "Fliperama de galeria" (2–3 semanas)
- Launcher com 4 jogos atirados: **Pato na Parede**, **Beco dos Bandidos**, **Treino de Tiro**, **Cabaré de Truques**.
- Novos assets: pato, cão, alvos recortados, pratos, latas; sons (pato, sino, ricochete).
- Nenhuma mudança no tracker. Só `stages/` + `targets/`.
- **Critério de sucesso:** um visitante joga 10 minutos sem instrução.

### Fase 2 — "Precisão e faroeste" (3–4 semanas)
- **Point Blank da Parede** (12 minigames) + **Duelo ao Sol** (abaixar a arma).
- Implementar: vidas, munição, penalidade por civil, timer de round, "abaixar a arma".
- **Critério de sucesso:** 2 jogos com perfis diferentes (festa × tensão) rodando estáveis.

### Fase 3 — "Rail e FMV" (4–8 semanas)
- **Mad Dog na Parede** (FMV com filmes de domínio público) — implementa `VideoStreamPlayer` + grade de cor + estado de cena.
- **Operação Lobo** — implementa tiro contínuo + scroll + ondas.
- **Critério de sucesso:** um jogo com vídeo e um com scroll, ambos jogáveis de ponta a ponta.

### Fase 4 — "Dois jogadores" (3–4 semanas)
- Laser verde + protocolo por jogador + **Duelo Verde** (Vs. Duck Hunt / Virtua Cop 2-like).
- **Critério de sucesso:** dois jogadores simultâneos sem confundir tiros.

---

## 9. Fontes

- [List of light-gun games — Wikipedia](https://en.wikipedia.org/wiki/List_of_light-gun_games) — catálogo por plataforma (arcade, 3DO, Amiga, consoles).
- [Light-gun shooter — Wikipedia](https://en.wikipedia.org/wiki/Light-gun_shooter) — história, design, pedal do Time Crisis, declínio e revival.
- [American Laser Games — Wikipedia](https://en.wikipedia.org/wiki/American_Laser_Games) — catálogo FMV completo e hardware (LaserDisc + Amiga 500).
- [Mad Dog McCree — Wikipedia](https://en.wikipedia.org/wiki/Mad_Dog_McCree) — revólver de 6 tiros, 3 vidas, reféns, *showdowns*.
- [Duck Hunt — Wikipedia](https://en.wikipedia.org/wiki/Duck_Hunt) — 3 tentativas por rodada, *VS. Duck Hunt* com 2 armas.
- [NES Zapper — Wikipedia](https://en.wikipedia.org/wiki/NES_Zapper) — lista de jogos licenciados e não licenciados.
- [Batocera Wiki — Tested games with light gun support](https://wiki.batocera.org/emulators:light_gun_game_spreadsheet) — lista prática e testada de ROMs de arcade.
- Documentação interna: [`README.md`](../README.md) §4 (regras invioláveis), §5 (como criar jogo), §7 (evolução); [`ATUALIZAR.md`](../ATUALIZAR.md) (detector R−G); [`plano-bangbang-engine.md`](plano-bangbang-engine.md).

---

## 10. Lista rápida (índice de consulta)

Nomes por década, só para localizar o jogo e voltar à tabela da família correspondente.

**1969–1989** — Duck Hunt (Sega, 1969) · Sea Devil (1972) · Killer Shark (1972) · Qwak! (Atari, 1974) · Wild Gunman (Nintendo, 1974) · Balloon Gun (Sega, 1975) · Desert Gun (Midway, 1977) · Desert Patrol (Taito, 1977) · Shoot Away (Namco, 1977) · Triple Hunt (Atari, 1977) · Claybuster (Taito, 1978) · Crossbow (Exidy, 1983) · Great Guns (Stern, 1983) · Cheyenne (Exidy, 1984) · VS. Duck Hunt / VS. Hogan's Alley (Nintendo, 1984) · Turkey Shoot (Williams, 1984) · Crackshot (Exidy, 1985) · N.Y. Captor (Taito, 1985) · Shooting Master (Sega, 1985) · Chiller (Exidy, 1986) · Clay Pigeon (Exidy, 1986) · Operation Wolf (Taito, 1987) · Operation Thunderbolt (Taito, 1988) · Beast Busters (SNK, 1989) · Line of Fire (Sega, 1989) · Mechanized Attack (SNK, 1989).

**1990–1999** — Mad Dog McCree (ALG, 1990) · Laser Ghost (Sega, 1990) · Space Gun (Taito, 1990) · Steel Gunner (Namco, 1990) · Golly! Ghost! (Namco, 1990) · Rail Chase (Sega, 1991) · Terminator 2 (Midway, 1991) · Who Shot Johnny Rock? (ALG, 1991) · Lethal Enforcers (Konami, 1992) · Mad Dog II (ALG, 1992) · Space Pirates (ALG, 1992) · Gallagher's Gallery (ALG, 1992) · Alien 3: The Gun (Sega, 1993) · Crime Patrol 1/2 (ALG, 1993) · Jurassic Park (Sega, 1993) · Lucky & Wild (Namco, 1993) · Under Fire (Taito, 1993) · Cops (Atari, 1994) · Fast Draw Showdown (ALG, 1994) · Lethal Enforcers II (Konami, 1994) · Point Blank (Namco, 1994) · Revolution X (Midway, 1994) · Shootout at Old Tucson (ALG, 1994) · Virtua Cop (Sega, 1994) · Area 51 (Atari, 1995) · Crypt Killer (Konami, 1995) · Time Crisis (Namco, 1995) · Virtua Cop 2 (Sega, 1995) · Zombie Raid (1995) · The House of the Dead (Sega, 1996/97) · Gunblade NY (Sega, 1996) · Police Trainer (1996) · Maximum Force (Atari, 1997) · Area 51: Site 4 (1998) · CarnEvil (Midway, 1998) · The House of the Dead 2 (Sega, 1998) · Crisis Zone (Namco, 1999) · Ghoul Panic (1999) · Golgo 13 (1999) · Point Blank 2 (Namco, 1999) · Silent Scope (Konami, 1999) · Zero Point (1998).

**2000–2010** — Big Buck Hunter (Incredible Technologies, 2000) · Confidential Mission (Sega, 2000) · Ninja Assault (Namco, 2000) · Point Blank 3 (Namco, 2000) · Police 911 (Konami, 2000) · Vampire Night (2000) · Deer Hunting USA (2000) · Silent Scope 2 (2000) · Lupin the 3rd: The Shooting (Sega, 2001) · Turkey Hunting USA (2001) · House of the Dead III (Sega, 2002) · Time Crisis 3 (Namco, 2002) · Virtua Cop 3 (Sega, 2003) · Ghost Squad (Sega, 2004) · Lethal Enforcers 3 (Konami, 2004) · Target: Terror (Raw Thrills, 2004) · Extreme Hunting (2005) · House of the Dead 4 (Sega, 2005) · Let's Go Jungle (Sega, 2006) · Time Crisis 4 (Namco, 2006) · 2 SPICY (Sega, 2007) · Silent Hill: The Arcade (Konami, 2007) · Rambo (Sega, 2008) · Elevator Action Death Parade (Taito, 2008) · Razing Storm (Namco, 2009) · Big Buck Hunter Pro (2009).

**2010–hoje** — Deadstorm Pirates (Namco, 2010) · Panic Museum (Taito, 2010) · Sega Golden Gun (2010) · Terminator Salvation (Raw Thrills, 2010) · Let's Go Island (Sega, 2011) · Music GunGun! 2 (Taito, 2011) · Operation G.H.O.S.T. (Sega, 2012) · Transformers: Human Alliance (Sega, 2013) · Jurassic Park Arcade (2014) · Silent Scope: Bone-Eater (Konami, 2014) · Time Crisis 5 (Namco, 2015) · Point Blank X (Namco, 2016) · House of the Dead: Scarlet Dawn (Sega, 2018) · Halo: Fireteam Raven (Raw Thrills, 2019) · Big Buck Hunter Reloaded (2020) · Elevator Action Invasion (Taito, 2021) · Enter the Gungeon: House of the Gundead (2023) · Angry Birds Boom! (Raw Thrills, 2024) · John Wick: Continental Pursuit (2026).
